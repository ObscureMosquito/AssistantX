// FastConformer CTC inference on NeMo Parakeet's tensor layout
#include "axasr.h"

#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>

#include "axm.h"
#include "ops.h"

#ifdef __APPLE__
#include <Accelerate/Accelerate.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#endif

static double now_ms(void)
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

enum { LN_FF1, LN_ATT, LN_CONV, LN_FF2, LN_OUT };

typedef struct
{
    const float *ln_g[5], *ln_b[5];
    ax_mat ff1a, ff1b, ff2a, ff2b, qkv, o, pos, pw1, pw2;
    const float *ff1a_b, *ff1b_b, *ff2a_b, *ff2b_b, *qkv_b, *o_b, *pw1_b, *pw2_b;
    const float *pbu, *pbv, *dw_w, *dw_b;
    const float *cn_g, *cn_b;
} layer_t;

struct axasr
{
    axm_file f;
    int L, d, H, ff, K, C, n_mels, vocab, blank, n_fft, hop, win;
    int norm_feats, causal_sub, xscale, conv_ln, conv_causal, att_left, att_right, att_chunked;
    int causal_sub_f;
    int norm_fixed;
    int norm_chunked;
    int conv_chunked;
    int hard_act;
    const float *feat_mean, *feat_std;
    float ext_mean[128], ext_sd[128];
    int ext_stats;
    const float *window, *fb;
    short fb_lo[128], fb_hi[128];
    float* fb4;
    int fb4_off[32], fb4_len[32], fb4_maxl;
    const float *c0w, *c0b, *c2w, *c2b, *c5w, *c5b, *c3b, *c6b, *outb;
    ax_mat c3, c6, out;
    layer_t* layer;
    ax_mat ctc;
    const float* ctc_b;
    char** tok;
    int ntok;
    ax_work wk;
    float** ptab;
    float** ptabp;
    int ptab_p4;
    float *sub1, *sub2, *sub3;
    size_t sub1_cap, sub2_cap, sub3_cap;
    int ptab_rows;
    char tapdir[512];
    double tw_re[256], tw_im[256];
    int rev[512];
#ifdef __APPLE__
    FFTSetup fft_setup;
#endif
    struct stream_spare* volatile spare;
};

static const float* vec(axasr* a, const char* name, size_t count, int* missing)
{
    (void)count;
    const axm_tensor* t = axm_get(&a->f, name);
    if (!t || t->dtype != AXM_F32) {
        fprintf(stderr, "axasr: missing %s\n", name);
        *missing = 1;
        return NULL;
    }

    return t->data;
}

static void mat(axasr* a, const char* name, int rows, int cols, ax_mat* m, int* missing)
{
    (void)rows;
    (void)cols;
    const axm_tensor* t = axm_get(&a->f, name);
    memset(m, 0, sizeof *m);
    if (!t || t->ndim != 2) {
        fprintf(stderr, "axasr: missing %s\n", name);
        *missing = 1;
        return;
    }

    m->rows = (int)t->shape[0];
    m->cols = (int)t->shape[1];
    m->dtype = (int)t->dtype;
    m->w = t->data;
    if (m->dtype == AXM_I4P3) {
        m->dtype = AXM_I8P3;
        m->nib = 1;
    }

    if (m->dtype == AXM_I8P3) {
        char sn[100];
        snprintf(sn, sizeof sn, "%s.scale", name);
        m->scale = vec(a, sn, (size_t)rows, missing);
        m->kp = (m->cols + 31) / 32 * 32;
        snprintf(sn, sizeof sn, "%s.wsum", name);
        const axm_tensor* ws = axm_get(&a->f, sn);
        if (ws && ws->dtype == AXM_I32 && ws->nbytes == (uint64_t)((m->rows + 2) / 3) * 3 * sizeof(int32_t)) {
            m->wsum = ws->data;
        } else {
            ax_mat_prepare(m);
        }
    }
}

static void fft_init(axasr* a)
{
    int n = a->n_fft, bits = 0;
    while ((1 << bits) < n) {
        bits++;
    }
    for (int i = 0; i < n; i++) {
        int r = 0;
        for (int b = 0; b < bits; b++) {
            if (i & (1 << b)) {
                r |= 1 << (bits - 1 - b);
            }
        }
        a->rev[i] = r;
    }
    for (int i = 0; i < n / 2; i++) {
        a->tw_re[i] = cos(-2 * M_PI * i / n);
        a->tw_im[i] = sin(-2 * M_PI * i / n);
    }
}

axasr* axasr_open(const char* path, const char** err)
{
    axasr* a = calloc(1, sizeof *a);
    if (axm_open(&a->f, path, err) != 0) {
        free(a);
        return NULL;
    }

    static char why[160];
    if (axm_check(&a->f, why, sizeof why) != 0) {
        *err = why;
        axasr_close(a);
        return NULL;
    }

    a->L = axm_config_int(&a->f, "n_layers", 0);
    a->d = axm_config_int(&a->f, "d_model", 0);
    a->H = axm_config_int(&a->f, "n_heads", 0);
    a->ff = axm_config_int(&a->f, "ff_dim", 0);
    a->K = axm_config_int(&a->f, "conv_kernel", 0);
    a->C = axm_config_int(&a->f, "sub_channels", 0);
    a->n_mels = axm_config_int(&a->f, "n_mels", 80);
    a->vocab = axm_config_int(&a->f, "vocab", 0);
    a->blank = axm_config_int(&a->f, "blank", a->vocab - 1);
    a->n_fft = axm_config_int(&a->f, "n_fft", 512);
    a->hop = axm_config_int(&a->f, "hop", 160);
    a->win = axm_config_int(&a->f, "win", 400);
    a->norm_feats = axm_config_int(&a->f, "normalize_per_feature", 1);
    a->causal_sub = axm_config_int(&a->f, "causal_subsampling", 0);
    a->hard_act = axm_config_int(&a->f, "hard_activations", 0);
    a->causal_sub_f = axm_config_int(&a->f, "causal_subsampling_freq", a->causal_sub);
    a->norm_fixed = axm_config_int(&a->f, "normalize_fixed", 0);
    a->norm_chunked = axm_config_int(&a->f, "normalize_chunked", 0);
    a->conv_chunked = axm_config_int(&a->f, "conv_chunked", 0);
    a->xscale = axm_config_int(&a->f, "xscale", 0);
    a->conv_ln = axm_config_int(&a->f, "conv_layer_norm", 0);
    a->conv_causal = axm_config_int(&a->f, "conv_causal", 0);
    a->att_left = axm_config_int(&a->f, "att_left", -1);
    a->att_right = axm_config_int(&a->f, "att_right", -1);
    a->att_chunked = axm_config_int(&a->f, "att_chunked", 0);
    if (!a->L || !a->d || !a->H || a->n_fft != 512 || a->n_mels > 128) {
        *err = "unsupported model config";
        axasr_close(a);
        return NULL;
    }

    int f3 = a->n_mels;
    for (int s = 0; s < 3; s++) {
        f3 = (f3 - 1) / 2 + 1;
    }
    size_t d = (size_t)a->d, ff = (size_t)a->ff, C = (size_t)a->C;
    int miss = 0;
    char n[128];
    a->window = vec(a, "preprocessor.featurizer.window", (size_t)a->win, &miss);
    if (a->norm_fixed) {
        a->feat_mean = vec(a, "preprocessor.featurizer.mean", (size_t)a->n_mels, &miss);
        a->feat_std = vec(a, "preprocessor.featurizer.std", (size_t)a->n_mels, &miss);
    }

    a->fb = vec(a, "preprocessor.featurizer.fb", (size_t)a->n_mels * (a->n_fft / 2 + 1), &miss);
#define P "encoder.pre_encode."
    a->c0w = vec(a, P "conv.0.weight", 9 * C, &miss);
    a->c0b = vec(a, P "conv.0.bias", C, &miss);
    a->c2w = vec(a, P "conv.2.weight", 9 * C, &miss);
    a->c2b = vec(a, P "conv.2.bias", C, &miss);
    a->c5w = vec(a, P "conv.5.weight", 9 * C, &miss);
    a->c5b = vec(a, P "conv.5.bias", C, &miss);
    mat(a, P "conv.3.weight", a->C, a->C, &a->c3, &miss);
    a->c3b = vec(a, P "conv.3.bias", C, &miss);
    mat(a, P "conv.6.weight", a->C, a->C, &a->c6, &miss);
    a->c6b = vec(a, P "conv.6.bias", C, &miss);
    mat(a, P "out.weight", a->d, a->C * f3, &a->out, &miss);
    a->outb = vec(a, P "out.bias", d, &miss);
#undef P
    a->layer = calloc((size_t)a->L, sizeof *a->layer);
    static const char* norms[5] = {"norm_feed_forward1", "norm_self_att", "norm_conv", "norm_feed_forward2",
                                   "norm_out"};
    for (int i = 0; i < a->L; i++) {
        layer_t* l = &a->layer[i];
#define V(field, fmt, count)                                                                                           \
    do {                                                                                                               \
        snprintf(n, sizeof n, "encoder.layers.%d." fmt, i);                                                            \
        l->field = vec(a, n, count, &miss);                                                                            \
    } while (0)
#define M(field, fmt, rows, cols)                                                                                      \
    do {                                                                                                               \
        snprintf(n, sizeof n, "encoder.layers.%d." fmt, i);                                                            \
        mat(a, n, (int)(rows), (int)(cols), &l->field, &miss);                                                         \
    } while (0)
        for (int j = 0; j < 5; j++) {
            snprintf(n, sizeof n, "encoder.layers.%d.%s.weight", i, norms[j]);
            l->ln_g[j] = vec(a, n, d, &miss);
            snprintf(n, sizeof n, "encoder.layers.%d.%s.bias", i, norms[j]);
            l->ln_b[j] = vec(a, n, d, &miss);
        }
        M(ff1a, "feed_forward1.linear1.weight", ff, d);
        V(ff1a_b, "feed_forward1.linear1.bias", ff);
        M(ff1b, "feed_forward1.linear2.weight", d, ff);
        V(ff1b_b, "feed_forward1.linear2.bias", d);
        M(ff2a, "feed_forward2.linear1.weight", ff, d);
        V(ff2a_b, "feed_forward2.linear1.bias", ff);
        M(ff2b, "feed_forward2.linear2.weight", d, ff);
        V(ff2b_b, "feed_forward2.linear2.bias", d);
        M(qkv, "self_attn.linear_qkv.weight", 3 * d, d);
        V(qkv_b, "self_attn.linear_qkv.bias", 3 * d);
        M(o, "self_attn.linear_out.weight", d, d);
        V(o_b, "self_attn.linear_out.bias", d);
        M(pos, "self_attn.linear_pos.weight", d, d);
        V(pbu, "self_attn.pos_bias_u", d);
        V(pbv, "self_attn.pos_bias_v", d);
        M(pw1, "conv.pointwise_conv1.weight", 2 * d, d);
        V(pw1_b, "conv.pointwise_conv1.bias", 2 * d);
        M(pw2, "conv.pointwise_conv2.weight", d, d);
        V(pw2_b, "conv.pointwise_conv2.bias", d);
        V(dw_w, "conv.depthwise_conv.weight", (size_t)a->K * d);
        V(dw_b, "conv.depthwise_conv.bias", d);
        if (a->conv_ln) {
            V(cn_g, "conv.norm.weight", d);
            V(cn_b, "conv.norm.bias", d);
        }
#undef V
#undef M
    }
    mat(a, "ctc_decoder.decoder_layers.0.weight", a->vocab, a->d, &a->ctc, &miss);
    a->ctc_b = vec(a, "ctc_decoder.decoder_layers.0.bias", (size_t)a->vocab, &miss);
    const axm_tensor* tk = axm_get(&a->f, "tokens");
    if (miss || !tk) {
        *err = "model file lacks tensors or has one of the wrong size";
        axasr_close(a);
        return NULL;
    }

    char* txt = malloc((size_t)tk->nbytes + 1);
    memcpy(txt, tk->data, (size_t)tk->nbytes);
    txt[tk->nbytes] = 0;
    a->ntok = 1;
    for (char* p = txt; *p; p++) {
        if (*p == '\n') {
            a->ntok++;
        }
    }
    a->tok = malloc(sizeof(char*) * (size_t)a->ntok);
    int i = 0;
    for (char *p = txt, *s = txt;; p++) {
        if (*p == '\n' || *p == 0) {
            int end = *p == 0;
            *p = 0;
            a->tok[i++] = s;
            s = p + 1;
            if (end) {
                break;
            }
        }
    }
    fft_init(a);
    for (int m = 0; m < a->n_mels && m < 128; m++) {
        const float* w = a->fb + (size_t)m * (a->n_fft / 2 + 1);
        int lo = 0, hi = a->n_fft / 2 + 1;
        while (lo < hi && w[lo] == 0.0f) {
            lo++;
        }
        while (hi > lo && w[hi - 1] == 0.0f) {
            hi--;
        }
        a->fb_lo[m] = (short)lo;
        a->fb_hi[m] = (short)hi;
    }
    {
        int M = a->n_mels, G = (M + 3) / 4, off = 0, bins = a->n_fft / 2 + 1;
        for (int g = 0; g < G; g++) {
            int L = 0;
            for (int m = 4 * g; m < 4 * g + 4 && m < M; m++) {
                if (a->fb_hi[m] - a->fb_lo[m] > L) {
                    L = a->fb_hi[m] - a->fb_lo[m];
                }
            }
            a->fb4_off[g] = off;
            a->fb4_len[g] = L;
            if (L > a->fb4_maxl) {
                a->fb4_maxl = L;
            }

            off += 4 * L;
        }
        a->fb4 = calloc((size_t)(off > 0 ? off : 1), sizeof(float));
        for (int m = 0; m < M; m++) {
            const float* w = a->fb + (size_t)m * bins;
            float* d = a->fb4 + a->fb4_off[m / 4] + m % 4;
            for (int k = a->fb_lo[m]; k < a->fb_hi[m]; k++) {
                d[4 * (k - a->fb_lo[m])] = w[k];
            }
        }
    }
#ifdef __APPLE__
    a->fft_setup = vDSP_create_fftsetup(9, kFFTRadix2);
#endif
    a->wk.threads = 1;
    return a;
}

