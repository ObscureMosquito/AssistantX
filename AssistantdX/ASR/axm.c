#include "axm.h"

#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <stdio.h>
#include <unistd.h>

#define AXM_ENTRY 120

static uint32_t rd32(const uint8_t* p)
{
    uint32_t v;
    memcpy(&v, p, 4);
    return v;
}
static uint64_t rd64(const uint8_t* p)
{
    uint64_t v;
    memcpy(&v, p, 8);
    return v;
}

int axm_open(axm_file* f, const char* path, const char** err)
{
    memset(f, 0, sizeof *f);
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        *err = "can't open the model file";
        return -1;
    }

    struct stat st;
    if (fstat(fd, &st) != 0 || st.st_size < 16) {
        close(fd);
        *err = "model file too small";
        return -1;
    }

    void* map = mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_SHARED, fd, 0);
    close(fd);
    if (map == MAP_FAILED) {
        *err = "can't map the model file";
        return -1;
    }

    const uint8_t* b = map;
    uint32_t version = memcmp(b, "AXASRM2\0", 8) == 0 ? 2 : memcmp(b, "AXASRM1\0", 8) == 0 ? 1 : 0;
    if (!version) {
        munmap(map, (size_t)st.st_size);
        *err = "not an .axm file";
        return -1;
    }

    uint32_t n = rd32(b + 8);
    if (16 + (uint64_t)n * AXM_ENTRY > (uint64_t)st.st_size) {
        munmap(map, (size_t)st.st_size);
        *err = "truncated directory";
        return -1;
    }

    f->map = map;
    f->size = (size_t)st.st_size;
    f->version = version;
    f->checksum = version == 2 ? rd32(b + 12) : 0;
    f->n = n;
    f->t = calloc(n, sizeof *f->t);
    for (uint32_t i = 0; i < n; i++) {
        const uint8_t* e = b + 16 + (size_t)i * AXM_ENTRY;
        axm_tensor* t = &f->t[i];
        memcpy(t->name, e, 80);
        t->name[79] = 0;
        t->dtype = rd32(e + 80);
        t->ndim = rd32(e + 84);
        for (int d = 0; d < 4; d++) {
            t->shape[d] = rd32(e + 88 + 4 * d);
        }
        uint64_t off = rd64(e + 104);
        t->nbytes = rd64(e + 112);
        if (off + t->nbytes > f->size) {
            axm_close(f);
            *err = "tensor outside the file";
            return -1;
        }

        t->data = b + off;
    }
    const axm_tensor* c = axm_get(f, "config");
    f->config = calloc(1, c ? (size_t)c->nbytes + 1 : 1);
    if (c) {
        memcpy(f->config, c->data, (size_t)c->nbytes);
    }

    return 0;
}

void axm_advise_willneed(const axm_file* f)
{
    if (f->map) {
        madvise(f->map, f->size, MADV_WILLNEED);
    }
}

void axm_touch(const axm_file* f)
{
    axm_advise_willneed(f);
    volatile unsigned char sink = 0;
    const volatile unsigned char* p = f->map;
    long page = sysconf(_SC_PAGESIZE);
    if (page <= 0) {
        page = 4096;
    }

    for (size_t i = 0; i < f->size; i += (size_t)page) {
        sink ^= p[i];
    }
    (void)sink;
}

void axm_close(axm_file* f)
{
    if (f->map) {
        munmap(f->map, f->size);
    }

    free(f->t);
    free(f->config);
    memset(f, 0, sizeof *f);
}

const axm_tensor* axm_get(const axm_file* f, const char* name)
{
    for (uint32_t i = 0; i < f->n; i++) {
        if (strcmp(f->t[i].name, name) == 0) {
            return &f->t[i];
        }
    }
    return NULL;
}

const char* axm_config_str(const axm_file* f, const char* key, char* buf, size_t n)
{
    size_t kl = strlen(key);
    for (const char* p = f->config; p && *p;) {
        const char* nl = strchr(p, '\n');
        if (strncmp(p, key, kl) == 0 && p[kl] == '=') {
            const char* v = p + kl + 1;
            size_t len = nl ? (size_t)(nl - v) : strlen(v);
            if (len >= n) {
                len = n - 1;
            }

            memcpy(buf, v, len);
            buf[len] = 0;
            return buf;
        }

        if (!nl) {
            break;
        }

        p = nl + 1;
    }
    return NULL;
}

