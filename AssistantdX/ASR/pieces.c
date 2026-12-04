#include "pieces.h"

#include <stdlib.h>
#include <string.h>

#define TOL 6

typedef struct
{
    int id, frame;
} ptok;

struct axasr_pieces
{
    const axasr* a;
    axasr_pieces_opts o;
    int fs, blank;
    long start;
    int seam;
    int prev_end;
    int cuts;
    ptok* tok;
    int ntok, cap;
    int seams[256], nseams;
};

static int env_int(const char* name, int def)
{
    const char* v = getenv(name);
    return v && *v ? atoi(v) : def;
}

void axasr_pieces_defaults(axasr_pieces_opts* o)
{
    o->min_piece_ms = env_int("AXASR_PIECE_MIN_MS", 8000);
    o->window_ms = env_int("AXASR_PIECE_WINDOW_MS", 8000);
    o->left_ms = env_int("AXASR_PIECE_LEFT_MS", 1000);
    o->right_ms = env_int("AXASR_PIECE_RIGHT_MS", 1000);
    o->pause_ms = env_int("AXASR_PIECE_PAUSE_MS", 0);
}

axasr_pieces* axasr_pieces_new(const axasr* a, const axasr_pieces_opts* o)
{
    axasr_pieces* p = calloc(1, sizeof *p);
    if (!p) {
        return NULL;
    }

    p->a = a;
    if (o) {
        p->o = *o;
    } else {
        axasr_pieces_defaults(&p->o);
    }

    p->fs = axasr_frame_samples(a);
    p->blank = axasr_blank(a);
    p->seam = -1;
    return p;
}

void axasr_pieces_free(axasr_pieces* p)
{
    if (!p) {
        return;
    }

    free(p->tok);
    free(p);
}

long axasr_pieces_start(const axasr_pieces* p)
{
    return p->start;
}
int axasr_pieces_cuts(const axasr_pieces* p)
{
    return p->cuts;
}

static int frames_of_ms(const axasr_pieces* p, int ms)
{
    return (int)(((long)ms * 16 + p->fs - 1) / p->fs);
}

static int word_start(const char* s)
{
    return (unsigned char)s[0] == 0xE2 && (unsigned char)s[1] == 0x96 && (unsigned char)s[2] == 0x81;
}

static int wordy(const char* s)
{
    if (word_start(s)) {
        s += 3;
    }

    for (; *s; s++) {
        unsigned char c = (unsigned char)*s;
        if ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c >= 0x80) {
            return 1;
        }
    }
    return 0;
}

static int path_tokens(const axasr_pieces* p, const int* path, int frames, int f0, ptok** out)
{
    ptok* t = malloc(sizeof(ptok) * (size_t)(frames > 0 ? frames : 1));
    int n = 0, prev = -1;
    for (int f = 0; f < frames; f++) {
        int c = path[f];
        if (c != prev && c != p->blank && *axasr_token(p->a, c)) {
            t[n].id = c;
            t[n].frame = f0 + f;
            n++;
        }

        prev = c;
    }
    *out = t;
    return n;
}

static void push(axasr_pieces* p, ptok t)
{
    if (p->ntok == p->cap) {
        p->cap = p->cap ? 2 * p->cap : 256;
        p->tok = realloc(p->tok, sizeof(ptok) * (size_t)p->cap);
    }

    p->tok[p->ntok++] = t;
}