static void stream_spare_free(axasr* a);

void axasr_close(axasr* a)
{
    if (!a) {
        return;
    }
#ifdef __APPLE__
    if (a->fft_setup) {
        vDSP_destroy_fftsetup(a->fft_setup);
    }
#endif
    if (a->ptab) {
        for (int i = 0; i < a->L; i++) {
            free(a->ptab[i]);
        }
        free(a->ptab);
    }

    if (a->ptabp) {
        for (int i = 0; i < a->L; i++) {
            free(a->ptabp[i]);
        }
        free(a->ptabp);
    }

    free(a->fb4);
    stream_spare_free(a);
    free(a->sub1);
    free(a->sub2);
    free(a->sub3);
    if (a->tok) {
        free(a->tok[0]);
    }

    free(a->tok);
    free(a->layer);
    ax_work_free(&a->wk);
    axm_close(&a->f);
    free(a);
}

int axasr_can_stream(const axasr* a)
{
    return a->att_chunked && a->att_right >= 0 && a->att_left >= 0 && (a->conv_causal || a->conv_chunked) &&
           !a->norm_feats;
}

size_t axasr_model_bytes(const axasr* a)
{
    return a->f.size;
}

double axasr_touch(axasr* a)
{
    double t0 = now_ms();
    axm_touch(&a->f);
    return now_ms() - t0;
}

void axasr_set_threads(axasr* a, int threads)
{
    a->wk.threads = threads < 1 ? 1 : threads > 2 ? 2 : threads;
    ax_set_threads(a->wk.threads);
}

void axasr_set_tap_dir(axasr* a, const char* dir)
{
    a->tapdir[0] = 0;
    if (dir) {
        snprintf(a->tapdir, sizeof a->tapdir, "%s", dir);
        char p[600];
        snprintf(p, sizeof p, "%s/taps.txt", dir);
        FILE* f = fopen(p, "w");
        if (f) {
            fclose(f);
        }
    }
}

static void tap(axasr* a, const char* name, const float* x, int rows, int cols)
{
    if (!a->tapdir[0]) {
        return;
    }

    char p[700];
    snprintf(p, sizeof p, "%s/%s.f32", a->tapdir, name);
    FILE* f = fopen(p, "wb");
    if (!f) {
        return;
    }

    fwrite(x, sizeof(float), (size_t)rows * cols, f);
    fclose(f);
    snprintf(p, sizeof p, "%s/taps.txt", a->tapdir);
    f = fopen(p, "a");
    if (f) {
        fprintf(f, "%s %d %d\n", name, rows, cols);
        fclose(f);
    }
}

static void __attribute__((unused)) fft(const axasr* a, double* re, double* im)
{
    int n = a->n_fft;
    for (int i = 0; i < n; i++) {
        int r = a->rev[i];
        if (r > i) {
            double t = re[i];
            re[i] = re[r];
            re[r] = t;
            t = im[i];
            im[i] = im[r];
            im[r] = t;
        }
    }
    for (int len = 2; len <= n; len <<= 1) {
        int half = len / 2, step = n / len;
        for (int s = 0; s < n; s += len) {
            for (int j = 0; j < half; j++) {
                double wr = a->tw_re[j * step], wi = a->tw_im[j * step];
                double xr = re[s + j + half], xi = im[s + j + half];
                double tr = xr * wr - xi * wi, ti = xr * wi + xi * wr;
                re[s + j + half] = re[s + j] - tr;
                im[s + j + half] = im[s + j] - ti;
                re[s + j] += tr;
                im[s + j] += ti;
            }
        }
    }
}

#ifdef AX_NEON_OPS
#include <arm_neon.h>
#ifdef AX_A5_KERNELS
#define AX_MLS(a, b, c) vmlsq_f32(a, b, c)
#define AX_MLA(a, b, c) vmlaq_f32(a, b, c)
#else
#define AX_MLS(a, b, c) vsubq_f32(a, vmulq_f32(b, c))
#define AX_MLA(a, b, c) vaddq_f32(a, vmulq_f32(b, c))
#endif
#endif
static void feature_frame(const axasr* a, const float* pcm, int n, int t, float* out)
{
    double tf = ax_now_ms();
    int nf = a->n_fft, bins = nf / 2 + 1, M = a->n_mels, left = (nf - a->win) / 2;
    float frame[512] __attribute__((aligned(64))), power[257 + 257];
    int s0 = t * a->hop - nf / 2;
    int vb = left > 1 - s0 ? left : 1 - s0, ve = left + a->win < n - s0 ? left + a->win : n - s0;
    if (ve < vb) {
        ve = vb;
    }
#ifdef AX_NEON_OPS
    ve = vb + (ve - vb) / 4 * 4;
#else
    ve = vb;
#endif
    memset(frame, 0, sizeof(float) * left);
    memset(frame + left + a->win, 0, sizeof(float) * (nf - left - a->win));
    for (int i = left; i < left + a->win; i++) {
#ifdef AX_NEON_OPS
        if (i == vb && ve > vb) {
            const float32x4_t c97 = vdupq_n_f32(0.97f);
            for (; i < ve; i += 4) {
                const float* x = pcm + s0 + i;
                float32x4_t d = AX_MLS(vld1q_f32(x), vld1q_f32(x - 1), c97);
                vst1q_f32(frame + i, vmulq_f32(d, vld1q_f32(a->window + i - left)));
            }
            if (i >= left + a->win) {
                break;
            }
        }
#endif
        int k = s0 + i;
        float v = 0.0f;
        if (k >= 0 && k < n) {
            v = k == 0 ? pcm[0] : pcm[k] - 0.97f * pcm[k - 1];
        }

        frame[i] = v * a->window[i - left];
    }
#ifdef AX_ATT_PROFILE
    double tw_ = ax_now_ms();
    ax_prof.feat[0] += tw_ - tf;
#endif
#ifdef __APPLE__
    float re[256] __attribute__((aligned(64))), im[256] __attribute__((aligned(64)));
    DSPSplitComplex sc = {re, im};
    vDSP_ctoz((const DSPComplex*)frame, 2, &sc, 1, (vDSP_Length)(nf / 2));
    vDSP_fft_zrip(a->fft_setup, &sc, 1, 9, kFFTDirection_Forward);
#ifdef AX_ATT_PROFILE
    double tx_ = ax_now_ms();
    ax_prof.feat[1] += tx_ - tw_;
    tw_ = tx_;
#endif
    power[0] = 0.25f * re[0] * re[0];
    power[nf / 2] = 0.25f * im[0] * im[0];
    int k = 1;
#ifdef AX_NEON_OPS
    for (const float32x4_t q25 = vdupq_n_f32(0.25f); k + 4 <= nf / 2; k += 4) {
        float32x4_t r4 = vld1q_f32(re + k), i4 = vld1q_f32(im + k);
        vst1q_f32(power + k, vmulq_f32(AX_MLA(vmulq_f32(r4, r4), i4, i4), q25));
    }
#endif
    for (; k < nf / 2; k++) {
        power[k] = 0.25f * (re[k] * re[k] + im[k] * im[k]);
    }
#ifdef AX_ATT_PROFILE
    tx_ = ax_now_ms();
    ax_prof.feat[2] += tx_ - tw_;
    tw_ = tx_;
#endif
#else
    double re[512], im[512];
    for (int i = 0; i < nf; i++) {
        re[i] = frame[i];
        im[i] = 0;
    }
    fft(a, re, im);
    for (int k = 0; k < bins; k++) {
        float r = (float)re[k], q = (float)im[k];
        power[k] = r * r + q * q;
    }
#endif
    memset(power + bins, 0, sizeof(float) * (size_t)a->fb4_maxl);
    for (int m0 = 0; m0 < M; m0 += 4) {
        int g = m0 / 4, L = a->fb4_len[g];
        const float* w4 = a->fb4 + a->fb4_off[g];
        const float* p0 = power + a->fb_lo[m0];
        const float* p1 = m0 + 1 < M ? power + a->fb_lo[m0 + 1] : power;
        const float* p2 = m0 + 2 < M ? power + a->fb_lo[m0 + 2] : power;
        const float* p3 = m0 + 3 < M ? power + a->fb_lo[m0 + 3] : power;
        float acc[4] = {0, 0, 0, 0};
        float a0 = 0, a1 = 0, a2 = 0, a3 = 0;
        for (int j = 0; j < L; j++, w4 += 4) {
            a0 += w4[0] * p0[j];
            a1 += w4[1] * p1[j];
            a2 += w4[2] * p2[j];
            a3 += w4[3] * p3[j];
        }
        acc[0] = a0;
        acc[1] = a1;
        acc[2] = a2;
        acc[3] = a3;
        for (int i = 0; i < 4 && m0 + i < M; i++) {
            int m = m0 + i;
            out[m] = logf(acc[i] + 5.9604644775390625e-08f);
            if (a->norm_fixed) {
                out[m] = (out[m] - a->feat_mean[m]) / a->feat_std[m];
            }
        }
    }
#if defined(AX_ATT_PROFILE) && defined(__APPLE__)
    ax_prof.feat[3] += ax_now_ms() - tw_;
#endif
    ax_prof.features += ax_now_ms() - tf;
}

static void feature_moments(const float* out, int valid, int M, int m, float* mean_out, float* sd_out)
{
    double sum = 0, sq = 0;
    for (int t = 0; t < valid; t++) {
        sum += out[(size_t)t * M + m];
    }
    float mean = (float)(sum / valid);
    for (int t = 0; t < valid; t++) {
        double c = out[(size_t)t * M + m] - mean;
        sq += c * c;
    }
    *mean_out = mean;
    *sd_out = (float)sqrt(sq / (valid - 1)) + 1e-5f;
}

typedef struct
{
    double s1[128], s2[128];
    long n;
} norm_sums;

static void norm_sums_add(norm_sums* ns, const float* feat, int f0, int f1, int M)
{
    for (int t = f0; t < f1; t++) {
        const float* x = feat + (size_t)t * M;
        for (int m = 0; m < M; m++) {
            double v = x[m];
            ns->s1[m] += v;
            ns->s2[m] += v * v;
        }
    }
    ns->n += f1 - f0;
}

static void norm_apply(const norm_sums* ns, float* feat, int f0, int f1, int M)
{
    double cnt = (double)ns->n, den = cnt - 1 < 1 ? 1 : cnt - 1;
    for (int m = 0; m < M; m++) {
        double mean = ns->s1[m] / cnt, var = (ns->s2[m] - cnt * mean * mean) / den;
        double sd = sqrt(var > 0 ? var : 0) + 1e-5;
        for (int t = f0; t < f1; t++) {
            feat[(size_t)t * M + m] = (float)((feat[(size_t)t * M + m] - mean) / sd);
        }
    }
}