uint32_t axm_crc32(uint32_t crc, const void* data, size_t n)
{
    static uint32_t table[256];
    static int ready;
    if (!ready) {
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i;
            for (int k = 0; k < 8; k++) {
                c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            }
            table[i] = c;
        }
        ready = 1;
    }

    const uint8_t* p = data;
    crc = ~crc;
    while (n--) {
        crc = table[(crc ^ *p++) & 0xff] ^ (crc >> 8);
    }
    return ~crc;
}

int axm_checksum_ok(const axm_file* f)
{
    if (f->version != 2 || f->size < 16) {
        return 0;
    }

    return axm_crc32(0, (const uint8_t*)f->map + 16, f->size - 16) == f->checksum;
}

int axm_config_int(const axm_file* f, const char* key, int def)
{
    size_t kl = strlen(key);
    for (const char* p = f->config; p && *p;) {
        const char* nl = strchr(p, '\n');
        if (strncmp(p, key, kl) == 0 && p[kl] == '=') {
            return atoi(p + kl + 1);
        }

        if (!nl) {
            break;
        }

        p = nl + 1;
    }
    return def;
}

typedef struct
{
    const axm_file* f;
    char* why;
    size_t n;
    int bad;
} axm_checker;

static void axm_problem(axm_checker* c, const char* what, const char* name)
{
    if (!c->bad) {
        snprintf(c->why, c->n, "%s %s", what, name);
    }

    c->bad = 1;
}

static void axm_need_vec(axm_checker* c, const char* name, uint64_t count)
{
    const axm_tensor* t = axm_get(c->f, name);
    if (!t || t->dtype != AXM_F32) {
        axm_problem(c, "missing", name);
    } else if (t->nbytes != count * 4) {
        axm_problem(c, "wrong size:", name);
    }
}

static uint64_t axm_mat_bytes(uint32_t dtype, uint64_t rows, uint64_t cols)
{
    uint64_t r3 = (rows + 2) / 3 * 3, kp = (cols + 31) / 32 * 32;
    switch (dtype) {
    case AXM_F32:
        return rows * cols * 4;
    case AXM_I8P3:
        return r3 * kp + 256;
    case AXM_I4P3:
        return r3 * kp / 2 + 256;
    default:
        return 0;
    }
}

static void axm_need_mat(axm_checker* c, const char* name, uint64_t rows, uint64_t cols)
{
    const axm_tensor* t = axm_get(c->f, name);
    if (!t || t->ndim != 2) {
        axm_problem(c, "missing", name);
        return;
    }

    uint64_t want = axm_mat_bytes(t->dtype, rows, cols);
    if (t->shape[0] != rows || t->shape[1] != cols || !want || t->nbytes != want) {
        axm_problem(c, "wrong size:", name);
        return;
    }

    if (t->dtype == AXM_I8P3 || t->dtype == AXM_I4P3) {
        char sn[100];
        snprintf(sn, sizeof sn, "%s.scale", name);
        axm_need_vec(c, sn, rows);
    }
}

