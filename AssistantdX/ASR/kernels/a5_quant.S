/* A5 activation quantize and dequantize */
#if defined(__arm__)

    .syntax unified
    .text
    .arm

    .globl _a5_absmax
    .align 4
_a5_absmax:
    vmov.i32 q8, #0
    vmov.i32 q9, #0
1:  pld [r0, #128]
    pld [r0, #160]
    vld1.32 {d0-d3}, [r0]!
    vld1.32 {d4-d7}, [r0]!
    vabs.f32 q0, q0
    vabs.f32 q1, q1
    vabs.f32 q2, q2
    vabs.f32 q3, q3
    vmax.f32 q8, q8, q0
    vmax.f32 q9, q9, q1
    vmax.f32 q8, q8, q2
    vmax.f32 q9, q9, q3
    subs r1, r1, #1
    bne 1b
    vmax.f32 q8, q8, q9
    vpmax.f32 d16, d16, d17
    vpmax.f32 d16, d16, d16
    vmov.32 r0, d16[0]
    bx lr

    .globl _a5_minmax
    .align 4
_a5_minmax:
    vmov.i32 q8, #0
    vmov.i32 q9, #0
1:  pld [r0, #128]
    pld [r0, #160]
    vld1.32 {d0-d3}, [r0]!
    vld1.32 {d4-d7}, [r0]!
    vmax.s32 q8, q8, q0
    vmax.u32 q9, q9, q0
    vmax.s32 q8, q8, q1
    vmax.u32 q9, q9, q1
    vmax.s32 q8, q8, q2
    vmax.u32 q9, q9, q2
    vmax.s32 q8, q8, q3
    vmax.u32 q9, q9, q3
    subs r1, r1, #1
    bne 1b
    vpmax.s32 d16, d16, d17
    vpmax.s32 d16, d16, d16
    vpmax.u32 d18, d18, d19
    vpmax.u32 d18, d18, d18
    vmov.32 r3, d18[0]
    cmp r3, #0x80000000
    movlo r3, #0
    str r3, [r2]
    vmov.32 r3, d16[0]
    str r3, [r2, #4]
    bx lr

    .globl _a5_quant_chunks
    .align 4
_a5_quant_chunks:
    ldr r12, [sp]
    vdup.32 q10, r3
    mov r3, #0x4b000000
    orr r3, r3, #0x00400000
    vdup.32 q11, r3
    sub r3, r3, r12
    vdup.32 q12, r3
1:  pld [r0, #128]
    pld [r0, #160]
    vld1.32 {d0-d3}, [r0]!
    vld1.32 {d4-d7}, [r0]!
    vmul.f32 q0, q0, q10
    vmul.f32 q1, q1, q10
    vmul.f32 q2, q2, q10
    vmul.f32 q3, q3, q10
    vadd.f32 q0, q0, q11
    vadd.f32 q1, q1, q11
    vadd.f32 q2, q2, q11
    vadd.f32 q3, q3, q11
    vsub.i32 q0, q0, q12
    vsub.i32 q1, q1, q12
    vsub.i32 q2, q2, q12
    vsub.i32 q3, q3, q12
    vqmovn.s32 d0, q0
    vqmovn.s32 d1, q1
    vqmovn.s32 d2, q2
    vqmovn.s32 d3, q3
    vqmovn.s16 d0, q0
    vqmovn.s16 d1, q1
    vst1.8 {d0-d1}, [r2]
    add r2, r2, #48
    subs r1, r1, #1
    bne 1b
    bx lr

    .globl _a5_dequant_row
    .align 4
_a5_dequant_row:
    push {r4, r5, r6, r7, lr}
    ldr r4, [sp, #20]
    ldr r5, [sp, #24]
    ldr r6, [sp, #28]
    ldr r7, [sp, #32]
    vdup.32 q15, r3
    vdup.32 q14, r7
    cmp r7, #0
    beq 2f
1:  vld1.32 {d0-d3}, [r0]!
    vld1.32 {d20-d23}, [r6]!
    vld1.32 {d4-d7}, [r1]!
    vld1.32 {d16-d19}, [r2]!
    vmls.i32 q0, q10, q14
    vmls.i32 q1, q11, q14
    vcvt.f32.s32 q0, q0
    vcvt.f32.s32 q1, q1
    vmul.f32 q2, q15, q2
    vmul.f32 q3, q15, q3
    vmul.f32 q0, q0, q2
    vmul.f32 q1, q1, q3
    vadd.f32 q0, q0, q8
    vadd.f32 q1, q1, q9
    vst1.32 {d0-d3}, [r4]!
    subs r5, r5, #1
    bne 1b
    pop {r4, r5, r6, r7, pc}
2:  vld1.32 {d0-d3}, [r0]!
    vld1.32 {d4-d7}, [r1]!
    vld1.32 {d16-d19}, [r2]!
    vcvt.f32.s32 q0, q0
    vcvt.f32.s32 q1, q1
    vmul.f32 q2, q15, q2
    vmul.f32 q3, q15, q3
    vmul.f32 q0, q0, q2
    vmul.f32 q1, q1, q3
    vadd.f32 q0, q0, q8
    vadd.f32 q1, q1, q9
    vst1.32 {d0-d3}, [r4]!
    subs r5, r5, #1
    bne 2b
    pop {r4, r5, r6, r7, pc}
#endif
