#ifndef AXASR_PIECES_H
#define AXASR_PIECES_H

#include "axasr.h"

typedef struct
{
    int min_piece_ms;
    int window_ms;
    int left_ms;
    int right_ms;
    int pause_ms;
} axasr_pieces_opts;

void axasr_pieces_defaults(axasr_pieces_opts* o);

typedef struct axasr_pieces axasr_pieces;

axasr_pieces* axasr_pieces_new(const axasr* a, const axasr_pieces_opts* o);
void axasr_pieces_free(axasr_pieces* p);
long axasr_pieces_start(const axasr_pieces* p);
int axasr_pieces_cuts(const axasr_pieces* p);
long axasr_pieces_cut(axasr_pieces* p, long end, const int* path, int frames, int forced);
char* axasr_pieces_finish(axasr_pieces* p, const int* path, int frames);
int axasr_pieces_debug(const axasr_pieces* p, int* ids, int* frames, int max, const int** seams, int* nseams);

#endif