static int norm_chunk_frames(const axasr* a)
{
    return 8 * (a->att_right + 1);
}

static float* features(axasr* a, const float* pcm, int n, int* frames_out)
{
    int valid = n / a->hop, M = a->n_mels;
    *frames_out = 0;
    if (valid < 2) {
        return NULL;
    }

    float* out = malloc(sizeof(float) * (size_t)valid * M);
    for (int t = 0; t < valid; t++) {
        feature_frame(a, pcm, n, t, out + (size_t)t * M);
    }
    if (a->norm_chunked) {
        norm_sums ns;
        memset(&ns, 0, sizeof ns);
        for (int f0 = 0, C = norm_chunk_frames(a); f0 < valid; f0 += C) {
            int f1 = f0 + C < valid ? f0 + C : valid;
            norm_sums_add(&ns, out, f0, f1, M);
            norm_apply(&ns, out, f0, f1, M);
        }
    }

    for (int m = 0; m < M && a->norm_feats; m++) {
        float mean, sd;
        if (a->ext_stats) {
            mean = a->ext_mean[m];
            sd = a->ext_sd[m];
        } else {
            feature_moments(out, valid, M, m, &mean, &sd);
        }

        for (int t = 0; t < valid; t++) {
            out[(size_t)t * M + m] = (out[(size_t)t * M + m] - mean) / sd;
        }
    }
    *frames_out = valid;
    return out;
}

int axasr_feature_stats(axasr* a, const float* pcm, int n, float* mean, float* sd)
{
    int valid = n / a->hop, M = a->n_mels;
    if (valid < 2 || M > 128) {
        return 0;
    }

    float* out = malloc(sizeof(float) * (size_t)valid * M);
    for (int t = 0; t < valid; t++) {
        feature_frame(a, pcm, n, t, out + (size_t)t * M);
    }
    for (int m = 0; m < M; m++) {
        feature_moments(out, valid, M, m, &mean[m], &sd[m]);
    }
    free(out);
    return M;
}

void axasr_set_feature_stats(axasr* a, const float* mean, const float* sd)
{
    a->ext_stats = mean && sd && a->n_mels <= 128;
    if (a->ext_stats) {
        memcpy(a->ext_mean, mean, sizeof(float) * (size_t)a->n_mels);
        memcpy(a->ext_sd, sd, sizeof(float) * (size_t)a->n_mels);
    }
}

static int conv_out(int t, int causal)
{
    return causal ? t / 2 + 1 : (t - 1) / 2 + 1;
}

static void conv3x3s2_cols(const float* in, int in0, int n_in, int F, int C, int depthwise, int ct, int cf,
                           const float* w, const float* b, int o0, int o1, float* out, int relu, int fb, int fe)
{
    int Fo = conv_out(F, cf), pt = ct ? 2 : 1, pf = cf ? 2 : 1;
    size_t row = depthwise ? (size_t)F * C : (size_t)F;
    for (int t = o0; t < o1; t++) {
        for (int f = fb; f < fe; f++) {
            float* o = out + ((size_t)(t - o0) * Fo + f) * C;
#ifdef AX_NEON_OPS
            if (C % 8 == 0) {
                if (!depthwise) {
                    int np = f + 3 <= fe ? 3 : 1;
                    float x27[27], *x9 = x27;
                    for (int p = 0; p < np; p++) {
                        for (int dt = 0; dt < 3; dt++) {
                            for (int df = 0; df < 3; df++) {
                                int ti = 2 * t + dt - pt, fi = 2 * (f + p) + df - pf;
                                x27[9 * p + dt * 3 + df] = ti < 0 || ti >= n_in || fi < 0 || fi >= F
                                                               ? 0.0f
                                                               : in[(size_t)(ti - in0) * row + fi];
                            }
                        }
                    }
                    if (np == 3) {
                        a5_conv0_x3(o, w, b, x27, (unsigned)(C / 8), (unsigned)C * 4, (unsigned)relu);
                        f += 2;
                        continue;
                    }

                    if (C % 32 == 0) {
                        a5_conv0_row32(o, w, b, x9, (unsigned)(C / 32), (unsigned)C * 4, (unsigned)relu);
                    } else {
                        a5_conv0_row(o, w, b, x9, (unsigned)(C / 8), (unsigned)C * 4);
                        if (relu) {
                            for (int c = 0; c < C; c++) {
                                if (o[c] < 0) {
                                    o[c] = 0;
                                }
                            }
                        }
                    }

                    continue;
                }

                if (f + 3 <= fe && 2 * f - pf >= 0 && 2 * (f + 2) + 2 - pf < F) {
                    const float* rows[3];
                    for (int dt = 0; dt < 3; dt++) {
                        int ti = 2 * t + dt - pt;
                        rows[dt] =
                            ti < 0 || ti >= n_in ? NULL : in + (size_t)(ti - in0) * row + (size_t)(2 * f - pf) * C;
                    }
                    a5_taps_x3(o, b, w, rows, (unsigned)C * 4, (unsigned)(C / 8));
                    f += 2;
                    continue;
                }

                if (C % 32 == 0) {
                    const float* xs[9];
                    for (int dt = 0; dt < 3; dt++) {
                        for (int df = 0; df < 3; df++) {
                            int ti = 2 * t + dt - pt, fi = 2 * f + df - pf;
                            xs[dt * 3 + df] = ti < 0 || ti >= n_in || fi < 0 || fi >= F
                                                  ? NULL
                                                  : in + (size_t)(ti - in0) * row + (size_t)fi * C;
                        }
                    }
                    a5_taps_row(o, b, w, (unsigned)C * 4, xs, 9, (unsigned)(C / 32));
                    continue;
                }

                memcpy(o, b, sizeof(float) * C);
                for (int dt = 0; dt < 3; dt++) {
                    int ti = 2 * t + dt - pt;
                    if (ti < 0 || ti >= n_in) {
                        continue;
                    }

                    for (int df = 0; df < 3; df++) {
                        int fi = 2 * f + df - pf;
                        if (fi < 0 || fi >= F) {
                            continue;
                        }

                        a5_fma_row(o, w + (dt * 3 + df) * C, in + (size_t)(ti - in0) * row + (size_t)fi * C,
                                   (unsigned)(C / 8));
                    }
                }
                continue;
            }
#endif
            for (int c = 0; c < C; c++) {
                o[c] = b[c];
            }
            for (int dt = 0; dt < 3; dt++) {
                int ti = 2 * t + dt - pt;
                if (ti < 0 || ti >= n_in) {
                    continue;
                }

                for (int df = 0; df < 3; df++) {
                    int fi = 2 * f + df - pf;
                    if (fi < 0 || fi >= F) {
                        continue;
                    }

                    const float* wt = w + (dt * 3 + df) * C;
                    if (depthwise) {
                        const float* x = in + (size_t)(ti - in0) * row + (size_t)fi * C;
                        for (int c = 0; c < C; c++) {
                            o[c] += wt[c] * x[c];
                        }
                    } else {
                        float x = in[(size_t)(ti - in0) * row + fi];
                        for (int c = 0; c < C; c++) {
                            o[c] += wt[c] * x;
                        }
                    }
                }
            }
            if (relu) {
                for (int c = 0; c < C; c++) {
                    if (o[c] < 0) {
                        o[c] = 0;
                    }
                }
            }
        }
    }
}

#ifdef AX_NEON_OPS
typedef struct
{
    float* x;
} relu_ctx;

static void relu_groups(void* arg, int begin, int end)
{
    float* x = ((relu_ctx*)arg)->x;
    a5_relu(x + (size_t)begin * 8, (unsigned)(end - begin));
}
#endif

static void relu(float* x, size_t n, int threads)
{
    size_t i = 0;
#ifdef AX_NEON_OPS
    i = n / 8 * 8;
    if (i) {
        relu_ctx c = {x};
        ax_parallel(threads, (int)(i / 8), relu_groups, &c);
    }
#endif
    for (; i < n; i++) {
        if (x[i] < 0) {
            x[i] = 0;
        }
    }
}

typedef struct
{
    axasr* a;
    const float* feats;
    int f0, n0, n1, F, F1, F2, C, ct, cf, pt, pf, r2a, r2b;
    size_t row1, row2;
    float* b2;
} sub12_ctx;

static void sub12_part(void* arg, int begin, int end)
{
    sub12_ctx* c = arg;
    axasr* a = c->a;
    int C = c->C, pt = c->pt, pf = c->pf;
    for (int part = begin; part < end; part++) {
        int fb = part * c->F2 / 2, fe = (part + 1) * c->F2 / 2;
        if (fb >= fe) {
            continue;
        }

        int gb = 2 * fb - pf, ge = 2 * (fe - 1) - pf + 3;
        if (gb < 0) {
            gb = 0;
        }

        if (ge > c->F1) {
            ge = c->F1;
        }

        float* ring = a->sub1 + (size_t)part * 3 * c->row1;
        int have1 = INT32_MIN;
        for (int o = c->r2a; o < c->r2b; o++) {
            for (int r = 2 * o - pt; r <= 2 * o - pt + 2; r++) {
                if (r < 0 || r >= c->n1 || r <= have1) {
                    continue;
                }

                conv3x3s2_cols(c->feats, c->f0, c->n0, c->F, C, 0, c->ct, c->cf, a->c0w, a->c0b, r, r + 1,
                               ring + (size_t)(r % 3) * c->row1 - (size_t)0, 1, gb, ge);
                have1 = r;
            }
            float* o_row = c->b2 + (size_t)(o - c->r2a) * c->row2;
            for (int f = fb; f < fe; f++) {
                float* op = o_row + (size_t)f * C;
#ifdef AX_NEON_OPS
                if (C % 8 == 0 && f + 3 <= fe && 2 * f - pf >= 0 && 2 * (f + 2) + 2 - pf < c->F1) {
                    const float* rows[3];
                    for (int dt = 0; dt < 3; dt++) {
                        int ti = 2 * o + dt - pt;
                        rows[dt] =
                            ti < 0 || ti >= c->n1 ? NULL : ring + (size_t)(ti % 3) * c->row1 + (size_t)(2 * f - pf) * C;
                    }
                    a5_taps_x3(op, a->c2b, a->c2w, rows, (unsigned)C * 4, (unsigned)(C / 8));
                    f += 2;
                    continue;
                }
#endif
                const float* xs[9];
                for (int dt = 0; dt < 3; dt++) {
                    for (int df = 0; df < 3; df++) {
                        int ti = 2 * o + dt - pt, fi = 2 * f + df - pf;
                        xs[dt * 3 + df] = ti < 0 || ti >= c->n1 || fi < 0 || fi >= c->F1
                                              ? NULL
                                              : ring + (size_t)(ti % 3) * c->row1 + (size_t)fi * C;
                    }
                }
#ifdef AX_NEON_OPS
                if (C % 32 == 0) {
                    a5_taps_row(op, a->c2b, a->c2w, (unsigned)C * 4, xs, 9, (unsigned)(C / 32));
                    continue;
                }
#endif
                for (int ch = 0; ch < C; ch++) {
                    op[ch] = a->c2b[ch];
                }
                for (int tp = 0; tp < 9; tp++) {
                    if (!xs[tp]) {
                        continue;
                    }

                    const float* wt = a->c2w + (size_t)tp * C;
                    for (int ch = 0; ch < C; ch++) {
                        op[ch] += wt[ch] * xs[tp][ch];
                    }
                }
            }
        }
    }
}

typedef struct
{
    const float* in;
    int in0, n_in, F, C, ct, cf;
    const float *w, *b;
    int o0, o1;
    float* out;
    int Fo;
} sub3_ctx;

static void sub3_cols(void* arg, int begin, int end)
{
    sub3_ctx* c = arg;
    conv3x3s2_cols(c->in, c->in0, c->n_in, c->F, c->C, 1, c->ct, c->cf, c->w, c->b, c->o0, c->o1, c->out, 0, begin,
                   end);
}

