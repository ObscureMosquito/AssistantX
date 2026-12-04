#include "vad.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define AX_VAD_FRAME 160
#define AX_VAD_DIGITAL (-75.0f)
#define AX_VAD_FLOOR0 (-70.0f)

static int env_int(const char* name, int def)
{
    const char* v = getenv(name);
    return v && *v ? atoi(v) : def;
}

void axasr_vad_init(axasr_vad* v)
{
    memset(v, 0, sizeof *v);
    v->on_db = (float)env_int("AXASR_VAD_ON_DB", 10);
    v->hang = env_int("AXASR_VAD_HANG_MS", 300) / 10;
    v->min_speech = env_int("AXASR_VAD_MIN_SPEECH_MS", 100) / 10;
    if (v->hang < 1) {
        v->hang = 1;
    }

    v->floor = AX_VAD_FLOOR0;
    v->have_floor = 0;
    v->candidate = -1;
    v->e1 = v->e2 = -100.0f;
}

static void frame(axasr_vad* v, float e)
{
    long end = (v->frames + 1) * AX_VAD_FRAME;
    if (e >= AX_VAD_DIGITAL && v->e1 >= AX_VAD_DIGITAL && v->e2 >= AX_VAD_DIGITAL && v->frames >= 2) {
        float m = (e + v->e1 + v->e2) / 3.0f;
        if (!v->have_floor || m < v->floor) {
            v->floor = m;
            v->have_floor = 1;
        }
    }

    v->e2 = v->e1;
    v->e1 = e;
    v->frames++;
    int speech = e >= AX_VAD_DIGITAL && e >= v->floor + v->on_db;
    if (speech) {
        v->speech_frames++;
        v->last_speech_end = end;
        v->quiet_run = 0;
        if (v->candidate >= 0) {
            v->candidate = -1;
            v->dropped++;
        }

        return;
    }

    v->quiet_run++;
    if (v->candidate < 0 && v->speech_frames >= v->min_speech && v->quiet_run == v->hang) {
        v->candidate = end;
        v->candidates++;
    }
}

int axasr_vad_feed(axasr_vad* v, const float* pcm, int n)
{
    long before = v->candidate;
    for (int i = 0; i < n; i++) {
        v->acc += pcm[i] * pcm[i];
        if (++v->part == AX_VAD_FRAME) {
            float e = 10.0f * log10f(v->acc / AX_VAD_FRAME + 1e-10f);
            v->acc = 0;
            v->part = 0;
            frame(v, e);
        }
    }
    return v->candidate != before;
}
