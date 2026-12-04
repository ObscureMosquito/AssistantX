#!/usr/bin/env python3
"""Generates a5k3x3.S.

usage: gen_k3x3.py OUTFILE
"""

import sys


def dreg(t, hi=0):
    return f"d{14 + 2 * t + hi}"


def reduce(emit, c):
    t0, t1, t2 = c, 3 + c, 6 + c
    emit(f"    vpadd.i32 {dreg(t0)}, {dreg(t0)}, {dreg(t0, 1)}")
    emit(f"    vpadd.i32 {dreg(t1)}, {dreg(t1)}, {dreg(t1, 1)}")
    emit(f"    vpadd.i32 {dreg(t2)}, {dreg(t2)}, {dreg(t2, 1)}")
    emit(f"    vpadd.i32 {dreg(t0)}, {dreg(t0)}, {dreg(t1)}")
    emit(f"    vpadd.i32 {dreg(t2)}, {dreg(t2)}, {dreg(t2)}")


def acc_of(pr):
    return 7 + 3 * pr[1] + pr[2]


def row_plan(nib, ncols=3):
    if not nib:
        return [(h, r, "load") for h in range(2) for r in range(3)]
    return [(0, 0, "load"), (0, 1, "shift"), (0, 2, "load"), (1, 2, "shift"), (1, 0, "load"), (1, 1, "shift")]


def body(emit, nib, ncols, skip=0, pld=None):
    plan = row_plan(nib)
    pairs = [(h, r, c, i) for i, (h, r, how) in enumerate(plan) for c in range(ncols)]
    P = len(pairs)
    owed = [(acc_of(pairs[P - 2]), 4 + (P - 2) % 3), (acc_of(pairs[P - 1]), 4 + (P - 1) % 3)]
    last_row = {}
    for h, r, how in plan:
        last_row[h] = r
    for p_, (h, r, c, i) in enumerate(pairs):
        tq = 4 + p_ % 3
        a_, t_ = owed.pop(0)
        nxt = plan[(i + 1) % len(plan)][2]
        emit(f"    vmull.s8 q{tq}, d6, d{2 * c}")
        emit(f"    vmlal.s8 q{tq}, d7, d{2 * c + 1}")
        if c == ncols - 1 and nxt == "shift":
            emit("    vshl.i8 q3, q3, #4")
        emit(f"    vpadal.s16 q{a_}, q{t_}")
        owed.append((acc_of((h, r, c)), tq))
        if c == ncols - 1 and nxt == "load":
            emit("    vld1.8 {d6-d7}, [r0:128]!")
        if c == ncols - 1 and pld and r == 0:
            for line in pld:
                emit(line)
        if r == last_row[h]:
            emit(f"    vld1.8 {{d{2 * c}-d{2 * c + 1}}}, [r1:128]!")
            if c == ncols - 1 and skip:
                emit(f"    add r1, r1, #{skip}")
    return owed


