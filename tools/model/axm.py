#!/usr/bin/env python3
"""Speech model files (.axm) for AssistantX.

python3 axm.py verify MODEL.axm [--language es]
    runs the checks assistantd makes format, tensor sizes, checksum, language
python3 axm.py info MODEL.axm
    the config and the tensor count
python3 axm.py record DIRECTORY
    verifies every <language>.axm there and writes models-package.plist
"""

import os
import plistlib
import struct
import sys
import zlib

MAGIC = b"AXASRM2\0"
ENTRY = struct.Struct("<80sII4IQQ")
F32, I8, U8, I32, I8P3, I4P3 = 0, 1, 2, 3, 4, 6
LANGUAGES = {"en", "fr", "de", "it", "es", "ja", "ko", "zh-cn", "zh-tw", "zh-hk"}


class ModelError(Exception):
    pass


def read(path):
    data = open(path, "rb").read()
    if len(data) < 16:
        raise ModelError("too small to be a model")
    if data[:8] != MAGIC:
        raise ModelError("not a version 2 .axm file")
    count, checksum = struct.unpack("<II", data[8:16])
    if 16 + count * ENTRY.size > len(data):
        raise ModelError("its tensor table is cut short")
    tensors = {}
    order = []
    for i in range(count):
        raw = ENTRY.unpack_from(data, 16 + i * ENTRY.size)
        name = raw[0].split(b"\0")[0].decode()
        dtype, ndim, shape, offset, nbytes = raw[1], raw[2], raw[3:7], raw[7], raw[8]
        if offset + nbytes > len(data):
            raise ModelError(f"tensor {name} lies outside the file")
        tensors[name] = (dtype, tuple(shape[:ndim]), data[offset : offset + nbytes])
        order.append(name)
    config = {}
    if "config" in tensors:
        for line in tensors["config"][2].decode().split("\n"):
            key, sep, value = line.partition("=")
            if sep:
                config[key] = value
    return {
        "data": data,
        "checksum": checksum,
        "tensors": tensors,
        "order": order,
        "config": config,
    }


