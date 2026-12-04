#!/usr/bin/env python3
"""Converts a NeMo FastConformer CTC model to an 8-bit .axm without PyTorch.

usage: convert.py MODEL.nemo OUT.axm
"""

import collections
import io
import pickle
import sys
import tarfile
import zipfile

import numpy as np
import yaml

import axm

TORCH_TYPES = {
    "FloatStorage": np.float32,
    "HalfStorage": np.float16,
    "DoubleStorage": np.float64,
    "LongStorage": np.int64,
    "IntStorage": np.int32,
    "ShortStorage": np.int16,
    "CharStorage": np.int8,
    "ByteStorage": np.uint8,
    "BoolStorage": np.bool_,
}


class StorageType:
    def __init__(self, name):
        self.name = name


def rebuild_tensor(storage, offset, size, stride, requires_grad=False, backward_hooks=None, metadata=None):
    if len(size) == 0:
        return np.array(storage[offset])
    item = storage.itemsize
    view = np.lib.stride_tricks.as_strided(storage[offset:], shape=tuple(size), strides=tuple(s * item for s in stride))
    return np.ascontiguousarray(view)


class Unpickler(pickle.Unpickler):
    def __init__(self, f, zf, prefix):
        super().__init__(f)
        self.zf, self.prefix, self.cache = zf, prefix, {}

    def find_class(self, module, name):
        if (module, name) == ("collections", "OrderedDict"):
            return collections.OrderedDict
        if (module, name) == ("torch._utils", "_rebuild_tensor_v2"):
            return rebuild_tensor
        if (module, name) == ("torch._utils", "_rebuild_parameter"):
            return lambda data, requires_grad, backward_hooks: data
        if module == "torch" and name in TORCH_TYPES:
            return StorageType(name)
        raise pickle.UnpicklingError(f"refused global {module}.{name}")

    def persistent_load(self, pid):
        kind, stype, key, _location, _numel = pid
        if kind != "storage" or not isinstance(stype, StorageType):
            raise pickle.UnpicklingError(f"unexpected persistent id {pid!r}")
        if key not in self.cache:
            raw = self.zf.read(f"{self.prefix}/data/{key}")
            self.cache[key] = np.frombuffer(raw, dtype=TORCH_TYPES[stype.name])
        return self.cache[key]


def read_weights(raw):
    zf = zipfile.ZipFile(io.BytesIO(raw))
    names = zf.namelist()
    pkl = [n for n in names if n.endswith("/data.pkl")][0]
    prefix = pkl[: -len("/data.pkl")]
    if f"{prefix}/byteorder" in names and zf.read(f"{prefix}/byteorder").strip() != b"little":
        raise SystemExit("big-endian checkpoint")
    with zf.open(pkl) as f:
        return {k: np.asarray(v) for k, v in Unpickler(f, zf, prefix).load().items()}


def read_nemo(path):
    weights = config = None
    with tarfile.open(path) as tar:
        for member in tar:
            if member.name.endswith("model_weights.ckpt") and weights is None:
                weights = read_weights(tar.extractfile(member).read())
            elif member.name.endswith("model_config.yaml") and config is None:
                config = yaml.safe_load(tar.extractfile(member).read().decode("utf-8"))
    if weights is None or config is None:
        raise SystemExit(f"{path}: no model_weights.ckpt or model_config.yaml")
    return weights, config


def options(cfg):
    pre, enc = cfg["preprocessor"], cfg["encoder"]
    att = enc.get("att_context_size", [-1, -1])
    if att and isinstance(att[0], list):
        att = att[0]
    ctc = cfg.get("aux_ctc", {}).get("decoder") or cfg.get("decoder", {})
    return {
        "normalize": pre.get("normalize", "per_feature"),
        "causal_subsampling": bool(enc.get("causal_downsampling", False)),
        "xscale": bool(enc.get("xscaling", False)),
        "conv_norm": enc.get("conv_norm_type", "batch_norm"),
        "conv_causal": enc.get("conv_context_size") == "causal",
        "att_context": att,
        "att_style": enc.get("att_context_style", "regular"),
        "tokens": list(ctc.get("vocabulary", [])) + ["<blk>"],
    }


