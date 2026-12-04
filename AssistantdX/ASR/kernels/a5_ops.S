/* A5 element-wise and convolution routines */
#if defined(__arm__)

    .syntax unified
    .text
    .arm

    .globl _a5_axpy
    .align 4
_a5_axpy:
    vdup.32 q15, r3
1:  pld [r0, #128]
    pld [r1, #128]
    vld1.32 {d0-d3}, [r0]
    vld1.32 {d4-d7}, [r1]!
    vmla.f32 q0, q2, q15
    vmla.f32 q1, q3, q15
    vst1.32 {d0-d3}, [r0]!
    subs r2, r2, #1
    bne 1b
    bx lr

    .globl _a5_relu
    .align 4
_a5_relu:
    vmov.i32 q15, #0
1:  pld [r0, #128]
    vld1.32 {d0-d3}, [r0]
    vmax.f32 q0, q0, q15
    vmax.f32 q1, q1, q15
    vst1.32 {d0-d3}, [r0]!
    subs r1, r1, #1
    bne 1b
    bx lr

    .globl _a5_fma_row
    .align 4
_a5_fma_row:
1:  pld [r0, #128]
    pld [r1, #128]
    pld [r2, #128]
    vld1.32 {d0-d3}, [r0]
    vld1.32 {d4-d7}, [r1]!
    vld1.32 {d16-d19}, [r2]!
    vmla.f32 q0, q2, q8
    vmla.f32 q1, q3, q9
    vst1.32 {d0-d3}, [r0]!
    subs r3, r3, #1
    bne 1b
    bx lr

    .globl _a5_conv0_row
    .align 4
_a5_conv0_row:
    push {r4, r5, r6, lr}
    vpush {d8-d9}
    ldr r4, [sp, #32]
    ldr r5, [sp, #36]
    vld1.32 {d0-d3}, [r3]!
    vld1.32 {d4[0]}, [r3]
1:  vld1.32 {d16-d19}, [r2]!
    mov r6, r1
    vld1.32 {d20-d23}, [r6], r5
    vmla.f32 q8, q10, d0[0]
    vmla.f32 q9, q11, d0[0]
    vld1.32 {d20-d23}, [r6], r5
    vmla.f32 q8, q10, d0[1]
    vmla.f32 q9, q11, d0[1]
    vld1.32 {d20-d23}, [r6], r5
    vmla.f32 q8, q10, d1[0]
    vmla.f32 q9, q11, d1[0]
    vld1.32 {d20-d23}, [r6], r5
    vmla.f32 q8, q10, d1[1]
    vmla.f32 q9, q11, d1[1]
    vld1.32 {d20-d23}, [r6], r5
    vmla.f32 q8, q10, d2[0]
    vmla.f32 q9, q11, d2[0]
    vld1.32 {d20-d23}, [r6], r5
    vmla.f32 q8, q10, d2[1]
    vmla.f32 q9, q11, d2[1]
    vld1.32 {d20-d23}, [r6], r5
    vmla.f32 q8, q10, d3[0]
    vmla.f32 q9, q11, d3[0]
    vld1.32 {d20-d23}, [r6], r5
    vmla.f32 q8, q10, d3[1]
    vmla.f32 q9, q11, d3[1]
    vld1.32 {d20-d23}, [r6]
    vmla.f32 q8, q10, d4[0]
    vmla.f32 q9, q11, d4[0]
    vst1.32 {d16-d19}, [r0]!
    add r1, r1, #32
    subs r4, r4, #1
    bne 1b
    vpop {d8-d9}
    pop {r4, r5, r6, pc}

    .globl _a5_layernorm_row
    .align 4
_a5_layernorm_row:
    push {r4, r5, r6, lr}
    vpush {d8-d15}
    ldr r4, [sp, #80]
    mov r5, r0
    mov r6, r1
    vmov.i32 q8, #0
    vmov.i32 q9, #0
1:  pld [r5, #128]
    vld1.32 {d0-d3}, [r5]!
    vadd.f32 q8, q8, q0
    vadd.f32 q9, q9, q1
    subs r6, r6, #1
    bne 1b
    vadd.f32 q8, q8, q9
    vpadd.f32 d16, d16, d17
    vpadd.f32 d16, d16, d16
    lsl r12, r1, #3
    vmov s28, r12
    vcvt.f32.u32 s28, s28
    vmov.32 r12, d16[0]
    vmov s2, r12
    vdiv.f32 s4, s2, s28
    vdup.32 q10, d2[0]
    mov r5, r0
    mov r6, r1
    vmov.i32 q8, #0
    vmov.i32 q9, #0
2:  vld1.32 {d0-d3}, [r5]!
    vsub.f32 q0, q0, q10
    vsub.f32 q1, q1, q10
    vmla.f32 q8, q0, q0
    vmla.f32 q9, q1, q1
    subs r6, r6, #1
    bne 2b
    vadd.f32 q8, q8, q9
    vpadd.f32 d16, d16, d17
    vpadd.f32 d16, d16, d16
    vmov.32 r12, d16[0]
    vmov s2, r12
    vdiv.f32 s2, s2, s28
    movw r12, #0xc5ac
    movt r12, #0x3727
    vmov s6, r12
    vadd.f32 s2, s2, s6
    vsqrt.f32 s2, s2
    vmov.f32 s6, #1.0
    vdiv.f32 s2, s6, s2
    vdup.32 q11, d1[0]
    lsl r5, r1, #5
3:  pld [r0, r5]
    pld [r4, #128]
    vld1.32 {d0-d3}, [r0]!
    vld1.32 {d4-d7}, [r2]!
    vld1.32 {d16-d19}, [r3]!
    vsub.f32 q0, q0, q10
    vsub.f32 q1, q1, q10
    vmul.f32 q0, q0, q11
    vmul.f32 q1, q1, q11
    vmul.f32 q0, q0, q2
    vmul.f32 q1, q1, q3
    vadd.f32 q0, q0, q8
    vadd.f32 q1, q1, q9
    vst1.32 {d0-d3}, [r4]!
    subs r1, r1, #1
    bne 3b
    vpop {d8-d15}
    pop {r4, r5, r6, pc}

    .globl _a5_sigmul
    .align 4
_a5_sigmul:
    push {r4, lr}
    vpush {d8-d15}
    adr r12, Lsig_consts
    vld1.32 {d16-d19}, [r12]!
    vld1.32 {d20-d23}, [r12]!
    vld1.32 {d24-d27}, [r12]!
    vld1.32 {d28-d29}, [r12]!
    mov r4, r12
1:  pld [r0, #128]
    pld [r1, #128]
    vld1.32 {d0-d3}, [r0]!
    vneg.f32 q0, q0
    vneg.f32 q1, q1
    vmin.f32 q0, q0, q8
    vmin.f32 q1, q1, q8
    vmax.f32 q0, q0, q9
    vmax.f32 q1, q1, q9
    vmul.f32 q2, q0, q10
    vmul.f32 q3, q1, q10
    vadd.f32 q2, q2, q11
    vadd.f32 q3, q3, q11
    vsub.f32 q6, q2, q11
    vsub.f32 q7, q3, q11
    vsub.i32 q2, q2, q11
    vsub.i32 q3, q3, q11
    vmls.f32 q0, q6, q12
    vmls.f32 q1, q7, q12
    vmls.f32 q0, q6, q13
    vmls.f32 q1, q7, q13
    mov r12, r4
    vld1.32 {d30[], d31[]}, [r12]!
    vmov q4, q15
    vmov q5, q15
    vld1.32 {d30[], d31[]}, [r12]!
    vmul.f32 q4, q4, q0
    vmul.f32 q5, q5, q1
    vadd.f32 q4, q4, q15
    vadd.f32 q5, q5, q15
    vld1.32 {d30[], d31[]}, [r12]!
    vmul.f32 q4, q4, q0
    vmul.f32 q5, q5, q1
    vadd.f32 q4, q4, q15
    vadd.f32 q5, q5, q15
    vld1.32 {d30[], d31[]}, [r12]!
    vmul.f32 q4, q4, q0
    vmul.f32 q5, q5, q1
    vadd.f32 q4, q4, q15
    vadd.f32 q5, q5, q15
    vld1.32 {d30[], d31[]}, [r12]!
    vmul.f32 q4, q4, q0
    vmul.f32 q5, q5, q1
    vadd.f32 q4, q4, q15
    vadd.f32 q5, q5, q15
    vld1.32 {d30[], d31[]}, [r12]
    vmul.f32 q4, q4, q0
    vmul.f32 q5, q5, q1
    vadd.f32 q4, q4, q15
    vadd.f32 q5, q5, q15
    vmul.f32 q6, q0, q0
    vmul.f32 q7, q1, q1
    vadd.f32 q0, q0, q14
    vadd.f32 q1, q1, q14
    vmla.f32 q0, q4, q6
    vmla.f32 q1, q5, q7
    vshl.i32 q2, q2, #23
    vshl.i32 q3, q3, #23
    vadd.i32 q0, q0, q2
    vadd.i32 q1, q1, q3
    vadd.f32 q0, q0, q14
    vadd.f32 q1, q1, q14
    vrecpe.f32 q4, q0
    vrecpe.f32 q5, q1
    vrecps.f32 q6, q0, q4
    vrecps.f32 q7, q1, q5
    vmul.f32 q4, q4, q6
    vmul.f32 q5, q5, q7
    vrecps.f32 q6, q0, q4
    vrecps.f32 q7, q1, q5
    vmul.f32 q4, q4, q6
    vmul.f32 q5, q5, q7
    vld1.32 {d0-d3}, [r1]!
    vmul.f32 q0, q0, q4
    vmul.f32 q1, q1, q5
    vst1.32 {d0-d3}, [r2]!
    subs r3, r3, #1
    bne 1b
    vpop {d8-d15}
    pop {r4, pc}

    .align 4
Lsig_consts:
    .float 88.3762626647949, 88.3762626647949, 88.3762626647949, 88.3762626647949
    .float -87.33654, -87.33654, -87.33654, -87.33654
    .float 1.44269504088896341, 1.44269504088896341, 1.44269504088896341, 1.44269504088896341
    .float 12582912.0, 12582912.0, 12582912.0, 12582912.0
    .float 0.693359375, 0.693359375, 0.693359375, 0.693359375
    .float -2.12194440e-4, -2.12194440e-4, -2.12194440e-4, -2.12194440e-4
    .float 1.0, 1.0, 1.0, 1.0
    .float 1.9875691500e-4, 1.3981999507e-3, 8.3334519073e-3, 4.1665795894e-2
    .float 1.6666665459e-1, 5.0000001201e-1

    .globl _a5_conv0_row32
    .align 4
_a5_conv0_row32:
    push {r4, r5, r6, lr}
    vpush {d8-d9}
    ldr r4, [sp, #32]
    ldr r5, [sp, #36]
    vld1.32 {d0-d3}, [r3]!
    vld1.32 {d4[0]}, [r3]
1:  vld1.32 {d16-d19}, [r2]!
    vld1.32 {d20-d23}, [r2]!
    vld1.32 {d24-d27}, [r2]!
    vld1.32 {d28-d31}, [r2]!
    mov r6, r1
    mov lr, r6
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q8, q3, d0[0]
    vmla.f32 q9, q4, d0[0]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q10, q3, d0[0]
    vmla.f32 q11, q4, d0[0]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q12, q3, d0[0]
    vmla.f32 q13, q4, d0[0]
    vld1.32 {d6-d9}, [lr]
    vmla.f32 q14, q3, d0[0]
    vmla.f32 q15, q4, d0[0]
    add r6, r6, r5
    mov lr, r6
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q8, q3, d0[1]
    vmla.f32 q9, q4, d0[1]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q10, q3, d0[1]
    vmla.f32 q11, q4, d0[1]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q12, q3, d0[1]
    vmla.f32 q13, q4, d0[1]
    vld1.32 {d6-d9}, [lr]
    vmla.f32 q14, q3, d0[1]
    vmla.f32 q15, q4, d0[1]
    add r6, r6, r5
    mov lr, r6
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q8, q3, d1[0]
    vmla.f32 q9, q4, d1[0]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q10, q3, d1[0]
    vmla.f32 q11, q4, d1[0]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q12, q3, d1[0]
    vmla.f32 q13, q4, d1[0]
    vld1.32 {d6-d9}, [lr]
    vmla.f32 q14, q3, d1[0]
    vmla.f32 q15, q4, d1[0]
    add r6, r6, r5
    mov lr, r6
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q8, q3, d1[1]
    vmla.f32 q9, q4, d1[1]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q10, q3, d1[1]
    vmla.f32 q11, q4, d1[1]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q12, q3, d1[1]
    vmla.f32 q13, q4, d1[1]
    vld1.32 {d6-d9}, [lr]
    vmla.f32 q14, q3, d1[1]
    vmla.f32 q15, q4, d1[1]
    add r6, r6, r5
    mov lr, r6
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q8, q3, d2[0]
    vmla.f32 q9, q4, d2[0]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q10, q3, d2[0]
    vmla.f32 q11, q4, d2[0]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q12, q3, d2[0]
    vmla.f32 q13, q4, d2[0]
    vld1.32 {d6-d9}, [lr]
    vmla.f32 q14, q3, d2[0]
    vmla.f32 q15, q4, d2[0]
    add r6, r6, r5
    mov lr, r6
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q8, q3, d2[1]
    vmla.f32 q9, q4, d2[1]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q10, q3, d2[1]
    vmla.f32 q11, q4, d2[1]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q12, q3, d2[1]
    vmla.f32 q13, q4, d2[1]
    vld1.32 {d6-d9}, [lr]
    vmla.f32 q14, q3, d2[1]
    vmla.f32 q15, q4, d2[1]
    add r6, r6, r5
    mov lr, r6
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q8, q3, d3[0]
    vmla.f32 q9, q4, d3[0]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q10, q3, d3[0]
    vmla.f32 q11, q4, d3[0]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q12, q3, d3[0]
    vmla.f32 q13, q4, d3[0]
    vld1.32 {d6-d9}, [lr]
    vmla.f32 q14, q3, d3[0]
    vmla.f32 q15, q4, d3[0]
    add r6, r6, r5
    mov lr, r6
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q8, q3, d3[1]
    vmla.f32 q9, q4, d3[1]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q10, q3, d3[1]
    vmla.f32 q11, q4, d3[1]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q12, q3, d3[1]
    vmla.f32 q13, q4, d3[1]
    vld1.32 {d6-d9}, [lr]
    vmla.f32 q14, q3, d3[1]
    vmla.f32 q15, q4, d3[1]
    add r6, r6, r5
    mov lr, r6
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q8, q3, d4[0]
    vmla.f32 q9, q4, d4[0]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q10, q3, d4[0]
    vmla.f32 q11, q4, d4[0]
    vld1.32 {d6-d9}, [lr]!
    vmla.f32 q12, q3, d4[0]
    vmla.f32 q13, q4, d4[0]
    vld1.32 {d6-d9}, [lr]
    vmla.f32 q14, q3, d4[0]
    vmla.f32 q15, q4, d4[0]
    ldr r12, [sp, #40]
    cmp r12, #0
    beq 8f
    vmov.i32 q3, #0
    vmax.f32 q8, q8, q3
    vmax.f32 q9, q9, q3
    vmax.f32 q10, q10, q3
    vmax.f32 q11, q11, q3
    vmax.f32 q12, q12, q3
    vmax.f32 q13, q13, q3
    vmax.f32 q14, q14, q3
    vmax.f32 q15, q15, q3
8:  vst1.32 {d16-d19}, [r0]!
    vst1.32 {d20-d23}, [r0]!
    vst1.32 {d24-d27}, [r0]!
    vst1.32 {d28-d31}, [r0]!
    add r1, r1, #128
    subs r4, r4, #1
    bne 1b
    vpop {d8-d9}
    pop {r4, r5, r6, pc}

    .globl _a5_taps_row
    .align 4
_a5_taps_row:
    push {r4, r5, r6, r7, r8, r10, r11, lr}
    ldr r4, [sp, #32]
    ldr r5, [sp, #36]
    ldr r6, [sp, #40]
    mov r10, #0
1:  vld1.32 {d16-d19}, [r1]!
    vld1.32 {d20-d23}, [r1]!
    vld1.32 {d24-d27}, [r1]!
    vld1.32 {d28-d31}, [r1]!
    mov r7, #0
2:  ldr r8, [r4, r7, lsl #2]
    cmp r8, #0
    beq 3f
    add r8, r8, r10
    mul r11, r7, r3
    add r11, r11, r2
    add r11, r11, r10
    pld [r8, #128]
    pld [r8, #160]
    pld [r8, #192]
    pld [r8, #224]
    pld [r11, #128]
    pld [r11, #160]
    pld [r11, #192]
    pld [r11, #224]
    vld1.32 {d0-d3}, [r11]!
    vld1.32 {d4-d7}, [r8]!
    vmla.f32 q8, q0, q2
    vmla.f32 q9, q1, q3
    vld1.32 {d0-d3}, [r11]!
    vld1.32 {d4-d7}, [r8]!
    vmla.f32 q10, q0, q2
    vmla.f32 q11, q1, q3
    vld1.32 {d0-d3}, [r11]!
    vld1.32 {d4-d7}, [r8]!
    vmla.f32 q12, q0, q2
    vmla.f32 q13, q1, q3
    vld1.32 {d0-d3}, [r11]
    vld1.32 {d4-d7}, [r8]
    vmla.f32 q14, q0, q2
    vmla.f32 q15, q1, q3
3:  add r7, r7, #1
    cmp r7, r5
    blo 2b
    vst1.32 {d16-d19}, [r0]!
    vst1.32 {d20-d23}, [r0]!
    vst1.32 {d24-d27}, [r0]!
    vst1.32 {d28-d31}, [r0]!
    add r10, r10, #128
    subs r6, r6, #1
    bne 1b
    pop {r4, r5, r6, r7, r8, r10, r11, pc}

    .globl _a5_sgemm_r4x8
    .align 4
_a5_sgemm_r4x8:
    push {r4, r5, r6, r7, r8, r10, r11, lr}
    ldr r4, [sp, #32]
    ldr r5, [sp, #36]
    ldr r6, [sp, #40]
    add r7, r0, r1
    add r8, r7, r1
    add r10, r8, r1
    vmov.i32 q8, #0
    vmov.i32 q9, #0
    vmov.i32 q10, #0
    vmov.i32 q11, #0
    vmov.i32 q12, #0
    vmov.i32 q13, #0
    vmov.i32 q14, #0
    vmov.i32 q15, #0
1:  vld1.32 {d0[0]}, [r0]!
    vld1.32 {d0[1]}, [r7]!
    vld1.32 {d1[0]}, [r8]!
    vld1.32 {d1[1]}, [r10]!
    vld1.32 {d4-d7}, [r2], r3
    vmla.f32 q8, q2, d0[0]
    vmla.f32 q9, q3, d0[0]
    vmla.f32 q10, q2, d0[1]
    vmla.f32 q11, q3, d0[1]
    vmla.f32 q12, q2, d1[0]
    vmla.f32 q13, q3, d1[0]
    vmla.f32 q14, q2, d1[1]
    vmla.f32 q15, q3, d1[1]
    subs r6, r6, #1
    bne 1b
    vst1.32 {d16-d19}, [r4], r5
    vst1.32 {d20-d23}, [r4], r5
    vst1.32 {d24-d27}, [r4], r5
    vst1.32 {d28-d31}, [r4]
    pop {r4, r5, r6, r7, r8, r10, r11, pc}

    .globl _a5_sgemm_t4x8
    .align 4
_a5_sgemm_t4x8:
    push {r4, r5, r6, lr}
    ldr r4, [sp, #16]
    ldr r5, [sp, #20]
    ldr r6, [sp, #24]
    vmov.i32 q8, #0
    vmov.i32 q9, #0
    vmov.i32 q10, #0
    vmov.i32 q11, #0
    vmov.i32 q12, #0
    vmov.i32 q13, #0
    vmov.i32 q14, #0
    vmov.i32 q15, #0
1:  pld [r0, r1, lsl #2]
    pld [r2, r3, lsl #2]
    vld1.32 {d0-d1}, [r0], r1
    vld1.32 {d4-d7}, [r2], r3
    vmla.f32 q8, q2, d0[0]
    vmla.f32 q9, q3, d0[0]
    vmla.f32 q10, q2, d0[1]
    vmla.f32 q11, q3, d0[1]
    vmla.f32 q12, q2, d1[0]
    vmla.f32 q13, q3, d1[0]
    vmla.f32 q14, q2, d1[1]
    vmla.f32 q15, q3, d1[1]
    subs r6, r6, #1
    bne 1b
    vst1.32 {d16-d19}, [r4], r5
    vst1.32 {d20-d23}, [r4], r5
    vst1.32 {d24-d27}, [r4], r5
    vst1.32 {d28-d31}, [r4]
    pop {r4, r5, r6, pc}

    .globl _a5_expsub4
    .align 4
_a5_expsub4:
    push {r4, lr}
    vpush {d8-d15}
    vld1.32 {d14-d15}, [r2]
    adr r12, Lexp4_consts
    vld1.32 {d16-d19}, [r12]!
    vld1.32 {d20-d23}, [r12]!
    vld1.32 {d24-d27}, [r12]!
    vld1.32 {d28-d29}, [r12]!
    mov r4, r12
1:  vld1.32 {d0-d1}, [r0]
    vsub.f32 q0, q0, q7
    vmin.f32 q0, q0, q8
    vmax.f32 q0, q0, q9
    vmul.f32 q2, q0, q10
    vadd.f32 q2, q2, q11
    vsub.f32 q6, q2, q11
    vsub.i32 q2, q2, q11
    vmls.f32 q0, q6, q12
    vmls.f32 q0, q6, q13
    mov r12, r4
    vld1.32 {d30[], d31[]}, [r12]!
    vmov q4, q15
    vld1.32 {d30[], d31[]}, [r12]!
    vmul.f32 q4, q4, q0
    vadd.f32 q4, q4, q15
    vld1.32 {d30[], d31[]}, [r12]!
    vmul.f32 q4, q4, q0
    vadd.f32 q4, q4, q15
    vld1.32 {d30[], d31[]}, [r12]!
    vmul.f32 q4, q4, q0
    vadd.f32 q4, q4, q15
    vld1.32 {d30[], d31[]}, [r12]!
    vmul.f32 q4, q4, q0
    vadd.f32 q4, q4, q15
    vld1.32 {d30[], d31[]}, [r12]
    vmul.f32 q4, q4, q0
    vadd.f32 q4, q4, q15
    vmul.f32 q6, q0, q0
    vadd.f32 q0, q0, q14
    vmla.f32 q0, q4, q6
    vshl.i32 q2, q2, #23
    vadd.i32 q0, q0, q2
    vst1.32 {d0-d1}, [r0]!
    subs r1, r1, #1
    bne 1b
    vpop {d8-d15}
    pop {r4, pc}
    .align 2
Lexp4_consts:
    .float 88.3762626647949, 88.3762626647949, 88.3762626647949, 88.3762626647949
    .float -87.33654, -87.33654, -87.33654, -87.33654
    .float 1.44269504088896341, 1.44269504088896341, 1.44269504088896341, 1.44269504088896341
    .float 12582912.0, 12582912.0, 12582912.0, 12582912.0
    .float 0.693359375, 0.693359375, 0.693359375, 0.693359375
    .float -2.12194440e-4, -2.12194440e-4, -2.12194440e-4, -2.12194440e-4
    .float 1.0, 1.0, 1.0, 1.0
    .float 1.9875691500e-4, 1.3981999507e-3, 8.3334519073e-3, 4.1665795894e-2
    .float 1.6666665459e-1, 5.0000001201e-1

    .align 2
Lsig3n_consts:
    .float -88.3762626647949, -88.3762626647949, -88.3762626647949, -88.3762626647949
    .float 87.33654, 87.33654, 87.33654, 87.33654
    .float -1.44269504088896341, -1.44269504088896341, -1.44269504088896341, -1.44269504088896341
    .float 12582912.0, 12582912.0, 12582912.0, 12582912.0
    .float 0.693359375, 0.693359375, 0.693359375, 0.693359375
    .float -2.12194440e-4, -2.12194440e-4, -2.12194440e-4, -2.12194440e-4
    .float 1.0, 1.0, 1.0, 1.0
    .float 1.9875691500e-4, 1.3981999507e-3, 8.3334519073e-3, 4.1665795894e-2
    .float 1.6666665459e-1, 5.0000001201e-1

    .globl _a5_sigmul3
    .align 4
_a5_sigmul3:
    push {r4, r5, lr}
    vpush {d8-d15}
    adr r12, Lsig3n_consts
    add r4, r12, #32
    vld1.32 {d24-d25}, [r4]
    add r4, r12, #48
    vld1.32 {d26-d27}, [r4]
    add r4, r12, #96
    vld1.32 {d28-d29}, [r4]
1:  pld [r0, #128]
    pld [r0, #160]
    pld [r1, #128]
    pld [r1, #160]
    vld1.32 {d0-d3}, [r0]!
    vld1.32 {d4-d5}, [r0]!
    vld1.32 {d30[], d31[]}, [r12]
    vmax.f32 q0, q0, q15
    vmax.f32 q1, q1, q15
    vmax.f32 q2, q2, q15
    add r5, r12, #16
    vld1.32 {d30[], d31[]}, [r5]
    vmin.f32 q0, q0, q15
    vmin.f32 q1, q1, q15
    vmin.f32 q2, q2, q15
    vmul.f32 q9, q0, q12
    vmul.f32 q10, q1, q12
    vmul.f32 q11, q2, q12
    vadd.f32 q9, q9, q13
    vadd.f32 q10, q10, q13
    vadd.f32 q11, q11, q13
    vsub.f32 q3, q9, q13
    vsub.f32 q4, q10, q13
    vsub.f32 q5, q11, q13
    vsub.i32 q9, q9, q13
    vsub.i32 q10, q10, q13
    vsub.i32 q11, q11, q13
    add r5, r12, #64
    vld1.32 {d30[], d31[]}, [r5]
    vmla.f32 q0, q3, q15
    vmla.f32 q1, q4, q15
    vmla.f32 q2, q5, q15
    add r5, r12, #80
    vld1.32 {d30[], d31[]}, [r5]
    vmla.f32 q0, q3, q15
    vmla.f32 q1, q4, q15
    vmla.f32 q2, q5, q15
    add r5, r12, #112
    vld1.32 {d30[], d31[]}, [r5]!
    vmul.f32 q6, q15, q0
    vmul.f32 q7, q15, q1
    vmul.f32 q8, q15, q2
    vld1.32 {d30[], d31[]}, [r5]!
    vsub.f32 q6, q15, q6
    vsub.f32 q7, q15, q7
    vsub.f32 q8, q15, q8
    vld1.32 {d30[], d31[]}, [r5]!
    vmul.f32 q6, q6, q0
    vmul.f32 q7, q7, q1
    vmul.f32 q8, q8, q2
    vsub.f32 q6, q15, q6
    vsub.f32 q7, q15, q7
    vsub.f32 q8, q15, q8
    vld1.32 {d30[], d31[]}, [r5]!
    vmul.f32 q6, q6, q0
    vmul.f32 q7, q7, q1
    vmul.f32 q8, q8, q2
    vsub.f32 q6, q15, q6
    vsub.f32 q7, q15, q7
    vsub.f32 q8, q15, q8
    vld1.32 {d30[], d31[]}, [r5]!
    vmul.f32 q6, q6, q0
    vmul.f32 q7, q7, q1
    vmul.f32 q8, q8, q2
    vsub.f32 q6, q15, q6
    vsub.f32 q7, q15, q7
    vsub.f32 q8, q15, q8
    vld1.32 {d30[], d31[]}, [r5]
    vmul.f32 q6, q6, q0
    vmul.f32 q7, q7, q1
    vmul.f32 q8, q8, q2
    vsub.f32 q6, q15, q6
    vsub.f32 q7, q15, q7
    vsub.f32 q8, q15, q8
    vmul.f32 q3, q0, q0
    vmul.f32 q4, q1, q1
    vmul.f32 q5, q2, q2
    vsub.f32 q0, q14, q0
    vsub.f32 q1, q14, q1
    vsub.f32 q2, q14, q2
    vmla.f32 q0, q6, q3
    vmla.f32 q1, q7, q4
    vmla.f32 q2, q8, q5
    vshl.i32 q9, q9, #23
    vshl.i32 q10, q10, #23
    vshl.i32 q11, q11, #23
    vadd.i32 q0, q0, q9
    vadd.i32 q1, q1, q10
    vadd.i32 q2, q2, q11
    vadd.f32 q0, q0, q14
    vadd.f32 q1, q1, q14
    vadd.f32 q2, q2, q14
    vrecpe.f32 q6, q0
    vrecpe.f32 q7, q1
    vrecpe.f32 q8, q2
    vrecps.f32 q3, q0, q6
    vrecps.f32 q4, q1, q7
    vrecps.f32 q5, q2, q8
    vmul.f32 q6, q6, q3
    vmul.f32 q7, q7, q4
    vmul.f32 q8, q8, q5
    vrecps.f32 q3, q0, q6
    vrecps.f32 q4, q1, q7
    vrecps.f32 q5, q2, q8
    vmul.f32 q6, q6, q3
    vmul.f32 q7, q7, q4
    vmul.f32 q8, q8, q5
    vld1.32 {d0-d3}, [r1]!
    vld1.32 {d4-d5}, [r1]!
    vmul.f32 q0, q0, q6
    vmul.f32 q1, q1, q7
    vmul.f32 q2, q2, q8
    vst1.32 {d0-d3}, [r2]!
    vst1.32 {d4-d5}, [r2]!
    subs r3, r3, #1
    bne 1b
    vpop {d8-d15}
    pop {r4, r5, pc}

    .globl _a5_sgemm_p4x8
    .align 4
_a5_sgemm_p4x8:
    push {r4, r5, r6, lr}
    vpush {d8-d11}
    ldr r4, [sp, #48]
    ldr r5, [sp, #52]
    vmov.i32 q8, #0
    vmov.i32 q9, #0
    vmov.i32 q10, #0
    vmov.i32 q11, #0
    vmov.i32 q12, #0
    vmov.i32 q13, #0
    vmov.i32 q14, #0
    vmov.i32 q15, #0
    lsr r5, r5, #1
1:  pld [r0, #128]
    vld1.32 {d0-d3}, [r0]!
    vld1.32 {d4-d7}, [r1], r2
    vld1.32 {d8-d11}, [r1], r2
    vmla.f32 q8, q2, d0[0]
    vmla.f32 q9, q3, d0[0]
    vmla.f32 q10, q2, d0[1]
    vmla.f32 q11, q3, d0[1]
    vmla.f32 q12, q2, d1[0]
    vmla.f32 q13, q3, d1[0]
    vmla.f32 q14, q2, d1[1]
    vmla.f32 q15, q3, d1[1]
    vmla.f32 q8, q4, d2[0]
    vmla.f32 q9, q5, d2[0]
    vmla.f32 q10, q4, d2[1]
    vmla.f32 q11, q5, d2[1]
    vmla.f32 q12, q4, d3[0]
    vmla.f32 q13, q5, d3[0]
    vmla.f32 q14, q4, d3[1]
    vmla.f32 q15, q5, d3[1]
    subs r5, r5, #1
    bne 1b
    vst1.32 {d16-d19}, [r3], r4
    vst1.32 {d20-d23}, [r3], r4
    vst1.32 {d24-d27}, [r3], r4
    vst1.32 {d28-d31}, [r3]
    vpop {d8-d11}
    pop {r4, r5, r6, pc}

    .globl _a5_sgemm_p4x4
    .align 4
_a5_sgemm_p4x4:
    push {r4, r5, r6, lr}
    ldr r4, [sp, #16]
    ldr r5, [sp, #20]
    vmov.i32 q8, #0
    vmov.i32 q10, #0
    vmov.i32 q12, #0
    vmov.i32 q14, #0
    lsr r5, r5, #1
1:  pld [r0, #128]
    vld1.32 {d0-d3}, [r0]!
    vld1.32 {d4-d5}, [r1], r2
    vld1.32 {d6-d7}, [r1], r2
    vmla.f32 q8, q2, d0[0]
    vmla.f32 q10, q2, d0[1]
    vmla.f32 q12, q2, d1[0]
    vmla.f32 q14, q2, d1[1]
    vmla.f32 q8, q3, d2[0]
    vmla.f32 q10, q3, d2[1]
    vmla.f32 q12, q3, d3[0]
    vmla.f32 q14, q3, d3[1]
    subs r5, r5, #1
    bne 1b
    vst1.32 {d16-d17}, [r3], r4
    vst1.32 {d20-d21}, [r3], r4
    vst1.32 {d24-d25}, [r3], r4
    vst1.32 {d28-d29}, [r3]
    pop {r4, r5, r6, pc}

    .globl _a5_sgemm_r4x8n2
    .align 4
_a5_sgemm_r4x8n2:
    push {r4, r5, r6, r7, r8, r10, r11, lr}
    vpush {d8-d11}
    ldr r4, [sp, #64]
    ldr r5, [sp, #68]
    ldr r6, [sp, #72]
    add r7, r0, r1
    add r8, r7, r1
    add r10, r8, r1
    vmov.i32 q8, #0
    vmov.i32 q9, #0
    vmov.i32 q10, #0
    vmov.i32 q11, #0
    vmov.i32 q12, #0
    vmov.i32 q13, #0
    vmov.i32 q14, #0
    vmov.i32 q15, #0
    lsr r6, r6, #1
1:  vld1.32 {d0}, [r0]!
    vld1.32 {d1}, [r7]!
    vld1.32 {d2}, [r8]!
    vld1.32 {d3}, [r10]!
    vld1.32 {d4-d7}, [r2], r3
    vld1.32 {d8-d11}, [r2], r3
    vmla.f32 q8, q2, d0[0]
    vmla.f32 q9, q3, d0[0]
    vmla.f32 q10, q2, d1[0]
    vmla.f32 q11, q3, d1[0]
    vmla.f32 q12, q2, d2[0]
    vmla.f32 q13, q3, d2[0]
    vmla.f32 q14, q2, d3[0]
    vmla.f32 q15, q3, d3[0]
    vmla.f32 q8, q4, d0[1]
    vmla.f32 q9, q5, d0[1]
    vmla.f32 q10, q4, d1[1]
    vmla.f32 q11, q5, d1[1]
    vmla.f32 q12, q4, d2[1]
    vmla.f32 q13, q5, d2[1]
    vmla.f32 q14, q4, d3[1]
    vmla.f32 q15, q5, d3[1]
    subs r6, r6, #1
    bne 1b
    vst1.32 {d16-d19}, [r4], r5
    vst1.32 {d20-d23}, [r4], r5
    vst1.32 {d24-d27}, [r4], r5
    vst1.32 {d28-d31}, [r4]
    vpop {d8-d11}
    pop {r4, r5, r6, r7, r8, r10, r11, pc}

    .globl _a5_sgemm_r4x4n2
    .align 4
_a5_sgemm_r4x4n2:
    push {r4, r5, r6, r7, r8, r10, r11, lr}
    ldr r4, [sp, #32]
    ldr r5, [sp, #36]
    ldr r6, [sp, #40]
    add r7, r0, r1
    add r8, r7, r1
    add r10, r8, r1
    vmov.i32 q8, #0
    vmov.i32 q9, #0
    vmov.i32 q10, #0
    vmov.i32 q11, #0
    lsr r6, r6, #1
1:  vld1.32 {d0}, [r0]!
    vld1.32 {d1}, [r7]!
    vld1.32 {d2}, [r8]!
    vld1.32 {d3}, [r10]!
    vld1.32 {d4-d5}, [r2], r3
    vld1.32 {d6-d7}, [r2], r3
    vmla.f32 q8, q2, d0[0]
    vmla.f32 q9, q2, d1[0]
    vmla.f32 q10, q2, d2[0]
    vmla.f32 q11, q2, d3[0]
    vmla.f32 q8, q3, d0[1]
    vmla.f32 q9, q3, d1[1]
    vmla.f32 q10, q3, d2[1]
    vmla.f32 q11, q3, d3[1]
    subs r6, r6, #1
    bne 1b
    vst1.32 {d16-d17}, [r4], r5
    vst1.32 {d18-d19}, [r4], r5
    vst1.32 {d20-d21}, [r4], r5
    vst1.32 {d22-d23}, [r4]
    pop {r4, r5, r6, r7, r8, r10, r11, pc}

    .globl _a5_sgemm_t4x8n2
    .align 4
_a5_sgemm_t4x8n2:
    push {r4, r5, r6, lr}
    vpush {d8-d11}
    ldr r4, [sp, #48]
    ldr r5, [sp, #52]
    ldr r6, [sp, #56]
    vmov.i32 q8, #0
    vmov.i32 q9, #0
    vmov.i32 q10, #0
    vmov.i32 q11, #0
    vmov.i32 q12, #0
    vmov.i32 q13, #0
    vmov.i32 q14, #0
    vmov.i32 q15, #0
    lsrs r12, r6, #1
    beq 2f
1:  add lr, r0, r1, lsl #2
    pld [lr]
    pld [lr, r1]
    add lr, r2, r3, lsl #2
    pld [lr]
    pld [lr, r3]
    vld1.32 {d0-d1}, [r0], r1
    vld1.32 {d2-d3}, [r0], r1
    vld1.32 {d4-d7}, [r2], r3
    vld1.32 {d8-d11}, [r2], r3
    vmla.f32 q8, q2, d0[0]
    vmla.f32 q9, q3, d0[0]
    vmla.f32 q10, q2, d0[1]
    vmla.f32 q11, q3, d0[1]
    vmla.f32 q12, q2, d1[0]
    vmla.f32 q13, q3, d1[0]
    vmla.f32 q14, q2, d1[1]
    vmla.f32 q15, q3, d1[1]
    vmla.f32 q8, q4, d2[0]
    vmla.f32 q9, q5, d2[0]
    vmla.f32 q10, q4, d2[1]
    vmla.f32 q11, q5, d2[1]
    vmla.f32 q12, q4, d3[0]
    vmla.f32 q13, q5, d3[0]
    vmla.f32 q14, q4, d3[1]
    vmla.f32 q15, q5, d3[1]
    subs r12, r12, #1
    bne 1b
2:  tst r6, #1
    beq 3f
    vld1.32 {d0-d1}, [r0]
    vld1.32 {d4-d7}, [r2]
    vmla.f32 q8, q2, d0[0]
    vmla.f32 q9, q3, d0[0]
    vmla.f32 q10, q2, d0[1]
    vmla.f32 q11, q3, d0[1]
    vmla.f32 q12, q2, d1[0]
    vmla.f32 q13, q3, d1[0]
    vmla.f32 q14, q2, d1[1]
    vmla.f32 q15, q3, d1[1]
3:
    vst1.32 {d16-d19}, [r4], r5
    vst1.32 {d20-d23}, [r4], r5
    vst1.32 {d24-d27}, [r4], r5
    vst1.32 {d28-d31}, [r4]
    vpop {d8-d11}
    pop {r4, r5, r6, pc}

    .globl _a5_expsub12
    .align 4
_a5_expsub12:
    push {r4, lr}
    vpush {d8-d15}
    vld1.32 {d28-d29}, [r2]
    adr r12, Lexp12_consts
    add r3, r12, #32
    vld1.32 {d24-d27}, [r3]
    mov r2, r0
1:  vld1.32 {d0-d3}, [r2]!
    vld1.32 {d4-d5}, [r2]!
    vsub.f32 q0, q0, q14
    vsub.f32 q1, q1, q14
    vsub.f32 q2, q2, q14
    vld1.32 {d30-d31}, [r12]
    vmin.f32 q0, q0, q15
    vmin.f32 q1, q1, q15
    vmin.f32 q2, q2, q15
    add r3, r12, #16
    vld1.32 {d30-d31}, [r3]
    vmax.f32 q0, q0, q15
    vmax.f32 q1, q1, q15
    vmax.f32 q2, q2, q15
    vmul.f32 q3, q0, q12
    vmul.f32 q4, q1, q12
    vmul.f32 q5, q2, q12
    vadd.f32 q3, q3, q13
    vadd.f32 q4, q4, q13
    vadd.f32 q5, q5, q13
    vsub.f32 q6, q3, q13
    vsub.f32 q7, q4, q13
    vsub.f32 q8, q5, q13
    vsub.i32 q3, q3, q13
    vsub.i32 q4, q4, q13
    vsub.i32 q5, q5, q13
    add r3, r12, #64
    vld1.32 {d18-d21}, [r3]
    add r4, r12, #112
    vld1.32 {d22[], d23[]}, [r4]!
    vmls.f32 q0, q6, q9
    vmls.f32 q1, q7, q9
    vmls.f32 q2, q8, q9
    vmls.f32 q0, q6, q10
    vmls.f32 q1, q7, q10
    vmls.f32 q2, q8, q10
    vmov q9, q11
    vmov q10, q11
    vld1.32 {d30[], d31[]}, [r4]!
    vmul.f32 q9, q9, q0
    vmul.f32 q10, q10, q1
    vmul.f32 q11, q11, q2
    vadd.f32 q9, q9, q15
    vadd.f32 q10, q10, q15
    vadd.f32 q11, q11, q15
    vld1.32 {d30[], d31[]}, [r4]!
    vmul.f32 q9, q9, q0
    vmul.f32 q10, q10, q1
    vmul.f32 q11, q11, q2
    vadd.f32 q9, q9, q15
    vadd.f32 q10, q10, q15
    vadd.f32 q11, q11, q15
    vld1.32 {d30[], d31[]}, [r4]!
    vmul.f32 q9, q9, q0
    vmul.f32 q10, q10, q1
    vmul.f32 q11, q11, q2
    vadd.f32 q9, q9, q15
    vadd.f32 q10, q10, q15
    vadd.f32 q11, q11, q15
    vld1.32 {d30[], d31[]}, [r4]!
    vmul.f32 q9, q9, q0
    vmul.f32 q10, q10, q1
    vmul.f32 q11, q11, q2
    vadd.f32 q9, q9, q15
    vadd.f32 q10, q10, q15
    vadd.f32 q11, q11, q15
    vld1.32 {d30[], d31[]}, [r4]!
    vmul.f32 q9, q9, q0
    vmul.f32 q10, q10, q1
    vmul.f32 q11, q11, q2
    vadd.f32 q9, q9, q15
    vadd.f32 q10, q10, q15
    vadd.f32 q11, q11, q15
    vmul.f32 q6, q0, q0
    vmul.f32 q7, q1, q1
    vmul.f32 q8, q2, q2
    vmov.f32 q15, #1.0
    vadd.f32 q0, q0, q15
    vadd.f32 q1, q1, q15
    vadd.f32 q2, q2, q15
    vmla.f32 q0, q9, q6
    vmla.f32 q1, q10, q7
    vmla.f32 q2, q11, q8
    vshl.i32 q3, q3, #23
    vshl.i32 q4, q4, #23
    vshl.i32 q5, q5, #23
    vadd.i32 q0, q0, q3
    vadd.i32 q1, q1, q4
    vadd.i32 q2, q2, q5
    vst1.32 {d0-d3}, [r0]!
    vst1.32 {d4-d5}, [r0]!
    subs r1, r1, #1
    bne 1b
    vpop {d8-d15}
    pop {r4, pc}
    .align 2
Lexp12_consts:
    .float 88.3762626647949, 88.3762626647949, 88.3762626647949, 88.3762626647949
    .float -87.33654, -87.33654, -87.33654, -87.33654
    .float 1.44269504088896341, 1.44269504088896341, 1.44269504088896341, 1.44269504088896341
    .float 12582912.0, 12582912.0, 12582912.0, 12582912.0
    .float 0.693359375, 0.693359375, 0.693359375, 0.693359375
    .float -2.12194440e-4, -2.12194440e-4, -2.12194440e-4, -2.12194440e-4
    .float 1.0, 1.0, 1.0, 1.0
    .float 1.9875691500e-4, 1.3981999507e-3, 8.3334519073e-3, 4.1665795894e-2
    .float 1.6666665459e-1, 5.0000001201e-1

    .globl _a5_scores4
    .align 4
_a5_scores4:
    push {r4, r5, r6, r7, r8, r9, r10, r11, lr}
    vpush {d8-d11}
    ldr r4, [r1]
    ldr r5, [r1, #4]
    ldr r6, [r1, #8]
    ldr r7, [r1, #12]
    vld1.32 {d10[], d11[]}, [r3]
    ldr r8, [sp, #68]
    ldr r9, [sp, #72]
    ldr r10, [sp, #76]
    mov r11, #64
    vld1.32 {d16-d17}, [r10]
    vmov q9, q8
    lsrs r12, r9, #1
    beq 2f
1:  vld1.32 {d4-d5}, [r0], r11
    vld1.32 {d6-d7}, [r0], r11
    vld1.32 {d0[0]}, [r4], r2
    vld1.32 {d0[1]}, [r5], r2
    vld1.32 {d1[0]}, [r6], r2
    vld1.32 {d1[1]}, [r7], r2
    vld1.32 {d2[0]}, [r4], r2
    vld1.32 {d2[1]}, [r5], r2
    vld1.32 {d3[0]}, [r6], r2
    vld1.32 {d3[1]}, [r7], r2
    vadd.f32 q2, q2, q0
    vadd.f32 q3, q3, q1
    vmul.f32 q2, q2, q5
    vmul.f32 q3, q3, q5
    vst1.32 {d4-d7}, [r8]!
    vmax.f32 q8, q8, q2
    vmax.f32 q9, q9, q3
    subs r12, r12, #1
    bne 1b
2:  tst r9, #1
    beq 3f
    vld1.32 {d4-d5}, [r0]
    vld1.32 {d0[0]}, [r4]
    vld1.32 {d0[1]}, [r5]
    vld1.32 {d1[0]}, [r6]
    vld1.32 {d1[1]}, [r7]
    vadd.f32 q2, q2, q0
    vmul.f32 q2, q2, q5
    vst1.32 {d4-d5}, [r8]
    vmax.f32 q8, q8, q2
3:  vmax.f32 q8, q8, q9
    vst1.32 {d16-d17}, [r10]
    vpop {d8-d11}
    pop {r4, r5, r6, r7, r8, r9, r10, r11, pc}

    .globl _a5_conv0_x3
    .align 4
_a5_conv0_x3:
    push {r4, r5, r6, r7, r8, lr}
    vpush {d8-d15}
    ldr r4, [sp, #88]
    ldr r5, [sp, #92]
    ldr r6, [sp, #96]
    vld1.32 {d0-d3}, [r3]!
    vld1.32 {d4-d7}, [r3]!
    vld1.32 {d8-d11}, [r3]!
    vld1.32 {d12}, [r3]!
    vld1.32 {d13[0]}, [r3]
    vmov.i32 q7, #0
1:  vld1.32 {d16-d19}, [r2]!
    vmov q10, q8
    vmov q11, q9
    vmov q12, q8
    vmov q13, q9
    mov r7, r1
    vld1.32 {d28-d31}, [r7], r5
    vmla.f32 q8, q14, d0[0]
    vmla.f32 q9, q15, d0[0]
    vmla.f32 q10, q14, d4[1]
    vmla.f32 q11, q15, d4[1]
    vmla.f32 q12, q14, d9[0]
    vmla.f32 q13, q15, d9[0]
    vld1.32 {d28-d31}, [r7], r5
    vmla.f32 q8, q14, d0[1]
    vmla.f32 q9, q15, d0[1]
    vmla.f32 q10, q14, d5[0]
    vmla.f32 q11, q15, d5[0]
    vmla.f32 q12, q14, d9[1]
    vmla.f32 q13, q15, d9[1]
    vld1.32 {d28-d31}, [r7], r5
    vmla.f32 q8, q14, d1[0]
    vmla.f32 q9, q15, d1[0]
    vmla.f32 q10, q14, d5[1]
    vmla.f32 q11, q15, d5[1]
    vmla.f32 q12, q14, d10[0]
    vmla.f32 q13, q15, d10[0]
    vld1.32 {d28-d31}, [r7], r5
    vmla.f32 q8, q14, d1[1]
    vmla.f32 q9, q15, d1[1]
    vmla.f32 q10, q14, d6[0]
    vmla.f32 q11, q15, d6[0]
    vmla.f32 q12, q14, d10[1]
    vmla.f32 q13, q15, d10[1]
    vld1.32 {d28-d31}, [r7], r5
    vmla.f32 q8, q14, d2[0]
    vmla.f32 q9, q15, d2[0]
    vmla.f32 q10, q14, d6[1]
    vmla.f32 q11, q15, d6[1]
    vmla.f32 q12, q14, d11[0]
    vmla.f32 q13, q15, d11[0]
    vld1.32 {d28-d31}, [r7], r5
    vmla.f32 q8, q14, d2[1]
    vmla.f32 q9, q15, d2[1]
    vmla.f32 q10, q14, d7[0]
    vmla.f32 q11, q15, d7[0]
    vmla.f32 q12, q14, d11[1]
    vmla.f32 q13, q15, d11[1]
    vld1.32 {d28-d31}, [r7], r5
    vmla.f32 q8, q14, d3[0]
    vmla.f32 q9, q15, d3[0]
    vmla.f32 q10, q14, d7[1]
    vmla.f32 q11, q15, d7[1]
    vmla.f32 q12, q14, d12[0]
    vmla.f32 q13, q15, d12[0]
    vld1.32 {d28-d31}, [r7], r5
    vmla.f32 q8, q14, d3[1]
    vmla.f32 q9, q15, d3[1]
    vmla.f32 q10, q14, d8[0]
    vmla.f32 q11, q15, d8[0]
    vmla.f32 q12, q14, d12[1]
    vmla.f32 q13, q15, d12[1]
    vld1.32 {d28-d31}, [r7], r5
    vmla.f32 q8, q14, d4[0]
    vmla.f32 q9, q15, d4[0]
    vmla.f32 q10, q14, d8[1]
    vmla.f32 q11, q15, d8[1]
    vmla.f32 q12, q14, d13[0]
    vmla.f32 q13, q15, d13[0]
    cmp r6, #0
    beq 2f
    vmax.f32 q8, q8, q7
    vmax.f32 q9, q9, q7
    vmax.f32 q10, q10, q7
    vmax.f32 q11, q11, q7
    vmax.f32 q12, q12, q7
    vmax.f32 q13, q13, q7
2:  mov r8, r0
    vst1.32 {d16-d19}, [r8], r5
    vst1.32 {d20-d23}, [r8], r5
    vst1.32 {d24-d27}, [r8]
    add r0, r0, #32
    add r1, r1, #32
    subs r4, r4, #1
    bne 1b
    vpop {d8-d15}
    pop {r4, r5, r6, r7, r8, pc}

    .globl _a5_taps_x3
    .align 4
_a5_taps_x3:
    push {r4, r5, r6, r7, r8, r9, r10, r11, lr}
    vpush {d8-d11}
    ldr r7, [sp, #68]
    ldr r12, [sp, #72]
    ldr r4, [r3]
    ldr r5, [r3, #4]
    ldr r6, [r3, #8]
    lsl r8, r7, #1
1:  vld1.32 {d16-d19}, [r1]!
    vmov q10, q8
    vmov q11, q9
    vmov q12, q8
    vmov q13, q9
    mov r9, r2
    cmp r4, #0
    beq 2f
    mov r10, r4
    vld1.32 {d28-d31}, [r9], r7
    mov r11, r10
    vld1.32 {d0-d3}, [r11], r8
    vld1.32 {d4-d7}, [r11], r8
    vld1.32 {d8-d11}, [r11]
    vmla.f32 q8, q14, q0
    vmla.f32 q9, q15, q1
    vmla.f32 q10, q14, q2
    vmla.f32 q11, q15, q3
    vmla.f32 q12, q14, q4
    vmla.f32 q13, q15, q5
    add r10, r10, r7
    vld1.32 {d28-d31}, [r9], r7
    mov r11, r10
    vld1.32 {d0-d3}, [r11], r8
    vld1.32 {d4-d7}, [r11], r8
    vld1.32 {d8-d11}, [r11]
    vmla.f32 q8, q14, q0
    vmla.f32 q9, q15, q1
    vmla.f32 q10, q14, q2
    vmla.f32 q11, q15, q3
    vmla.f32 q12, q14, q4
    vmla.f32 q13, q15, q5
    add r10, r10, r7
    vld1.32 {d28-d31}, [r9], r7
    mov r11, r10
    vld1.32 {d0-d3}, [r11], r8
    vld1.32 {d4-d7}, [r11], r8
    vld1.32 {d8-d11}, [r11]
    vmla.f32 q8, q14, q0
    vmla.f32 q9, q15, q1
    vmla.f32 q10, q14, q2
    vmla.f32 q11, q15, q3
    vmla.f32 q12, q14, q4
    vmla.f32 q13, q15, q5
    b 5f
2:  add r9, r9, r8
    add r9, r9, r7
5:
    cmp r5, #0
    beq 3f
    mov r10, r5
    vld1.32 {d28-d31}, [r9], r7
    mov r11, r10
    vld1.32 {d0-d3}, [r11], r8
    vld1.32 {d4-d7}, [r11], r8
    vld1.32 {d8-d11}, [r11]
    vmla.f32 q8, q14, q0
    vmla.f32 q9, q15, q1
    vmla.f32 q10, q14, q2
    vmla.f32 q11, q15, q3
    vmla.f32 q12, q14, q4
    vmla.f32 q13, q15, q5
    add r10, r10, r7
    vld1.32 {d28-d31}, [r9], r7
    mov r11, r10
    vld1.32 {d0-d3}, [r11], r8
    vld1.32 {d4-d7}, [r11], r8
    vld1.32 {d8-d11}, [r11]
    vmla.f32 q8, q14, q0
    vmla.f32 q9, q15, q1
    vmla.f32 q10, q14, q2
    vmla.f32 q11, q15, q3
    vmla.f32 q12, q14, q4
    vmla.f32 q13, q15, q5
    add r10, r10, r7
    vld1.32 {d28-d31}, [r9], r7
    mov r11, r10
    vld1.32 {d0-d3}, [r11], r8
    vld1.32 {d4-d7}, [r11], r8
    vld1.32 {d8-d11}, [r11]
    vmla.f32 q8, q14, q0
    vmla.f32 q9, q15, q1
    vmla.f32 q10, q14, q2
    vmla.f32 q11, q15, q3
    vmla.f32 q12, q14, q4
    vmla.f32 q13, q15, q5
    b 6f
3:  add r9, r9, r8
    add r9, r9, r7
6:
    cmp r6, #0
    beq 4f
    mov r10, r6
    vld1.32 {d28-d31}, [r9], r7
    mov r11, r10
    vld1.32 {d0-d3}, [r11], r8
    vld1.32 {d4-d7}, [r11], r8
    vld1.32 {d8-d11}, [r11]
    vmla.f32 q8, q14, q0
    vmla.f32 q9, q15, q1
    vmla.f32 q10, q14, q2
    vmla.f32 q11, q15, q3
    vmla.f32 q12, q14, q4
    vmla.f32 q13, q15, q5
    add r10, r10, r7
    vld1.32 {d28-d31}, [r9], r7
    mov r11, r10
    vld1.32 {d0-d3}, [r11], r8
    vld1.32 {d4-d7}, [r11], r8
    vld1.32 {d8-d11}, [r11]
    vmla.f32 q8, q14, q0
    vmla.f32 q9, q15, q1
    vmla.f32 q10, q14, q2
    vmla.f32 q11, q15, q3
    vmla.f32 q12, q14, q4
    vmla.f32 q13, q15, q5
    add r10, r10, r7
    vld1.32 {d28-d31}, [r9], r7
    mov r11, r10
    vld1.32 {d0-d3}, [r11], r8
    vld1.32 {d4-d7}, [r11], r8
    vld1.32 {d8-d11}, [r11]
    vmla.f32 q8, q14, q0
    vmla.f32 q9, q15, q1
    vmla.f32 q10, q14, q2
    vmla.f32 q11, q15, q3
    vmla.f32 q12, q14, q4
    vmla.f32 q13, q15, q5
    b 7f
4:  add r9, r9, r8
    add r9, r9, r7
7:
    mov r11, r0
    vst1.32 {d16-d19}, [r11], r7
    vst1.32 {d20-d23}, [r11], r7
    vst1.32 {d24-d27}, [r11]
    add r0, r0, #32
    add r2, r2, #32
    cmp r4, #0
    addne r4, r4, #32
    cmp r5, #0
    addne r5, r5, #32
    cmp r6, #0
    addne r6, r6, #32
    subs r12, r12, #1
    bne 1b
    vpop {d8-d11}
    pop {r4, r5, r6, r7, r8, r9, r10, r11, pc}

#endif