def row_sums(q):
    import numpy as np

    sums = np.zeros((q.shape[0] + 2) // 3 * 3, np.int32)
    sums[: q.shape[0]] = q.astype(np.int32).sum(axis=1)
    return sums


def pack3(q):
    import numpy as np

    n, k = q.shape
    kp = (k + 31) // 32 * 32
    nb = (n + 2) // 3
    full = np.zeros((nb * 3, kp), np.int8)
    full[:n, :k] = q
    p = full.reshape(nb, 3, kp // 16, 16).transpose(0, 2, 1, 3).reshape(-1)
    return np.concatenate([p, np.zeros(256, np.int8)])


def unpack3(p, n, k):
    import numpy as np

    kp = (k + 31) // 32 * 32
    nb = (n + 2) // 3
    full = np.frombuffer(p, np.int8, nb * 3 * kp).reshape(nb, kp // 16, 3, 16).transpose(0, 2, 1, 3)
    return full.reshape(nb * 3, kp)[:n, :k]


def mat_bytes(dtype, rows, cols):
    r3, kp = (rows + 2) // 3 * 3, (cols + 31) // 32 * 32
    return {F32: rows * cols * 4, I8P3: r3 * kp + 256, I4P3: r3 * kp // 2 + 256}.get(dtype)


def check_sizes(model):
    cfg, t = model["config"], model["tensors"]

    def num(k, d=0):
        return int(cfg.get(k, d))

    L, d, H, ff = num("n_layers"), num("d_model"), num("n_heads"), num("ff_dim")
    K, C, M, V = num("conv_kernel"), num("sub_channels"), num("n_mels", 80), num("vocab")
    blank, nfft, win = num("blank", V - 1), num("n_fft", 512), num("win", 400)
    if not (
        0 < L <= 64
        and 0 < H
        and 0 < d <= 4096
        and d % H == 0
        and 0 < ff <= 16384
        and 0 < K <= 63
        and K % 2
        and 0 < C <= 1024
        and 0 < M <= 128
        and 2 <= V <= 65536
        and 0 <= blank < V
        and nfft == 512
        and 0 < win <= nfft
        and num("hop", 160) > 0
    ):
        return ["unsupported model config"]
    problems = []

    def vec(name, count):
        if name not in t or t[name][0] != F32:
            problems.append(f"missing {name}")
        elif len(t[name][2]) != count * 4:
            problems.append(f"wrong size: {name}")

    def mat(name, rows, cols):
        if name not in t or len(t[name][1]) != 2:
            problems.append(f"missing {name}")
            return
        dtype, shape, blob = t[name]
        if shape != (rows, cols) or mat_bytes(dtype, rows, cols) != len(blob):
            problems.append(f"wrong size: {name}")
            return
        if dtype in (I8P3, I4P3):
            vec(name + ".scale", rows)

    f3 = M
    for _ in range(3):
        f3 = (f3 - 1) // 2 + 1
    vec("preprocessor.featurizer.window", win)
    if num("normalize_fixed"):
        vec("preprocessor.featurizer.mean", M)
        vec("preprocessor.featurizer.std", M)
    vec("preprocessor.featurizer.fb", M * (nfft // 2 + 1))
    p = "encoder.pre_encode."
    for k in ("0", "2", "5"):
        vec(p + f"conv.{k}.weight", 9 * C)
        vec(p + f"conv.{k}.bias", C)
    for k in ("3", "6"):
        mat(p + f"conv.{k}.weight", C, C)
        vec(p + f"conv.{k}.bias", C)
    mat(p + "out.weight", d, C * f3)
    vec(p + "out.bias", d)
    for i in range(L):
        q = f"encoder.layers.{i}."
        for n in ("norm_feed_forward1", "norm_self_att", "norm_conv", "norm_feed_forward2", "norm_out"):
            vec(q + n + ".weight", d)
            vec(q + n + ".bias", d)
        for x in ("feed_forward1", "feed_forward2"):
            mat(q + x + ".linear1.weight", ff, d)
            vec(q + x + ".linear1.bias", ff)
            mat(q + x + ".linear2.weight", d, ff)
            vec(q + x + ".linear2.bias", d)
        mat(q + "self_attn.linear_qkv.weight", 3 * d, d)
        vec(q + "self_attn.linear_qkv.bias", 3 * d)
        mat(q + "self_attn.linear_out.weight", d, d)
        vec(q + "self_attn.linear_out.bias", d)
        mat(q + "self_attn.linear_pos.weight", d, d)
        vec(q + "self_attn.pos_bias_u", d)
        vec(q + "self_attn.pos_bias_v", d)
        mat(q + "conv.pointwise_conv1.weight", 2 * d, d)
        vec(q + "conv.pointwise_conv1.bias", 2 * d)
        mat(q + "conv.pointwise_conv2.weight", d, d)
        vec(q + "conv.pointwise_conv2.bias", d)
        vec(q + "conv.depthwise_conv.weight", K * d)
        vec(q + "conv.depthwise_conv.bias", d)
        if num("conv_layer_norm"):
            vec(q + "conv.norm.weight", d)
            vec(q + "conv.norm.bias", d)
    mat("ctc_decoder.decoder_layers.0.weight", V, d)
    vec("ctc_decoder.decoder_layers.0.bias", V)
    if "tokens" not in t:
        problems.append("missing tokens")
    return problems


def write(path, model, language=None):
    tensors, order = dict(model["tensors"]), list(model["order"])
    lines = [f"{k}={v}" for k, v in model["config"].items() if k != "language" or not language]
    if language:
        lines.append(f"language={language}")
    config = "\n".join(lines).encode()
    tensors["config"] = (U8, (len(config),), config)
    if "config" not in order:
        order.insert(0, "config")
    head = 16 + ENTRY.size * len(order)
    offset = (head + 63) // 64 * 64
    entries, body = [], bytearray(offset - 16)
    for name in order:
        dtype, shape, blob = tensors[name]
        entries.append(
            ENTRY.pack(name.encode(), dtype, len(shape), *(list(shape) + [0] * (4 - len(shape))), offset, len(blob))
        )
        end = (offset + len(blob) + 63) // 64 * 64
        body.extend(blob + b"\0" * (end - offset - len(blob)))
        offset = end
    table = b"".join(entries)
    body[: len(table)] = table
    checksum = zlib.crc32(bytes(body)) & 0xFFFFFFFF
    with open(path, "wb") as f:
        f.write(MAGIC + struct.pack("<II", len(order), checksum))
        f.write(body)
    return len(body) + 16, checksum


def verify(path, language=None):
    model = read(path)
    problems = check_sizes(model)
    if zlib.crc32(model["data"][16:]) & 0xFFFFFFFF != model["checksum"]:
        problems.append("checksum mismatch: the file is damaged or incomplete")
    lang = model["config"].get("language", "")
    if not lang:
        problems.append("no language in its config")
    elif lang.lower() not in LANGUAGES and lang.split("-")[0].lower() not in LANGUAGES:
        problems.append(f"language {lang} isn't one Siri speaks on iOS 5 to 7")
    elif language and lang.replace("_", "-").lower() != language.replace("_", "-").lower():
        problems.append(f"its language is {lang}, not {language}")
    return model, problems


def main(argv):
    if len(argv) < 3 or argv[1] not in ("verify", "info", "record"):
        sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
        return 2
    args = argv[2:]
    language = None
    if "--language" in args:
        i = args.index("--language")
        language = args[i + 1] if i + 1 < len(args) else ""
        del args[i : i + 2]
    try:
        if argv[1] == "verify":
            if len(args) != 1:
                raise ModelError("verify needs one MODEL.axm")
            model, problems = verify(args[0], language)
            for p in problems:
                print(f"{args[0]}: {p}")
            if problems:
                return 1
            print(f"{args[0]}: ok (language {model['config']['language']}, " f"{len(model['tensors'])} tensors)")
        elif argv[1] == "record":
            if len(args) != 1:
                raise ModelError("record needs one DIRECTORY")
            records = {}
            for name in sorted(os.listdir(args[0])):
                if not name.endswith(".axm"):
                    continue
                path = os.path.join(args[0], name)
                _, problems = verify(path, name[:-4])
                if problems:
                    raise ModelError(f"{name}: " + "; ".join(problems))
                st = os.stat(path)
                # whole seconds, as AXModels compares them
                records[name] = {"size": st.st_size, "modified": int(st.st_mtime)}
            with open(os.path.join(args[0], "models-package.plist"), "wb") as f:
                plistlib.dump(records, f)
            print(f"{args[0]}: recorded {', '.join(records) or 'no models'}")
        else:
            model = read(args[0])
            print(f"{len(model['tensors'])} tensors")
            for k, v in model["config"].items():
                print(f"  {k}={v}")
    except (ModelError, OSError) as e:
        sys.stderr.write(f"axm: {e}\n")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
