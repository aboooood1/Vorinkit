/*
 * Vorinkit MP3 encoder JNI wrapper.
 *
 * Encodes a WAV file (PCM 8/16/24/32-bit int or 32-bit float, mono or
 * stereo, 8-48 kHz) to a CBR MP3 using LAME 3.100 (libmp3lame, LGPL-2.0+).
 * LAME is linked statically into this separate shared library
 * (libvorinkit_lame.so) so it can be replaced/relinked independently;
 * see assets/licenses/lame-LGPL.txt and the third-party README for the
 * source offer. No ID3 tags and no Xing/VBR tag are written.
 *
 * Build (arm64, minSdk 24) and host-test commands are documented in
 * ~/workspace/vorinkit-thirdparty/README-lame.md. The same file compiles
 * on the host with -DHOST_TEST for testing the WAV parser + encoder.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lame.h"

#ifndef HOST_TEST
#include <jni.h>
#endif

#define FRAMES_PER_BLOCK 8192

static uint16_t rd16(const unsigned char *p) {
    return (uint16_t)(p[0] | (p[1] << 8));
}
static uint32_t rd32(const unsigned char *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
           ((uint32_t)p[3] << 24);
}

static int fail(char *err, size_t err_len, const char *msg) {
    if (err && err_len > 0) snprintf(err, err_len, "%s", msg);
    return -1;
}

/* Convert one sample (little-endian) to int16. fmt: 1 = PCM int, 3 = float. */
static int16_t convert_sample(const unsigned char *p, int fmt, int bits) {
    if (fmt == 3) { /* 32-bit float */
        float f;
        uint32_t u = rd32(p);
        memcpy(&f, &u, sizeof(f));
        if (f > 1.0f) f = 1.0f;
        if (f < -1.0f) f = -1.0f;
        return (int16_t)(f * 32767.0f);
    }
    switch (bits) {
        case 8:  /* unsigned */
            return (int16_t)(((int)p[0] - 128) << 8);
        case 16:
            return (int16_t)rd16(p);
        case 24: {
            int32_t v = (int32_t)(p[0] | (p[1] << 8) | (p[2] << 16));
            if (v & 0x800000) v |= (int32_t)0xFF000000;
            return (int16_t)(v >> 8);
        }
        case 32:
            return (int16_t)((int32_t)rd32(p) >> 16);
        default:
            return 0;
    }
}

/*
 * Encode input WAV to output MP3 at CBR bitrate_kbps (clamped 32..320).
 * Returns 0 on success; on failure returns -1, fills err with a plain
 * message, and removes any partial output file.
 */
