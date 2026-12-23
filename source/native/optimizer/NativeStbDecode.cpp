#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#define STBI_ONLY_JPEG
#define STBI_NO_STDIO
#define STBI_NO_LINEAR
#define STBI_NO_HDR

#include "stb_image.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

extern "C" {

int ulisegas_stb_probe(
    const unsigned char* srcData, int srcLen,
    int* outWidth, int* outHeight, int* outComp
) {
    if (!srcData || srcLen <= 8) return 0;
    int w = 0, h = 0, comp = 0;
    if (!stbi_info_from_memory(srcData, srcLen, &w, &h, &comp)) return 0;
    if (w <= 0 || h <= 0) return 0;
    if (outWidth) *outWidth = w;
    if (outHeight) *outHeight = h;
    if (outComp) *outComp = comp;
    return 1;
}

uint64_t ulisegas_stb_decode_premul_rgba(
    const unsigned char* srcData, int srcLen,
    int minPixels, int maxDim,
    int* outWidth, int* outHeight, int* outComp
) {
    if (!srcData || srcLen <= 8) return 0;
    int w = 0, h = 0, comp = 0;
    if (!stbi_info_from_memory(srcData, srcLen, &w, &h, &comp)) return 0;
    if (w <= 0 || h <= 0) return 0;
    if (maxDim > 0 && (w > maxDim || h > maxDim)) return 0;
    int64_t pixels = (int64_t)w * (int64_t)h;
    if (minPixels > 0 && pixels < (int64_t)minPixels) return 0;
    // Guard against integer overflow or absurdly huge allocations (>1 GB RGBA)
    if (pixels <= 0 || pixels > 268435456LL) return 0;

    int dw = 0, dh = 0, dc = 0;
    unsigned char* rgba = stbi_load_from_memory(srcData, srcLen, &dw, &dh, &dc, 4);
    if (!rgba || dw <= 0 || dh <= 0) {
        if (rgba) stbi_image_free(rgba);
        return 0;
    }

    // Pure integer exact premultiply in-place (only needed when source has alpha channel: comp==2 or comp==4)
    if (dc == 2 || dc == 4) {
        const size_t totalBytes = (size_t)dw * (size_t)dh * 4u;
        unsigned char* p = rgba;
        unsigned char* end = rgba + totalBytes;
        while (p < end) {
            unsigned int a = (unsigned int)p[3];
            if (a == 0u) {
                p[0] = 0;
                p[1] = 0;
                p[2] = 0;
            } else if (a < 255u) {
                unsigned int r = (unsigned int)p[0] * a + 128u;
                unsigned int g = (unsigned int)p[1] * a + 128u;
                unsigned int b = (unsigned int)p[2] * a + 128u;
                p[0] = (unsigned char)((r + (r >> 8)) >> 8);
                p[1] = (unsigned char)((g + (g >> 8)) >> 8);
                p[2] = (unsigned char)((b + (b >> 8)) >> 8);
            }
            p += 4;
        }
    }

    if (outWidth) *outWidth = dw;
    if (outHeight) *outHeight = dh;
    if (outComp) *outComp = dc;
    return (uint64_t)(uintptr_t)rgba;
}

void ulisegas_stb_copy_chunk(
    uint64_t ptrVal, int byteOff,
    unsigned char* dst, int byteLen,
    int swizzleBGRA
) {
    if (!ptrVal || !dst || byteLen <= 0 || byteOff < 0) return;
    const unsigned char* src = ((const unsigned char*)(uintptr_t)ptrVal) + (size_t)byteOff;
    if (!swizzleBGRA) {
        memcpy(dst, src, (size_t)byteLen);
        return;
    }
    const uint32_t* s = (const uint32_t*)src;
    uint32_t* d = (uint32_t*)dst;
    const int count = byteLen >> 2;
    for (int i = 0; i < count; ++i) {
        uint32_t px = s[i];
        d[i] = (px & 0xFF00FF00u) | ((px & 0x00FF0000u) >> 16) | ((px & 0x000000FFu) << 16);
    }
}

void ulisegas_stb_free(uint64_t ptrVal) {
    if (!ptrVal) return;
    stbi_image_free((void*)(uintptr_t)ptrVal);
}

int stb_vorbis_decode_memory(const unsigned char* mem, int len, int* channels, int* sample_rate, short** output);

uint64_t ulisegas_ogg_decode_pcm(
    const unsigned char* srcData, int srcLen,
    int* outByteLen, int* outChannels, int* outSampleRate
) {
    if (!srcData || srcLen < 32) return 0;
    if (srcData[0] != 'O' || srcData[1] != 'g' || srcData[2] != 'g' || srcData[3] != 'S') return 0;
    // Skip absurdly huge compressed OGGs (>24 MB)
    if (srcLen > 24 * 1024 * 1024) return 0;

    int ch = 0;
    int sr = 0;
    short* pcm = NULL;
    int samplesPerCh = stb_vorbis_decode_memory(srcData, srcLen, &ch, &sr, &pcm);
    if (samplesPerCh <= 0 || ch <= 0 || sr <= 0 || !pcm) {
        if (pcm) free(pcm);
        return 0;
    }
    int64_t totalBytes = (int64_t)samplesPerCh * (int64_t)ch * 2LL;
    if (totalBytes <= 0 || totalBytes > 256LL * 1024LL * 1024LL) {
        free(pcm);
        return 0;
    }
    if (outByteLen) *outByteLen = (int)totalBytes;
    if (outChannels) *outChannels = ch;
    if (outSampleRate) *outSampleRate = sr;
    return (uint64_t)(uintptr_t)pcm;
}

void ulisegas_ogg_copy_pcm(uint64_t ptrVal, unsigned char* dst, int byteLen) {
    if (!ptrVal || !dst || byteLen <= 0) return;
    memcpy(dst, (const void*)(uintptr_t)ptrVal, (size_t)byteLen);
}

void ulisegas_ogg_free(uint64_t ptrVal) {
    if (!ptrVal) return;
    free((void*)(uintptr_t)ptrVal);
}

uint64_t ulisegas_tmp_copy(const unsigned char* srcData, int srcLen) {
    if (!srcData || srcLen <= 0) return 0;
    void* buf = malloc((size_t)srcLen);
    if (!buf) return 0;
    memcpy(buf, srcData, (size_t)srcLen);
    return (uint64_t)(uintptr_t)buf;
}

void ulisegas_tmp_free(uint64_t ptrVal) {
    if (!ptrVal) return;
    free((void*)(uintptr_t)ptrVal);
}

} // extern "C"