static void subsample_rows(axasr* a, const float* feats, int f0, int n0, int n1, int n2, int e0, int e1, float* x)
{
    double tsub = ax_now_ms();
    int C = a->C, F = a->n_mels, ct = a->causal_sub, cf = a->causal_sub_f, pt = ct ? 2 : 1, pf = cf ? 2 : 1;
    int F1 = conv_out(F, cf), F2 = conv_out(F1, cf), F3 = conv_out(F2, cf);
    int r2a = 2 * e0 - pt, r2b = 2 * (e1 - 1) - pt + 3;
    if (r2a < 0) {
        r2a = 0;
    }

    if (r2b > n2) {
        r2b = n2;
    }

    int n_2 = r2b - r2a, n_3 = e1 - e0;
    size_t row1 = (size_t)F1 * C, row2 = (size_t)F2 * C;
    size_t need1 = 2 * 3 * row1, need2 = (size_t)(n_2 > 0 ? n_2 : 1) * row2, need3 = need2;
    if (a->sub1_cap < need1) {
        free(a->sub1);
        a->sub1 = malloc(sizeof(float) * need1);
        a->sub1_cap = need1;
    }

    if (a->sub2_cap < need2) {
        free(a->sub2);
        a->sub2 = malloc(sizeof(float) * need2);
        a->sub2_cap = need2;
    }

    if (a->sub3_cap < need3) {
        free(a->sub3);
        a->sub3 = malloc(sizeof(float) * need3);
        a->sub3_cap = need3;
    }

    float *b2 = a->sub2, *b3 = a->sub3;
#ifdef AX_ATT_PROFILE
#define SUB_T(i)                                                                                                       \
    do {                                                                                                               \
        double t_ = ax_now_ms();                                                                                       \
        ax_prof.sub[i] += t_ - ts_;                                                                                    \
        ts_ = t_;                                                                                                      \
    } while (0)
    double ts_ = ax_now_ms();
#else
#define SUB_T(i)                                                                                                       \
    do {                                                                                                               \
    } while (0)
#endif
    sub12_ctx sc = {a, feats, f0, n0, n1, F, F1, F2, C, ct, cf, pt, pf, r2a, r2b, row1, row2, b2};
    ax_parallel(a->wk.threads, 2, sub12_part, &sc);
    SUB_T(0);
    ax_linear(&a->c3, a->c3b, b2, n_2 * F2, b3, &a->wk);
    SUB_T(1);
    relu(b3, (size_t)n_2 * F2 * C, a->wk.threads);
    SUB_T(2);
    sub3_ctx s3 = {b3, r2a, n2, F2, C, ct, cf, a->c5w, a->c5b, e0, e1, b2, F3};
    ax_parallel(a->wk.threads, F3, sub3_cols, &s3);
    SUB_T(3);
    ax_linear(&a->c6, a->c6b, b2, n_3 * F3, b3, &a->wk);
    relu(b3, (size_t)n_3 * F3 * C, a->wk.threads);
    SUB_T(4);
    ax_linear(&a->out, a->outb, b3, n_3, x, &a->wk);
    SUB_T(5);
#undef SUB_T
    ax_prof.subsample += ax_now_ms() - tsub;
}

static float* subsample(axasr* a, const float* feats, int T, int* T_out)
{
    int cs = a->causal_sub, T1 = conv_out(T, cs), T2 = conv_out(T1, cs), T3 = conv_out(T2, cs);
    float* x = malloc(sizeof(float) * (size_t)T3 * a->d);
    subsample_rows(a, feats, 0, T, T1, T2, 0, T3, x);
    *T_out = T3;
    return x;
}

typedef struct
{
    float *n, *h, *o, *q, *k, *v, *pe, *p, *att, *s, *g;
    int qs;
} bufs_t;

static void rel_pos_emb(int T, int d, float* pe)
{
    float c = (float)(-(log(10000.0) / d));
    for (int m = 0; m < 2 * T - 1; m++) {
        float pos = (float)(T - 1 - m);
        for (int i = 0; i < d / 2; i++) {
            float div = expf((float)(2 * i) * c);
            pe[(size_t)m * d + 2 * i] = sinf(pos * div);
            pe[(size_t)m * d + 2 * i + 1] = cosf(pos * div);
        }
    }
}

#ifdef AX_NEON_ATT
#include <arm_neon.h>
typedef struct
{
    int nq, nk, dk;
    const float* q;
    int qs;
    const float* k;
    int ks;
    const float* v;
    int vs;
    const float* p;
    int ps;
    int m0, sr, sj;
    const float *u, *vb;
    float scale;
    float* out;
    int os;
    const float *kp, *pp;
} att_blk;

#define AQ 16

static struct
{
    float* p;
    size_t cap;
    volatile int used;
} att_slots[2];

static float* att_work_get(size_t nfloats, int* slot)
{
    for (;;) {
        for (int i = 0; i < 2; i++) {
            if (__sync_bool_compare_and_swap(&att_slots[i].used, 0, 1)) {
                if (att_slots[i].cap < nfloats) {
                    free(att_slots[i].p);
                    att_slots[i].p = malloc(sizeof(float) * nfloats);
                    att_slots[i].cap = att_slots[i].p ? nfloats : 0;
                }

                *slot = i;
                return att_slots[i].p;
            }
        }
    }
}

static void att_work_put(int slot)
{
    __sync_synchronize();
    att_slots[slot].used = 0;
}

static size_t att_work_floats(int dk, int nk, int nm)
{
    int nk4 = (nk + 3) / 4 * 4, nm4 = (nm + 3) / 4 * 4;
    return (size_t)2 * dk * AQ + (size_t)nk4 * AQ * 2 + (size_t)nm4 * AQ + (size_t)AQ * dk + (size_t)4 * dk + 64;
}

static void rows4x16(const float* A, int as, int n, int dk, const float* B, float* C, float* tmp, int nq)
{
    int nc = (nq + 3) / 4 * 4;
    if (dk % 2) {
        nc = AQ;
    }

    for (int i = 0; i < n; i += 4) {
        const float* a = A + (size_t)i * as;
        int lda = as;
        if (i + 4 > n) {
            for (int r = 0; r < 4; r++) {
                for (int e = 0; e < dk; e++) {
                    tmp[r * dk + e] = i + r < n ? A[(size_t)(i + r) * as + e] : 0.0f;
                }
            }
            a = tmp;
            lda = dk;
        }

        void (*k)(const float*, unsigned, const float*, unsigned, float*, unsigned, unsigned) =
            dk % 2 == 0 ? a5_sgemm_r4x8n2 : a5_sgemm_r4x8;
        for (int c = 0; c < nc; c += 8) {
            if (nc - c >= 8) {
                k(a, (unsigned)lda * 4, B + c, AQ * 4, C + (size_t)i * AQ + c, AQ * 4, (unsigned)dk);
            } else {
                a5_sgemm_r4x4n2(a, (unsigned)lda * 4, B + c, AQ * 4, C + (size_t)i * AQ + c, AQ * 4, (unsigned)dk);
            }
        }
    }
}

#ifdef AX_ATT_PROFILE
#define ATT_T(i)                                                                                                       \
    do {                                                                                                               \
        double t_ = ax_now_ms();                                                                                       \
        ax_prof.att[i] += t_ - tp_;                                                                                    \
        tp_ = t_;                                                                                                      \
    } while (0)
#else
#define ATT_T(i)                                                                                                       \
    do {                                                                                                               \
    } while (0)
#endif

static void queries_t(const att_blk* jb, int nq, int dk, float* qut, float* qvt)
{
    const uint32x4_t lane = {0, 1, 2, 3};
    int ncol = (nq + 3) / 4 * 4;
    for (int r0 = 0; r0 < ncol; r0 += 4) {
        uint32x4_t live = vcltq_u32(vaddq_u32(vdupq_n_u32((uint32_t)r0), lane), vdupq_n_u32((uint32_t)nq));
        const float* q0 = jb->q + (size_t)(r0 < nq ? r0 : nq - 1) * jb->qs;
        const float* q1 = jb->q + (size_t)(r0 + 1 < nq ? r0 + 1 : nq - 1) * jb->qs;
        const float* q2 = jb->q + (size_t)(r0 + 2 < nq ? r0 + 2 : nq - 1) * jb->qs;
        const float* q3 = jb->q + (size_t)(r0 + 3 < nq ? r0 + 3 : nq - 1) * jb->qs;
        for (int e = 0; e < dk; e += 4) {
            float32x4x2_t ab = vtrnq_f32(vld1q_f32(q0 + e), vld1q_f32(q1 + e));
            float32x4x2_t cd = vtrnq_f32(vld1q_f32(q2 + e), vld1q_f32(q3 + e));
            float32x4_t t0 = vcombine_f32(vget_low_f32(ab.val[0]), vget_low_f32(cd.val[0]));
            float32x4_t t1 = vcombine_f32(vget_low_f32(ab.val[1]), vget_low_f32(cd.val[1]));
            float32x4_t t2 = vcombine_f32(vget_high_f32(ab.val[0]), vget_high_f32(cd.val[0]));
            float32x4_t t3 = vcombine_f32(vget_high_f32(ab.val[1]), vget_high_f32(cd.val[1]));
            float32x4_t u4 = vld1q_f32(jb->u + e), v4 = vld1q_f32(jb->vb + e);
            float32x2_t ul = vget_low_f32(u4), uh = vget_high_f32(u4), vl = vget_low_f32(v4), vh = vget_high_f32(v4);
#define QT_STORE(T, E, US, VS)                                                                                         \
    vst1q_f32(qut + (size_t)(E) * AQ + r0,                                                                             \
              vreinterpretq_f32_u32(vandq_u32(vreinterpretq_u32_f32(vaddq_f32(T, US)), live)));                        \
    vst1q_f32(qvt + (size_t)(E) * AQ + r0,                                                                             \
              vreinterpretq_f32_u32(vandq_u32(vreinterpretq_u32_f32(vaddq_f32(T, VS)), live)))
            QT_STORE(t0, e, vdupq_lane_f32(ul, 0), vdupq_lane_f32(vl, 0));
            QT_STORE(t1, e + 1, vdupq_lane_f32(ul, 1), vdupq_lane_f32(vl, 1));
            QT_STORE(t2, e + 2, vdupq_lane_f32(uh, 0), vdupq_lane_f32(vh, 0));
            QT_STORE(t3, e + 3, vdupq_lane_f32(uh, 1), vdupq_lane_f32(vh, 1));
#undef QT_STORE
        }
    }
}

static void softmax4(const att_blk* jb, int nq, int nk, int mlo, float* act, const float* bdt, float* sc)
{
    int bstep = jb->sj * AQ;
    for (int r0 = 0; r0 < nq; r0 += 4) {
        int nl = nq - r0 < 4 ? nq - r0 : 4;
        const float* bp[4];
        for (int k = 0; k < 4; k++) {
            int r = r0 + (k < nl ? k : nl - 1);
            bp[k] = bdt + (size_t)(jb->m0 + jb->sr * r - mlo) * AQ + r;
        }
        float m4[4] = {-1e30f, -1e30f, -1e30f, -1e30f};
        a5_scores4(act + r0, bp, bstep * 4, &jb->scale, sc, (unsigned)nk, m4);
        unsigned n3 = (unsigned)nk / 3;
        if (n3) {
            a5_expsub12(sc, n3, m4);
        }

        if (nk % 3) {
            a5_expsub4(sc + 12 * n3, (unsigned)nk % 3, m4);
        }

        float32x4_t sum = vdupq_n_f32(0.0f);
        for (int j = 0; j < nk; j++) {
            sum = vaddq_f32(sum, vld1q_f32(sc + 4 * j));
        }
        float s4[4], i4[4];
        vst1q_f32(s4, sum);
        for (int k = 0; k < 4; k++) {
            i4[k] = 1.0f / s4[k];
        }
        float32x4_t inv = vld1q_f32(i4);
        for (int j = 0; j < nk; j++) {
            vst1q_f32(act + (size_t)j * AQ + r0, vmulq_f32(vld1q_f32(sc + 4 * j), inv));
        }
    }
}

