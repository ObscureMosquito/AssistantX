#!/usr/bin/env python3
"""Generates a7k3x3.S.

usage: gen_a7.py OUTFILE
"""

import sys


def ACC(r, c):
    return 16 + 3 * r + c


ACT = [(0, 1, 2), (25, 26, 27)]
W0, W1 = (3, 4, 5), (28, 29, 30)
T3 = [6, 7, 31]


def tile_end(e, accumulate, float_out=False):
    for r in range(3):
        for c in range(3):
            e(f"    addv s{ACC(r, c)}, v{ACC(r, c)}.4s")
    if float_out:
        e("    ldr q4, [x7, #32]")
        e("    ldr q5, [x7, #48]")
        e("    ldr q6, [x7, #64]")
        for c in range(3):
            v = ACC(0, c)
            e(f"    ins v{v}.s[1], v{ACC(1, c)}.s[0]")
            e(f"    ins v{v}.s[2], v{ACC(2, c)}.s[0]")
            if accumulate:
                e("    ldr d30, [x16]")
                e("    ldr s31, [x16, #8]")
                e("    ins v30.s[2], v31.s[0]")
                e(f"    add v{v}.4s, v{v}.4s, v30.4s")
                e("    add x16, x16, x17")
            e("    ld1r {v0.4s}, [x15], #4")
            e("    ld1r {v1.4s}, [x14], #4")
            e(f"    mls v{v}.4s, v6.4s, v0.4s")
            e(f"    scvtf v{v}.4s, v{v}.4s")
            e("    fmul v1.4s, v1.4s, v4.4s")
            e(f"    fmul v{v}.4s, v{v}.4s, v1.4s")
            e(f"    fadd v{v}.4s, v{v}.4s, v5.4s")
            e(f"    str d{v}, [x2]")
            e("    add x12, x2, #8")
            e(f"    st1 {{v{v}.s}}[2], [x12]")
            e("    add x2, x2, x5")
        return
    for c in range(3):
        e(f"    ins v{ACC(0, c)}.s[1], v{ACC(1, c)}.s[0]")
        e(f"    ins v{ACC(0, c)}.s[2], v{ACC(2, c)}.s[0]")
        if accumulate:
            e("    ldr d30, [x2]")
            e("    ldr s31, [x2, #8]")
            e("    ins v30.s[2], v31.s[0]")
            e(f"    add v{ACC(0, c)}.4s, v{ACC(0, c)}.4s, v30.4s")
        e(f"    str d{ACC(0, c)}, [x2]")
        e("    add x12, x2, #8")
        e(f"    st1 {{v{ACC(0, c)}.s}}[2], [x12]")
        e("    add x2, x2, x5")


EPI_SETUP = """    ldr x14, [x7]
    ldr x15, [x7, #8]
    ldr x16, [x7, #16]
    ldr w17, [x7, #24]"""


def panel(name, accumulate, nib, float_out=False):
    if nib:
        return panel_nib(name, accumulate, float_out)
    o = []
    e = o.append
    e(f"""
    .globl _{name}
    .p2align 4
_{name}:
    mov w6, w6
    mov w5, w5""")
    if float_out:
        e(EPI_SETUP)
    e("""2:
    mov x9, x0
    mov x10, x1
    add x1, x1, x6
    mov w11, w3""")
    for r in range(3):
        for c in range(3):
            e(f"    movi v{ACC(r, c)}.4s, #0")
    e("1:")
    e(f"    ld1 {{v{ACT[0][0]}.16b, v{ACT[0][1]}.16b, v{ACT[0][2]}.16b}}, [x10], #48")
    e(f"    ld1 {{v{ACT[1][0]}.16b, v{ACT[1][1]}.16b, v{ACT[1][2]}.16b}}, [x10], #48")
    e(f"    ld1 {{v{W0[0]}.16b, v{W0[1]}.16b, v{W0[2]}.16b}}, [x9], #48")
    e(f"    ld1 {{v{W1[0]}.16b, v{W1[1]}.16b, v{W1[2]}.16b}}, [x9], #48")
    for r in range(3):
        for c in range(3):
            t = T3[(3 * r + c) % 3]
            e(f"    smull v{t}.8h, v{W0[r]}.8b, v{ACT[0][c]}.8b")
            e(f"    smlal2 v{t}.8h, v{W0[r]}.16b, v{ACT[0][c]}.16b")
            e(f"    smlal v{t}.8h, v{W1[r]}.8b, v{ACT[1][c]}.8b")
            e(f"    smlal2 v{t}.8h, v{W1[r]}.16b, v{ACT[1][c]}.16b")
            e(f"    sadalp v{ACC(r, c)}.4s, v{t}.8h")
    e("    subs w11, w11, #1")
    e("    b.ne 1b")
    tile_end(e, accumulate, float_out)
    e("""    subs w4, w4, #1
    b.ne 2b
    ret
""")
    return "\n".join(o)


B1 = [8, 9, 10]
B2 = [11, 12, 13]
R2 = [14, 15, 31]
NIB_T = [6, 7]


