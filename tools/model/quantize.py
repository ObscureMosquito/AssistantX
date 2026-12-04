#!/usr/bin/env python3
"""Makes the 4-bit model from an 8-bit .axm and axcalib's statistics (GPTQ).

usage: quantize.py Q8.axm STATSDIR[,STATSDIR...] OUT.axm LANGUAGE
"""

import os
import sys

import numpy as np

import axm

BITS = 4
LEVELS = (1 << (BITS - 1)) - 1
KEEP_8_BITS = "pre_encode"
RANGES = (1.0, 1.25, 1.55, 1.9, 2.3, 2.8)
DAMP = 0.01
BLOCK = 128


def load_h(dirs, name, k):
    h, frames = np.zeros((k, k)), 0
    for d in dirs:
        for line in open(os.path.join(d, "index.tsv")):
            n, kk, fr = line.rstrip("\n").split("\t")
            if n == name:
                assert int(kk) == k
                frames += int(fr)
        h += np.fromfile(os.path.join(d, name + ".h"), np.float64).reshape(k, k)
    assert frames > 0, "no statistics for " + name
    return h / frames


def row_scales(w):
    amax = np.abs(w).max(axis=1)
    amax = np.where(amax > 0, amax, 1.0)
    best_s, best_e = amax / LEVELS, np.full(w.shape[0], np.inf)
    for c in np.linspace(0.25, 1.0, 61):
        s = amax * c / LEVELS
        q = np.clip(np.round(w / s[:, None]), -LEVELS, LEVELS)
        e = ((w - q * s[:, None]) ** 2).sum(axis=1)
        better = e < best_e
        best_e = np.where(better, e, best_e)
        best_s = np.where(better, s, best_s)
    return best_s.astype(np.float32)


def a_code(x, low):
    v = 16.0 * np.clip(np.round((x - low) / 16.0), -8, 7) + low
    return np.where(v < -127, v + 16.0, v)


def gptq(w, h, s):
    # AXM_I4P3 pairs share a byte, B is 16 n with n in [-7, 7] and A holds n in its low 4 bits
    # Rows 0 and 1 pair per column and row 2 pairs columns j and 16 + j, so 16-31 round first
    w = w.copy()
    n, k = w.shape
    assert k % 32 == 0
    order = np.arange(k).reshape(-1, 32)[:, list(range(16, 32)) + list(range(16))].reshape(-1)
    w = w[:, order]
    h = h[order][:, order]
    s = s / 16.0
    rt = np.arange(n) % 3
    r0 = np.nonzero(rt == 0)[0]
    r0p = r0[r0 + 1 < n]
    dead = np.diag(h) <= 0
    h[dead, dead] = 1.0
    w[:, dead] = 0.0
    h[np.diag_indices(k)] += DAMP * np.mean(np.diag(h))
    hinv = np.linalg.inv(h)
    u = np.linalg.cholesky((hinv + hinv.T) / 2).T
    q = np.zeros((n, k))
    for b0 in range(0, k, BLOCK):
        b1 = min(b0 + BLOCK, k)
        wb = w[:, b0:b1]
        err = np.zeros((n, b1 - b0))
        for j in range(b0, b1):
            c = wb[:, j - b0]
            x = c / s
            qc = 16.0 * np.clip(np.round(x / 16.0), -7, 7)
            low = np.zeros(n)
            low[r0p] = np.mod(qc[r0p + 1] / 16.0, 16.0)
            qc[r0] = a_code(x[r0], low[r0])
            if j % 32 >= 16:
                r2 = rt == 2
                qc[r2] = a_code(x[r2], np.mod(q[r2, j - 16] / 16.0, 16.0))
            q[:, j] = qc
            e = (c - qc * s) / u[j, j]
            err[:, j - b0] = e
            if j + 1 < b1:
                wb[:, j - b0 + 1 :] -= np.outer(e, u[j, j + 1 : b1])
        if b1 < k:
            w[:, b1:] -= err @ u[b0:b1, b1:]
    out = np.zeros((n, k))
    out[:, order] = q
    return out


def round_matrix(w, h):
    n = w.shape[0]
    s0 = row_scales(w).astype(np.float64)
    best_e = np.full(n, np.inf)
    q, s = np.zeros_like(w), s0
    pair = np.arange(n)
    pair = np.where(pair % 3 == 1, pair - 1, pair)
    for m in RANGES:
        qm = gptq(w, h, s0 * m)
        sm = s0 * m / 16.0
        qh = qm @ h
        num, den = (qh * w).sum(axis=1), (qh * qm).sum(axis=1)
        sr = np.where(den > 0, num / np.where(den > 0, den, 1.0), sm)
        sm = np.where(sr > 0, sr, sm)
        d = w - qm * sm[:, None]
        er = ((d @ h) * d).sum(axis=1)
        # Rows 0 and 1 share bytes and keep the same range
        er = np.bincount(pair, er, minlength=n)[pair]
        better = er < best_e
        best_e = np.where(better, er, best_e)
        q[better] = qm[better]
        s = np.where(better, sm, s)
    return q.astype(np.int8), s.astype(np.float32)


def pack4(q):
    body = axm.pack3(q)[:-256].reshape(-1, 2, 3, 16)

    def shifted(x):
        return (x.astype(np.uint8) << 4).astype(np.uint8).view(np.int8)

    p0, p1, p2 = body[:, 0, 0], body[:, 0, 2], body[:, 1, 0]
    assert np.array_equal(shifted(p0), body[:, 0, 1])
    assert np.array_equal(shifted(p1), body[:, 1, 2])
    assert np.array_equal(shifted(p2), body[:, 1, 1])
    assert min(p0.min(), p1.min(), p2.min()) > -128
    return np.stack([p0, p1, p2], axis=1).tobytes() + bytes(256)


def main():
    if len(sys.argv) != 5:
        sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
        return 2
    src, dirs, dst, language = sys.argv[1], sys.argv[2].split(","), sys.argv[3], sys.argv[4]
    model = axm.read(src)
    tensors = model["tensors"]
    done = 0
    for name in model["order"]:
        dtype, shape, data = tensors[name]
        if dtype != axm.I8P3 or KEEP_8_BITS in name:
            continue
        n, k = shape
        scale = np.frombuffer(tensors[name + ".scale"][2], np.float32)
        w = axm.unpack3(data, n, k).astype(np.float64) * scale.astype(np.float64)[:, None]
        q, s = round_matrix(w, load_h(dirs, name, k))
        tensors[name] = (axm.I4P3, shape, pack4(q))
        tensors[name + ".scale"] = (axm.F32, (n,), s.tobytes())
        tensors[name + ".wsum"] = (axm.I32, tensors[name + ".wsum"][1], axm.row_sums(q).tobytes())
        done += 1
        print(f"{done} {name}", flush=True)
    size, checksum = axm.write(dst, model, language)
    _, problems = axm.verify(dst, language)
    if problems:
        sys.stderr.write(f"{dst}: " + "; ".join(problems) + "\n")
        return 1
    print(f"{dst}: {size / 1e6:.1f} MB, language {language}, checksum {checksum:08x}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
