// The one call of Apple's libcompression that Packs.c makes, on LZFSE's own library.
#pragma once
#include <lzfse.h>
enum { COMPRESSION_LZFSE = 0x801 };
static inline size_t compression_decode_scratch_buffer_size(int a) { (void)a; return lzfse_decode_scratch_size(); }
static inline size_t compression_decode_buffer(uint8_t *d, size_t dn, const uint8_t *s, size_t sn, void *t, int a) { (void)a; return lzfse_decode_buffer(d, dn, s, sn, t); }
