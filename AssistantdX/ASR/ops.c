#include "ops.h"
#ifdef AX_A5_KERNELS
#include <arm_neon.h>
#endif

#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <sched.h>
#include <stdlib.h>
#include <string.h>

#include "axm.h"

#if defined(__AVX2__) && !defined(AX_A5_KERNELS)
#include <immintrin.h>
#endif
#ifdef __APPLE__
#include <Accelerate/Accelerate.h>
#include <mach/mach_time.h>
#endif
#include <time.h>

ax_profile ax_prof;
static int ax_threads = 1;
void ax_set_threads(int t)
{
    ax_threads = t < 1 ? 1 : t > 2 ? 2 : t;
}

double ax_now_ms(void)
{
#ifdef __APPLE__
    static double k;
    if (!k) {
        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        k = (double)tb.numer / tb.denom / 1e6;
    }

    return (double)mach_absolute_time() * k;
#else
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1e3 + ts.tv_nsec / 1e6;
#endif
}

#define AX_KERNEL_OFFSET(type, field, offset)                                                                          \
    _Static_assert(offsetof(type, field) == (offset), "the kernels read " #type "." #field " at " #offset)

#ifdef AX_A5_KERNELS
void a5_p3f_pld(const int8_t* w, const int8_t* a, int32_t* y, unsigned iters, unsigned ncb, unsigned ystride_bytes,
                unsigned astride_bytes, unsigned next_w_offset);
void a5_p3facc_pld(const int8_t* w, const int8_t* a, int32_t* y, unsigned iters, unsigned ncb, unsigned ystride_bytes,
                   unsigned astride_bytes, unsigned next_w_offset);
typedef struct a5_epi
{
    const float* sx;
    const int32_t* zx;
    const int32_t* acc;
    unsigned acc_stride;
    unsigned frames;
    unsigned rows;
    void (*edge)(struct a5_epi* ep, unsigned f0);
    float* y_tile;
    unsigned ystride;
    unsigned pad[3];
    int32_t tile[12];
    float sw[4];
    float bias[4];
    int32_t wsum[4];
} __attribute__((aligned(16))) a5_epi;
AX_KERNEL_OFFSET(a5_epi, sx, 0);
AX_KERNEL_OFFSET(a5_epi, zx, 4);
AX_KERNEL_OFFSET(a5_epi, acc, 8);
AX_KERNEL_OFFSET(a5_epi, acc_stride, 12);
AX_KERNEL_OFFSET(a5_epi, frames, 16);
AX_KERNEL_OFFSET(a5_epi, rows, 20);
AX_KERNEL_OFFSET(a5_epi, edge, 24);
AX_KERNEL_OFFSET(a5_epi, y_tile, 28);
AX_KERNEL_OFFSET(a5_epi, ystride, 32);
AX_KERNEL_OFFSET(a5_epi, tile, 48);
AX_KERNEL_OFFSET(a5_epi, sw, 96);
AX_KERNEL_OFFSET(a5_epi, bias, 112);
AX_KERNEL_OFFSET(a5_epi, wsum, 128);
void a5_p3fy_pld(const int8_t* w, const int8_t* a, float* y, unsigned iters, unsigned ncb, unsigned ystride_bytes,
                 unsigned astride_bytes, unsigned next_w_offset, const a5_epi* ep);
void a5_p3fyacc_pld(const int8_t* w, const int8_t* a, float* y, unsigned iters, unsigned ncb, unsigned ystride_bytes,
                    unsigned astride_bytes, unsigned next_w_offset, const a5_epi* ep);
typedef void (*a5_tail_fn)(const int8_t* w, const int8_t* a, void* y, unsigned iters, unsigned ystride_bytes,
                           const a5_epi* ep);
void a5_t3x1(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x1acc(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x1y(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x1yacc(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x2(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x2acc(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x2y(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x2yacc(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
float a5_absmax(const float* x, unsigned chunks);
void a5_minmax(const float* x, unsigned chunks, float mm[2]);
void a5_quant_chunks(const float* x, unsigned chunks, int8_t* dst, float inv, int z);
void a5_dequant_row(const int32_t* acc, const float* sw, const float* bias, float sx, float* y, unsigned groups8,
                    const int32_t* wsum, int z);
void a5_p3fn_pld(const int8_t* w, const int8_t* a, int32_t* y, unsigned iters, unsigned ncb, unsigned ystride_bytes,
                 unsigned astride_bytes, unsigned next_w_offset);
void a5_p3faccn_pld(const int8_t* w, const int8_t* a, int32_t* y, unsigned iters, unsigned ncb, unsigned ystride_bytes,
                    unsigned astride_bytes, unsigned next_w_offset);
void a5_p3fyn_pld(const int8_t* w, const int8_t* a, float* y, unsigned iters, unsigned ncb, unsigned ystride_bytes,
                  unsigned astride_bytes, unsigned next_w_offset, const a5_epi* ep);
void a5_p3fyaccn_pld(const int8_t* w, const int8_t* a, float* y, unsigned iters, unsigned ncb, unsigned ystride_bytes,
                     unsigned astride_bytes, unsigned next_w_offset, const a5_epi* ep);
void a5_t3x1n(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x1accn(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x1yn(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x1yaccn(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x2n(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x2accn(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x2yn(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
void a5_t3x2yaccn(const int8_t*, const int8_t*, void*, unsigned, unsigned, const a5_epi*);
#endif

#ifdef AX_A7_KERNELS
typedef void (*a7_panel_fn)(const int8_t* w, const int8_t* a, int32_t* y, unsigned iters, unsigned ncb,
                            unsigned ystride_bytes, unsigned astride_bytes);
void a7_p3f(const int8_t*, const int8_t*, int32_t*, unsigned, unsigned, unsigned, unsigned);
void a7_p3facc(const int8_t*, const int8_t*, int32_t*, unsigned, unsigned, unsigned, unsigned);
void a7_p3fn(const int8_t*, const int8_t*, int32_t*, unsigned, unsigned, unsigned, unsigned);
void a7_p3faccn(const int8_t*, const int8_t*, int32_t*, unsigned, unsigned, unsigned, unsigned);
typedef struct
{
    const float* sx;
    const int32_t* zx;
    const int32_t* acc;
    uint32_t acc_stride;
    uint32_t pad;
    float sw[4];
    float bias[4];
    int32_t wsum[4];
} a7_epi;
AX_KERNEL_OFFSET(a7_epi, sx, 0);
AX_KERNEL_OFFSET(a7_epi, zx, 8);
AX_KERNEL_OFFSET(a7_epi, acc, 16);
AX_KERNEL_OFFSET(a7_epi, acc_stride, 24);
AX_KERNEL_OFFSET(a7_epi, sw, 32);
AX_KERNEL_OFFSET(a7_epi, bias, 48);
AX_KERNEL_OFFSET(a7_epi, wsum, 64);
typedef void (*a7_fy_fn)(const int8_t* w, const int8_t* a, float* y, unsigned iters, unsigned ncb,
                         unsigned ystride_bytes, unsigned astride_bytes, const a7_epi* ep);
void a7_p3fy(const int8_t*, const int8_t*, float*, unsigned, unsigned, unsigned, unsigned, const a7_epi*);
void a7_p3fyacc(const int8_t*, const int8_t*, float*, unsigned, unsigned, unsigned, unsigned, const a7_epi*);
void a7_p3fyn(const int8_t*, const int8_t*, float*, unsigned, unsigned, unsigned, unsigned, const a7_epi*);
void a7_p3fyaccn(const int8_t*, const int8_t*, float*, unsigned, unsigned, unsigned, unsigned, const a7_epi*);
void a7_minmax(const float* x, unsigned chunks, float mm[2]);
void a7_quant_chunks(const float* x, unsigned chunks, int8_t* dst, float inv, int z);
void a7_dequant_row(const int32_t* acc, const float* sw, const float* bias, float sx, float* y, unsigned groups8,
                    const int32_t* wsum, int z);
#endif

static void __attribute__((unused)) unpack4(const uint8_t* src, int8_t* dst, size_t iters)
{
    static const unsigned char a_at[3] = {0, 32, 48}, b_at[3] = {16, 80, 64};
    for (size_t u = 0; u < iters; u++, src += 48, dst += 96) {
        for (int p = 0; p < 3; p++) {
            for (int i = 0; i < 16; i++) {
                dst[a_at[p] + i] = (int8_t)src[16 * p + i];
                dst[b_at[p] + i] = (int8_t)(uint8_t)(src[16 * p + i] << 4);
            }
        }
    }
}

static void* grow(void* p, size_t* have, size_t need)
{
    if (need <= *have) {
        return p;
    }

    free(p);
    void* q = NULL;
    if (posix_memalign(&q, 64, need) != 0) {
        abort();
    }

    *have = need;
    return q;
}

#define AX_AHALF 64
static int ax_asym(void)
{
    static int v = -1;
    if (v < 0) {
        const char* e = getenv("AXASR_ASYM");
        v = e ? atoi(e) != 0 : 1;
    }

    return v;
}

void ax_mat_prepare(ax_mat* m)
{
    if (m->dtype != AXM_I8P3 || m->wsum) {
        return;
    }

    int nb = (m->rows + 2) / 3, kp = m->kp;
    int32_t* ws = calloc((size_t)nb * 3, sizeof(int32_t));
    const int8_t* w = m->w;
    int8_t* tmp = m->nib ? malloc((size_t)3 * kp) : NULL;
    for (int rb = 0; rb < nb; rb++) {
        const int8_t* wb = w + (size_t)rb * 3 * kp;
        if (m->nib) {
            unpack4((const uint8_t*)w + (size_t)rb * 3 * (kp / 2), tmp, (size_t)kp / 32);
            wb = tmp;
        }

        for (int j = 0; j < kp / 16; j++) {
            for (int r = 0; r < 3; r++) {
                const int8_t* p = wb + j * 48 + r * 16;
                int32_t sum = 0;
                for (int i = 0; i < 16; i++) {
                    sum += p[i];
                }
                ws[3 * rb + r] += sum;
            }
        }
    }
    free(tmp);
    m->wsum = ws;
}

void ax_work_free(ax_work* wk)
{
    free(wk->zx);
    free(wk->zeros);
    free(wk->qa);
    free(wk->sx);
    free(wk->acc);
    memset(wk, 0, sizeof *wk);
}

#define AX_CHUNKS 8

static struct
{
    pthread_mutex_t mu;
    pthread_cond_t cv;
    volatile uint32_t word;
    volatile int done;
    void (*volatile fn)(void*, int, int);
    void* volatile ctx;
    volatile int n, step;
    volatile int sleeping;
    int started;
} pool = {.mu = PTHREAD_MUTEX_INITIALIZER, .cv = PTHREAD_COND_INITIALIZER};

static int pool_claim(int back, uint32_t* gen)
{
    for (;;) {
        uint32_t w = pool.word, lo = w & 0xff, hi = (w >> 8) & 0xff;
        *gen = w >> 16;
        if (lo >= hi) {
            return -1;
        }

        uint32_t nw = back ? (w & 0xffff00ffu) | ((hi - 1) << 8) : (w & 0xffffff00u) | (lo + 1);
        if (__sync_bool_compare_and_swap(&pool.word, w, nw)) {
            return back ? (int)hi - 1 : (int)lo;
        }
    }
}

static void pool_chunk(int c)
{
    __sync_synchronize();
    int b = c * pool.step, e = b + pool.step < pool.n ? b + pool.step : pool.n;
    if (b < e) {
        pool.fn(pool.ctx, b, e);
    }

    __sync_synchronize();
    __sync_fetch_and_add(&pool.done, 1);
}

static void* pool_main(void* arg)
{
    for (;;) {
        uint32_t gen;
        int c = pool_claim(1, &gen);
        if (c >= 0) {
            pool_chunk(c);
            continue;
        }

        for (int spin = 0; (pool.word >> 16) == gen; spin++) {
            if (spin < 200000) {
                continue;
            }

            pthread_mutex_lock(&pool.mu);
            pool.sleeping = 1;
            __sync_synchronize();
            while ((pool.word >> 16) == gen) {
                pthread_cond_wait(&pool.cv, &pool.mu);
            }
            pool.sleeping = 0;
            pthread_mutex_unlock(&pool.mu);
        }
    }
    return arg;
}

void ax_parallel(int threads, int n, void (*fn)(void* ctx, int begin, int end), void* ctx)
{
    if (threads <= 1 || n < 2) {
        fn(ctx, 0, n);
        return;
    }

    if (!pool.started) {
        pthread_t th;
        if (pthread_create(&th, NULL, pool_main, NULL) != 0) {
            fn(ctx, 0, n);
            return;
        }

        pthread_detach(th);
        pool.started = 1;
    }

    int step = (n + AX_CHUNKS - 1) / AX_CHUNKS, chunks = (n + step - 1) / step;
    pool.fn = fn;
    pool.ctx = ctx;
    pool.n = n;
    pool.step = step;
    pool.done = 0;
    __sync_synchronize();
    uint32_t gen = ((pool.word >> 16) + 1) & 0xffffu;
    pool.word = gen << 16 | (uint32_t)chunks << 8;
    __sync_synchronize();
    if (pool.sleeping) {
        pthread_mutex_lock(&pool.mu);
        pthread_cond_signal(&pool.cv);
        pthread_mutex_unlock(&pool.mu);
    }

    uint32_t g;
    int c;
    while ((c = pool_claim(0, &g)) >= 0) {
        pool_chunk(c);
    }
    for (int spin = 0; pool.done < chunks; spin++) {
        if ((spin & 4095) == 4095) {
            sched_yield();
        }
    }
    __sync_synchronize();
}

static void linear_f32(const ax_mat* W, const float* bias, const float* x, int T, float* y)
{
    const float* w = W->w;
    double t0 = ax_now_ms();
#ifdef __APPLE__
    cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, T, W->rows, W->cols, 1.0f, x, W->cols, w, W->cols, 0.0f, y,
                W->rows);
#else
    for (int t = 0; t < T; t++) {
        for (int o = 0; o < W->rows; o++) {
            float s = 0;
            for (int k = 0; k < W->cols; k++) {
                s += x[(size_t)t * W->cols + k] * w[(size_t)o * W->cols + k];
            }
            y[(size_t)t * W->rows + o] = s;
        }
    }
#endif
    if (bias) {
        for (int t = 0; t < T; t++) {
            for (int o = 0; o < W->rows; o++) {
                y[(size_t)t * W->rows + o] += bias[o];
            }
        }
    }

    ax_prof.f32gemm += ax_now_ms() - t0;
}

#define AX_KS ax_ks()

static int ax_ks(void)
{
    static int v;
    if (!v) {
        const char* e = getenv("AXASR_KS");
        v = e ? atoi(e) : 512;
        if (v < 32 || v % 32) {
            v = 512;
        }
    }

    return v;
}
static int __attribute__((unused)) ax_group_bytes(void)
{
    static int v;
    if (!v) {
        const char* e = getenv("AXASR_GROUP_BYTES");
        v = e ? atoi(e) : 8192;
        if (v < 512) {
            v = 8192;
        }
    }

    return v;
}

typedef struct
{
    const ax_mat* W;
    const int8_t* qa;
    int32_t* acc;
    int mp, nblocks_t, stride;
    float* y;
    const float* bias;
    const ax_work* wk;
    int n, T;
    int ys;
} gemm_ctx;

static int acc_stride(int n)
{
    return ((3 * ((n + 2) / 3) + 7) / 8) * 8 + 8;
}

#ifdef AX_A5_KERNELS
static void epi_edge(a5_epi* ep, unsigned f0)
{
    for (unsigned c = 0; c < 3; c++) {
        unsigned f = f0 + c;
        if (f >= ep->frames) {
            break;
        }

        float* yr = (float*)((char*)ep->y_tile + c * ep->ystride);
        const int32_t* pr = ep->acc ? (const int32_t*)((const char*)ep->acc + f * ep->acc_stride) : NULL;
        for (unsigned r = 0; r < ep->rows; r++) {
            int32_t v = ep->tile[4 * c + r] + (pr ? pr[r] : 0) - ep->zx[f] * ep->wsum[r];
            yr[r] = (float)v * (ep->sx[f] * ep->sw[r]) + ep->bias[r];
        }
    }
}
#endif

static void gemm_rows(void* arg, int begin, int end)
{
    gemm_ctx* g = arg;
    const ax_mat* W = g->W;
    const int8_t* wp = W->w;
    int kp = W->kp;
#ifdef AX_A5_KERNELS
    int gb = ax_group_bytes() / (3 * (kp < AX_KS ? kp : AX_KS));
    if (gb < 1) {
        gb = 1;
    }

    int full = g->T / 3, tailn = g->T % 3;
    static a5_tail_fn const tails8[2][4] = {{a5_t3x1, a5_t3x1acc, a5_t3x1y, a5_t3x1yacc},
                                            {a5_t3x2, a5_t3x2acc, a5_t3x2y, a5_t3x2yacc}};
    static a5_tail_fn const tails4[2][4] = {{a5_t3x1n, a5_t3x1accn, a5_t3x1yn, a5_t3x1yaccn},
                                            {a5_t3x2n, a5_t3x2accn, a5_t3x2yn, a5_t3x2yaccn}};
    const int nib = W->nib;
    const a5_tail_fn(*tails)[4] = nib ? tails4 : tails8;
    const size_t wrow = nib ? (size_t)3 * (kp / 2) : (size_t)3 * kp;
    int ngroups = full ? (full + gb - 1) / gb : 1;
    for (int k0 = 0; k0 < kp; k0 += AX_KS) {
        int kn = kp - k0 < AX_KS ? kp - k0 : AX_KS, last = k0 + kn >= kp;
        for (int gi = 0; gi < ngroups; gi++) {
            int cb0 = gi * gb, ncb = full - cb0 < gb ? full - cb0 : gb;
            int with_tail = tailn && gi == ngroups - 1;
            for (int rb = begin; rb < end; rb++) {
                const int8_t* wr = wp + (size_t)rb * wrow + (nib ? 3 * (k0 / 2) : 3 * k0);
                unsigned next_w = (unsigned)wrow;
                const int8_t* qa_slice = g->qa + (size_t)g->nblocks_t * 3 * k0;
                a5_epi ep;
                int rows = g->n - 3 * rb < 3 ? g->n - 3 * rb : 3;
                if (last) {
                    ep.acc_stride = (unsigned)g->stride * 4;
                    ep.rows = (unsigned)rows;
                    ep.edge = epi_edge;
                    ep.ystride = (unsigned)g->n * 4;
                    for (int r = 0; r < 4; r++) {
                        int ok = r < rows;
                        ep.sw[r] = ok ? W->scale[3 * rb + r] : 0.0f;
                        ep.bias[r] = ok ? g->bias[3 * rb + r] : 0.0f;
                        ep.wsum[r] = ok ? W->wsum[3 * rb + r] : 0;
                    }
                }

                if (ncb > 0) {
                    const int8_t* ar = qa_slice + (size_t)cb0 * 3 * kn;
                    int32_t* accr = g->acc + (size_t)3 * cb0 * g->stride + 3 * rb;
                    if (!last) {
                        (nib ? (k0 ? a5_p3faccn_pld : a5_p3fn_pld) : (k0 ? a5_p3facc_pld : a5_p3f_pld))(
                            wr, ar, accr, kn / 32, ncb, g->stride * 4, 3 * kn, next_w);
                    } else {
                        ep.sx = g->wk->sx + 3 * cb0;
                        ep.zx = g->wk->zx + 3 * cb0;
                        ep.acc = k0 ? accr : NULL;
                        ep.frames = (unsigned)(g->T - 3 * cb0);
                        (nib ? (k0 ? a5_p3fyaccn_pld : a5_p3fyn_pld) : (k0 ? a5_p3fyacc_pld : a5_p3fy_pld))(
                            wr, ar, g->y + (size_t)3 * cb0 * g->ys + 3 * rb, kn / 32, ncb, (unsigned)g->ys * 4, 3 * kn,
                            next_w, &ep);
                    }
                }

                if (with_tail) {
                    const int8_t* ar = qa_slice + (size_t)full * 3 * kn;
                    int32_t* accr = g->acc + (size_t)3 * full * g->stride + 3 * rb;
                    if (!last) {
                        tails[tailn - 1][k0 ? 1 : 0](wr, ar, accr, kn / 32, g->stride * 4, NULL);
                    } else {
                        ep.sx = g->wk->sx + 3 * full;
                        ep.zx = g->wk->zx + 3 * full;
                        ep.acc = k0 ? accr : NULL;
                        ep.frames = (unsigned)tailn;
                        tails[tailn - 1][k0 ? 3 : 2](wr, ar, g->y + (size_t)3 * full * g->ys + 3 * rb, kn / 32,
                                                     (unsigned)g->ys * 4, &ep);
                    }
                }
            }
        }
    }
#elif defined(AX_A7_KERNELS)
    int gb = ax_group_bytes() / (3 * (kp < AX_KS ? kp : AX_KS));
    if (gb < 1) {
        gb = 1;
    }

    const int nib = W->nib, nbt = g->nblocks_t, full = g->T / 3, rbfull = g->n / 3;
    const size_t wrow = nib ? (size_t)3 * (kp / 2) : (size_t)3 * kp;
    for (int k0 = 0; k0 < kp; k0 += AX_KS) {
        int kn = kp - k0 < AX_KS ? kp - k0 : AX_KS, last = k0 + kn >= kp;
        const int8_t* qa_slice = g->qa + (size_t)nbt * 3 * k0;
        a7_panel_fn fn = nib ? (k0 ? a7_p3faccn : a7_p3fn) : (k0 ? a7_p3facc : a7_p3f);
        a7_fy_fn fy = nib ? (k0 ? a7_p3fyaccn : a7_p3fyn) : (k0 ? a7_p3fyacc : a7_p3fy);
        for (int cb0 = 0; cb0 < nbt; cb0 += gb) {
            int ncb = nbt - cb0 < gb ? nbt - cb0 : gb;
            int nfl = !last ? 0 : full - cb0 < 0 ? 0 : full - cb0 < ncb ? full - cb0 : ncb;
            for (int rb = begin; rb < end; rb++) {
                const int8_t* wr = wp + (size_t)rb * wrow + (nib ? 3 * (k0 / 2) : 3 * k0);
                const int8_t* ar = qa_slice + (size_t)cb0 * 3 * kn;
                int32_t* accr = g->acc + (size_t)3 * cb0 * g->stride + 3 * rb;
                int nf = rb < rbfull ? nfl : 0;
                if (nf) {
                    a7_epi ep;
                    ep.sx = g->wk->sx + 3 * cb0;
                    ep.zx = g->wk->zx + 3 * cb0;
                    ep.acc = accr;
                    ep.acc_stride = (uint32_t)g->stride * 4;
                    for (int r = 0; r < 4; r++) {
                        int ok = r < 3;
                        ep.sw[r] = ok ? W->scale[3 * rb + r] : 0.0f;
                        ep.bias[r] = ok ? g->bias[3 * rb + r] : 0.0f;
                        ep.wsum[r] = ok ? W->wsum[3 * rb + r] : 0;
                    }
                    fy(wr, ar, g->y + (size_t)3 * cb0 * g->ys + 3 * rb, (unsigned)(kn / 32), (unsigned)nf,
                       (unsigned)g->ys * 4, (unsigned)(3 * kn), &ep);
                }

                if (ncb > nf) {
                    fn(wr, ar + (size_t)nf * 3 * kn, accr + (size_t)3 * nf * g->stride, (unsigned)(kn / 32),
                       (unsigned)(ncb - nf), (unsigned)g->stride * 4, (unsigned)(3 * kn));
                }
            }
        }
    }
#elif defined(__AVX2__)
    int8_t* wtmp = W->nib ? malloc((size_t)3 * kp) : NULL;
    for (int rb = begin; rb < end; rb++) {
        const int8_t* w = wp + (size_t)rb * 3 * kp;
        if (W->nib) {
            unpack4((const uint8_t*)wp + (size_t)rb * 3 * (kp / 2), wtmp, (size_t)kp / 32);
            w = wtmp;
        }

        for (int cb = 0; cb < g->nblocks_t; cb++) {
            __m256i s[9];
            for (int q = 0; q < 9; q++) {
                s[q] = _mm256_setzero_si256();
            }
            for (int k0 = 0; k0 < kp; k0 += AX_KS) {
                int kn = kp - k0 < AX_KS ? kp - k0 : AX_KS;
                const int8_t* a = g->qa + (size_t)g->nblocks_t * 3 * k0 + (size_t)cb * 3 * kn;
                const int8_t* wk = w + 3 * k0;
                for (int j = 0; j < kn / 16; j++) {
                    __m256i wv[3], av[3];
                    for (int r = 0; r < 3; r++) {
                        wv[r] = _mm256_cvtepi8_epi16(_mm_loadu_si128((const __m128i*)(wk + j * 48 + r * 16)));
                    }
                    for (int c = 0; c < 3; c++) {
                        av[c] = _mm256_cvtepi8_epi16(_mm_loadu_si128((const __m128i*)(a + j * 48 + c * 16)));
                    }
                    for (int r = 0; r < 3; r++) {
                        for (int c = 0; c < 3; c++) {
                            s[3 * r + c] = _mm256_add_epi32(s[3 * r + c], _mm256_madd_epi16(wv[r], av[c]));
                        }
                    }
                }
            }
            for (int r = 0; r < 3; r++) {
                for (int c = 0; c < 3; c++) {
                    __m128i h =
                        _mm_add_epi32(_mm256_castsi256_si128(s[3 * r + c]), _mm256_extracti128_si256(s[3 * r + c], 1));
                    h = _mm_add_epi32(h, _mm_shuffle_epi32(h, 0x4e));
                    h = _mm_add_epi32(h, _mm_shuffle_epi32(h, 0xb1));
                    g->acc[(size_t)(3 * cb + c) * g->stride + 3 * rb + r] = _mm_cvtsi128_si32(h);
                }
            }
        }
    }
    free(wtmp);
#else
    int8_t* wtmp = W->nib ? malloc((size_t)3 * kp) : NULL;
    for (int rb = begin; rb < end; rb++) {
        const int8_t* w = wp + (size_t)rb * 3 * kp;
        if (W->nib) {
            unpack4((const uint8_t*)wp + (size_t)rb * 3 * (kp / 2), wtmp, (size_t)kp / 32);
            w = wtmp;
        }

        for (int cb = 0; cb < g->nblocks_t; cb++) {
            int32_t s[9] = {0};
            for (int k0 = 0; k0 < kp; k0 += AX_KS) {
                int kn = kp - k0 < AX_KS ? kp - k0 : AX_KS;
                const int8_t* a = g->qa + (size_t)g->nblocks_t * 3 * k0 + (size_t)cb * 3 * kn;
                for (int j = 0; j < kn / 16; j++) {
                    for (int r = 0; r < 3; r++) {
                        for (int c = 0; c < 3; c++) {
                            const int8_t *wr = w + 3 * k0 + j * 48 + r * 16, *ac = a + j * 48 + c * 16;
                            int32_t d = 0;
                            for (int i = 0; i < 16; i++) {
                                d += wr[i] * ac[i];
                            }
                            s[3 * r + c] += d;
                        }
                    }
                }
            }
            for (int r = 0; r < 3; r++) {
                for (int c = 0; c < 3; c++) {
                    g->acc[(size_t)(3 * cb + c) * g->stride + 3 * rb + r] = s[3 * r + c];
                }
            }
        }
    }
    free(wtmp);
#endif
}

typedef struct
{
    const ax_mat* W;
    const float* x;
    ax_work* wk;
    int k, kp, mb;
} quant_ctx;

static void quant_frames(void* arg, int begin, int end)
{
    quant_ctx* c = arg;
    int k = c->k, kp = c->kp, mb = c->mb;
    for (int t = begin; t < end; t++) {
        const float* xt = c->x + (size_t)t * k;
        float amax = 0;
        if (ax_asym()) {
            float mn = xt[0], mx = xt[0];
#ifdef AX_A5_KERNELS
            if (k % 16 == 0) {
                float mm[2];
                a5_minmax(xt, (unsigned)(k / 16), mm);
                mn = mm[0];
                mx = mm[1];
            } else
#elif defined(AX_A7_KERNELS)
            if (k % 16 == 0) {
                float mm[2];
                a7_minmax(xt, (unsigned)(k / 16), mm);
                mn = mm[0];
                mx = mm[1];
            } else
#endif
                for (int i = 1; i < k; i++) {
                    if (xt[i] < mn) {
                        mn = xt[i];
                    }

                    if (xt[i] > mx) {
                        mx = xt[i];
                    }
                }
            if (mn > 0) {
                mn = 0;
            }

            if (mx < 0) {
                mx = 0;
            }

            float s = mx > mn ? (mx - mn) / (float)(2 * AX_AHALF - 1) : 1.0f, inv = 1.0f / s;
            int z = -AX_AHALF - (int)lrintf(mn * inv);
            c->wk->sx[t] = s;
            c->wk->zx[t] = z;
            for (int k0 = 0; k0 < k; k0 += AX_KS) {
                int kn = kp - k0 < AX_KS ? kp - k0 : AX_KS;
                int kv = k - k0 < AX_KS ? k - k0 : AX_KS;
                int8_t* dst = c->wk->qa + (size_t)mb * 3 * k0 + (size_t)(t / 3) * 3 * kn + (t % 3) * 16;
#ifdef AX_A5_KERNELS
                if (kv % 16 == 0) {
                    a5_quant_chunks(xt + k0, (unsigned)(kv / 16), dst, inv, z);
                    continue;
                }
#elif defined(AX_A7_KERNELS)
                if (kv % 16 == 0) {
                    a7_quant_chunks(xt + k0, (unsigned)(kv / 16), dst, inv, z);
                    continue;
                }
#endif
                for (int i = 0; i < kv; i++) {
                    long q = lrintf(xt[k0 + i] * inv) + z;
                    if (q > 127) {
                        q = 127;
                    }

                    if (q < -128) {
                        q = -128;
                    }

                    dst[(i / 16) * 48 + (i % 16)] = (int8_t)q;
                }
            }
            continue;
        }
#ifdef AX_A5_KERNELS
        int neon = k % 16 == 0;
        if (neon) {
            amax = a5_absmax(xt, (unsigned)(k / 16));
        } else
#endif
            for (int i = 0; i < k; i++) {
                float a = fabsf(xt[i]);
                if (a > amax) {
                    amax = a;
                }
            }
        float s = amax > 0 ? amax / (float)(AX_AHALF - 1) : 1.0f, inv = 1.0f / s;
        c->wk->sx[t] = s;
        c->wk->zx[t] = 0;
        for (int k0 = 0; k0 < k; k0 += AX_KS) {
            int kn = kp - k0 < AX_KS ? kp - k0 : AX_KS;
            int kv = k - k0 < AX_KS ? k - k0 : AX_KS;
            int8_t* dst = c->wk->qa + (size_t)mb * 3 * k0 + (size_t)(t / 3) * 3 * kn + (t % 3) * 16;
#ifdef AX_A5_KERNELS
            if (neon) {
                a5_quant_chunks(xt + k0, (unsigned)(kv / 16), dst, inv, 0);
                continue;
            }
#endif
            for (int i = 0; i < kv; i++) {
                long q = lrintf(xt[k0 + i] * inv);
                if (q > 127) {
                    q = 127;
                }

                if (q < -127) {
                    q = -127;
                }

                dst[(i / 16) * 48 + (i % 16)] = (int8_t)q;
            }
        }
    }
}

typedef struct
{
    const ax_mat* W;
    const float* bias;
    ax_work* wk;
    float* y;
    int n, stride, T;
} dequant_ctx;

static void __attribute__((unused)) dequant_frames(void* arg, int begin, int end)
{
    dequant_ctx* c = arg;
    int n = c->n;
    for (int t = begin; t < end; t++) {
        float st = c->wk->sx[t];
        const int32_t* at = c->wk->acc + (size_t)t * c->stride;
        float* yt = c->y + (size_t)t * n;
        int z = c->wk->zx[t];
        int o = 0;
#ifdef AX_A5_KERNELS
        o = n / 8 * 8;
        if (o) {
            a5_dequant_row(at, c->W->scale, c->bias, st, yt, (unsigned)(o / 8), c->W->wsum, z);
        }
#elif defined(AX_A7_KERNELS)
        o = n / 8 * 8;
        if (o) {
            a7_dequant_row(at, c->W->scale, c->bias, st, yt, (unsigned)(o / 8), c->W->wsum, z);
        }
#endif
        for (; o < n; o++) {
            yt[o] = (float)(at[o] - z * c->W->wsum[o]) * (st * c->W->scale[o]) + c->bias[o];
        }
    }
}

#if defined(AX_A7_KERNELS)
static void __attribute__((unused)) dequant_edges(void* arg, int begin, int end)
{
    dequant_ctx* c = arg;
    int n = c->n, r0 = n / 3 * 3, tfull = c->T / 3 * 3;
    for (int t = begin; t < end; t++) {
        float st = c->wk->sx[t];
        const int32_t* at = c->wk->acc + (size_t)t * c->stride;
        float* yt = c->y + (size_t)t * n;
        int z = c->wk->zx[t];
        int o = r0;
        if (t >= tfull) {
            o = n / 8 * 8;
            if (o) {
                a7_dequant_row(at, c->W->scale, c->bias, st, yt, (unsigned)(o / 8), c->W->wsum, z);
            }
        }

        for (; o < n; o++) {
            yt[o] = (float)(at[o] - z * c->W->wsum[o]) * (st * c->W->scale[o]) + c->bias[o];
        }
    }
}
#endif

static void qa_zero_padding(int8_t* qa, int T, int k, int kp, int mb)
{
    size_t total = (size_t)mb * 3 * kp;
    if (k != kp) {
        memset(qa, 0, total + 256);
        return;
    }

    memset(qa + total, 0, 256);
    if (T % 3 == 0) {
        return;
    }

    for (int k0 = 0; k0 < kp; k0 += AX_KS) {
        int kn = kp - k0 < AX_KS ? kp - k0 : AX_KS;
        int8_t* blk = qa + (size_t)mb * 3 * k0 + (size_t)(mb - 1) * 3 * kn;
        for (int f = T % 3; f < 3; f++) {
            for (int c = 0; c < kn / 16; c++) {
                memset(blk + (size_t)c * 48 + f * 16, 0, 16);
            }
        }
    }
}

static void linear_q8(const ax_mat* W, const float* bias, const float* x, int T, float* y, ax_work* wk)
{
    int k = W->cols, kp = W->kp, n = W->rows;
    int mb = (T + 2) / 3, mp = 3 * mb, nb = (n + 2) / 3, stride = acc_stride(n);
    wk->qa = grow(wk->qa, &wk->qa_size, (size_t)mb * 3 * kp + 256);
    wk->sx = grow(wk->sx, &wk->sx_size, sizeof(float) * (mp + 4));
    wk->zx = grow(wk->zx, &wk->zx_size, sizeof(int32_t) * (mp + 4));
    wk->acc = grow(wk->acc, &wk->acc_size, sizeof(int32_t) * (size_t)stride * mp);
    double t0 = ax_now_ms();
    qa_zero_padding(wk->qa, T, k, kp, mb);
    quant_ctx qc = {W, x, wk, k, kp, mb};
    ax_parallel(wk->threads, T, quant_frames, &qc);
    if (!bias) {
        wk->zeros = grow(wk->zeros, &wk->zeros_size, sizeof(float) * (size_t)n);
        memset(wk->zeros, 0, sizeof(float) * (size_t)n);
        bias = wk->zeros;
    }

    double t1 = ax_now_ms();
    gemm_ctx g = {W, wk->qa, wk->acc, mp, mb, stride, y, bias, wk, n, T, n};
    ax_parallel(wk->threads, nb, gemm_rows, &g);
    double t2 = ax_now_ms();
#if defined(AX_A7_KERNELS)
    dequant_ctx dc = {W, bias, wk, y, n, stride, T};
    ax_parallel(wk->threads, T, dequant_edges, &dc);
#elif !defined(AX_A5_KERNELS)
    dequant_ctx dc = {W, bias, wk, y, n, stride, T};
    ax_parallel(wk->threads, T, dequant_frames, &dc);
#endif
    double t3 = ax_now_ms();
    ax_prof.quant += t1 - t0;
    ax_prof.gemm += t2 - t1;
    ax_prof.dequant += t3 - t2;
    int si = 0;
    while (si < ax_prof.nshapes && !(ax_prof.shape[si].rows == n && ax_prof.shape[si].cols == k)) {
        si++;
    }
    if (si < 24) {
        if (si == ax_prof.nshapes) {
            ax_prof.nshapes++;
            ax_prof.shape[si].rows = n;
            ax_prof.shape[si].cols = k;
        }

        ax_prof.shape[si].calls++;
        ax_prof.shape[si].ms += t2 - t1;
        ax_prof.shape[si].macs += (double)n * k * T;
    }
}

#ifdef AX_CALIB
void (*ax_calib_hook)(const ax_mat* W, const float* x, int T);
#endif

void ax_linear(const ax_mat* W, const float* bias, const float* x, int T, float* y, ax_work* wk)
{
    if (T <= 0) {
        return;
    }
#ifdef AX_CALIB
    if (ax_calib_hook) {
        ax_calib_hook(W, x, T);
    }
#endif
#ifdef AX_ATT_PROFILE
    double t0 = ax_now_ms();
#endif
    if (W->dtype == AXM_I8P3) {
        linear_q8(W, bias, x, T, y, wk);
    } else {
        linear_f32(W, bias, x, T, y);
    }
#ifdef AX_ATT_PROFILE
    ax_prof.oth[5] += ax_now_ms() - t0;
#endif
}

typedef struct
{
    const float *x, *g, *b;
    float* y;
    int d;
} ln_ctx;

static void __attribute__((unused)) ln_rows(void* arg, int begin, int end)
{
    ln_ctx* c = arg;
#ifdef AX_NEON_OPS
    for (int t = begin; t < end; t++) {
        a5_layernorm_row(c->x + (size_t)t * c->d, (unsigned)(c->d / 8), c->g, c->b, c->y + (size_t)t * c->d);
    }
#else
    (void)c;
    (void)begin;
    (void)end;
#endif
}

void ax_layernorm(const float* x, int T, int d, const float* g, const float* b, float* y)
{
#ifdef AX_NEON_OPS
    if (d % 8 == 0) {
        double t0 = ax_now_ms();
        ln_ctx c = {x, g, b, y, d};
        ax_parallel(ax_threads, T, ln_rows, &c);
        ax_prof.layernorm += ax_now_ms() - t0;
        return;
    }
#endif
    for (int t = 0; t < T; t++) {
        const float* xt = x + (size_t)t * d;
        float* yt = y + (size_t)t * d;
        double m = 0, v = 0;
        for (int i = 0; i < d; i++) {
            m += xt[i];
        }
        float mean = (float)(m / d);
        for (int i = 0; i < d; i++) {
            float c = xt[i] - mean;
            v += (double)c * c;
        }
        float inv = 1.0f / sqrtf((float)(v / d) + 1e-5f);
        for (int i = 0; i < d; i++) {
            yt[i] = (xt[i] - mean) * inv * g[i] + b[i];
        }
    }
}

typedef struct
{
    float* x;
} swish_ctx;

static void __attribute__((unused)) swish_groups(void* arg, int begin, int end)
{
#ifdef AX_A5_KERNELS
    float* x = ((swish_ctx*)arg)->x + (size_t)begin * 8;
    int n = (end - begin) * 8, n12 = n / 24 * 2;
    if (n12) {
        a5_sigmul3(x, x, x, (unsigned)n12);
    }

    if (n - 12 * n12) {
        a5_sigmul(x + 12 * n12, x + 12 * n12, x + 12 * n12, (unsigned)((n - 12 * n12) / 8));
    }
#elif defined(AX_A7_KERNELS)
    float* x = ((swish_ctx*)arg)->x + (size_t)begin * 8;
    a7_sigmul(x, x, x, (unsigned)(end - begin));
#else
    (void)arg;
    (void)begin;
    (void)end;
#endif
}

static int ax_hard(void)
{
    static int v = -1;
    if (v < 0) {
        const char* e = getenv("AXASR_HARD");
        v = e && atoi(e) != 0;
    }

    return v;
}

static inline float hard_sigmoid(float z)
{
    float g = z * (1.0f / 6.0f) + 0.5f;
    return g < 0 ? 0 : g > 1 ? 1 : g;
}

static void hard_gate(const float* z, const float* a, float* o, int n)
{
    int i = 0;
#if defined(AX_A5_KERNELS) && !defined(AX_HARD_C)
    const float32x4_t k6 = vdupq_n_f32(1.0f / 6.0f), half = vdupq_n_f32(0.5f);
    const float32x4_t zero = vdupq_n_f32(0.0f), one = vdupq_n_f32(1.0f);
    for (; i + 12 <= n; i += 12) {
        float32x4_t g0 = vaddq_f32(vmulq_f32(vld1q_f32(z + i), k6), half);
        float32x4_t g1 = vaddq_f32(vmulq_f32(vld1q_f32(z + i + 4), k6), half);
        float32x4_t g2 = vaddq_f32(vmulq_f32(vld1q_f32(z + i + 8), k6), half);
        g0 = vminq_f32(vmaxq_f32(g0, zero), one);
        g1 = vminq_f32(vmaxq_f32(g1, zero), one);
        g2 = vminq_f32(vmaxq_f32(g2, zero), one);
        float32x4_t a0 = vld1q_f32(a + i), a1 = vld1q_f32(a + i + 4), a2 = vld1q_f32(a + i + 8);
        vst1q_f32(o + i, vmulq_f32(a0, g0));
        vst1q_f32(o + i + 4, vmulq_f32(a1, g1));
        vst1q_f32(o + i + 8, vmulq_f32(a2, g2));
    }
    for (; i + 4 <= n; i += 4) {
        float32x4_t g = vminq_f32(vmaxq_f32(vaddq_f32(vmulq_f32(vld1q_f32(z + i), k6), half), zero), one);
        vst1q_f32(o + i, vmulq_f32(vld1q_f32(a + i), g));
    }
#endif
    for (; i < n; i++) {
        o[i] = a[i] * hard_sigmoid(z[i]);
    }
}

static void hard_groups(void* arg, int begin, int end)
{
    float* x = ((swish_ctx*)arg)->x + (size_t)begin * 8;
    hard_gate(x, x, x, (end - begin) * 8);
}

void ax_swish(float* x, int n, int hard)
{
    double t0 = ax_now_ms();
    int i = 0;
    if (hard || ax_hard()) {
        i = n / 8 * 8;
        if (i) {
            swish_ctx c = {x};
            ax_parallel(ax_threads, i / 8, hard_groups, &c);
        }
        hard_gate(x + i, x + i, x + i, n - i);
        ax_prof.swish += ax_now_ms() - t0;
        return;
    }
#if defined(AX_A5_KERNELS) || defined(AX_A7_KERNELS)
    i = n / 8 * 8;
    if (i) {
        swish_ctx c = {x};
        ax_parallel(ax_threads, i / 8, swish_groups, &c);
    }
#endif
    for (; i < n; i++) {
        x[i] = x[i] / (1.0f + expf(-x[i]));
    }
    ax_prof.swish += ax_now_ms() - t0;
}

typedef struct
{
    const float* h;
    float* out;
    int d, hard;
} glu_ctx;

static void glu_frames(void* arg, int begin, int end)
{
    const glu_ctx* c = arg;
    int d = c->d;
    for (int t = begin; t < end; t++) {
        const float *a = c->h + (size_t)t * 2 * d, *gate = a + d;
        float* o = c->out + (size_t)t * d;
        if (c->hard) {
            hard_gate(gate, a, o, d);
            continue;
        }

        int i = 0;
#ifdef AX_A5_KERNELS
        int n12 = d / 24 * 2;
        if (n12) {
            a5_sigmul3(gate, a, o, (unsigned)n12);
        }

        i = 12 * n12;
        int r8 = (d - i) / 8 * 8;
        if (r8) {
            a5_sigmul(gate + i, a + i, o + i, (unsigned)(r8 / 8));
        }

        i += r8;
#elif defined(AX_A7_KERNELS)
        i = d / 8 * 8;
        if (i) {
            a7_sigmul(gate, a, o, (unsigned)(i / 8));
        }
#endif
        for (; i < d; i++) {
            o[i] = a[i] / (1.0f + expf(-gate[i]));
        }
    }
}

void ax_glu(const float* h, int T, int d, float* out, int hard)
{
    glu_ctx c = {h, out, d, hard || ax_hard()};
    ax_parallel(ax_threads, T, glu_frames, &c);
}

void ax_axpy(float* r, const float* x, int n, float a)
{
#ifdef AX_ATT_PROFILE
    double t0 = ax_now_ms();
#endif
    int i = 0;
#ifdef AX_NEON_OPS
    i = n / 8 * 8;
    if (i) {
        a5_axpy(r, x, (unsigned)(i / 8), a);
    }
#endif
    for (; i < n; i++) {
        r[i] += a * x[i];
    }
#ifdef AX_ATT_PROFILE
    ax_prof.oth[0] += ax_now_ms() - t0;
#endif
}