static int encode_wav_to_mp3(const char *input_path, const char *output_path,
                             int bitrate_kbps, char *err, size_t err_len) {
    FILE *in = NULL, *out = NULL;
    lame_t gfp = NULL;
    unsigned char *raw = NULL;
    int16_t *pcm = NULL;
    unsigned char *mp3buf = NULL;
    int result = -1;

    int audio_fmt = 0, channels = 0, bits = 0;
    uint32_t sample_rate = 0;
    long data_offset = -1;
    uint64_t data_size = 0;
    int have_fmt = 0;

    in = fopen(input_path, "rb");
    if (!in) return fail(err, err_len, "Could not open the input file.");

    /* ---- Parse RIFF/WAVE header and walk chunks (fmt + data). ---- */
    unsigned char header[12];
    if (fread(header, 1, 12, in) != 12 ||
        memcmp(header, "RIFF", 4) != 0 || memcmp(header + 8, "WAVE", 4) != 0) {
        fail(err, err_len, "This file is not a WAV file.");
        goto done;
    }
    for (;;) {
        unsigned char chunk_hdr[8];
        if (fread(chunk_hdr, 1, 8, in) != 8) break;
        uint32_t chunk_size = rd32(chunk_hdr + 4);
        long chunk_data_pos = ftell(in);
        if (chunk_data_pos < 0) break;

        if (memcmp(chunk_hdr, "fmt ", 4) == 0 && chunk_size >= 16) {
            unsigned char fmt[40];
            size_t to_read = chunk_size < sizeof(fmt) ? chunk_size : sizeof(fmt);
            if (fread(fmt, 1, to_read, in) != to_read) break;
            audio_fmt = rd16(fmt);
            channels = rd16(fmt + 2);
            sample_rate = rd32(fmt + 4);
            bits = rd16(fmt + 14);
            if (audio_fmt == 0xFFFE && chunk_size >= 40) {
                /* WAVE_FORMAT_EXTENSIBLE: real format is first 2 bytes of
                   the SubFormat GUID at offset 24. */
                audio_fmt = rd16(fmt + 24);
            }
            have_fmt = 1;
        } else if (memcmp(chunk_hdr, "data", 4) == 0) {
            data_offset = chunk_data_pos;
            if (chunk_size == 0xFFFFFFFFu) {
                /* Streaming WAV: data runs to end of file. */
                if (fseek(in, 0, SEEK_END) == 0) {
                    long end = ftell(in);
                    data_size = end > data_offset
                                    ? (uint64_t)(end - data_offset) : 0;
                }
            } else {
                data_size = chunk_size;
            }
            if (have_fmt) break;
            /* data before fmt is rare; keep scanning for fmt. */
        }
        /* Skip chunk body (padded to even size). */
        long next = chunk_data_pos + (long)chunk_size + (chunk_size & 1);
        if (fseek(in, next, SEEK_SET) != 0) break;
    }

    if (!have_fmt) {
        fail(err, err_len, "This WAV file is missing its format information.");
        goto done;
    }
    if (data_offset < 0 || data_size == 0) {
        fail(err, err_len, "This WAV file has no audio in it.");
        goto done;
    }
    if (channels < 1 || channels > 2) {
        fail(err, err_len,
             "Only mono or stereo WAV files can be converted to MP3.");
        goto done;
    }
    if (sample_rate < 8000 || sample_rate > 48000) {
        fail(err, err_len,
             "MP3 supports sample rates from 8 kHz to 48 kHz; this file "
             "is outside that range.");
        goto done;
    }
    if (audio_fmt == 1) {
        if (bits != 8 && bits != 16 && bits != 24 && bits != 32) {
            fail(err, err_len,
                 "This WAV bit depth is not supported (use 8, 16, 24 or "
                 "32-bit PCM).");
            goto done;
        }
    } else if (audio_fmt == 3) {
        if (bits != 32) {
            fail(err, err_len,
                 "Only 32-bit float WAV files are supported for float audio.");
            goto done;
        }
    } else {
        fail(err, err_len,
             "This WAV file uses a compressed format that cannot be "
             "converted. Use a plain PCM WAV file.");
        goto done;
    }

    int bytes_per_sample = (bits + 7) / 8;
    int frame_bytes = bytes_per_sample * channels;
    uint64_t total_frames = data_size / (uint64_t)frame_bytes;
    if (total_frames == 0) {
        fail(err, err_len, "This WAV file has no audio in it.");
        goto done;
    }

    /* ---- Set up LAME: CBR, quality 2, no tags. ---- */
    if (bitrate_kbps < 32) bitrate_kbps = 32;
    if (bitrate_kbps > 320) bitrate_kbps = 320;

    gfp = lame_init();
    if (!gfp) {
        fail(err, err_len, "The MP3 encoder could not start.");
        goto done;
    }
    lame_set_in_samplerate(gfp, (int)sample_rate);
    lame_set_num_channels(gfp, channels);
    lame_set_brate(gfp, bitrate_kbps);
    lame_set_VBR(gfp, vbr_off);
    lame_set_quality(gfp, 2);
    lame_set_mode(gfp, channels == 1 ? MONO : JOINT_STEREO);
    lame_set_bWriteVbrTag(gfp, 0);
    lame_set_write_id3tag_automatic(gfp, 0);
    if (lame_init_params(gfp) < 0) {
        fail(err, err_len, "The MP3 encoder rejected these settings.");
        goto done;
    }

    out = fopen(output_path, "wb");
    if (!out) {
        fail(err, err_len, "Could not create the output file.");
        goto done;
    }
    if (fseek(in, data_offset, SEEK_SET) != 0) {
        fail(err, err_len, "Could not read the audio data.");
        goto done;
    }

    raw = malloc((size_t)FRAMES_PER_BLOCK * frame_bytes);
    pcm = malloc((size_t)FRAMES_PER_BLOCK * channels * sizeof(int16_t));
    size_t mp3buf_size = (size_t)(1.25 * FRAMES_PER_BLOCK) + 7200;
    mp3buf = malloc(mp3buf_size);
    if (!raw || !pcm || !mp3buf) {
        fail(err, err_len, "Not enough memory to convert this file.");
        goto done;
    }

    uint64_t frames_left = total_frames;
    while (frames_left > 0) {
        int want = frames_left > FRAMES_PER_BLOCK
                       ? FRAMES_PER_BLOCK : (int)frames_left;
        size_t got = fread(raw, frame_bytes, want, in);
        if (got == 0) break; /* truncated file: encode what we have */
        for (size_t i = 0; i < got * (size_t)channels; i++) {
            pcm[i] = convert_sample(raw + i * bytes_per_sample,
                                    audio_fmt, bits);
        }
        int written;
        if (channels == 2) {
            written = lame_encode_buffer_interleaved(
                gfp, pcm, (int)got, mp3buf, (int)mp3buf_size);
        } else {
            written = lame_encode_buffer(gfp, pcm, NULL, (int)got,
                                         mp3buf, (int)mp3buf_size);
        }
        if (written < 0) {
            fail(err, err_len, "MP3 encoding failed.");
            goto done;
        }
        if (written > 0 && fwrite(mp3buf, 1, written, out) != (size_t)written) {
            fail(err, err_len, "Could not write the output file "
                               "(storage may be full).");
            goto done;
        }
        frames_left -= got;
        if (got < (size_t)want) break;
    }

    int flushed = lame_encode_flush(gfp, mp3buf, (int)mp3buf_size);
    if (flushed < 0) {
        fail(err, err_len, "MP3 encoding failed while finishing the file.");
        goto done;
    }
    if (flushed > 0 && fwrite(mp3buf, 1, flushed, out) != (size_t)flushed) {
        fail(err, err_len, "Could not write the output file "
                           "(storage may be full).");
        goto done;
    }
    if (fflush(out) != 0) {
        fail(err, err_len, "Could not write the output file "
                           "(storage may be full).");
        goto done;
    }
    result = 0;

done:
    free(raw);
    free(pcm);
    free(mp3buf);
    if (gfp) lame_close(gfp);
    if (in) fclose(in);
    if (out) fclose(out);
    if (result != 0 && out) remove(output_path);
    return result;
}