def panel(name, accumulate=False, float_out=False, nib=False):
    out = []
    emit = out.append
    emit(f"""
    .globl _{name}
    .align 4
_{name}:
    push {{r4, r5, r6, r8, r9, r10, r11, lr}}
    vpush {{d8-d15}}
    mov r4, r0
    mov r5, r3
    ldr r6, [sp, #96]
    ldr r8, [sp, #100]
    lsl r11, r3, #{4 if nib else 5}
    add r11, r11, r11, lsl #1
    mov r10, r1
    ldr r12, [sp, #108]
    cmp r12, #0
    moveq r12, r11
    add r12, r4, r12
    add r9, r12, r11
    ldr r11, [sp, #104]
2:
    mov r0, r4
    mov r1, r10
    add r10, r10, r11
    mov r3, r5
    vmov.i32 q7, #0
    vmov.i32 q8, #0
    vmov.i32 q9, #0
    vmov.i32 q10, #0
    vmov.i32 q11, #0
    vmov.i32 q12, #0
    vmov.i32 q13, #0
    vmov.i32 q14, #0
    vmov.i32 q15, #0
    vmov.i32 q5, #0
    vmov.i32 q6, #0
    vld1.8 {{d0-d3}}, [r1:128]!
    vld1.8 {{d4-d5}}, [r1:128]!""")
    emit("    vld1.8 {d6-d7}, [r0:128]!")
    emit("1:")
    owed = body(emit, nib, 3, pld=["    pld [r12]", "    cmp r12, r9", "    addlo r12, r12, #32"])
    emit("    subs r3, r3, #1")
    emit("    bne 1b")
    for a_, t_ in owed:
        emit(f"    vpadal.s16 q{a_}, q{t_}")
    emit("    mov lr, r2")
    if float_out:
        emit("""\
    ldr r3, [sp, #112]
    ldr r0, [sp, #96]
    sub r0, r0, r6
    add r0, r0, r0, lsl #1
    ldr r1, [r3, #16]
    sub r1, r1, r0
    cmp r1, #3
    blt 8f
    ldr r1, [r3, #20]
    cmp r1, #3
    blt 8f
    add r1, r3, #96
    vld1.32 {d0-d1}, [r1]!
    vld1.32 {d6-d7}, [r1]!
    vld1.32 {d8-d9}, [r1]
    ldr r1, [r3, #0]
    add r1, r1, r0, lsl #2
    vld1.32 {d2-d3}, [r1]
    ldr r1, [r3, #4]
    add r1, r1, r0, lsl #2
    vld1.32 {d4-d5}, [r1]""")
        if accumulate:
            emit("""\
    ldr r1, [r3, #12]
    mul r0, r1, r0
    ldr r1, [r3, #8]
    add r1, r1, r0
    ldr r0, [r3, #12]""")
        zs = ["d4[0]", "d4[1]", "d5[0]"]
        ss = ["d2[0]", "d2[1]", "d3[0]"]

        for c in range(3):
            dA, dB = f"d{14 + 2 * c}", f"d{26 + 2 * c}"
            reduce(emit, c)
            if accumulate:
                emit("    vld1.32 {d10-d11}, [r1], r0")
                emit(f"    vadd.i32 {dA}, {dA}, d10")
                emit(f"    vadd.i32 {dB}, {dB}, d11")
            emit(f"    vmls.i32 {dA}, d8, {zs[c]}")
            emit(f"    vmls.i32 {dB}, d9, {zs[c]}")
            emit(f"    vcvt.f32.s32 {dA}, {dA}")
            emit(f"    vcvt.f32.s32 {dB}, {dB}")
            emit(f"    vmul.f32 d12, d0, {ss[c]}")
            emit(f"    vmul.f32 d13, d1, {ss[c]}")
            emit(f"    vmul.f32 {dA}, {dA}, d12")
            emit(f"    vmul.f32 {dB}, {dB}, d13")
            emit(f"    vadd.f32 {dA}, {dA}, d6")
            emit(f"    vadd.f32 {dB}, {dB}, d7")
            emit(f"    vst1.32 {{{dA}}}, [lr]!")
            emit(f"    vst1.32 {{{dB}[0]}}, [lr]")
            emit("    sub lr, lr, #8")
            emit("    add lr, lr, r8")
        emit("    b 9f")
        emit("8:")
        for c in range(3):
            reduce(emit, c)
        emit("    add r1, r3, #48")
        for c in range(3):
            emit(f"    vst1.32 {{{dreg(c)}}}, [r1]!")
            emit(f"    vst1.32 {{{dreg(6 + c)}}}, [r1]!")
        emit("""\
    str r2, [r3, #28]
    push {r2, r9, r12, lr}
    mov r1, r0
    mov r0, r3
    ldr r3, [r3, #24]
    blx r3
    pop {r2, r9, r12, lr}
    add lr, r2, r8
    add lr, lr, r8
    add lr, lr, r8
9:  mov r2, lr
    subs r6, r6, #1
    bne 2b
    vpop {d8-d15}
    pop {r4, r5, r6, r8, r9, r10, r11, pc}
""")
        return "\n".join(out)
    for c in range(3):
        t0, t2 = c, 6 + c
        reduce(emit, c)
        if accumulate:
            emit("    vld1.32 {d0}, [lr]!")
            emit("    vld1.32 {d1[0]}, [lr]")
            emit(f"    vadd.i32 {dreg(t0)}, {dreg(t0)}, d0")
            emit(f"    vadd.i32 {dreg(t2)}, {dreg(t2)}, d1")
            emit("    sub lr, lr, #8")
        emit(f"    vst1.32 {{{dreg(t0)}}}, [lr]!")
        emit(f"    vst1.32 {{{dreg(t2)}[0]}}, [lr]")
        emit("    sub lr, lr, #8")
        emit("    add lr, lr, r8")
    emit("""\
    mov r2, lr
    subs r6, r6, #1
    bne 2b
    vpop {d8-d15}
    pop {r4, r5, r6, r8, r9, r10, r11, pc}
""")
    return "\n".join(out)