static void attend_block(const att_blk* jb, float* work)
{
#ifdef AX_ATT_PROFILE
    double tp_ = ax_now_ms();
#endif
    int nq = jb->nq, nk = jb->nk, dk = jb->dk;
    int mlo = jb->m0 + (jb->sr < 0 ? jb->sr * (nq - 1) : 0) + (jb->sj < 0 ? jb->sj * (nk - 1) : 0);
    int mhi = jb->m0 + (jb->sr > 0 ? jb->sr * (nq - 1) : 0) + (jb->sj > 0 ? jb->sj * (nk - 1) : 0);
    if (jb->pp) {
        mlo -= mlo & 3;
    }

    int nm = mhi - mlo + 1, nk4 = (nk + 3) / 4 * 4, nm4 = (nm + 3) / 4 * 4;
    float *qut = work, *qvt = qut + dk * AQ;
    float* act = qvt + dk * AQ;
    float* bdt = act + (size_t)nk4 * AQ;
    float* srow = bdt + (size_t)nm4 * AQ;
    float* o = srow + nk4 * AQ;
    float* tmp = o + AQ * dk;
    queries_t(jb, nq, dk, qut, qvt);
    ATT_T(0);
    int ncol = (nq + 3) / 4 * 4;
    if (jb->kp) {
        for (int j = 0; j < nk; j += 4) {
            const float* g = jb->kp + (size_t)j * dk;
            for (int c = 0; c < ncol; c += 8) {
                (ncol - c >= 8 ? a5_sgemm_p4x8 : a5_sgemm_p4x4)(g, qut + c, AQ * 4, act + (size_t)j * AQ + c, AQ * 4,
                                                                (unsigned)dk);
            }
        }
    } else {
        rows4x16(jb->k, jb->ks, nk, dk, qut, act, tmp, nq);
    }

    ATT_T(1);
    if (jb->pp) {
        for (int m = 0; m < nm; m += 4) {
            const float* g = jb->pp + (size_t)(mlo + m) * dk;
            for (int c = 0; c < ncol; c += 8) {
                (ncol - c >= 8 ? a5_sgemm_p4x8 : a5_sgemm_p4x4)(g, qvt + c, AQ * 4, bdt + (size_t)m * AQ + c, AQ * 4,
                                                                (unsigned)dk);
            }
        }
    } else {
        rows4x16(jb->p + (size_t)mlo * jb->ps, jb->ps, nm, dk, qvt, bdt, tmp, nq);
    }

    ATT_T(2);
    softmax4(jb, nq, nk, mlo, act, bdt, srow);
    for (int j = 0; j < nk; j++) {
        for (int r = nq; r < AQ; r++) {
            act[(size_t)j * AQ + r] = 0.0f;
        }
    }
    ATT_T(3);
    int nq4 = (nq + 3) / 4 * 4;
    void (*pv)(const float*, unsigned, const float*, unsigned, float*, unsigned, unsigned) =
        jb->kp ? a5_sgemm_t4x8n2 : a5_sgemm_t4x8;
    for (int r = 0; r < nq4; r += 4) {
        for (int e = 0; e < dk; e += 8) {
            pv(act + r, AQ * 4, jb->v + e, (unsigned)jb->vs * 4, o + (size_t)r * dk + e, (unsigned)dk * 4,
               (unsigned)nk);
        }
    }
    ATT_T(4);
    for (int r = 0; r < nq; r++) {
        memcpy(jb->out + (size_t)r * jb->os, o + (size_t)r * dk, sizeof(float) * dk);
    }
    ATT_T(5);
}
#endif

typedef struct
{
    const axasr* a;
    const layer_t* l;
    const bufs_t* b;
    int T;
} att_ctx;

#ifdef AX_NEON_ATT
#define ATT_PACK_MIN 64

typedef struct
{
    const att_ctx* c;
    int h;
    const float *kp, *vh, *pp;
} att_head_ctx;

static void pack_panels4(const float* src, int n, int sstride, int dk, float* dst)
{
    int i = 0;
    for (; i + 4 <= n; i += 4) {
        const float* s = src + (size_t)i * sstride;
        float* g = dst + (size_t)i * dk;
        for (int e = 0; e < dk; e += 4) {
            float32x4_t a = vld1q_f32(s + e), b = vld1q_f32(s + sstride + e);
            float32x4_t c = vld1q_f32(s + 2 * (size_t)sstride + e), d = vld1q_f32(s + 3 * (size_t)sstride + e);
            float32x4x2_t ab = vtrnq_f32(a, b), cd = vtrnq_f32(c, d);
            vst1q_f32(g + (size_t)e * 4, vcombine_f32(vget_low_f32(ab.val[0]), vget_low_f32(cd.val[0])));
            vst1q_f32(g + (size_t)e * 4 + 4, vcombine_f32(vget_low_f32(ab.val[1]), vget_low_f32(cd.val[1])));
            vst1q_f32(g + (size_t)e * 4 + 8, vcombine_f32(vget_high_f32(ab.val[0]), vget_high_f32(cd.val[0])));
            vst1q_f32(g + (size_t)e * 4 + 12, vcombine_f32(vget_high_f32(ab.val[1]), vget_high_f32(cd.val[1])));
        }
    }
    for (; i < n; i++) {
        for (int e = 0; e < dk; e++) {
            dst[(size_t)(i & ~3) * dk + (size_t)e * 4 + (i & 3)] = src[(size_t)i * sstride + e];
        }
    }
}

static void attention_head_blocks(void* arg, int begin, int end)
{
    const att_head_ctx* hc = arg;
    const att_ctx* c = hc->c;
    int d = c->a->d, dk = d / c->a->H, T = c->T, h = hc->h;
    const bufs_t* b = c->b;
    int slot;
    float* work = att_work_get(att_work_floats(dk, T, T + AQ + 4), &slot);
    for (int blk = begin; blk < end; blk++) {
        int s0 = blk * AQ, nq = T - s0 < AQ ? T - s0 : AQ;
        att_blk jb = {nq,
                      T,
                      dk,
                      b->q + (size_t)s0 * b->qs + h * dk,
                      b->qs,
                      NULL,
                      0,
                      hc->vh,
                      dk,
                      NULL,
                      0,
                      T - 1 - s0,
                      -1,
                      1,
                      c->l->pbu + h * dk,
                      c->l->pbv + h * dk,
                      1.0f / sqrtf((float)dk),
                      b->att + (size_t)s0 * d + h * dk,
                      d,
                      hc->kp,
                      hc->pp};
        attend_block(&jb, work);
    }
    att_work_put(slot);
}

static int attention_packed(const att_ctx* ac)
{
    const axasr* a = ac->a;
    int d = a->d, H = a->H, dk = d / H, T = ac->T;
    if (dk % 8 || T < ATT_PACK_MIN || (a->att_chunked && a->att_right >= 0) || a->att_left >= 0 || a->att_right >= 0) {
        return 0;
    }

    const bufs_t* b = ac->b;
    int T4 = (T + 3) / 4 * 4, P4 = (2 * T - 1 + 3) / 4 * 4;
    float* kp = calloc((size_t)(T4 + P4 + T) * dk, sizeof(float));
    if (!kp) {
        return 0;
    }

    float *pp = kp + (size_t)T4 * dk, *vh = pp + (size_t)P4 * dk;
    for (int h = 0; h < H; h++) {
        pack_panels4(b->k + h * dk, T, b->qs, dk, kp);
        pack_panels4(b->p + h * dk, 2 * T - 1, d, dk, pp);
        for (int j = 0; j < T; j++) {
            memcpy(vh + (size_t)j * dk, b->v + (size_t)j * b->qs + h * dk, sizeof(float) * dk);
        }
        att_head_ctx hc = {ac, h, kp, vh, pp};
        ax_parallel(a->wk.threads, (T + AQ - 1) / AQ, attention_head_blocks, &hc);
    }
    free(kp);
    return 1;
}
#endif

static void attention_heads(void* arg, int begin, int end)
{
    att_ctx* c = arg;
    int d = c->a->d, dk = d / c->a->H, T = c->T;
    const bufs_t* b = c->b;
#ifdef AX_NEON_ATT
    if (dk % 8 == 0) {
        const axasr* a = c->a;
        int chunked = a->att_chunked && a->att_right >= 0;
        int chunk = chunked ? a->att_right + 1 : AQ;
        int lchunks = chunked ? (a->att_left >= 0 ? a->att_left / chunk : 1 << 20) : 0;
        int nkmax = chunked ? (lchunks + 1) * chunk : T;
        if (nkmax > T) {
            nkmax = T;
        }

        int slot;
        float* work = att_work_get(att_work_floats(dk, nkmax, nkmax + AQ), &slot);
        for (int h = begin; h < end; h++) {
            for (int i0 = 0; i0 < T; i0 += chunk) {
                for (int s0 = i0; s0 < i0 + chunk && s0 < T; s0 += AQ) {
                    int nq = i0 + chunk < T ? i0 + chunk - s0 : T - s0;
                    if (nq > AQ) {
                        nq = AQ;
                    }

                    int j0 = 0, j1 = T;
                    if (chunked) {
                        j0 = (i0 / chunk - lchunks) * chunk;
                        j1 = i0 + chunk;
                        if (j0 < 0) {
                            j0 = 0;
                        }

                        if (j1 > T) {
                            j1 = T;
                        }
                    }

                    att_blk jb = {nq,
                                  j1 - j0,
                                  dk,
                                  b->q + (size_t)s0 * b->qs + h * dk,
                                  b->qs,
                                  b->k + (size_t)j0 * b->qs + h * dk,
                                  b->qs,
                                  b->v + (size_t)j0 * b->qs + h * dk,
                                  b->qs,
                                  b->p + h * dk,
                                  d,
                                  T - 1 - s0 + j0,
                                  -1,
                                  1,
                                  c->l->pbu + h * dk,
                                  c->l->pbv + h * dk,
                                  1.0f / sqrtf((float)dk),
                                  b->att + (size_t)s0 * d + h * dk,
                                  d,
                                  NULL,
                                  NULL};
                    attend_block(&jb, work);
                }
            }
        }
        att_work_put(slot);
        return;
    }
#endif
    float scale = 1.0f / sqrtf((float)dk);
    float* s = b->s + (size_t)begin * T;
    const axasr* a = c->a;
    for (int h = begin; h < end; h++, s += T) {
        for (int i = 0; i < T; i++) {
            int j0 = 0, j1 = T;
            if (a->att_chunked && a->att_right >= 0) {
                int chunk = a->att_right + 1, ci = i / chunk;
                int lchunks = a->att_left >= 0 ? a->att_left / chunk : 1 << 20;
                j0 = (ci - lchunks) * chunk;
                j1 = (ci + 1) * chunk;
            } else {
                if (a->att_left >= 0) {
                    j0 = i - a->att_left;
                }

                if (a->att_right >= 0) {
                    j1 = i + a->att_right + 1;
                }
            }

            if (j0 < 0) {
                j0 = 0;
            }

            if (j1 > T) {
                j1 = T;
            }

            const float* qi = b->q + (size_t)i * b->qs + h * dk;
            float qu[256], qv[256];
            for (int e = 0; e < dk; e++) {
                qu[e] = qi[e] + c->l->pbu[h * dk + e];
                qv[e] = qi[e] + c->l->pbv[h * dk + e];
            }
            float mx = -1e30f;
            for (int j = j0; j < j1; j++) {
                const float* kj = b->k + (size_t)j * b->qs + h * dk;
                const float* pj = b->p + (size_t)(T - 1 - i + j) * d + h * dk;
                float ac = 0, bd = 0;
                for (int e = 0; e < dk; e++) {
                    ac += qu[e] * kj[e];
                    bd += qv[e] * pj[e];
                }
                s[j] = (ac + bd) * scale;
                if (s[j] > mx) {
                    mx = s[j];
                }
            }
            float sum = 0;
            for (int j = j0; j < j1; j++) {
                s[j] = expf(s[j] - mx);
                sum += s[j];
            }
            float inv = 1.0f / sum;
            float* out = b->att + (size_t)i * d + h * dk;
            for (int e = 0; e < dk; e++) {
                out[e] = 0;
            }
            for (int j = j0; j < j1; j++) {
                const float* vj = b->v + (size_t)j * b->qs + h * dk;
                float w = s[j] * inv;
                for (int e = 0; e < dk; e++) {
                    out[e] += w * vj[e];
                }
            }
        }
    }
}

static void ffn(axasr* a, const ax_mat* w1, const float* b1, const ax_mat* w2, const float* b2, const float* x, int T,
                bufs_t* b, float* y)
{
    ax_linear(w1, b1, x, T, b->h, &a->wk);
    ax_swish(b->h, T * w1->rows, a->hard_act);
    ax_linear(w2, b2, b->h, T, y, &a->wk);
}

typedef struct
{
    const layer_t* l;
    float* out;
    const float* g;
    int d, K, base, lo, hi, chunk;
} dw_ctx;

