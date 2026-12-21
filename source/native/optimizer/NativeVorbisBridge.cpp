#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include "ogg/ogg.h"
#include "vorbis/codec.h"
#include "vorbis/vorbisenc.h"

struct UlisegasVorbisEnc {
    FILE* outFile = nullptr;
    ogg_stream_state os;
    ogg_page og;
    ogg_packet op;
    vorbis_info vi;
    vorbis_comment vc;
    vorbis_dsp_state vd;
    vorbis_block vb;
    int channels = 2;
    bool initialized = false;
    bool eos = false;
};

static bool flush_pages(UlisegasVorbisEnc* enc, bool forceFlush) {
    while (true) {
        int res = forceFlush ? ogg_stream_flush(&enc->os, &enc->og) : ogg_stream_pageout(&enc->os, &enc->og);
        if (res == 0) break;
        if (fwrite(enc->og.header, 1, enc->og.header_len, enc->outFile) != (size_t)enc->og.header_len) return false;
        if (fwrite(enc->og.body, 1, enc->og.body_len, enc->outFile) != (size_t)enc->og.body_len) return false;
        if (ogg_page_eos(&enc->og)) enc->eos = true;
    }
    return true;
}

static bool drain_blocks(UlisegasVorbisEnc* enc) {
    while (vorbis_analysis_blockout(&enc->vd, &enc->vb) == 1) {
        vorbis_analysis(&enc->vb, nullptr);
        vorbis_bitrate_addblock(&enc->vb);
        while (vorbis_bitrate_flushpacket(&enc->vd, &enc->op)) {
            ogg_stream_packetin(&enc->os, &enc->op);
            if (!flush_pages(enc, false)) return false;
        }
    }
    return true;
}

extern "C" {

void* ulisegas_vorbis_open(const char* outPath, int channels, int sampleRate, float quality, int serialSeed) {
    if (!outPath || channels < 1 || channels > 2 || sampleRate < 8000 || sampleRate > 192000) return nullptr;
    if (quality < -0.1f) quality = -0.1f;
    if (quality > 1.0f) quality = 1.0f;

    UlisegasVorbisEnc* enc = new UlisegasVorbisEnc();
    enc->channels = channels;
    enc->outFile = fopen(outPath, "wb");
    if (!enc->outFile) {
        delete enc;
        return nullptr;
    }

    vorbis_info_init(&enc->vi);
    if (vorbis_encode_init_vbr(&enc->vi, channels, sampleRate, quality) != 0) {
        vorbis_info_clear(&enc->vi);
        fclose(enc->outFile);
        delete enc;
        return nullptr;
    }

    vorbis_comment_init(&enc->vc);
    vorbis_comment_add_tag(&enc->vc, "ENCODER", "Ulisegas Engine Mod Optimizer");
    vorbis_analysis_init(&enc->vd, &enc->vi);
    vorbis_block_init(&enc->vd, &enc->vb);

    unsigned int serial = (0x554C4900u ^ (unsigned int)serialSeed) ^ (unsigned int)((uintptr_t)enc >> 3) ^ (unsigned int)time(nullptr);
    ogg_stream_init(&enc->os, (int)serial);

    ogg_packet hdr, hdrComm, hdrCode;
    vorbis_analysis_headerout(&enc->vd, &enc->vc, &hdr, &hdrComm, &hdrCode);
    ogg_stream_packetin(&enc->os, &hdr);
    ogg_stream_packetin(&enc->os, &hdrComm);
    ogg_stream_packetin(&enc->os, &hdrCode);

    if (!flush_pages(enc, true)) {
        ogg_stream_clear(&enc->os);
        vorbis_block_clear(&enc->vb);
        vorbis_dsp_clear(&enc->vd);
        vorbis_comment_clear(&enc->vc);
        vorbis_info_clear(&enc->vi);
        fclose(enc->outFile);
        delete enc;
        return nullptr;
    }

    enc->initialized = true;
    return (void*)enc;
}

int ulisegas_vorbis_write_pcm16(void* handle, const unsigned char* pcmBytes, int byteCount) {
    if (!handle || !pcmBytes || byteCount <= 0) return 0;
    UlisegasVorbisEnc* enc = (UlisegasVorbisEnc*)handle;
    if (!enc->initialized) return -1;

    const int frameSize = enc->channels * 2;
    const int numFrames = byteCount / frameSize;
    if (numFrames <= 0) return 0;

    float** buffer = vorbis_analysis_buffer(&enc->vd, numFrames);
    if (!buffer || !buffer[0] || (enc->channels == 2 && !buffer[1])) return -3;
    const int16_t* samples = (const int16_t*)pcmBytes;
    const float invScale = 1.0f / 32768.0f;

    if (enc->channels == 2) {
        float* ch0 = buffer[0];
        float* ch1 = buffer[1];
        for (int i = 0; i < numFrames; ++i) {
            ch0[i] = samples[i * 2 + 0] * invScale;
            ch1[i] = samples[i * 2 + 1] * invScale;
        }
    } else {
        float* ch0 = buffer[0];
        for (int i = 0; i < numFrames; ++i) {
            ch0[i] = samples[i] * invScale;
        }
    }

    vorbis_analysis_wrote(&enc->vd, numFrames);
    return drain_blocks(enc) ? 0 : -2;
}

int ulisegas_vorbis_close(void* handle) {
    if (!handle) return 0;
    UlisegasVorbisEnc* enc = (UlisegasVorbisEnc*)handle;
    int status = 0;
    if (enc->initialized) {
        vorbis_analysis_wrote(&enc->vd, 0);
        if (!drain_blocks(enc)) status = -1;
        if (!flush_pages(enc, true)) status = -2;
    }
    ogg_stream_clear(&enc->os);
    vorbis_block_clear(&enc->vb);
    vorbis_dsp_clear(&enc->vd);
    vorbis_comment_clear(&enc->vc);
    vorbis_info_clear(&enc->vi);
    if (enc->outFile) fclose(enc->outFile);
    delete enc;
    return status;
}

} // extern "C"