def tail(name, ncols, accumulate=False, float_out=False, nib=False):
    out = []
    emit = out.append
    emit(f"""
    .globl _{name}
    .align 4
_{name}:
    push {{r4, r5, r6, lr}}
    vpush {{d8-d15}}
    vmov.i32 q7, #0
    vmov.i32 q8, #0
    vmov.i32 q9, #0
    vmov.i32 q10, #0
    vmov.i32 q11, #0
    vmov.i32 q12, #0
    vmov.i32 q13, #0
    vmov.i32 q14, #0
    vmov.i32 q15, #0
    vmov.i32 q5, #0
    vmov.i32 q6, #0""")
    skip = 16 * (3 - ncols)
    for c in range(ncols):
        emit(f"    vld1.8 {{d{2 * c}-d{2 * c + 1}}}, [r1:128]!")
    if skip:
        emit(f"    add r1, r1, #{skip}")
    emit("    vld1.8 {d6-d7}, [r0:128]!")
    emit("1:")
    owed = body(emit, nib, ncols, skip=skip)
    emit("    subs r3, r3, #1")
    emit("    bne 1b")
    for a_, t_ in owed:
        emit(f"    vpadal.s16 q{a_}, q{t_}")
    emit("    ldr r4, [sp, #80]")
    emit("    mov lr, r2")

    if not float_out:
        for c in range(ncols):
            reduce(emit, c)
            dA, dB = dreg(c), dreg(6 + c)
            if accumulate:
                emit("    vld1.32 {d0}, [lr]!")
                emit("    vld1.32 {d1[0]}, [lr]")
                emit(f"    vadd.i32 {dA}, {dA}, d0")
                emit(f"    vadd.i32 {dB}, {dB}, d1")
                emit("    sub lr, lr, #8")
            emit(f"    vst1.32 {{{dA}}}, [lr]!")
            emit(f"    vst1.32 {{{dB}[0]}}, [lr]")
            emit("    sub lr, lr, #8")
            emit("    add lr, lr, r4")
        emit("""\
    vpop {d8-d15}
    pop {r4, r5, r6, pc}
""")
        return "\n".join(out)
    emit("""\
    ldr r3, [sp, #84]
    ldr r1, [r3, #20]
    cmp r1, #3
    blt 8f
    add r1, r3, #96
    vld1.32 {d0-d1}, [r1]!
    vld1.32 {d6-d7}, [r1]!
    vld1.32 {d8-d9}, [r1]
    ldr r1, [r3, #0]
    vld1.32 {d2-d3}, [r1]
    ldr r1, [r3, #4]
    vld1.32 {d4-d5}, [r1]""")
    if accumulate:
        emit("    ldr r1, [r3, #8]")
        emit("    ldr r5, [r3, #12]")
    zs = ["d4[0]", "d4[1]", "d5[0]"]
    ss = ["d2[0]", "d2[1]", "d3[0]"]
    for c in range(ncols):
        dA, dB = dreg(c), dreg(6 + c)
        reduce(emit, c)
        if accumulate:
            emit("    vld1.32 {d10-d11}, [r1], r5")
            emit(f"    vadd.i32 {dA}, {dA}, d10")
            emit(f"    vadd.i32 {dB}, {dB}, d11")
        emit(f"    vmls.i32 {dA}, d8, {zs[c]}")
        emit(f"    vmls.i32 {dB}, d9, {zs[c]}")
        emit(f"    vcvt.f32.s32 {dA}, {dA}")
        emit(f"    vcvt.f32.s32 {dB}, {dB}")
        emit(f"    vmul.f32 d12, d0, {ss[c]}")
        emit(f"    vmul.f32 d13, d1, {ss[c]}")
        emit(f"    vmul.f32 {dA}, {dA}, d12")
        emit(f"    vmul.f32 {dB}, {dB}, d13")
        emit(f"    vadd.f32 {dA}, {dA}, d6")
        emit(f"    vadd.f32 {dB}, {dB}, d7")
        emit(f"    vst1.32 {{{dA}}}, [lr]!")
        emit(f"    vst1.32 {{{dB}[0]}}, [lr]")
        emit("    sub lr, lr, #8")
        emit("    add lr, lr, r4")
    emit("    b 9f")
    emit("8:")
    for c in range(ncols):
        reduce(emit, c)
    emit("    add r1, r3, #48")
    for c in range(ncols):
        emit(f"    vst1.32 {{{dreg(c)}}}, [r1]!")
        emit(f"    vst1.32 {{{dreg(6 + c)}}}, [r1]!")
    emit("""\
    str r2, [r3, #28]
    mov r0, r3
    mov r1, #0
    ldr r3, [r3, #24]
    blx r3
9:  vpop {d8-d15}
    pop {r4, r5, r6, pc}
""")
    return "\n".join(out)