static void dw_frames(void* arg, int begin, int end)
{
    const dw_ctx* c = arg;
    const layer_t* l = c->l;
    int d = c->d, K = c->K;
    for (int t = begin; t < end; t++) {
        float* o = c->out + (size_t)t * d;
        int hi = c->hi;
        if (c->chunk > 0 && (t / c->chunk + 1) * c->chunk < hi) {
            hi = (t / c->chunk + 1) * c->chunk;
        }
#ifdef AX_NEON_OPS
        if (d % 32 == 0 && K <= 32) {
            const float* xs[32];
            for (int j = 0; j < K; j++) {
                int row = t + c->base + j;
                xs[j] = row < c->lo || row >= hi ? NULL : c->g + (size_t)row * d;
            }
            a5_taps_row(o, l->dw_b, l->dw_w, (unsigned)d * 4, xs, (unsigned)K, (unsigned)(d / 32));
            continue;
        }
#endif
        for (int ch = 0; ch < d; ch++) {
            o[ch] = l->dw_b[ch];
        }
        for (int j = 0; j < K; j++) {
            int row = t + c->base + j;
            if (row < c->lo || row >= hi) {
                continue;
            }

            const float *gi = c->g + (size_t)row * d, *w = l->dw_w + (size_t)j * d;
#ifdef AX_NEON_OPS
            if (d % 8 == 0) {
                a5_fma_row(o, w, gi, (unsigned)(d / 8));
                continue;
            }
#endif
            for (int ch = 0; ch < d; ch++) {
                o[ch] += w[ch] * gi[ch];
            }
        }
    }
}

static void conformer_layer(axasr* a, const layer_t* l, float* x, int T, bufs_t* b)
{
    int d = a->d, K = a->K;
    ax_layernorm(x, T, d, l->ln_g[LN_FF1], l->ln_b[LN_FF1], b->n);
    ffn(a, &l->ff1a, l->ff1a_b, &l->ff1b, l->ff1b_b, b->n, T, b, b->o);
    ax_axpy(x, b->o, T * d, 0.5f);
    ax_layernorm(x, T, d, l->ln_g[LN_ATT], l->ln_b[LN_ATT], b->n);
    ax_linear(&l->qkv, l->qkv_b, b->n, T, b->h, &a->wk);
    b->q = b->h;
    b->k = b->h + d;
    b->v = b->h + 2 * d;
    b->qs = 3 * d;
    ax_linear(&l->pos, NULL, b->pe, 2 * T - 1, b->p, &a->wk);
    att_ctx ac = {a, l, b, T};
    double ta = ax_now_ms();
#ifdef AX_NEON_ATT
    if (!attention_packed(&ac))
#endif
        ax_parallel(a->wk.threads, a->H, attention_heads, &ac);
    ax_prof.attention += ax_now_ms() - ta;
    ax_linear(&l->o, l->o_b, b->att, T, b->o, &a->wk);
    ax_axpy(x, b->o, T * d, 1.0f);
    ax_layernorm(x, T, d, l->ln_g[LN_CONV], l->ln_b[LN_CONV], b->n);
    ax_linear(&l->pw1, l->pw1_b, b->n, T, b->h, &a->wk);
    double tc = ax_now_ms();
    ax_glu(b->h, T, d, b->g, a->hard_act);
    int pad = a->conv_causal ? K - 1 : (K - 1) / 2;
    dw_ctx dc = {l, b->n, b->g, d, K, -pad, 0, T, a->conv_chunked ? a->att_right + 1 : 0};
    ax_parallel(a->wk.threads, T, dw_frames, &dc);
    if (a->conv_ln) {
        ax_layernorm(b->n, T, d, l->cn_g, l->cn_b, b->n);
    }

    ax_swish(b->n, T * d, a->hard_act);
    ax_prof.conv += ax_now_ms() - tc;
    ax_linear(&l->pw2, l->pw2_b, b->n, T, b->o, &a->wk);
    ax_axpy(x, b->o, T * d, 1.0f);
    ax_layernorm(x, T, d, l->ln_g[LN_FF2], l->ln_b[LN_FF2], b->n);
    ffn(a, &l->ff2a, l->ff2a_b, &l->ff2b, l->ff2b_b, b->n, T, b, b->o);
    ax_axpy(x, b->o, T * d, 0.5f);
    ax_layernorm(x, T, d, l->ln_g[LN_OUT], l->ln_b[LN_OUT], x);
}

static int argmax_first(const float* lt, int n)
{
    int c = 0;
#ifdef AX_NEON_OPS
    if (n >= 8) {
        float32x4_t m = vld1q_f32(lt);
        for (c = 4; c + 4 <= n; c += 4) {
            m = vmaxq_f32(m, vld1q_f32(lt + c));
        }
        float32x2_t m2 = vpmax_f32(vget_low_f32(m), vget_high_f32(m));
        float mx = vget_lane_f32(vpmax_f32(m2, m2), 0);
        for (; c < n; c++) {
            if (lt[c] > mx) {
                mx = lt[c];
            }
        }
        for (c = 0; lt[c] != mx; c++) {
        }
        return c;
    }
#endif
    int best = 0;
    for (c = 1; c < n; c++) {
        if (lt[c] > lt[best]) {
            best = c;
        }
    }
    return best;
}

char* axasr_transcribe(axasr* a, const float* pcm, int n, axasr_stats* st)
{
    return axasr_transcribe_cancellable(a, pcm, n, st, NULL);
}

char* axasr_path_text(const axasr* a, const int* path, int T)
{
    size_t cap = 64, len = 0;
    char* text = malloc(cap);
    int prev = -1;
    for (int t = 0; t < T; t++) {
        int best = path[t];
        if (best != prev && best != a->blank && best >= 0 && best < a->ntok) {
            const char* s = a->tok[best];
            size_t sl = strlen(s);
            if (len + sl + 4 > cap) {
                cap = (len + sl + 4) * 2;
                text = realloc(text, cap);
            }

            memcpy(text + len, s, sl);
            len += sl;
        }

        prev = best;
    }
    text[len] = 0;
    char* w = text;
    for (const char* r = text; *r;) {
        if ((unsigned char)r[0] == 0xE2 && (unsigned char)r[1] == 0x96 && (unsigned char)r[2] == 0x81) {
            if (w != text) {
                *w++ = ' ';
            }

            r += 3;
        } else {
            *w++ = *r++;
        }
    }
    *w = 0;
    return text;
}

int axasr_blank(const axasr* a)
{
    return a->blank;
}

const char* axasr_token(const axasr* a, int c)
{
    return c >= 0 && c < a->ntok && c != a->blank ? a->tok[c] : "";
}

int axasr_frame_samples(const axasr* a)
{
    return a->hop * 8;
}

char* axasr_transcribe_cancellable(axasr* a, const float* pcm, int n, axasr_stats* st, const volatile int* cancel)
{
    axasr_stats local;
    if (!st) {
        st = &local;
    }

    int* path = NULL;
    int T = axasr_transcribe_path(a, pcm, n, st, cancel, &path);
    if (T < 0) {
        return NULL;
    }

    double t0 = now_ms();
    char* text = axasr_path_text(a, path, T);
    double ms = now_ms() - t0;
    st->ctc_ms += ms;
    st->total_ms += ms;
    free(path);
    return text;
}

int axasr_transcribe_path(axasr* a, const float* pcm, int n, axasr_stats* st, const volatile int* cancel,
                          int** path_out)
{
    axasr_stats local;
    if (!st) {
        st = &local;
    }

    memset(st, 0, sizeof *st);
    *path_out = NULL;
    double t0 = now_ms();
    int T0;
    if (cancel && *cancel) {
        return -1;
    }

    float* feats = features(a, pcm, n, &T0);
    double t1 = now_ms();
    st->features_ms = t1 - t0;
    if (!feats) {
        return 0;
    }

    tap(a, "features", feats, T0, a->n_mels);
    if (cancel && *cancel) {
        free(feats);
        return -1;
    }

    int T;
    float* x = subsample(a, feats, T0, &T);
    free(feats);
    double t2 = now_ms();
    st->subsample_ms = t2 - t1;
    tap(a, "subsample", x, T, a->d);
    if (a->xscale) {
        float sc = sqrtf((float)a->d);
        for (size_t i = 0; i < (size_t)T * a->d; i++) {
            x[i] *= sc;
        }
    }

    int d = a->d, big = a->ff > 3 * d ? a->ff : 3 * d;
    bufs_t b;
    b.n = malloc(sizeof(float) * (size_t)T * d);
    b.h = malloc(sizeof(float) * (size_t)T * big);
    b.o = malloc(sizeof(float) * (size_t)T * d);
    b.q = b.k = b.v = NULL;
    b.att = malloc(sizeof(float) * (size_t)T * d);
    b.g = malloc(sizeof(float) * (size_t)T * d);
    b.pe = malloc(sizeof(float) * (size_t)(2 * T - 1) * d);
    b.p = malloc(sizeof(float) * (size_t)(2 * T - 1) * d);
    b.s = malloc(sizeof(float) * (size_t)a->H * T);
    rel_pos_emb(T, d, b.pe);
    int stopped = 0;
    for (int i = 0; i < a->L && !stopped; i++) {
        if (cancel && *cancel) {
            stopped = 1;
            break;
        }

        conformer_layer(a, &a->layer[i], x, T, &b);
        char name[32];
        snprintf(name, sizeof name, "layer%d", i);
        tap(a, name, x, T, d);
    }
    if (stopped) {
        free(x);
        free(b.n);
        free(b.h);
        free(b.o);
        free(b.att);
        free(b.g);
        free(b.pe);
        free(b.p);
        free(b.s);
        return -1;
    }

    double t3 = now_ms();
    st->encoder_ms = t3 - t2;
    float* logits = malloc(sizeof(float) * (size_t)T * a->vocab);
    ax_linear(&a->ctc, a->ctc_b, x, T, logits, &a->wk);
    tap(a, "ctc_logits", logits, T, a->vocab);
    int* path = malloc(sizeof(int) * (size_t)(T > 0 ? T : 1));
    for (int t = 0; t < T; t++) {
        path[t] = argmax_first(logits + (size_t)t * a->vocab, a->vocab);
    }
    double t4 = now_ms();
    st->ctc_ms = t4 - t3;
    st->total_ms = t4 - t0;
    st->frames = T;
    free(logits);
    free(x);
    free(b.n);
    free(b.h);
    free(b.o);
    free(b.att);
    free(b.g);
    free(b.pe);
    free(b.p);
    free(b.s);
    *path_out = path;
    return T;
}

typedef struct
{
    float *k, *v;
    float* g;
    int hist;
    float *kb, *vb;
    size_t ring_bytes;
    int start, cap;
} lcache_t;

static float* ring_map(size_t bytes)
{
#ifndef __APPLE__
    (void)bytes;
    return NULL;
#else
    vm_address_t base = 0, mirror;
    vm_prot_t cur, max;
    if (vm_allocate(mach_task_self(), &base, 2 * bytes, VM_FLAGS_ANYWHERE) != KERN_SUCCESS) {
        return NULL;
    }

    mirror = base + bytes;
    if (vm_remap(mach_task_self(), &mirror, bytes, 0, VM_FLAGS_FIXED | VM_FLAGS_OVERWRITE, mach_task_self(), base,
                 FALSE, &cur, &max, VM_INHERIT_DEFAULT) != KERN_SUCCESS ||
        mirror != base + bytes) {
        vm_deallocate(mach_task_self(), base, 2 * bytes);
        return NULL;
    }
    volatile float *a = (volatile float*)base, *b = (volatile float*)mirror;
    a[0] = 1.0f;
    int ok = b[0] == 1.0f;
    a[0] = 0.0f;
    if (!ok) {
        vm_deallocate(mach_task_self(), base, 2 * bytes);
        return NULL;
    }

    return (float*)base;
#endif
}

static void ring_unmap(float* p, size_t bytes)
{
#ifdef __APPLE__
    vm_deallocate(mach_task_self(), (vm_address_t)p, 2 * bytes);
#else
    (void)p;
    (void)bytes;
#endif
}

static void lcache_alloc_kv(lcache_t* c, int rows, int d)
{
#ifdef __APPLE__
    size_t page = vm_page_size;
#else
    size_t page = (size_t)sysconf(_SC_PAGESIZE);
#endif
    size_t row = sizeof(float) * (size_t)d, unit = 1;
    while ((row * unit) % page) {
        unit++;
    }
    if (unit <= 64) {
        int cap = (int)(((size_t)rows + unit - 1) / unit * unit);
        size_t bytes = (size_t)cap * row;
        c->kb = ring_map(bytes);
        c->vb = c->kb ? ring_map(bytes) : NULL;
        if (c->vb) {
            c->ring_bytes = bytes;
            c->cap = cap;
            c->start = 0;
            c->k = c->kb;
            c->v = c->vb;
#ifdef AX_ATT_PROFILE
            static int said;
            if (!said++) {
                fprintf(stderr, "kv cache: rings of %d rows (%zu bytes, page %zu)\n", cap, bytes, page);
            }
#endif
            return;
        }

        if (c->kb) {
            ring_unmap(c->kb, bytes);
        }

        c->kb = NULL;
    }

    c->ring_bytes = 0;
#ifdef AX_ATT_PROFILE
    static int said_plain;
    if (!said_plain++) {
        fprintf(stderr, "kv cache: plain buffers (the ring was refused)\n");
    }
#endif
    c->k = malloc(row * (size_t)rows);
    c->v = malloc(row * (size_t)rows);
}

