#include "astc_decomp.h"
#include <stdint.h>
#include <string.h>

extern "C" int ulisegas_astc_parse_header(
    const unsigned char* srcData, int srcLen,
    int* outWidth, int* outHeight,
    int* outBlockW, int* outBlockH
) {
    if (!srcData || srcLen < 16) return 0;
    // Standard ASTC file magic: 0x13, 0xAB, 0xA1, 0x5C (little-endian 0x5CA1AB13)
    if (srcData[0] != 0x13 || srcData[1] != 0xAB || srcData[2] != 0xA1 || srcData[3] != 0x5C)
        return 0;

    int bw = (int)srcData[4];
    int bh = (int)srcData[5];
    int bz = (int)srcData[6];
    if (bw < 4 || bw > 12 || bh < 4 || bh > 12 || bz != 1)
        return 0;

    int w = (int)srcData[7] | ((int)srcData[8] << 8) | ((int)srcData[9] << 16);
    int h = (int)srcData[10] | ((int)srcData[11] << 8) | ((int)srcData[12] << 16);
    int d = (int)srcData[13] | ((int)srcData[14] << 8) | ((int)srcData[15] << 16);
    if (w <= 0 || h <= 0 || d != 1 || w > 16384 || h > 16384)
        return 0;

    int blocksX = (w + bw - 1) / bw;
    int blocksY = (h + bh - 1) / bh;
    long long needBytes = 16LL + (long long)blocksX * (long long)blocksY * 16LL;
    if ((long long)srcLen < needBytes)
        return 0;

    if (outWidth) *outWidth = w;
    if (outHeight) *outHeight = h;
    if (outBlockW) *outBlockW = bw;
    if (outBlockH) *outBlockH = bh;
    return 1;
}

extern "C" int ulisegas_astc_decode_rgba(
    const unsigned char* srcData, int srcLen,
    unsigned char* dstRgba, int dstLen,
    int flipY
) {
    int w = 0, h = 0, bw = 0, bh = 0;
    if (!ulisegas_astc_parse_header(srcData, srcLen, &w, &h, &bw, &bh))
        return 0;
    if (!dstRgba || (long long)dstLen < (long long)w * (long long)h * 4LL)
        return 0;

    const int blocksX = (w + bw - 1) / bw;
    const int blocksY = (h + bh - 1) / bh;
    uint8_t blockPixels[12 * 12 * 4];
    const uint8_t* ptr = srcData + 16;

    for (int by = 0; by < blocksY; ++by) {
        const int pyBase = by * bh;
        const int copyH = (pyBase + bh <= h) ? bh : (h - pyBase);
        for (int bx = 0; bx < blocksX; ++bx) {
            if (!basisu::astc::decompress(blockPixels, ptr, false, bw, bh)) {
                memset(blockPixels, 0, (size_t)(bw * bh * 4));
            }
            ptr += 16;

            const int pxBase = bx * bw;
            const int copyW = (pxBase + bw <= w) ? bw : (w - pxBase);
            const size_t rowBytes = (size_t)copyW * 4u;

            for (int y = 0; y < copyH; ++y) {
                const int srcRow = y;
                const int dstRow = flipY ? (h - 1 - (pyBase + y)) : (pyBase + y);
                memcpy(
                    dstRgba + ((size_t)dstRow * (size_t)w + (size_t)pxBase) * 4u,
                    blockPixels + ((size_t)srcRow * (size_t)bw) * 4u,
                    rowBytes
                );
            }
        }
    }
    return 1;
}