def convert(src, opts):
    n_layers = 1 + max(int(k.split(".")[2]) for k in src if k.startswith("encoder.layers."))
    att_left, att_right = opts["att_context"]
    if opts["att_style"] == "chunked_limited" and att_right >= 0 and att_left < 0:
        chunk = att_right + 1
        att_left = -(-420 // chunk) * chunk
    d_model = src["encoder.layers.0.norm_out.weight"].shape[0]
    sub_ch = src["encoder.pre_encode.conv.0.weight"].shape[0]
    vocab = src["ctc_decoder.decoder_layers.0.weight"].shape[0]
    config = {
        "arch": "fastconformer_ctc",
        "n_layers": n_layers,
        "d_model": d_model,
        "n_heads": src["encoder.layers.0.self_attn.pos_bias_u"].shape[0],
        "ff_dim": src["encoder.layers.0.feed_forward1.linear1.weight"].shape[0],
        "conv_kernel": src["encoder.layers.0.conv.depthwise_conv.weight"].shape[-1],
        "sub_channels": sub_ch,
        "sub_factor": 8,
        "n_mels": src["preprocessor.featurizer.fb"].shape[1],
        "vocab": vocab,
        "blank": vocab - 1,
        "sample_rate": 16000,
        "n_fft": 512,
        "hop": 160,
        "win": 400,
        "preemph": 0.97,
        "normalize_per_feature": int(opts["normalize"] == "per_feature"),
        "normalize_fixed": int(opts["normalize"] == "fixed"),
        "normalize_chunked": int(opts["normalize"] == "chunked"),
        "causal_subsampling": int(opts["causal_subsampling"]),
        "causal_subsampling_freq": int(opts["causal_subsampling"]),
        "xscale": int(opts["xscale"]),
        "conv_layer_norm": int(opts["conv_norm"] == "layer_norm"),
        "conv_causal": int(opts["conv_causal"]),
        "conv_chunked": 0,
        "att_left": att_left,
        "att_right": att_right,
        "att_chunked": int(opts["att_style"] == "chunked_limited"),
        "hard_activations": 0,
        "weights": "q8",
    }
    tensors, order = {}, []

    def add(name, dtype, arr, shape=None):
        tensors[name] = (dtype, tuple(shape if shape is not None else arr.shape), arr.tobytes())
        order.append(name)

    def add_matrix(name, w):
        w = w.astype(np.float32)
        amax = np.abs(w).max(axis=1)
        scale = np.where(amax > 0, amax / 127.0, 1.0).astype(np.float32)
        q = np.clip(np.round(w / scale[:, None]), -127, 127).astype(np.int8)
        add(name, axm.I8P3, axm.pack3(q), shape=w.shape)
        add(name + ".scale", axm.F32, scale)
        add(name + ".wsum", axm.I32, axm.row_sums(q))

    add("config", axm.U8, np.zeros(0, np.uint8))
    add("tokens", axm.U8, np.frombuffer("\n".join(opts["tokens"]).encode("utf-8"), np.uint8))
    add("preprocessor.featurizer.window", axm.F32, src["preprocessor.featurizer.window"])
    add("preprocessor.featurizer.fb", axm.F32, src["preprocessor.featurizer.fb"][0])
    if opts["normalize"] == "fixed":
        add("preprocessor.featurizer.mean", axm.F32, src["preprocessor.featurizer.mean"].astype(np.float32))
        add("preprocessor.featurizer.std", axm.F32, src["preprocessor.featurizer.std"].astype(np.float32))

    p = "encoder.pre_encode."
    for c in (0, 2, 5):
        w = src[p + f"conv.{c}.weight"][:, 0].reshape(sub_ch, 9).T
        add(p + f"conv.{c}.weight", axm.F32, np.ascontiguousarray(w))
        add(p + f"conv.{c}.bias", axm.F32, src[p + f"conv.{c}.bias"])
    for c in (3, 6):
        add_matrix(p + f"conv.{c}.weight", src[p + f"conv.{c}.weight"][:, :, 0, 0])
        add(p + f"conv.{c}.bias", axm.F32, src[p + f"conv.{c}.bias"])
    # The engine's subsampling is channel-last, column f * C + c where NeMo uses c * F + f
    wo = src[p + "out.weight"]
    freq = wo.shape[1] // sub_ch
    wo = wo.reshape(-1, sub_ch, freq).transpose(0, 2, 1).reshape(wo.shape[0], -1)
    add_matrix(p + "out.weight", np.ascontiguousarray(wo))
    add(p + "out.bias", axm.F32, src[p + "out.bias"])

    for i in range(n_layers):
        L = f"encoder.layers.{i}."
        for norm in ("norm_feed_forward1", "norm_self_att", "norm_conv", "norm_feed_forward2", "norm_out"):
            add(L + norm + ".weight", axm.F32, src[L + norm + ".weight"])
            add(L + norm + ".bias", axm.F32, src[L + norm + ".bias"])
        for ffn in ("feed_forward1", "feed_forward2"):
            for lin in ("linear1", "linear2"):
                add_matrix(L + f"{ffn}.{lin}.weight", src[L + f"{ffn}.{lin}.weight"])
                add(L + f"{ffn}.{lin}.bias", axm.F32, src[L + f"{ffn}.{lin}.bias"])
        A = L + "self_attn."
        qkv = np.concatenate([src[A + f"linear_{x}.weight"] for x in "qkv"], 0)
        add_matrix(A + "linear_qkv.weight", qkv)
        qkv_bias = np.concatenate([src[A + f"linear_{x}.bias"] for x in "qkv"]).astype(np.float32)
        add(A + "linear_qkv.bias", axm.F32, qkv_bias)
        add_matrix(A + "linear_out.weight", src[A + "linear_out.weight"])
        add(A + "linear_out.bias", axm.F32, src[A + "linear_out.bias"])
        add_matrix(A + "linear_pos.weight", src[A + "linear_pos.weight"])
        add(A + "pos_bias_u", axm.F32, src[A + "pos_bias_u"])
        add(A + "pos_bias_v", axm.F32, src[A + "pos_bias_v"])
        C = L + "conv."
        add_matrix(C + "pointwise_conv1.weight", src[C + "pointwise_conv1.weight"][:, :, 0])
        add(C + "pointwise_conv1.bias", axm.F32, src[C + "pointwise_conv1.bias"])
        add_matrix(C + "pointwise_conv2.weight", src[C + "pointwise_conv2.weight"][:, :, 0])
        add(C + "pointwise_conv2.bias", axm.F32, src[C + "pointwise_conv2.bias"])
        if opts["conv_norm"] == "layer_norm":
            dw = src[C + "depthwise_conv.weight"][:, 0, :]
            db = src[C + "depthwise_conv.bias"]
            add(C + "norm.weight", axm.F32, src[C + "batch_norm.weight"])
            add(C + "norm.bias", axm.F32, src[C + "batch_norm.bias"])
        else:
            g = src[C + "batch_norm.weight"] / np.sqrt(src[C + "batch_norm.running_var"] + 1e-5)
            dw = src[C + "depthwise_conv.weight"][:, 0, :] * g[:, None]
            db = (src[C + "depthwise_conv.bias"] - src[C + "batch_norm.running_mean"]) * g + src[C + "batch_norm.bias"]
        add(C + "depthwise_conv.weight", axm.F32, np.ascontiguousarray(dw.T.astype(np.float32)))
        add(C + "depthwise_conv.bias", axm.F32, db.astype(np.float32))

    add_matrix("ctc_decoder.decoder_layers.0.weight", src["ctc_decoder.decoder_layers.0.weight"][:, :, 0])
    add("ctc_decoder.decoder_layers.0.bias", axm.F32, src["ctc_decoder.decoder_layers.0.bias"])
    return {"tensors": tensors, "order": order, "config": {k: str(v) for k, v in config.items()}}


def main():
    if len(sys.argv) != 3:
        sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
        return 2
    weights, cfg = read_nemo(sys.argv[1])
    model = convert(weights, options(cfg))
    size, _ = axm.write(sys.argv[2], model)
    print(f"{sys.argv[2]}: {len(model['order'])} tensors, {size / 1e6:.1f} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
