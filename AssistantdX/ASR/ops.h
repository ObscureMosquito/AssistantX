#ifndef AXASR_OPS_H
#define AXASR_OPS_H

#include <stddef.h>
#include <stdint.h>

typedef struct
{
    int rows, cols;
    int dtype;
    const void* w;
    int nib;
    const float* scale;
    int kp;
    const int32_t* wsum;
} ax_mat;

void ax_mat_prepare(ax_mat* m);

typedef struct
{
    int8_t* qa;
    float* sx;
    int32_t* zx;
    size_t zx_size;
    int32_t* acc;
    float* zeros;
    size_t qa_size, sx_size, acc_size, zeros_size;
    int threads;
} ax_work;

void ax_work_free(ax_work* wk);
void ax_linear(const ax_mat* W, const float* bias, const float* x, int T, float* y, ax_work* wk);

#ifdef AX_CALIB
extern void (*ax_calib_hook)(const ax_mat* W, const float* x, int T);
#endif

void ax_layernorm(const float* x, int T, int d, const float* g, const float* b, float* y);
void ax_swish(float* x, int n, int hard);
void ax_glu(const float* h, int T, int d, float* out, int hard);
void ax_axpy(float* r, const float* x, int n, float a);

typedef struct
{
    double quant, gemm, dequant, f32gemm, attention, conv, elementwise;
    double features, subsample, layernorm, swish;
    double att[6];
    double sub[6];
    double feat[4];
    double oth[6];
    struct
    {
        int rows, cols, calls;
        double ms, macs;
    } shape[24];
    int nshapes;
} ax_profile;
extern ax_profile ax_prof;
double ax_now_ms(void);

#if defined(__arm__) && defined(__ARM_NEON__)
#define AX_A5_KERNELS 1
void a5_axpy(float* r, const float* x, unsigned n8, float a);
void a5_relu(float* x, unsigned n8);
void a5_fma_row(float* o, const float* w, const float* x, unsigned n8);
void a5_conv0_row(float* o, const float* w, const float* b, const float* x9, unsigned c8, unsigned wstride_bytes);
void a5_layernorm_row(const float* x, unsigned d8, const float* g, const float* b, float* y);
void a5_sigmul(const float* z, const float* m, float* out, unsigned n8);
void a5_sigmul3(const float* z, const float* m, float* out, unsigned n12);
void a5_conv0_row32(float* o, const float* w, const float* b, const float* x9, unsigned c32, unsigned wstride_bytes,
                    unsigned relu);
void a5_conv0_x3(float* o, const float* w, const float* b, const float* x27, unsigned c8, unsigned stride_bytes,
                 unsigned relu);
void a5_taps_x3(float* o, const float* b, const float* w, const float* const* rows, unsigned stride_bytes, unsigned c8);
void a5_taps_row(float* o, const float* b, const float* w, unsigned wstride_bytes, const float* const* x,
                 unsigned ntaps, unsigned c32);
void a5_sgemm_r4x8(const float* A, unsigned lda, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a5_sgemm_p4x8(const float* Ap, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a5_sgemm_r4x8n2(const float* A, unsigned lda, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a5_sgemm_p4x4(const float* Ap, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a5_sgemm_r4x4n2(const float* A, unsigned lda, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a5_sgemm_t4x8n2(const float* At, unsigned lda, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a5_sgemm_t4x8(const float* At, unsigned lda, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a5_expsub4(float* x, unsigned n4, const float* mx4);
void a5_scores4(const float* act, const float* const* bp, int bstep_bytes, const float* scale, float* sc, unsigned nk,
                float* mx4);
void a5_expsub12(float* x, unsigned n12, const float* mx4);
#endif

#if defined(__aarch64__) && !defined(AX_NO_A7)
#define AX_A7_KERNELS 1
void a7_sigmul(const float* z, const float* m, float* out, unsigned n8);
void a7_expsub4(float* x, unsigned n4, const float* mx4);
void a7_sgemm_r4x8(const float* A, unsigned lda, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a7_sgemm_r4x4(const float* A, unsigned lda, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a7_sgemm_p4x8(const float* Ap, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a7_sgemm_p4x4(const float* Ap, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a7_sgemm_t4x8(const float* At, unsigned lda, const float* B, unsigned ldb, float* C, unsigned ldc, unsigned K);
void a7_scores4(const float* act, const float* const* bp, int bstep_bytes, const float* scale, float* sc, unsigned nk,
                float* mx4);

#define a5_sgemm_r4x8 a7_sgemm_r4x8
#define a5_sgemm_r4x8n2 a7_sgemm_r4x8
#define a5_sgemm_r4x4n2 a7_sgemm_r4x4
#define a5_sgemm_p4x8 a7_sgemm_p4x8
#define a5_sgemm_p4x4 a7_sgemm_p4x4
#define a5_sgemm_t4x8 a7_sgemm_t4x8
#define a5_sgemm_t4x8n2 a7_sgemm_t4x8
#define a5_expsub4 a7_expsub4
#define a5_expsub12(x, n12, mx4) a7_expsub4(x, 3 * (n12), mx4)
#define a5_scores4 a7_scores4

void a7_axpy(float* r, const float* x, unsigned n8, float a);
void a7_relu(float* x, unsigned n8);
void a7_fma_row(float* o, const float* w, const float* x, unsigned n8);
void a7_layernorm_row(const float* x, unsigned d8, const float* g, const float* b, float* y);
void a7_conv0(float* o, const float* w, const float* b, const float* x9, unsigned c8, unsigned wstride_bytes,
              unsigned relu);
void a7_taps(float* o, const float* b, const float* w, unsigned wstride_bytes, const float* const* x, unsigned ntaps,
             unsigned c8);

#define a5_axpy a7_axpy
#define a5_relu a7_relu
#define a5_fma_row a7_fma_row
#define a5_layernorm_row a7_layernorm_row
#define a5_conv0_row(o, w, b, x9, c8, ws) a7_conv0(o, w, b, x9, c8, ws, 0)
#define a5_conv0_row32(o, w, b, x9, c32, ws, relu) a7_conv0(o, w, b, x9, 4 * (c32), ws, relu)
#define a5_taps_row(o, b, w, ws, x, nt, c32) a7_taps(o, b, w, ws, x, nt, 4 * (c32))
static inline void a5_conv0_x3(float* o, const float* w, const float* b, const float* x27, unsigned c8,
                               unsigned stride_bytes, unsigned relu)
{
    for (unsigned p = 0; p < 3; p++) {
        a7_conv0(o + p * (stride_bytes / 4), w, b, x27 + 9 * p, c8, stride_bytes, relu);
    }
}
static inline void a5_taps_x3(float* o, const float* b, const float* w, const float* const* rows, unsigned stride_bytes,
                              unsigned c8)
{
    unsigned C = stride_bytes / 4;
    for (unsigned p = 0; p < 3; p++) {
        const float* xs[9];
        for (unsigned dt = 0; dt < 3; dt++) {
            for (unsigned df = 0; df < 3; df++) {
                xs[3 * dt + df] = rows[dt] ? rows[dt] + (2 * p + df) * C : NULL;
            }
        }
        a7_taps(o + p * C, b, w, stride_bytes, xs, 9, c8);
    }
}
#endif
#if defined(AX_A5_KERNELS) || defined(AX_A7_KERNELS)
#define AX_NEON_ATT 1
#define AX_NEON_OPS 1
#endif

void ax_set_threads(int threads);
void ax_parallel(int threads, int n, void (*fn)(void* ctx, int begin, int end), void* ctx);

#endif
