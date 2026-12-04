#ifndef AXASR_VAD_H
#define AXASR_VAD_H

typedef struct
{
    float on_db;
    int hang, min_speech;
    long frames;
    float floor, e1, e2;
    int have_floor;
    int speech_frames, quiet_run;
    long last_speech_end;
    long candidate;
    int candidates, dropped;
    float acc;
    int part;
} axasr_vad;

void axasr_vad_init(axasr_vad* v);
int axasr_vad_feed(axasr_vad* v, const float* pcm, int n);

#endif
