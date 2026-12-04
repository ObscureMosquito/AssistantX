#ifndef AXASR_AXM_H
#define AXASR_AXM_H

#include <stddef.h>
#include <stdint.h>

enum { AXM_F32 = 0, AXM_I8 = 1, AXM_U8 = 2, AXM_I32 = 3, AXM_I8P3 = 4, AXM_I4P3 = 6 };

typedef struct
{
    char name[80];
    uint32_t dtype, ndim, shape[4];
    const void* data;
    uint64_t nbytes;
} axm_tensor;

typedef struct
{
    void* map;
    size_t size;
    uint32_t version;
    uint32_t checksum;
    uint32_t n;
    axm_tensor* t;
    char* config;
} axm_file;

int axm_open(axm_file* f, const char* path, const char** err);
void axm_close(axm_file* f);
void axm_advise_willneed(const axm_file* f);
void axm_touch(const axm_file* f);
const axm_tensor* axm_get(const axm_file* f, const char* name);
int axm_config_int(const axm_file* f, const char* key, int def);
const char* axm_config_str(const axm_file* f, const char* key, char* buf, size_t n);
int axm_checksum_ok(const axm_file* f);
int axm_check(const axm_file* f, char* why, size_t n);
uint32_t axm_crc32(uint32_t crc, const void* data, size_t n);

#endif