static void lcache_free(lcache_t* c)
{
    if (c->ring_bytes) {
        ring_unmap(c->kb, c->ring_bytes);
        ring_unmap(c->vb, c->ring_bytes);
    } else {
        free(c->k);
        free(c->v);
    }

    free(c->g);
}

struct stream_spare
{
    lcache_t* lc;
    bufs_t b;
};

static void stream_bufs_free(lcache_t* lc, bufs_t* b, int L)
{
    for (int i = 0; i < L; i++) {
        lcache_free(&lc[i]);
    }
    free(lc);
    free(b->n);
    free(b->h);
    free(b->o);
    free(b->att);
    free(b->s);
}

static void stream_spare_free(axasr* a)
{
    struct stream_spare* sp = a->spare;
    if (sp && __sync_bool_compare_and_swap(&a->spare, sp, NULL)) {
        stream_bufs_free(sp->lc, &sp->b, a->L);
        free(sp);
    }
}

struct axasr_stream
{
    axasr* a;
    float* pcm;
    int npcm, cappcm;
    float* feat;
    int nfeat, capfeat;
    int chunk, keep, nc;
    int e_done;
    lcache_t* lc;
    bufs_t b;
    int prev;
    char* text;
    size_t len, cap;
    double feed_ms;
    float* tap_logits;
    int borrowed_pcm;
    char* peek_text;
    int peek_npcm;
    norm_sums ns;
    int nnorm;
};

typedef struct
{
    const axasr* a;
    const layer_t* l;
    const bufs_t* b;
    const lcache_t* c;
    const float* ptab;
    const float* ptabp;
    int n, nc, chunk;
} satt_ctx;

static void attention_stream_heads(void* arg, int begin, int end)
{
    satt_ctx* c = arg;
    int d = c->a->d, dk = d / c->a->H, n = c->n, nc = c->nc, nk = nc + n;
    const bufs_t* b = c->b;
#ifdef AX_A5_KERNELS
    if (dk % 8 == 0) {
        int slot;
        float* work = att_work_get(att_work_floats(dk, nk, nk + AQ), &slot);
        for (int h = begin; h < end; h++) {
            for (int s0 = 0; s0 < n; s0 += AQ) {
                int nq = n - s0 < AQ ? n - s0 : AQ;
                att_blk jb = {nq,
                              nk,
                              dk,
                              b->q + (size_t)s0 * b->qs + h * dk,
                              b->qs,
                              c->c->k + h * dk,
                              d,
                              c->c->v + h * dk,
                              d,
                              c->ptab ? c->ptab + h * dk : NULL,
                              d,
                              s0 + nc + c->chunk - 1,
                              1,
                              -1,
                              c->l->pbu + h * dk,
                              c->l->pbv + h * dk,
                              1.0f / sqrtf((float)dk),
                              b->att + (size_t)s0 * d + h * dk,
                              d,
                              NULL,
                              c->ptabp ? c->ptabp + (size_t)h * c->a->ptab_p4 * 4 * dk : NULL};
                attend_block(&jb, work);
            }
        }
        att_work_put(slot);
        return;
    }
#endif
    float scale = 1.0f / sqrtf((float)dk);
    float* s = b->s + (size_t)begin * nk;
    for (int h = begin; h < end; h++, s += nk) {
        for (int r = 0; r < n; r++) {
            const float* qi = b->q + (size_t)r * b->qs + h * dk;
            float qu[256], qv[256];
            for (int e = 0; e < dk; e++) {
                qu[e] = qi[e] + c->l->pbu[h * dk + e];
                qv[e] = qi[e] + c->l->pbv[h * dk + e];
            }
            float mx = -1e30f;
            for (int j = 0; j < nk; j++) {
                const float* kj = c->c->k + (size_t)j * d + h * dk;
                const float* pj = c->ptab + (size_t)(r + nc - j + c->chunk - 1) * d + h * dk;
                float ac = 0, bd = 0;
                for (int e = 0; e < dk; e++) {
                    ac += qu[e] * kj[e];
                    bd += qv[e] * pj[e];
                }
                s[j] = (ac + bd) * scale;
                if (s[j] > mx) {
                    mx = s[j];
                }
            }
            float sum = 0;
            for (int j = 0; j < nk; j++) {
                s[j] = expf(s[j] - mx);
                sum += s[j];
            }
            float inv = 1.0f / sum;
            float* out = b->att + (size_t)r * d + h * dk;
            for (int e = 0; e < dk; e++) {
                out[e] = 0;
            }
            for (int j = 0; j < nk; j++) {
                const float* vj = c->c->v + (size_t)j * d + h * dk;
                float w = s[j] * inv;
                for (int e = 0; e < dk; e++) {
                    out[e] += w * vj[e];
                }
            }
        }
    }
}

static void conformer_layer_stream(axasr* a, const layer_t* l, lcache_t* c, const float* ptab, const float* ptabp,
                                   float* x, int n, int nc, int chunk, bufs_t* b)
{
    int d = a->d, K = a->K;
    ax_layernorm(x, n, d, l->ln_g[LN_FF1], l->ln_b[LN_FF1], b->n);
    ffn(a, &l->ff1a, l->ff1a_b, &l->ff1b, l->ff1b_b, b->n, n, b, b->o);
    ax_axpy(x, b->o, n * d, 0.5f);
    ax_layernorm(x, n, d, l->ln_g[LN_ATT], l->ln_b[LN_ATT], b->n);
    ax_linear(&l->qkv, l->qkv_b, b->n, n, b->h, &a->wk);
#ifdef AX_ATT_PROFILE
    double tkv = ax_now_ms();
#endif
    for (int r = 0; r < n; r++) {
        memcpy(c->k + (size_t)(nc + r) * d, b->h + (size_t)r * 3 * d + d, sizeof(float) * d);
        memcpy(c->v + (size_t)(nc + r) * d, b->h + (size_t)r * 3 * d + 2 * d, sizeof(float) * d);
    }
#ifdef AX_ATT_PROFILE
    ax_prof.oth[1] += ax_now_ms() - tkv;
#endif
    b->q = b->h;
    b->qs = 3 * d;
    satt_ctx ac = {a, l, b, c, ptab, ptabp, n, nc, chunk};
    double ta = ax_now_ms();
    ax_parallel(a->wk.threads, a->H, attention_stream_heads, &ac);
    ax_prof.attention += ax_now_ms() - ta;
    ax_linear(&l->o, l->o_b, b->att, n, b->o, &a->wk);
    ax_axpy(x, b->o, n * d, 1.0f);
    ax_layernorm(x, n, d, l->ln_g[LN_CONV], l->ln_b[LN_CONV], b->n);
    ax_linear(&l->pw1, l->pw1_b, b->n, n, b->h, &a->wk);
    double tc = ax_now_ms();
    int H = a->conv_causal ? K - 1 : (K - 1) / 2;
    float* g = c->g + (size_t)H * d;
    ax_glu(b->h, n, d, g, a->hard_act);
    int first_valid = H - c->hist;
    dw_ctx dc = {l, b->n, c->g, d, K, 0, first_valid, H + n, 0};
    ax_parallel(a->wk.threads, n, dw_frames, &dc);
    memmove(c->g, c->g + (size_t)n * d, sizeof(float) * (size_t)H * d);
    c->hist = c->hist + n > H ? H : c->hist + n;
    if (a->conv_ln) {
        ax_layernorm(b->n, n, d, l->cn_g, l->cn_b, b->n);
    }

    ax_swish(b->n, n * d, a->hard_act);
    ax_prof.conv += ax_now_ms() - tc;
    ax_linear(&l->pw2, l->pw2_b, b->n, n, b->o, &a->wk);
    ax_axpy(x, b->o, n * d, 1.0f);
    ax_layernorm(x, n, d, l->ln_g[LN_FF2], l->ln_b[LN_FF2], b->n);
    ffn(a, &l->ff2a, l->ff2a_b, &l->ff2b, l->ff2b_b, b->n, n, b, b->o);
    ax_axpy(x, b->o, n * d, 0.5f);
    ax_layernorm(x, n, d, l->ln_g[LN_OUT], l->ln_b[LN_OUT], x);
}

static void stream_text(axasr_stream* s, const float* logits, int n)
{
    axasr* a = s->a;
    for (int t = 0; t < n; t++) {
        const float* lt = logits + (size_t)t * a->vocab;
        int best = argmax_first(lt, a->vocab);
        if (best != s->prev && best != a->blank && best < a->ntok) {
            const char* tk = a->tok[best];
            size_t tl = strlen(tk);
            if (s->len + tl + 4 > s->cap) {
                s->cap = (s->len + tl + 4) * 2;
                s->text = realloc(s->text, s->cap);
            }

            memcpy(s->text + s->len, tk, tl);
            s->len += tl;
        }

        s->prev = best;
    }
}

static void stream_chunk(axasr_stream* s, int n, int n1, int n2)
{
    axasr* a = s->a;
    int d = a->d, e0 = s->e_done;
#ifdef AX_ATT_PROFILE
    double tch = ax_now_ms();
#endif
    float* x = malloc(sizeof(float) * (size_t)n * d);
    subsample_rows(a, s->feat, 0, a->norm_chunked ? s->nnorm : s->nfeat, n1, n2, e0, e0 + n, x);
#ifdef AX_ATT_PROFILE
    double txs = ax_now_ms();
#endif
    if (a->xscale) {
        float sc = sqrtf((float)d);
        for (size_t i = 0; i < (size_t)n * d; i++) {
            x[i] *= sc;
        }
    }
#ifdef AX_ATT_PROFILE
    ax_prof.oth[2] += ax_now_ms() - txs;
#endif
    for (int i = 0; i < a->L; i++) {
        conformer_layer_stream(a, &a->layer[i], &s->lc[i], a->ptab[i], a->ptabp ? a->ptabp[i] : NULL, x, n, s->nc,
                               s->chunk, &s->b);
    }
    float* logits = malloc(sizeof(float) * (size_t)n * a->vocab);
    ax_linear(&a->ctc, a->ctc_b, x, n, logits, &a->wk);
#ifdef AX_ATT_PROFILE
    double ttx = ax_now_ms();
#endif
    stream_text(s, logits, n);
#ifdef AX_ATT_PROFILE
    ax_prof.oth[3] += ax_now_ms() - ttx;
#endif
    if (a->tapdir[0]) {
        s->tap_logits = realloc(s->tap_logits, sizeof(float) * (size_t)(e0 + n) * a->vocab);
        memcpy(s->tap_logits + (size_t)e0 * a->vocab, logits, sizeof(float) * (size_t)n * a->vocab);
    }

    free(logits);
    free(x);
    int total = s->nc + n, drop = total > s->keep ? total - s->keep : 0;
#ifdef AX_ATT_PROFILE
    double tmv = ax_now_ms();
#endif
    if (drop) {
        for (int i = 0; i < a->L; i++) {
            lcache_t* c = &s->lc[i];
            if (c->ring_bytes) {
                c->start += drop;
                if (c->start >= c->cap) {
                    c->start -= c->cap;
                }

                c->k = c->kb + (size_t)c->start * d;
                c->v = c->vb + (size_t)c->start * d;
                continue;
            }

            memmove(c->k, c->k + (size_t)drop * d, sizeof(float) * (size_t)(total - drop) * d);
            memmove(c->v, c->v + (size_t)drop * d, sizeof(float) * (size_t)(total - drop) * d);
        }
    }
#ifdef AX_ATT_PROFILE
    ax_prof.oth[1] += ax_now_ms() - tmv;
    ax_prof.oth[4] += ax_now_ms() - tch;
#endif
    s->nc = total - drop;
    s->e_done += n;
}

