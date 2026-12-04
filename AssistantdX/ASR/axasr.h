#ifndef AXASR_H
#define AXASR_H

#include <stddef.h>

typedef struct axasr axasr;

typedef struct
{
    double features_ms, subsample_ms, encoder_ms, ctc_ms, total_ms;
    int frames;
} axasr_stats;

axasr* axasr_open(const char* model_path, const char** err);
void axasr_close(axasr* a);
void axasr_set_threads(axasr* a, int threads);
int axasr_can_stream(const axasr* a);
size_t axasr_model_bytes(const axasr* a);
double axasr_touch(axasr* a);
void axasr_set_tap_dir(axasr* a, const char* dir);
char* axasr_transcribe(axasr* a, const float* pcm, int n, axasr_stats* stats);
char* axasr_transcribe_cancellable(axasr* a, const float* pcm, int n, axasr_stats* stats, const volatile int* cancel);
int axasr_transcribe_path(axasr* a, const float* pcm, int n, axasr_stats* stats, const volatile int* cancel,
                          int** path);
char* axasr_path_text(const axasr* a, const int* path, int frames);
int axasr_blank(const axasr* a);
int axasr_frame_samples(const axasr* a);
const char* axasr_token(const axasr* a, int c);
int axasr_feature_stats(axasr* a, const float* pcm, int n, float* mean, float* sd);
void axasr_set_feature_stats(axasr* a, const float* mean, const float* sd);

typedef struct axasr_stream axasr_stream;

axasr_stream* axasr_stream_begin(axasr* a);
void axasr_stream_feed(axasr_stream* s, const float* pcm, int n);
char* axasr_stream_finish(axasr_stream* s, axasr_stats* stats);
char* axasr_stream_peek(axasr_stream* s, axasr_stats* stats);
void axasr_stream_free(axasr_stream* s);
void axasr_bench_gemm(axasr* a, int frames, int reps);

#endif