#ifndef HOST_TEST
/* Kotlin: object Mp3Encoder { external fun nativeEncode(...) } */
JNIEXPORT jstring JNICALL
Java_com_vorinkit_vorinkit_Mp3Encoder_nativeEncode(JNIEnv *env, jobject thiz,
                                                   jstring input_wav,
                                                   jstring output_mp3,
                                                   jint bitrate_kbps) {
    (void)thiz;
    const char *in_path = (*env)->GetStringUTFChars(env, input_wav, NULL);
    const char *out_path = (*env)->GetStringUTFChars(env, output_mp3, NULL);
    char err[256];
    err[0] = '\0';
    if (!in_path || !out_path) {
        snprintf(err, sizeof(err), "Missing file path.");
    } else {
        encode_wav_to_mp3(in_path, out_path, (int)bitrate_kbps,
                          err, sizeof(err));
    }
    if (in_path) (*env)->ReleaseStringUTFChars(env, input_wav, in_path);
    if (out_path) (*env)->ReleaseStringUTFChars(env, output_mp3, out_path);
    return (*env)->NewStringUTF(env, err); /* "" on success */
}
#else
int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: %s input.wav output.mp3 bitrateKbps\n",
                argv[0]);
        return 2;
    }
    char err[256];
    err[0] = '\0';
    int rc = encode_wav_to_mp3(argv[1], argv[2], atoi(argv[3]),
                               err, sizeof(err));
    if (rc != 0) {
        fprintf(stderr, "error: %s\n", err);
        return 1;
    }
    printf("ok\n");
    return 0;
}
#endif