static void stream_release(axasr_stream* s)
{
    axasr* a = s->a;
    if (s->lc && s->lc[0].ring_bytes) {
        struct stream_spare* sp = malloc(sizeof *sp);
        if (sp) {
            sp->lc = s->lc;
            sp->b = s->b;
            if (__sync_bool_compare_and_swap(&a->spare, NULL, sp)) {
                s->lc = NULL;
                return;
            }

            free(sp);
        }
    }

    if (s->lc) {
        stream_bufs_free(s->lc, &s->b, a->L);
    }

    s->lc = NULL;
}

axasr_stream* axasr_stream_begin(axasr* a)
{
    if (!axasr_can_stream(a)) {
        return NULL;
    }

    axasr_stream* s = calloc(1, sizeof *s);
    s->a = a;
    s->chunk = a->att_right + 1;
    s->keep = a->att_left / s->chunk * s->chunk;
    int d = a->d, rows = s->keep + 2 * s->chunk - 1;
    if (!a->ptab) {
        a->ptab = calloc((size_t)a->L, sizeof(float*));
        a->ptab_rows = rows;
        float* pe = malloc(sizeof(float) * (size_t)rows * d);
        float c = (float)(-(log(10000.0) / d));
        for (int m = 0; m < rows; m++) {
            float pos = (float)(m - (s->chunk - 1));
            for (int i = 0; i < d / 2; i++) {
                float div = expf((float)(2 * i) * c);
                pe[(size_t)m * d + 2 * i] = sinf(pos * div);
                pe[(size_t)m * d + 2 * i + 1] = cosf(pos * div);
            }
        }
        for (int i = 0; i < a->L; i++) {
            a->ptab[i] = malloc(sizeof(float) * (size_t)rows * d);
            ax_linear(&a->layer[i].pos, NULL, pe, rows, a->ptab[i], &a->wk);
        }
#ifdef AX_A5_KERNELS
        int dk = d / a->H;
        if (dk % 8 == 0) {
            a->ptab_p4 = (rows + 3) / 4;
            a->ptabp = calloc((size_t)a->L, sizeof(float*));
            for (int i = 0; i < a->L; i++) {
                a->ptabp[i] = calloc((size_t)a->H * a->ptab_p4 * 4 * dk, sizeof(float));
                for (int h = 0; h < a->H; h++) {
                    pack_panels4(a->ptab[i] + h * dk, rows, d, dk, a->ptabp[i] + (size_t)h * a->ptab_p4 * 4 * dk);
                }
                free(a->ptab[i]);
                a->ptab[i] = NULL;
            }
        }
#endif
        free(pe);
    }

    int n = s->chunk, big = a->ff > 3 * d ? a->ff : 3 * d, nk = s->keep + s->chunk;
    struct stream_spare* sp = a->spare;
    if (sp && __sync_bool_compare_and_swap(&a->spare, sp, NULL)) {
        s->lc = sp->lc;
        s->b = sp->b;
        free(sp);
        for (int i = 0; i < a->L; i++) {
            lcache_t* c = &s->lc[i];
            c->start = 0;
            c->k = c->kb;
            c->v = c->vb;
            c->hist = 0;
            memset(c->g, 0, sizeof(float) * (size_t)(a->K - 1 + s->chunk) * d);
        }
    } else {
        s->lc = calloc((size_t)a->L, sizeof *s->lc);
        for (int i = 0; i < a->L; i++) {
            lcache_alloc_kv(&s->lc[i], s->keep + s->chunk, d);
            s->lc[i].g = calloc((size_t)(a->K - 1 + s->chunk) * d, sizeof(float));
        }
        s->b.n = malloc(sizeof(float) * (size_t)n * d);
        s->b.h = malloc(sizeof(float) * (size_t)n * big);
        s->b.o = malloc(sizeof(float) * (size_t)n * d);
        s->b.att = malloc(sizeof(float) * (size_t)n * d);
        s->b.s = malloc(sizeof(float) * (size_t)a->H * nk);
    }

    s->b.q = NULL;
    s->prev = -1;
    s->cap = 64;
    s->text = malloc(s->cap);
    return s;
}

static int stage_rows(const axasr* a, int n)
{
    return n <= 0 ? 0 : a->causal_sub ? (n + 1) / 2 : n / 2;
}

void axasr_stream_feed(axasr_stream* s, const float* pcm, int n)
{
    axasr* a = s->a;
    double t0 = ax_now_ms();
    if (s->npcm + n > s->cappcm) {
        s->cappcm = (s->npcm + n) * 2 + 16000;
        s->pcm = realloc(s->pcm, sizeof(float) * (size_t)s->cappcm);
    }

    memcpy(s->pcm + s->npcm, pcm, sizeof(float) * (size_t)n);
    s->npcm += n;
    int ready = s->npcm >= a->n_fft / 2 ? (s->npcm - a->n_fft / 2) / a->hop + 1 : 0;
    if (ready > s->npcm / a->hop) {
        ready = s->npcm / a->hop;
    }

    if (ready > s->capfeat) {
        s->capfeat = ready * 2 + 100;
        s->feat = realloc(s->feat, sizeof(float) * (size_t)s->capfeat * a->n_mels);
    }

    for (; s->nfeat < ready; s->nfeat++) {
        feature_frame(a, s->pcm, s->npcm, s->nfeat, s->feat + (size_t)s->nfeat * a->n_mels);
    }
    int usable = s->nfeat;
    if (a->norm_chunked) {
        int C = norm_chunk_frames(a);
        while (s->nfeat - s->nnorm >= C) {
            norm_sums_add(&s->ns, s->feat, s->nnorm, s->nnorm + C, a->n_mels);
            norm_apply(&s->ns, s->feat, s->nnorm, s->nnorm + C, a->n_mels);
            s->nnorm += C;
        }
        usable = s->nnorm;
    }

    int n1 = stage_rows(a, usable), n2 = stage_rows(a, n1), n3 = stage_rows(a, n2);
    while (n3 - s->e_done >= s->chunk) {
        stream_chunk(s, s->chunk, n1, n2);
    }
    s->feed_ms += ax_now_ms() - t0;
}

char* axasr_stream_finish(axasr_stream* s, axasr_stats* st)
{
    axasr* a = s->a;
    double t0 = ax_now_ms();
    if (s->peek_text && s->peek_npcm == s->npcm) {
        char* text = s->peek_text;
        s->peek_text = NULL;
        if (st) {
            memset(st, 0, sizeof *st);
            st->total_ms = ax_now_ms() - t0;
            st->encoder_ms = s->feed_ms;
            st->frames = s->e_done;
        }

        free(s->text);
        s->text = NULL;
        stream_release(s);
        free(s->pcm);
        free(s->feat);
        free(s->tap_logits);
        free(s);
        return text;
    }

    int F = s->npcm / a->hop;
    if (F > s->capfeat) {
        s->capfeat = F;
        s->feat = realloc(s->feat, sizeof(float) * (size_t)s->capfeat * a->n_mels);
    }

    for (; s->nfeat < F; s->nfeat++) {
        feature_frame(a, s->pcm, s->npcm, s->nfeat, s->feat + (size_t)s->nfeat * a->n_mels);
    }
    if (a->norm_chunked && F >= 2) {
        for (int C = norm_chunk_frames(a); s->nnorm < F;) {
            int f1 = s->nnorm + C < F ? s->nnorm + C : F;
            norm_sums_add(&s->ns, s->feat, s->nnorm, f1, a->n_mels);
            norm_apply(&s->ns, s->feat, s->nnorm, f1, a->n_mels);
            s->nnorm = f1;
        }
    }

    if (F >= 2) {
        int cs = a->causal_sub, n1 = conv_out(F, cs), n2 = conv_out(n1, cs), n3 = conv_out(n2, cs);
        while (s->e_done < n3) {
            int n = n3 - s->e_done < s->chunk ? n3 - s->e_done : s->chunk;
            stream_chunk(s, n, n1, n2);
        }
    }

    s->text[s->len] = 0;
    char* w = s->text;
    for (const char* r = s->text; *r;) {
        if ((unsigned char)r[0] == 0xE2 && (unsigned char)r[1] == 0x96 && (unsigned char)r[2] == 0x81) {
            if (w != s->text) {
                *w++ = ' ';
            }

            r += 3;
        } else {
            *w++ = *r++;
        }
    }
    *w = 0;
    if (st) {
        memset(st, 0, sizeof *st);
        st->total_ms = ax_now_ms() - t0;
        st->encoder_ms = s->feed_ms;
        st->frames = s->e_done;
    }

    if (s->tap_logits) {
        tap(a, "ctc_logits", s->tap_logits, s->e_done, a->vocab);
    }

    free(s->tap_logits);
    char* text = s->text;
    stream_release(s);
    if (!s->borrowed_pcm) {
        free(s->pcm);
    }

    free(s->feat);
    free(s->peek_text);
    free(s);
    return text;
}

void axasr_stream_free(axasr_stream* s)
{
    if (!s) {
        return;
    }

    stream_release(s);
    if (!s->borrowed_pcm) {
        free(s->pcm);
    }

    free(s->feat);
    free(s->text);
    free(s->tap_logits);
    free(s->peek_text);
    free(s);
}

char* axasr_stream_peek(axasr_stream* s, axasr_stats* st)
{
    axasr* a = s->a;
    int d = a->d, n = s->chunk, big = a->ff > 3 * d ? a->ff : 3 * d, nk = s->keep + s->chunk;
    axasr_stream* t = malloc(sizeof *t);
    *t = *s;
    t->borrowed_pcm = 1;
    t->peek_text = NULL;
    t->tap_logits = NULL;
    t->feat = malloc(sizeof(float) * (size_t)(s->capfeat > 0 ? s->capfeat : 1) * a->n_mels);
    memcpy(t->feat, s->feat, sizeof(float) * (size_t)s->nfeat * a->n_mels);
    t->lc = calloc((size_t)a->L, sizeof *t->lc);
    for (int i = 0; i < a->L; i++) {
        size_t kv = sizeof(float) * (size_t)(s->keep + s->chunk) * d,
               g = sizeof(float) * (size_t)(a->K - 1 + s->chunk) * d;
        t->lc[i].k = malloc(kv);
        memcpy(t->lc[i].k, s->lc[i].k, kv);
        t->lc[i].v = malloc(kv);
        memcpy(t->lc[i].v, s->lc[i].v, kv);
        t->lc[i].g = malloc(g);
        memcpy(t->lc[i].g, s->lc[i].g, g);
        t->lc[i].hist = s->lc[i].hist;
    }
    t->b.n = malloc(sizeof(float) * (size_t)n * d);
    t->b.h = malloc(sizeof(float) * (size_t)n * big);
    t->b.o = malloc(sizeof(float) * (size_t)n * d);
    t->b.q = NULL;
    t->b.att = malloc(sizeof(float) * (size_t)n * d);
    t->b.s = malloc(sizeof(float) * (size_t)a->H * nk);
    t->text = malloc(s->cap);
    memcpy(t->text, s->text, s->len);
    char* text = axasr_stream_finish(t, st);
    free(s->peek_text);
    s->peek_text = strdup(text);
    s->peek_npcm = s->npcm;
    return text;
}

void axasr_bench_gemm(axasr* a, int frames, int reps)
{
    const layer_t* l = &a->layer[0];
    const ax_mat* ms[4] = {&l->ff1a, &l->ff1b, &l->qkv, &l->o};
    const char* names[4] = {"ff up", "ff down", "qkv", "out"};
    for (int i = 0; i < 4; i++) {
        const ax_mat* m = ms[i];
        float *x = malloc(sizeof(float) * (size_t)frames * m->cols),
              *y = malloc(sizeof(float) * (size_t)frames * m->rows);
        for (int k = 0; k < frames * m->cols; k++) {
            x[k] = (float)((k * 2654435761u) % 2001) / 1000.0f - 1.0f;
        }
        ax_linear(m, NULL, x, frames, y, &a->wk);
        double best = 1e30;
        for (int r = 0; r < 3; r++) {
            double t0 = ax_now_ms();
            for (int k = 0; k < reps; k++) {
                ax_linear(m, NULL, x, frames, y, &a->wk);
            }
            double ms_ = (ax_now_ms() - t0) / reps;
            if (ms_ < best) {
                best = ms_;
            }
        }
        fprintf(stderr, "%-8s %5d x %5d x %3d: %.3f ms  %.2f GOPS (quantize + gemm + epilogue)\n", names[i], m->rows,
                m->cols, frames, best, 2.0 * m->rows * m->cols * frames / (best * 1e6));
        free(x);
        free(y);
    }
}