int axm_check(const axm_file* f, char* why, size_t n)
{
    axm_checker c = {f, why, n, 0};
    int L = axm_config_int(f, "n_layers", 0), d = axm_config_int(f, "d_model", 0);
    int H = axm_config_int(f, "n_heads", 0), ff = axm_config_int(f, "ff_dim", 0);
    int K = axm_config_int(f, "conv_kernel", 0), C = axm_config_int(f, "sub_channels", 0);
    int M = axm_config_int(f, "n_mels", 80), V = axm_config_int(f, "vocab", 0);
    int blank = axm_config_int(f, "blank", V - 1), nfft = axm_config_int(f, "n_fft", 512);
    int win = axm_config_int(f, "win", 400), hop = axm_config_int(f, "hop", 160);
    if (!(L > 0 && L <= 64 && H > 0 && d > 0 && d <= 4096 && d % H == 0 && ff > 0 && ff <= 16384 && K > 0 && K <= 63 &&
          (K & 1) && C > 0 && C <= 1024 && M > 0 && M <= 128 && V >= 2 && V <= 65536 && blank >= 0 && blank < V &&
          nfft == 512 && win > 0 && win <= nfft && hop > 0)) {
        snprintf(why, n, "unsupported model config");
        return -1;
    }
    int f3 = M;
    for (int s = 0; s < 3; s++) {
        f3 = (f3 - 1) / 2 + 1;
    }
    char nm[128];
    axm_need_vec(&c, "preprocessor.featurizer.window", (uint64_t)win);
    if (axm_config_int(f, "normalize_fixed", 0)) {
        axm_need_vec(&c, "preprocessor.featurizer.mean", (uint64_t)M);
        axm_need_vec(&c, "preprocessor.featurizer.std", (uint64_t)M);
    }

    axm_need_vec(&c, "preprocessor.featurizer.fb", (uint64_t)M * (nfft / 2 + 1));
    static const char *dw[3] = {"0", "2", "5"}, *pw[2] = {"3", "6"};
    for (int i = 0; i < 3; i++) {
        snprintf(nm, sizeof nm, "encoder.pre_encode.conv.%s.weight", dw[i]);
        axm_need_vec(&c, nm, 9 * (uint64_t)C);
        snprintf(nm, sizeof nm, "encoder.pre_encode.conv.%s.bias", dw[i]);
        axm_need_vec(&c, nm, (uint64_t)C);
    }
    for (int i = 0; i < 2; i++) {
        snprintf(nm, sizeof nm, "encoder.pre_encode.conv.%s.weight", pw[i]);
        axm_need_mat(&c, nm, (uint64_t)C, (uint64_t)C);
        snprintf(nm, sizeof nm, "encoder.pre_encode.conv.%s.bias", pw[i]);
        axm_need_vec(&c, nm, (uint64_t)C);
    }
    axm_need_mat(&c, "encoder.pre_encode.out.weight", (uint64_t)d, (uint64_t)C * f3);
    axm_need_vec(&c, "encoder.pre_encode.out.bias", (uint64_t)d);
    static const char* norms[5] = {"norm_feed_forward1", "norm_self_att", "norm_conv", "norm_feed_forward2",
                                   "norm_out"};
    static const char* ffs[2] = {"feed_forward1", "feed_forward2"};
    int conv_ln = axm_config_int(f, "conv_layer_norm", 0);
    uint64_t D = (uint64_t)d, F = (uint64_t)ff;
    for (int l = 0; l < L && !c.bad; l++) {
#define VEC(fmt, count)                                                                                                \
    do {                                                                                                               \
        snprintf(nm, sizeof nm, "encoder.layers.%d." fmt, l);                                                          \
        axm_need_vec(&c, nm, count);                                                                                   \
    } while (0)
#define MAT(fmt, rows, cols)                                                                                           \
    do {                                                                                                               \
        snprintf(nm, sizeof nm, "encoder.layers.%d." fmt, l);                                                          \
        axm_need_mat(&c, nm, rows, cols);                                                                              \
    } while (0)
        for (int j = 0; j < 5; j++) {
            snprintf(nm, sizeof nm, "encoder.layers.%d.%s.weight", l, norms[j]);
            axm_need_vec(&c, nm, D);
            snprintf(nm, sizeof nm, "encoder.layers.%d.%s.bias", l, norms[j]);
            axm_need_vec(&c, nm, D);
        }
        for (int j = 0; j < 2; j++) {
            snprintf(nm, sizeof nm, "encoder.layers.%d.%s.linear1.weight", l, ffs[j]);
            axm_need_mat(&c, nm, F, D);
            snprintf(nm, sizeof nm, "encoder.layers.%d.%s.linear1.bias", l, ffs[j]);
            axm_need_vec(&c, nm, F);
            snprintf(nm, sizeof nm, "encoder.layers.%d.%s.linear2.weight", l, ffs[j]);
            axm_need_mat(&c, nm, D, F);
            snprintf(nm, sizeof nm, "encoder.layers.%d.%s.linear2.bias", l, ffs[j]);
            axm_need_vec(&c, nm, D);
        }
        MAT("self_attn.linear_qkv.weight", 3 * D, D);
        VEC("self_attn.linear_qkv.bias", 3 * D);
        MAT("self_attn.linear_out.weight", D, D);
        VEC("self_attn.linear_out.bias", D);
        MAT("self_attn.linear_pos.weight", D, D);
        VEC("self_attn.pos_bias_u", D);
        VEC("self_attn.pos_bias_v", D);
        MAT("conv.pointwise_conv1.weight", 2 * D, D);
        VEC("conv.pointwise_conv1.bias", 2 * D);
        MAT("conv.pointwise_conv2.weight", D, D);
        VEC("conv.pointwise_conv2.bias", D);
        VEC("conv.depthwise_conv.weight", (uint64_t)K * D);
        VEC("conv.depthwise_conv.bias", D);
        if (conv_ln) {
            VEC("conv.norm.weight", D);
            VEC("conv.norm.bias", D);
        }
#undef VEC
#undef MAT
    }
    axm_need_mat(&c, "ctc_decoder.decoder_layers.0.weight", (uint64_t)V, D);
    axm_need_vec(&c, "ctc_decoder.decoder_layers.0.bias", (uint64_t)V);
    if (!axm_get(f, "tokens")) {
        axm_problem(&c, "missing", "tokens");
    }

    return c.bad ? -1 : 0;
}
