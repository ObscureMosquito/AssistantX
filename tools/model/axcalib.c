#include <Accelerate/Accelerate.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "axasr.h"
#include "axm.h"
#include "ops.h"

typedef struct
{
    const ax_mat* W;
    char name[80];
    int k;
    double* h;
    float* tmp;
    long frames;
} slot;
static slot slots[1024];
static int nslots;
static axm_file file;

static slot* find(const ax_mat* W)
{
    for (int i = 0; i < nslots; i++) {
        if (slots[i].W == W) {
            return &slots[i];
        }
    }
    if (W->dtype != AXM_I8P3) {
        return NULL;
    }

    const char* name = NULL;
    for (uint32_t i = 0; i < file.n; i++) {
        const axm_tensor* t = &file.t[i];
        if (t->dtype != AXM_I8P3 || (int)t->shape[0] != W->rows || (int)t->shape[1] != W->cols) {
            continue;
        }

        if (memcmp(t->data, W->w, (size_t)t->nbytes) == 0) {
            name = t->name;
            break;
        }
    }
    if (!name) {
        fprintf(stderr, "axcalib: a %dx%d matrix has no name\n", W->rows, W->cols);
        exit(1);
    }

    if (nslots == 1024) {
        fprintf(stderr, "axcalib: too many matrices\n");
        exit(1);
    }

    slot* s = &slots[nslots++];
    memset(s, 0, sizeof *s);
    s->W = W;
    s->k = W->cols;
    snprintf(s->name, sizeof s->name, "%s", name);
    s->h = calloc((size_t)s->k * s->k, sizeof(double));
    s->tmp = malloc((size_t)s->k * s->k * sizeof(float));
    return s;
}

static void hook(const ax_mat* W, const float* x, int T)
{
    slot* s = find(W);
    if (!s) {
        return;
    }

    int k = s->k;
    cblas_ssyrk(CblasRowMajor, CblasUpper, CblasTrans, k, T, 1.0f, x, k, 0.0f, s->tmp, k);
    for (int i = 0; i < k; i++) {
        double* h = s->h + (size_t)i * k;
        const float* t = s->tmp + (size_t)i * k;
        for (int j = i; j < k; j++) {
            h[j] += t[j];
        }
    }
    s->frames += T;
}

static float* read_wav(const char* path, int* n)
{
    FILE* f = fopen(path, "rb");
    if (!f) {
        return NULL;
    }

    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    unsigned char* b = malloc((size_t)size);
    if (fread(b, 1, (size_t)size, f) != (size_t)size) {
        fclose(f);
        free(b);
        return NULL;
    }

    fclose(f);
    long p = 12, data = -1, dn = 0;
    while (p + 8 <= size) {
        uint32_t cs;
        memcpy(&cs, b + p + 4, 4);
        if (!memcmp(b + p, "data", 4)) {
            data = p + 8;
            dn = cs;
            break;
        }

        p += 8 + cs + (cs & 1);
    }
    if (data < 0) {
        free(b);
        return NULL;
    }

    if (data + dn > size) {
        dn = size - data;
    }

    *n = (int)(dn / 2);
    float* x = malloc(sizeof(float) * (size_t)(*n > 0 ? *n : 1));
    for (int i = 0; i < *n; i++) {
        int16_t v;
        memcpy(&v, b + data + 2 * i, 2);
        x[i] = v / 32768.0f;
    }
    free(b);
    return x;
}

int main(int argc, char** argv)
{
    const char *model = NULL, *out = NULL, *man = NULL;
    int part = 0, nparts = 1;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "-m") && i + 1 < argc) {
            man = argv[++i];
        } else if (!strcmp(argv[i], "-part") && i + 2 < argc) {
            part = atoi(argv[i + 1]);
            nparts = atoi(argv[i + 2]);
            i += 2;
        } else if (!model) {
            model = argv[i];
        } else {
            out = argv[i];
        }
    }
    if (!model || !out || !man) {
        fprintf(stderr, "usage: axcalib MODEL.axm OUTDIR -m MANIFEST [-part I N]\n");
        return 2;
    }

    const char* err = NULL;
    axasr* a = NULL;
    if (axm_open(&file, model, &err) || !(a = axasr_open(model, &err))) {
        fprintf(stderr, "axcalib: %s\n", err);
        return 1;
    }

    ax_calib_hook = hook;
    FILE* m = fopen(man, "r");
    if (!m) {
        perror(man);
        return 1;
    }

    char line[8192];
    long ln = 0, done = 0;
    while (fgets(line, sizeof line, m)) {
        if (line[0] == '#' || line[0] == '\n') {
            continue;
        }

        if (ln++ % nparts != part) {
            continue;
        }

        line[strcspn(line, "\t\n")] = 0;
        int n = 0;
        float* pcm = read_wav(line, &n);
        if (!pcm) {
            fprintf(stderr, "axcalib: can't read %s\n", line);
            continue;
        }

        free(axasr_transcribe(a, pcm, n, NULL));
        free(pcm);
        done++;
    }
    fclose(m);
    char p[2048];
    snprintf(p, sizeof p, "%s/index.tsv", out);
    FILE* ix = fopen(p, "w");
    if (!ix) {
        perror(p);
        return 1;
    }

    int written = 0;
    for (int i = 0; i < nslots; i++) {
        slot* s = &slots[i];
        int k = s->k;
        for (int r = 0; r < k; r++) {
            for (int c = 0; c < r; c++) {
                s->h[(size_t)r * k + c] = s->h[(size_t)c * k + r];
            }
        }
        snprintf(p, sizeof p, "%s/%s.h", out, s->name);
        FILE* f = fopen(p, "wb");
        if (!f || fwrite(s->h, sizeof(double), (size_t)k * k, f) != (size_t)k * k) {
            perror(p);
            return 1;
        }

        fclose(f);
        fprintf(ix, "%s\t%d\t%ld\n", s->name, k, s->frames);
        written++;
    }
    fclose(ix);
    fprintf(stderr, "axcalib: %ld utterances, %d matrices\n", done, written);
    return 0;
}