def nib_iteration(e, row2):
    e(f"    ld1 {{v{ACT[0][0]}.16b, v{ACT[0][1]}.16b, v{ACT[0][2]}.16b}}, [x10], #48")
    e(f"    ld1 {{v{ACT[1][0]}.16b, v{ACT[1][1]}.16b, v{ACT[1][2]}.16b}}, [x10], #48")
    e("    ld1 {v3.16b, v4.16b, v5.16b}, [x9], #48")
    for k in range(3):
        e(f"    shl v{28 + k}.16b, v{3 + k}.16b, #4")
        e(f"    sshr v{28 + k}.16b, v{28 + k}.16b, #4")
    for c in range(3):
        t = NIB_T[c % 2]
        e(f"    smull v{t}.8h, v3.8b, v{ACT[0][c]}.8b")
        e(f"    smlal2 v{t}.8h, v3.16b, v{ACT[0][c]}.16b")
        e(f"    smlal v{t}.8h, v5.8b, v{ACT[1][c]}.8b")
        e(f"    smlal2 v{t}.8h, v5.16b, v{ACT[1][c]}.16b")
        e(f"    sadalp v{ACC(0, c)}.4s, v{t}.8h")
    for c in range(3):
        if row2 == "second":
            e(f"    smlal v{R2[c]}.8h, v4.8b, v{ACT[0][c]}.8b")
        else:
            e(f"    smull v{R2[c]}.8h, v4.8b, v{ACT[0][c]}.8b")
        e(f"    smlal2 v{R2[c]}.8h, v4.16b, v{ACT[0][c]}.16b")
        if row2 != "first":
            e(f"    sadalp v{ACC(2, c)}.4s, v{R2[c]}.8h")
    for c in range(3):
        e(f"    smlal v{B1[c]}.8h, v28.8b, v{ACT[0][c]}.8b")
        e(f"    smlal2 v{B1[c]}.8h, v28.16b, v{ACT[0][c]}.16b")
        e(f"    smlal v{B1[c]}.8h, v30.8b, v{ACT[1][c]}.8b")
        e(f"    smlal2 v{B1[c]}.8h, v30.16b, v{ACT[1][c]}.16b")
        e(f"    smlal v{B2[c]}.8h, v29.8b, v{ACT[1][c]}.8b")
        e(f"    smlal2 v{B2[c]}.8h, v29.16b, v{ACT[1][c]}.16b")


def panel_nib(name, accumulate, float_out=False):
    o = []
    e = o.append
    e(f"""
    .globl _{name}
    .p2align 4
_{name}:
    stp d8, d9, [sp, #-64]!
    stp d10, d11, [sp, #16]
    stp d12, d13, [sp, #32]
    stp d14, d15, [sp, #48]
    mov w6, w6
    mov w5, w5""")
    if float_out:
        e(EPI_SETUP)
    e("""2:
    mov x9, x0
    mov x10, x1
    add x1, x1, x6
    mov w11, w3""")
    for r in range(3):
        for c in range(3):
            e(f"    movi v{ACC(r, c)}.4s, #0")
    e("4:")
    e("    mov w13, #16")
    e("    cmp w11, w13")
    e("    csel w13, w11, w13, lo")
    e("    sub w11, w11, w13")
    for v in B1 + B2:
        e(f"    movi v{v}.8h, #0")
    e("    lsr w12, w13, #1")
    e("    cbz w12, 5f")
    e("1:")
    nib_iteration(e, "first")
    nib_iteration(e, "second")
    e("    subs w12, w12, #1")
    e("    b.ne 1b")
    e("5:  tbz w13, #0, 6f")
    nib_iteration(e, "single")
    e("6:")
    for c in range(3):
        e(f"    sadalp v{ACC(1, c)}.4s, v{B1[c]}.8h")
        e(f"    saddlp v6.4s, v{B2[c]}.8h")
        e("    shl v6.4s, v6.4s, #4")
        e(f"    add v{ACC(2, c)}.4s, v{ACC(2, c)}.4s, v6.4s")
    e("    cbnz w11, 4b")
    for c in range(3):
        e(f"    shl v{ACC(1, c)}.4s, v{ACC(1, c)}.4s, #4")
    tile_end(e, accumulate, float_out)
    e("""    subs w4, w4, #1
    b.ne 2b
    ldp d10, d11, [sp, #16]
    ldp d12, d13, [sp, #32]
    ldp d14, d15, [sp, #48]
    ldp d8, d9, [sp], #64
    ret
""")
    return "\n".join(o)


def main():
    src = [
        "/* A7 int8 GEMM kernels, generated by gen_a7.py */",
        "#if defined(__aarch64__)",
        "    .text",
    ]
    for nib in (False, True):
        for acc in (False, True):
            src.append(panel("a7_p3f" + ("acc" if acc else "") + ("n" if nib else ""), acc, nib))
            src.append(panel("a7_p3fy" + ("acc" if acc else "") + ("n" if nib else ""), acc, nib, float_out=True))
    src.append("#endif")
    open(sys.argv[1], "w").write("\n".join(src) + "\n")


if __name__ == "__main__":
    main()