def main():
    src = [
        "/* A5 int8 GEMM kernels, generated by gen_k3x3.py */",
        "#if defined(__arm__)",
        "    .syntax unified",
        "    .text",
        "    .arm",
    ]
    src.append(panel("a5_p3f_pld"))
    src.append(panel("a5_p3facc_pld", accumulate=True))
    src.append(panel("a5_p3fy_pld", float_out=True))
    src.append(panel("a5_p3fyacc_pld", accumulate=True, float_out=True))
    for nc in (1, 2):
        src.append(tail(f"a5_t3x{nc}", nc))
        src.append(tail(f"a5_t3x{nc}acc", nc, accumulate=True))
        src.append(tail(f"a5_t3x{nc}y", nc, float_out=True))
        src.append(tail(f"a5_t3x{nc}yacc", nc, accumulate=True, float_out=True))
    src.append(panel("a5_p3fn_pld", nib=True))
    src.append(panel("a5_p3faccn_pld", accumulate=True, nib=True))
    src.append(panel("a5_p3fyn_pld", float_out=True, nib=True))
    src.append(panel("a5_p3fyaccn_pld", accumulate=True, float_out=True, nib=True))
    for nc in (1, 2):
        src.append(tail(f"a5_t3x{nc}n", nc, nib=True))
        src.append(tail(f"a5_t3x{nc}accn", nc, accumulate=True, nib=True))
        src.append(tail(f"a5_t3x{nc}yn", nc, float_out=True, nib=True))
        src.append(tail(f"a5_t3x{nc}yaccn", nc, accumulate=True, float_out=True, nib=True))
    src.append("#endif")
    open(sys.argv[1], "w").write("\n".join(src) + "\n")


if __name__ == "__main__":
    main()
