package com.vorinkit.vorinkit

import java.io.File

/**
 * MP3 encoding via bundled LAME 3.100 (libvorinkit_lame.so, arm64 only).
 * LAME is LGPL-2.0+; license text ships in assets/licenses/lame-LGPL.txt.
 *
 * Encoding is a single native call, so [progress] only reports 0.0 at the
 * start and 1.0 at the end, and [isCancelled] is only checked before and
 * after the encode (a running encode cannot be interrupted). Callers
 * should show an indeterminate indicator while this runs and call it off
 * the main thread.
 */
object Mp3Encoder {

    /** WAV files larger than this are rejected before encoding. */
    private const val MAX_INPUT_BYTES = 500L * 1024 * 1024

    @Volatile
    private var libraryLoaded = false

    @Synchronized
    private fun ensureLibraryLoaded() {
        if (libraryLoaded) return
        try {
            System.loadLibrary("vorinkit_lame")
        } catch (e: UnsatisfiedLinkError) {
            throw Exception(
                "MP3 encoding is not available on this device " +
                    "(it needs a 64-bit ARM processor)."
            )
        }
        libraryLoaded = true
    }

    /** Returns "" on success, otherwise a plain-language error message. */
    private external fun nativeEncode(
        inputWav: String,
        outputMp3: String,
        bitrateKbps: Int,
    ): String

    /**
     * Encode the WAV file at [inputPath] to an MP3 at [outputPath] using
     * constant bitrate [bitrateKbps] (clamped to 32..320 in native code).
     * Supports PCM WAV (8/16/24/32-bit int, 32-bit float), mono or stereo,
     * 8-48 kHz. Throws [Exception] with a plain message on any failure.
     */
    fun encode(
        inputPath: String,
        outputPath: String,
        bitrateKbps: Int,
        progress: (Double) -> Unit,
        isCancelled: () -> Boolean,
    ) {
        val input = File(inputPath)
        if (!input.isFile) throw Exception("The input file could not be found.")
        if (input.length() > MAX_INPUT_BYTES) {
            throw Exception("This file is too large to convert (over 500 MB).")
        }
        if (isCancelled()) throw Exception("Cancelled.")

        ensureLibraryLoaded()
        progress(0.0)
        val error = nativeEncode(inputPath, outputPath, bitrateKbps)
        if (error.isNotEmpty()) throw Exception(error)
        if (isCancelled()) {
            File(outputPath).delete()
            throw Exception("Cancelled.")
        }
        progress(1.0)
    }
}