static void join(axasr_pieces* p, const ptok* w, int nw, int wf0)
{
    int from = 0;
    if (p->seam >= 0) {
        int a0 = p->ntok;
        while (a0 > 0 && p->tok[a0 - 1].frame >= wf0) {
            a0--;
        }
        int na = p->ntok - a0, nb = 0;
        while (nb < nw && w[nb].frame < p->prev_end + TOL) {
            nb++;
        }
        int best_i = -1, best_j = -1, best_d = 1 << 30;
        if (na > 0 && nb > 0) {
            const ptok* A = p->tok + a0;
            int* dp = calloc((size_t)(na + 1) * (nb + 1), sizeof(int));
#define DP(i, j) dp[(i) * (nb + 1) + (j)]
#define EQ(i, j) (A[i].id == w[j].id && abs(A[i].frame - w[j].frame) <= TOL)
            for (int i = 1; i <= na; i++) {
                for (int j = 1; j <= nb; j++) {
                    DP(i, j) = EQ(i - 1, j - 1)              ? DP(i - 1, j - 1) + 1
                               : DP(i - 1, j) > DP(i, j - 1) ? DP(i - 1, j)
                                                             : DP(i, j - 1);
                }
            }
            for (int i = na, j = nb; i > 0 && j > 0;) {
                if (EQ(i - 1, j - 1) && DP(i, j) == DP(i - 1, j - 1) + 1) {
                    int d = abs(A[i - 1].frame - p->seam);
                    if (d < best_d) {
                        best_d = d;
                        best_i = i - 1;
                        best_j = j - 1;
                    }

                    i--;
                    j--;
                } else if (DP(i - 1, j) >= DP(i, j - 1)) {
                    i--;
                } else {
                    j--;
                }
            }
#undef EQ
#undef DP
            free(dp);
        }

        if (best_i >= 0) {
            p->ntok = a0 + best_i + 1;
            from = best_j + 1;
        } else {
            while (p->ntok > 0 && p->tok[p->ntok - 1].frame >= p->seam) {
                p->ntok--;
            }
            while (from < nw && w[from].frame < p->seam) {
                from++;
            }
        }
    }

    for (int i = from; i < nw; i++) {
        push(p, w[i]);
    }
}

static int seam_of(const axasr_pieces* p, const ptok* w, int nw, int wf0, int ef, int forced)
{
    int left = frames_of_ms(p, p->o.left_ms), right = frames_of_ms(p, p->o.right_ms);
    int lo = wf0 + left + 1;
    int s = -1;
    if (forced) {
        for (int i = 0; i < nw; i++) {
            if (!wordy(axasr_token(p->a, w[i].id))) {
                continue;
            }

            int j = i + 1;
            while (j < nw && !wordy(axasr_token(p->a, w[j].id))) {
                j++;
            }
            if (j < nw && word_start(axasr_token(p->a, w[j].id)) && w[j].frame <= ef - right && w[i].frame + 1 >= lo) {
                s = w[i].frame + 1;
            }
        }
        if (s < 0) {
            s = ef - right;
        }
    } else {
        for (int i = nw - 1; i >= 0 && s < 0; i--) {
            if (wordy(axasr_token(p->a, w[i].id))) {
                s = w[i].frame + 1;
            }
        }
        if (s < 0) {
            s = ef;
        }
    }

    if (s < lo) {
        s = lo;
    }

    if (s > ef) {
        s = ef;
    }

    return s;
}

long axasr_pieces_cut(axasr_pieces* p, long end, const int* path, int frames, int forced)
{
    int wf0 = (int)(p->start / p->fs), ef = wf0 + frames;
    ptok* w;
    int nw = path_tokens(p, path, frames, wf0, &w);
    join(p, w, nw, wf0);
    int s = seam_of(p, w, nw, wf0, ef, forced);
    free(w);
    p->seam = s;
    p->prev_end = ef;
    if (p->nseams < 256) {
        p->seams[p->nseams++] = s;
    }

    p->cuts++;
    long ns = (long)(s - frames_of_ms(p, p->o.left_ms)) * p->fs;
    if (ns <= p->start) {
        ns = p->start + p->fs;
    }

    if (ns > end) {
        ns = end / p->fs * p->fs;
    }

    p->start = ns;
    return ns;
}

char* axasr_pieces_finish(axasr_pieces* p, const int* path, int frames)
{
    int wf0 = (int)(p->start / p->fs);
    ptok* w;
    int nw = path_tokens(p, path, frames, wf0, &w);
    join(p, w, nw, wf0);
    free(w);
    int* seq = malloc(sizeof(int) * (size_t)(2 * p->ntok + 1));
    int m = 0;
    for (int i = 0; i < p->ntok; i++) {
        seq[m++] = p->tok[i].id;
        seq[m++] = p->blank;
    }
    char* text = axasr_path_text(p->a, seq, m);
    free(seq);
    return text;
}

int axasr_pieces_debug(const axasr_pieces* p, int* ids, int* frames, int max, const int** seams, int* nseams)
{
    int n = p->ntok < max ? p->ntok : max;
    for (int i = 0; i < n; i++) {
        ids[i] = p->tok[i].id;
        frames[i] = p->tok[i].frame;
    }
    *seams = p->seams;
    *nseams = p->nseams;
    return p->ntok;
}
