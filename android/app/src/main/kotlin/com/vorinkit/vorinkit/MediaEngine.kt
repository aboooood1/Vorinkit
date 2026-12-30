package com.vorinkit.vorinkit

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Movie
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.graphics.Typeface
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.GLUtils
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/**
 * Vorinkit media engine (contract 1.3.0).
 *
 * Channels: MethodChannel `vorinkit/media`, EventChannel
 * `vorinkit/media_progress` with events {id, progress:Double 0..1}.
 * Errors are PlatformException("media_error", plainMessage, null);
 * cancellation is PlatformException("cancelled", ...).
 *
 * Pipeline: video is decoded to a SurfaceTexture, rendered through
 * OpenGL ES 2.0 (crop/flip/rotate/blur/watermark/subtitles) into the
 * encoder input surface. Audio is decoded to PCM, optionally resampled
 * (speed change is a plain resample, so pitch changes too) and encoded
 * as AAC/Opus. When a job has both audio and video they are encoded to
 * temporary single-track files first and then sample-copied interleaved
 * into the final container; this keeps A/V sync a matter of PTS offsets
 * and avoids muxer start-order deadlocks.
 */
object MediaEngine {

    private const val MAX_INPUT_BYTES = 500L * 1024L * 1024L
    private const val MAX_DURATION_MS = 30L * 60L * 1000L
    private const val MAX_REVERSE_MS = 60_000L
    private const val MAX_OUT_W = 3840
    private const val MAX_OUT_H = 2160

    private val mainHandler = Handler(Looper.getMainLooper())
    private val jobExecutor = Executors.newSingleThreadExecutor()
    private val quickExecutor = Executors.newSingleThreadExecutor()
    private val cancelFlags = ConcurrentHashMap<String, AtomicBoolean>()

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private class MediaException(message: String) : Exception(message)
    private class CancelledException : Exception("Cancelled")

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "vorinkit/media").setMethodCallHandler { call, result ->
            handle(call, result)
        }
        EventChannel(messenger, "vorinkit/media_progress").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            }
        )
    }

    // ------------------------------------------------------------------
    // Dispatch / job bookkeeping
    // ------------------------------------------------------------------

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
        when (call.method) {
            "cancel" -> {
                val id = args.str("id")
                val flag = if (id != null) cancelFlags[id] else null
                if (flag != null) flag.set(true)
                result.success(flag != null)
            }
            "probe", "thumbnail" -> {
                quickExecutor.execute {
                    try {
                        val value = if (call.method == "probe") probe(args) else thumbnail(args)
                        postSuccess(result, value)
                    } catch (t: Throwable) {
                        postError(result, t)
                    }
                }
            }
            "transcode", "extractFrames", "decodeAudio", "encodeMp3" -> {
                val id = args.str("id") ?: run {
                    result.error("media_error", "Missing job id", null)
                    return
                }
                val flag = AtomicBoolean(false)
                cancelFlags[id] = flag
                jobExecutor.execute {
                    try {
                        if (flag.get()) throw CancelledException()
                        val value: Any = when (call.method) {
                            "transcode" -> transcode(id, args, flag)
                            "extractFrames" -> extractFrames(id, args, flag)
                            "decodeAudio" -> decodeAudio(id, args, flag)
                            else -> encodeMp3(id, args, flag)
                        }
                        sendProgress(id, 1.0, force = true)
                        postSuccess(result, value)
                    } catch (t: Throwable) {
                        postError(result, t)
                    } finally {
                        cancelFlags.remove(id)
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post {
            try {
                result.success(value)
            } catch (ignored: Throwable) {
            }
        }
    }

    private fun postError(result: MethodChannel.Result, t: Throwable) {
        val code: String
        val message: String
        when (t) {
            is CancelledException -> {
                code = "cancelled"
                message = "Cancelled"
            }
            is MediaException -> {
                code = "media_error"
                message = t.message ?: "Media operation failed"
            }
            is OutOfMemoryError -> {
                code = "media_error"
                message = "Not enough memory for this media. Try a smaller file or lower resolution."
            }
            else -> {
                code = "media_error"
                val detail = t.message?.takeIf { it.isNotBlank() }
                message = if (detail != null) "Media operation failed: $detail"
                else "Media operation failed (${t.javaClass.simpleName})"
            }
        }
        mainHandler.post {
            try {
                result.error(code, message, null)
            } catch (ignored: Throwable) {
            }
        }
    }

    private val lastProgressAt = ConcurrentHashMap<String, Long>()
    private val lastProgressValue = ConcurrentHashMap<String, Double>()

    private fun sendProgress(id: String, progress: Double, force: Boolean = false) {
        val clamped = progress.coerceIn(0.0, 1.0)
        val now = System.currentTimeMillis()
        if (!force) {
            val lastAt = lastProgressAt[id] ?: 0L
            val lastVal = lastProgressValue[id] ?: -1.0
            if (now - lastAt < 120 && abs(clamped - lastVal) < 0.02) return
        }
        lastProgressAt[id] = now
        lastProgressValue[id] = clamped
        val sink = eventSink ?: return
        mainHandler.post {
            try {
                sink.success(mapOf<String, Any?>("id" to id, "progress" to clamped))
            } catch (ignored: Throwable) {
            }
        }
    }

    private fun checkCancelled(flag: AtomicBoolean) {
        if (flag.get()) throw CancelledException()
    }

    // ------------------------------------------------------------------
    // Argument helpers
    // ------------------------------------------------------------------

    private fun Map<*, *>.str(key: String): String? = (this[key] as? String)?.takeIf { it.isNotEmpty() }
    private fun Map<*, *>.bool(key: String, default: Boolean = false): Boolean =
        (this[key] as? Boolean) ?: default

    private fun Map<*, *>.int(key: String, default: Int = 0): Int = when (val v = this[key]) {
        is Number -> v.toInt()
        else -> default
    }

    private fun Map<*, *>.dbl(key: String, default: Double = 0.0): Double = when (val v = this[key]) {
        is Number -> v.toDouble()
        else -> default
    }

    private fun Map<*, *>.hasNum(key: String): Boolean = this[key] is Number

    private fun requireFile(path: String?, what: String = "Input file"): File {
        if (path.isNullOrEmpty()) throw MediaException("$what path is missing")
        val file = File(path)
        if (!file.isFile) throw MediaException("$what not found: ${file.name}")
        if (file.length() > MAX_INPUT_BYTES) {
            throw MediaException("$what is larger than 500 MB, which is not supported")
        }
        if (file.length() == 0L) throw MediaException("$what is empty")
        return file
    }

    private fun ensureParent(file: File) {
        val parent = file.absoluteFile.parentFile
        if (parent != null && !parent.exists()) parent.mkdirs()
    }

    private fun deleteQuietly(file: File?) {
        try {
            if (file != null && file.exists()) file.delete()
        } catch (ignored: Throwable) {
        }
    }

    // ------------------------------------------------------------------
    // Probe
    // ------------------------------------------------------------------

    private class ProbeInfo(
        val durationMs: Long,
        val width: Int,          // display width (rotation applied)
        val height: Int,         // display height
        val codedWidth: Int,
        val codedHeight: Int,
        val rotation: Int,       // 0/90/180/270 clockwise to display
        val videoMime: String?,
        val audioMime: String?,
        val frameRate: Double,
        val bitrate: Int,
        val audioSampleRate: Int,
        val audioChannels: Int
    ) {
        val hasVideo: Boolean get() = videoMime != null
        val hasAudio: Boolean get() = audioMime != null
    }

    private fun probeFile(path: String): ProbeInfo {
        requireFile(path)
        var videoMime: String? = null
        var audioMime: String? = null
        var codedW = 0
        var codedH = 0
        var frameRate = 0.0
        var rotation = 0
        var durationMs = 0L
        var bitrate = 0
        var sampleRate = 0
        var channels = 0

        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(path)
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (format.containsKey(MediaFormat.KEY_DURATION)) {
                    durationMs = max(durationMs, format.getLong(MediaFormat.KEY_DURATION) / 1000)
                }
                when {
                    mime.startsWith("video/") && videoMime == null -> {
                        videoMime = mime
                        if (format.containsKey(MediaFormat.KEY_WIDTH)) {
                            codedW = format.getInteger(MediaFormat.KEY_WIDTH)
                        }
                        if (format.containsKey(MediaFormat.KEY_HEIGHT)) {
                            codedH = format.getInteger(MediaFormat.KEY_HEIGHT)
                        }
                        if (format.containsKey(MediaFormat.KEY_ROTATION)) {
                            rotation = format.getInteger(MediaFormat.KEY_ROTATION)
                        }
                        frameRate = readFrameRate(format)
                        if (format.containsKey(MediaFormat.KEY_BIT_RATE)) {
                            bitrate += format.getInteger(MediaFormat.KEY_BIT_RATE)
                        }
                    }
                    mime.startsWith("audio/") && audioMime == null -> {
                        audioMime = mime
                        if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                        if (format.containsKey(MediaFormat.KEY_BIT_RATE)) {
                            bitrate += format.getInteger(MediaFormat.KEY_BIT_RATE)
                        }
                    }
                }
            }
        } catch (e: MediaException) {
            throw e
        } catch (t: Throwable) {
            throw MediaException("Could not read this media file. It may be corrupted or in an unsupported format.")
        } finally {
            try {
                extractor.release()
            } catch (ignored: Throwable) {
            }
        }

        // Retriever fills gaps (rotation/duration/bitrate live in container metadata).
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            fun meta(key: Int): String? = try {
                retriever.extractMetadata(key)
            } catch (ignored: Throwable) {
                null
            }
            if (durationMs <= 0) {
                durationMs = meta(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            }
            if (codedW <= 0) {
                codedW = meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            }
            if (codedH <= 0) {
                codedH = meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            }
            val metaRotation =
                meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull()
            if (metaRotation != null) rotation = metaRotation
            if (bitrate <= 0) {
                bitrate = meta(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toIntOrNull() ?: 0
            }
            if (frameRate <= 0) {
                frameRate = meta(MediaMetadataRetriever.METADATA_KEY_CAPTURE_FRAMERATE)
                    ?.toDoubleOrNull() ?: 0.0
            }
        } catch (ignored: Throwable) {
            // Extractor data alone is usable.
        } finally {
            try {
                retriever.release()
            } catch (ignored: Throwable) {
            }
        }

        rotation = ((rotation % 360) + 360) % 360
        if (rotation % 90 != 0) rotation = 0
        val swapped = rotation == 90 || rotation == 270
        return ProbeInfo(
            durationMs = durationMs,
            width = if (swapped) codedH else codedW,
            height = if (swapped) codedW else codedH,
            codedWidth = codedW,
            codedHeight = codedH,
            rotation = rotation,
            videoMime = videoMime,
            audioMime = audioMime,
            frameRate = frameRate,
            bitrate = bitrate,
            audioSampleRate = sampleRate,
            audioChannels = channels
        )
    }

    private fun readFrameRate(format: MediaFormat): Double {
        if (!format.containsKey(MediaFormat.KEY_FRAME_RATE)) return 0.0
        return try {
            format.getInteger(MediaFormat.KEY_FRAME_RATE).toDouble()
        } catch (ignored: Throwable) {
            try {
                format.getFloat(MediaFormat.KEY_FRAME_RATE).toDouble()
            } catch (ignored2: Throwable) {
                0.0
            }
        }
    }

    private fun probe(args: Map<*, *>): Map<String, Any?> {
        val path = args.str("path") ?: throw MediaException("Missing file path")
        val info = probeFile(path)
        return mapOf(
            "durationMs" to info.durationMs.coerceIn(0, Int.MAX_VALUE.toLong()).toInt(),
            "width" to info.width,
            "height" to info.height,
            "rotation" to info.rotation,
            "videoMime" to info.videoMime,
            "audioMime" to info.audioMime,
            "hasVideo" to info.hasVideo,
            "hasAudio" to info.hasAudio,
            "frameRate" to info.frameRate,
            "bitrate" to info.bitrate
        )
    }

    // ------------------------------------------------------------------
    // Transcode options
    // ------------------------------------------------------------------

    private class Opts(val raw: Map<*, *>) {
        val trimStartMs: Long = max(0, raw.int("trimStartMs")).toLong()
        val trimEndMs: Long = max(0, raw.int("trimEndMs")).toLong()
        val reqWidth: Int = raw.int("width")
        val reqHeight: Int = raw.int("height")
        val hasCrop: Boolean =
            raw.hasNum("cropLeft") && raw.hasNum("cropTop") &&
                raw.hasNum("cropWidth") && raw.hasNum("cropHeight")
        val cropLeft: Double = raw.dbl("cropLeft").coerceIn(0.0, 1.0)
        val cropTop: Double = raw.dbl("cropTop").coerceIn(0.0, 1.0)
        val cropWidth: Double = raw.dbl("cropWidth").coerceIn(0.01, 1.0)
        val cropHeight: Double = raw.dbl("cropHeight").coerceIn(0.01, 1.0)
        val rotationDeg: Int = (((raw.int("rotationDeg") % 360) + 360) % 360 / 90) * 90
        val flipH: Boolean = raw.bool("flipH")
        val flipV: Boolean = raw.bool("flipV")
        val speed: Double = raw.dbl("speed", 1.0).let { if (it <= 0.0) 1.0 else it.coerceIn(0.25, 4.0) }
        val fps: Int = raw.int("fps").coerceIn(0, 120)
        val videoBitrate: Int = raw.int("videoBitrate")
        val audioBitrate: Int = raw.int("audioBitrate")
        var videoCodec: String = (raw.str("videoCodec") ?: "h264").lowercase()
        val container: String = (raw.str("container") ?: "mp4").lowercase()
        var audioOnly: Boolean = raw.bool("audioOnly")
        var audioCodec: String = (raw.str("audioCodec") ?: "aac").lowercase()
        val dropAudio: Boolean = raw.bool("dropAudio")
        val loopCount: Int = raw.int("loopCount", 1).coerceIn(1, 100)
        val reverse: Boolean = raw.bool("reverse")
        val watermarkText: String? = raw.str("watermarkText")
        val subtitlesPath: String? = raw.str("subtitlesPath")
        val hasBlur: Boolean =
            raw.hasNum("blurX") && raw.hasNum("blurY") && raw.hasNum("blurW") && raw.hasNum("blurH") &&
                raw.dbl("blurW") > 0.0 && raw.dbl("blurH") > 0.0
        val blurX: Double = raw.dbl("blurX").coerceIn(0.0, 1.0)
        val blurY: Double = raw.dbl("blurY").coerceIn(0.0, 1.0)
        val blurW: Double = raw.dbl("blurW").coerceIn(0.0, 1.0)
        val blurH: Double = raw.dbl("blurH").coerceIn(0.0, 1.0)
        val replaceAudioPath: String? = raw.str("replaceAudioPath")
        val gifInput: Boolean = raw.bool("gifInput")
    }

    private class Segment(
        val path: String,
        val probe: ProbeInfo,
        val trimStartMs: Long,
        val trimEndMs: Long // exclusive-ish end, already resolved (> trimStartMs)
    ) {
        val durationMs: Long get() = max(0L, trimEndMs - trimStartMs)
    }

    private fun videoMimeFor(codec: String): String = when (codec) {
        "h264" -> MediaFormat.MIMETYPE_VIDEO_AVC
        "hevc" -> MediaFormat.MIMETYPE_VIDEO_HEVC
        "vp9" -> MediaFormat.MIMETYPE_VIDEO_VP9
        "vp8" -> MediaFormat.MIMETYPE_VIDEO_VP8
        else -> throw MediaException("Unsupported video codec: $codec")
    }

    private fun audioMimeFor(codec: String): String = when (codec) {
        "aac" -> MediaFormat.MIMETYPE_AUDIO_AAC
        "opus" -> MediaFormat.MIMETYPE_AUDIO_OPUS
        "vorbis" -> MediaFormat.MIMETYPE_AUDIO_VORBIS
        else -> throw MediaException("Unsupported audio codec: $codec")
    }

    private fun hasEncoder(mime: String): Boolean {
        return try {
            val list = MediaCodecList(MediaCodecList.REGULAR_CODECS)
            list.codecInfos.any { info ->
                info.isEncoder && info.supportedTypes.any { it.equals(mime, ignoreCase = true) }
            }
        } catch (ignored: Throwable) {
            false
        }
    }

    private fun muxerFormatFor(container: String): Int = when (container) {
        "mp4", "m4a" -> MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4
        "webm" -> {
            if (Build.VERSION.SDK_INT < 29) {
                throw MediaException("WebM output needs Android 10 or newer")
            }
            MediaMuxer.OutputFormat.MUXER_OUTPUT_WEBM
        }
        "ogg" -> {
            if (Build.VERSION.SDK_INT < 29) {
                throw MediaException("OGG output needs Android 10 or newer")
            }
            MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG
        }
        else -> throw MediaException("Unsupported container: $container")
    }

    private fun even(value: Int): Int {
        val v = max(2, value)
        return if (v % 2 == 0) v else v - 1
    }

    /**
     * Output dimensions from the first segment's display size, crop,
     * additional rotation and any requested width/height (one of them may
     * be 0 = derive from aspect). Always even, capped at 3840x2160.
     */
    private fun computeOutputDims(displayW: Int, displayH: Int, opts: Opts): Pair<Int, Int> {
        var srcW = max(2, displayW)
        var srcH = max(2, displayH)
        if (opts.hasCrop) {
            srcW = max(2, (srcW * opts.cropWidth).roundToInt())
            srcH = max(2, (srcH * opts.cropHeight).roundToInt())
        }
        if (opts.rotationDeg == 90 || opts.rotationDeg == 270) {
            val t = srcW; srcW = srcH; srcH = t
        }
        var outW: Int
        var outH: Int
        when {
            opts.reqWidth > 0 && opts.reqHeight > 0 -> {
                outW = opts.reqWidth; outH = opts.reqHeight
            }
            opts.reqWidth > 0 -> {
                outW = opts.reqWidth
                outH = (opts.reqWidth.toDouble() * srcH / srcW).roundToInt()
            }
            opts.reqHeight > 0 -> {
                outH = opts.reqHeight
                outW = (opts.reqHeight.toDouble() * srcW / srcH).roundToInt()
            }
            else -> {
                outW = srcW; outH = srcH
            }
        }
        if (outW > MAX_OUT_W || outH > MAX_OUT_H) {
            throw MediaException("Output size ${outW}x$outH is larger than the 3840x2160 limit. Choose a smaller size.")
        }
        return Pair(even(outW), even(outH))
    }

    private fun resolveSegment(path: String, opts: Opts): Segment {
        val info = probeFile(path)
        val duration = info.durationMs
        val start = if (duration > 0) min(opts.trimStartMs, max(0L, duration - 1)) else opts.trimStartMs
        var end = when {
            opts.trimEndMs > 0 -> opts.trimEndMs
            duration > 0 -> duration
            else -> 0L
        }
        if (duration > 0) end = min(end, duration)
        if (end <= start) {
            throw MediaException("The selected trim range is empty")
        }
        return Segment(path, info, start, end)
    }

    // ------------------------------------------------------------------
    // Transcode orchestration
    // ------------------------------------------------------------------

    private fun transcode(id: String, args: Map<*, *>, flag: AtomicBoolean): Map<String, Any?> {
        val outputPath = args.str("output") ?: throw MediaException("Missing output path")
        val outputFile = File(outputPath)
        ensureParent(outputFile)
        val optsMap = (args["options"] as? Map<*, *>) ?: emptyMap<String, Any?>()
        val opts = Opts(optsMap)
        val notes = ArrayList<String>()

        val mergeInputs = (optsMap["mergeInputs"] as? List<*>)?.mapNotNull { it as? String }
            ?.filter { it.isNotEmpty() }
        val isMerge = !mergeInputs.isNullOrEmpty()
        if (isMerge && opts.gifInput) throw MediaException("GIF input cannot be combined with merge")
        if (isMerge && opts.reverse) throw MediaException("Reverse cannot be combined with merging several files")
        if (opts.gifInput && opts.reverse) throw MediaException("Reverse is not supported for GIF input")

        if (opts.container == "ogg" || opts.container == "m4a") opts.audioOnly = true
        if (opts.gifInput && opts.audioOnly) throw MediaException("A GIF has no audio to extract")

        // Container/codec compatibility, adjusting defaults with a note
        // instead of failing jobs that only picked a container.
        when (opts.container) {
            "mp4", "m4a" -> {
                if (opts.videoCodec == "vp9" || opts.videoCodec == "vp8") {
                    throw MediaException("${opts.videoCodec.uppercase()} video cannot go in an MP4 file. Use WebM for ${opts.videoCodec.uppercase()}.")
                }
                if (opts.audioCodec == "vorbis") {
                    throw MediaException("Vorbis audio cannot go in an MP4/M4A file. Use OGG or WebM.")
                }
                if (opts.audioCodec == "opus" && opts.container == "m4a") {
                    opts.audioCodec = "aac"
                    notes.add("M4A uses AAC audio, so the audio was encoded as AAC.")
                }
            }
            "webm" -> {
                if (opts.videoCodec == "h264" || opts.videoCodec == "hevc") {
                    opts.videoCodec = "vp9"
                    notes.add("WebM uses VP9 video, so the video was encoded as VP9.")
                }
                if (opts.audioCodec == "aac") {
                    opts.audioCodec = "opus"
                    notes.add("WebM uses Opus audio, so the audio was encoded as Opus.")
                }
            }
            "ogg" -> {
                if (opts.audioCodec == "aac") {
                    opts.audioCodec = "opus"
                    notes.add("OGG uses Opus audio, so the audio was encoded as Opus.")
                }
            }
            else -> throw MediaException("Unsupported container: ${opts.container}")
        }
        // Validate container/API early (also gives the API 29 gate).
        val muxerFormat = muxerFormatFor(opts.container)

        if (!opts.audioOnly) {
            val mime = videoMimeFor(opts.videoCodec)
            if (!hasEncoder(mime)) {
                val name = when (opts.videoCodec) {
                    "hevc" -> "HEVC (H.265)"
                    "vp9" -> "VP9"
                    "vp8" -> "VP8"
                    else -> "H.264"
                }
                throw MediaException("This device has no $name video encoder")
            }
        }
        val wantAudioTrack = !opts.dropAudio && !opts.gifInput
        if (wantAudioTrack || opts.audioOnly) {
            if (opts.audioCodec == "opus" && Build.VERSION.SDK_INT < 29) {
                throw MediaException("Opus encoding needs Android 10 or newer")
            }
            if (!hasEncoder(audioMimeFor(opts.audioCodec))) {
                val name = when (opts.audioCodec) {
                    "opus" -> "Opus"
                    "vorbis" -> "Vorbis"
                    else -> "AAC"
                }
                throw MediaException("This device has no $name audio encoder")
            }
        }
        if (opts.speed != 1.0) {
            notes.add("Speed change resamples the audio, so the pitch changes too.")
        }

        // Segments
        val segments: List<Segment>
        var gifInfo: GifInfo? = null
        if (opts.gifInput) {
            val input = args.str("input") ?: throw MediaException("Missing input path")
            requireFile(input)
            gifInfo = readGifInfo(input)
            val start = min(opts.trimStartMs, max(0L, gifInfo.durationMs - 1))
            var end = if (opts.trimEndMs > 0) opts.trimEndMs else gifInfo.durationMs
            end = min(end, gifInfo.durationMs)
            if (end <= start) throw MediaException("The selected trim range is empty")
            val fakeProbe = ProbeInfo(
                durationMs = gifInfo.durationMs, width = gifInfo.width, height = gifInfo.height,
                codedWidth = gifInfo.width, codedHeight = gifInfo.height, rotation = 0,
                videoMime = "image/gif", audioMime = null, frameRate = 0.0, bitrate = 0,
                audioSampleRate = 0, audioChannels = 0
            )
            segments = listOf(Segment(input, fakeProbe, start, end))
        } else if (isMerge) {
            segments = mergeInputs!!.map { path ->
                requireFile(path)
                resolveSegment(path, opts)
            }
        } else {
            val input = args.str("input") ?: throw MediaException("Missing input path")
            requireFile(input)
            segments = listOf(resolveSegment(input, opts))
        }

        val totalSourceMs = segments.sumOf { it.durationMs } * opts.loopCount
        if (totalSourceMs > MAX_DURATION_MS) {
            throw MediaException("This job is longer than 30 minutes, which is not supported")
        }
        if (opts.reverse) {
            val seg = segments[0]
            if (seg.durationMs > MAX_REVERSE_MS) {
                throw MediaException("Reverse is limited to 60 seconds. Trim the clip first.")
            }
            val downscaled = (opts.reqWidth in 1..1280) || (opts.reqHeight in 1..720)
            if ((seg.probe.width > 1280 || seg.probe.height > 720) && !downscaled) {
                throw MediaException("Reverse is limited to 720p. Choose an output height of 720 or less.")
            }
        }
        if (!opts.audioOnly && !opts.gifInput) {
            for (seg in segments) {
                if (!seg.probe.hasVideo) {
                    throw MediaException(
                        if (isMerge) "One of the files to merge has no video track: ${File(seg.path).name}"
                        else "This file has no video track. Use an audio-only option instead."
                    )
                }
            }
        }

        // Audio source decision
        var replaceProbe: ProbeInfo? = null
        if (opts.replaceAudioPath != null && !opts.dropAudio && !opts.gifInput) {
            requireFile(opts.replaceAudioPath, "Replacement audio file")
            replaceProbe = probeFile(opts.replaceAudioPath)
            if (!replaceProbe.hasAudio) {
                throw MediaException("The replacement file has no audio track")
            }
        }
        val anySegmentAudio = segments.any { it.probe.hasAudio }
        val hasAudio = when {
            opts.dropAudio || opts.gifInput -> false
            replaceProbe != null -> true
            opts.audioOnly -> {
                if (!anySegmentAudio) throw MediaException("This file has no audio track")
                true
            }
            else -> anySegmentAudio
        }
        if (!opts.audioOnly && !opts.dropAudio && !opts.gifInput && replaceProbe == null && !anySegmentAudio) {
            notes.add("The input had no audio track, so the output is silent.")
        }

        val first = segments[0].probe
        val outDims = if (opts.audioOnly) Pair(0, 0)
        else computeOutputDims(first.width, first.height, opts)
        val targetFps = when {
            opts.fps > 0 -> opts.fps
            opts.gifInput -> 20
            first.frameRate > 0 -> first.frameRate.roundToInt().coerceIn(1, 60)
            else -> 30
        }

        val cues = if (opts.subtitlesPath != null && !opts.audioOnly) {
            requireFile(opts.subtitlesPath, "Subtitles file")
            parseSrt(File(opts.subtitlesPath))
        } else emptyList()
        if (opts.subtitlesPath != null && cues.isEmpty() && !opts.audioOnly) {
            notes.add("No subtitle cues were found in the SRT file, so none were burned in.")
        }

        val totalOutMs = (totalSourceMs / opts.speed).roundToLong()
        val progress = ProgressTracker(id, totalSourceMs.toDouble())

        val tempVideo: File?
        val tempAudio: File?
        try {
            checkCancelled(flag)
            if (opts.audioOnly) {
                encodeAudioTrack(
                    segments, opts, replaceProbe, totalOutMs, outputFile, muxerFormat,
                    progress, flag
                )
                tempVideo = null; tempAudio = null
            } else if (!hasAudio) {
                encodeVideoTrack(
                    segments, opts, gifInfo, outDims.first, outDims.second, targetFps,
                    cues, outputFile, muxerFormat, progress, flag
                )
                tempVideo = null; tempAudio = null
            } else {
                val dir = outputFile.absoluteFile.parentFile ?: File(".")
                val stamp = System.nanoTime()
                tempVideo = File(dir, ".vorinkit_video_$stamp.tmp")
                tempAudio = File(dir, ".vorinkit_audio_$stamp.tmp")
                try {
                    progress.phase(0.0, 0.75)
                    encodeVideoTrack(
                        segments, opts, gifInfo, outDims.first, outDims.second, targetFps,
                        cues, tempVideo, muxerFormat, progress, flag
                    )
                    progress.phase(0.75, 0.95)
                    encodeAudioTrack(
                        segments, opts, replaceProbe, totalOutMs, tempAudio, muxerFormat,
                        progress, flag
                    )
                    progress.phase(0.95, 1.0)
                    remux(tempVideo, tempAudio, outputFile, muxerFormat, flag)
                    progress.report(1.0)
                } finally {
                    deleteQuietly(tempVideo)
                    deleteQuietly(tempAudio)
                }
            }
        } catch (t: Throwable) {
            deleteQuietly(outputFile)
            throw t
        }

        if (!outputFile.isFile || outputFile.length() == 0L) {
            deleteQuietly(outputFile)
            throw MediaException("Encoding produced no output. The input may use an unsupported codec.")
        }
        return mapOf(
            "output" to outputFile.absolutePath,
            "durationMs" to totalOutMs.coerceIn(0, Int.MAX_VALUE.toLong()).toInt(),
            "width" to outDims.first,
            "height" to outDims.second,
            "note" to if (notes.isEmpty()) null else notes.joinToString(" ")
        )
    }

    /** Maps per-phase source-time progress onto 0..1. */
    private class ProgressTracker(val id: String, val totalSourceMs: Double) {
        private var phaseStart = 0.0
        private var phaseEnd = 1.0
        fun phase(start: Double, end: Double) {
            phaseStart = start; phaseEnd = end
        }

        fun reportSource(doneSourceMs: Double) {
            val fraction = if (totalSourceMs <= 0) 0.0
            else (doneSourceMs / totalSourceMs).coerceIn(0.0, 1.0)
            report(phaseStart + (phaseEnd - phaseStart) * fraction)
        }

        fun report(fraction: Double) {
            // sendProgress is on the enclosing object; route through it.
            MediaEngine.sendProgress(id, fraction)
        }
    }

    // ------------------------------------------------------------------
    // Single-track encoder + muxer with a drain thread
    // ------------------------------------------------------------------

    /**
     * Owns one MediaCodec encoder and a single-track MediaMuxer. A drain
     * thread moves encoded samples to the muxer so the producer (GL
     * rendering / PCM feeding) can never deadlock against a full encoder
     * output queue.
     */
    private class TrackEncoder(
        mime: String,
        format: MediaFormat,
        outputFile: File,
        muxerFormat: Int,
        val isVideo: Boolean
    ) {
        val encoder: MediaCodec = try {
            MediaCodec.createEncoderByType(mime)
        } catch (t: Throwable) {
            throw MediaException("This device could not create a $mime encoder")
        }
        private val muxer: MediaMuxer
        var inputSurface: Surface? = null
            private set

        @Volatile
        var drainError: Throwable? = null
            private set

        @Volatile
        private var aborting = false
        private var drainThread: Thread? = null
        private var trackIndex = -1
        private var muxerStarted = false
        var samplesWritten = 0L
            private set

        init {
            try {
                encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                if (isVideo) inputSurface = encoder.createInputSurface()
                muxer = MediaMuxer(outputFile.absolutePath, muxerFormat)
            } catch (t: Throwable) {
                try {
                    encoder.release()
                } catch (ignored: Throwable) {
                }
                if (t is MediaException) throw t
                throw MediaException("Could not start the encoder: ${t.message ?: t.javaClass.simpleName}")
            }
        }

        fun start() {
            encoder.start()
            val thread = Thread({ drainLoop() }, "vorinkit-media-drain")
            thread.isDaemon = true
            drainThread = thread
            thread.start()
        }

        private fun drainLoop() {
            val info = MediaCodec.BufferInfo()
            try {
                while (true) {
                    if (aborting) return
                    val index = try {
                        encoder.dequeueOutputBuffer(info, 10_000)
                    } catch (t: Throwable) {
                        if (aborting) return
                        throw t
                    }
                    when {
                        index == MediaCodec.INFO_TRY_AGAIN_LATER -> continue
                        index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            if (muxerStarted) throw MediaException("Encoder format changed twice")
                            trackIndex = muxer.addTrack(encoder.outputFormat)
                            muxer.start()
                            muxerStarted = true
                        }
                        index >= 0 -> {
                            val buffer = encoder.getOutputBuffer(index)
                            if (buffer != null && info.size > 0 &&
                                (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0
                            ) {
                                if (!muxerStarted) {
                                    throw MediaException("Encoder produced data before its format")
                                }
                                buffer.position(info.offset)
                                buffer.limit(info.offset + info.size)
                                muxer.writeSampleData(trackIndex, buffer, info)
                                samplesWritten++
                            }
                            val eos = (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                            encoder.releaseOutputBuffer(index, false)
                            if (eos) return
                        }
                    }
                }
            } catch (t: Throwable) {
                if (!aborting) drainError = t
            }
        }

        fun checkDrainError() {
            val error = drainError
            if (error != null) {
                if (error is MediaException) throw error
                throw MediaException("Encoding failed: ${error.message ?: error.javaClass.simpleName}")
            }
        }

        /** Signal end of stream, wait for the drain thread, stop everything. */
        fun finish() {
            try {
                if (isVideo) {
                    try {
                        encoder.signalEndOfInputStream()
                    } catch (ignored: Throwable) {
                    }
                }
                drainThread?.join(30_000)
                if (drainThread?.isAlive == true) {
                    aborting = true
                    drainThread?.join(2_000)
                }
                checkDrainError()
                if (!muxerStarted || samplesWritten == 0L) {
                    throw MediaException("Encoding produced no data. The input may use an unsupported codec.")
                }
            } finally {
                releaseAll(stopMuxer = muxerStarted)
            }
        }

        fun abort() {
            aborting = true
            try {
                drainThread?.join(2_000)
            } catch (ignored: Throwable) {
            }
            releaseAll(stopMuxer = false)
        }

        private fun releaseAll(stopMuxer: Boolean) {
            try {
                encoder.stop()
            } catch (ignored: Throwable) {
            }
            try {
                encoder.release()
            } catch (ignored: Throwable) {
            }
            try {
                inputSurface?.release()
            } catch (ignored: Throwable) {
            }
            inputSurface = null
            if (stopMuxer) {
                try {
                    muxer.stop()
                } catch (ignored: Throwable) {
                }
            }
            try {
                muxer.release()
            } catch (ignored: Throwable) {
            }
        }
    }

    // ------------------------------------------------------------------
    // EGL + GL renderer
    // ------------------------------------------------------------------

    private class EglCore(surface: Surface, width: Int, height: Int) {
        private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
        private var context: EGLContext = EGL14.EGL_NO_CONTEXT
        private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE

        init {
            display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            if (display == EGL14.EGL_NO_DISPLAY) throw MediaException("Could not open the graphics display")
            val version = IntArray(2)
            if (!EGL14.eglInitialize(display, version, 0, version, 1)) {
                throw MediaException("Could not initialise graphics")
            }
            var config = chooseConfig(recordable = true)
            if (config == null) config = chooseConfig(recordable = false)
            if (config == null) throw MediaException("No suitable graphics configuration on this device")
            val contextAttribs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
            context = EGL14.eglCreateContext(display, config, EGL14.EGL_NO_CONTEXT, contextAttribs, 0)
            if (context == EGL14.EGL_NO_CONTEXT) throw MediaException("Could not create a graphics context")
            val surfaceAttribs = intArrayOf(EGL14.EGL_NONE)
            eglSurface = EGL14.eglCreateWindowSurface(display, config, surface, surfaceAttribs, 0)
            if (eglSurface == EGL14.EGL_NO_SURFACE) {
                throw MediaException("Could not create a graphics surface for the encoder")
            }
            if (!EGL14.eglMakeCurrent(display, eglSurface, eglSurface, context)) {
                throw MediaException("Could not make the graphics context current")
            }
            GLES20.glViewport(0, 0, width, height)
        }

        private fun chooseConfig(recordable: Boolean): EGLConfig? {
            val attribs = ArrayList<Int>()
            attribs.add(EGL14.EGL_RED_SIZE); attribs.add(8)
            attribs.add(EGL14.EGL_GREEN_SIZE); attribs.add(8)
            attribs.add(EGL14.EGL_BLUE_SIZE); attribs.add(8)
            attribs.add(EGL14.EGL_ALPHA_SIZE); attribs.add(8)
            attribs.add(EGL14.EGL_RENDERABLE_TYPE); attribs.add(EGL14.EGL_OPENGL_ES2_BIT)
            if (recordable) {
                attribs.add(0x3142) // EGL_RECORDABLE_ANDROID
                attribs.add(1)
            }
            attribs.add(EGL14.EGL_NONE)
            val configs = arrayOfNulls<EGLConfig>(1)
            val num = IntArray(1)
            val ok = EGL14.eglChooseConfig(
                display, attribs.toIntArray(), 0, configs, 0, 1, num, 0
            )
            return if (ok && num[0] > 0) configs[0] else null
        }

        fun setPresentationTime(ptsUs: Long) {
            android.opengl.EGLExt.eglPresentationTimeANDROID(display, eglSurface, ptsUs * 1000)
        }

        fun swapBuffers() {
            if (!EGL14.eglSwapBuffers(display, eglSurface)) {
                throw MediaException("Graphics frame submission failed")
            }
        }

        fun release() {
            try {
                EGL14.eglMakeCurrent(
                    display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT
                )
            } catch (ignored: Throwable) {
            }
            try {
                if (eglSurface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, eglSurface)
            } catch (ignored: Throwable) {
            }
            try {
                if (context != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, context)
            } catch (ignored: Throwable) {
            }
            try {
                if (display != EGL14.EGL_NO_DISPLAY) EGL14.eglTerminate(display)
            } catch (ignored: Throwable) {
            }
            eglSurface = EGL14.EGL_NO_SURFACE
            context = EGL14.EGL_NO_CONTEXT
            display = EGL14.EGL_NO_DISPLAY
        }
    }

    /**
     * Draws one textured quad (external OES for decoder frames, 2D for
     * bitmaps) applying crop/flip/rotation in texture coordinates, an
     * optional pixelate region in the fragment shader, and optional
     * watermark/subtitle overlay quads.
     */
    private class GlRenderer(private val outW: Int, private val outH: Int) {
        private var externalProgram = 0
        private var tex2dProgram = 0
        private var overlayTexture = 0
        private var overlayBitmapKey: String? = null
        private var watermarkTexture = 0

        init {
            externalProgram = buildProgram(external = true)
            tex2dProgram = buildProgram(external = false)
            GLES20.glDisable(GLES20.GL_DEPTH_TEST)
            GLES20.glClearColor(0f, 0f, 0f, 1f)
        }

        private fun buildProgram(external: Boolean): Int {
            val vertex = """
                attribute vec4 aPosition;
                attribute vec2 aTexCoord;
                attribute vec2 aOutNorm;
                varying vec2 vTexCoord;
                varying vec2 vOutNorm;
                uniform mat4 uTexMatrix;
                void main() {
                    gl_Position = aPosition;
                    vTexCoord = (uTexMatrix * vec4(aTexCoord, 0.0, 1.0)).xy;
                    vOutNorm = aOutNorm;
                }
            """.trimIndent()
            val fragment = if (external) """
                #extension GL_OES_EGL_image_external : require
                precision mediump float;
                varying vec2 vTexCoord;
                varying vec2 vOutNorm;
                uniform samplerExternalOES uTexture;
                uniform vec4 uBlurRect;
                uniform vec2 uBlurBlock;
                void main() {
                    vec2 coord = vTexCoord;
                    if (uBlurRect.z > 0.0 &&
                        vOutNorm.x >= uBlurRect.x && vOutNorm.x <= uBlurRect.x + uBlurRect.z &&
                        vOutNorm.y >= uBlurRect.y && vOutNorm.y <= uBlurRect.y + uBlurRect.w) {
                        coord = floor(coord / uBlurBlock) * uBlurBlock + uBlurBlock * 0.5;
                    }
                    gl_FragColor = texture2D(uTexture, coord);
                }
            """.trimIndent() else """
                precision mediump float;
                varying vec2 vTexCoord;
                varying vec2 vOutNorm;
                uniform sampler2D uTexture;
                uniform vec4 uBlurRect;
                uniform vec2 uBlurBlock;
                uniform float uAlpha;
                void main() {
                    vec2 coord = vTexCoord;
                    if (uBlurRect.z > 0.0 &&
                        vOutNorm.x >= uBlurRect.x && vOutNorm.x <= uBlurRect.x + uBlurRect.z &&
                        vOutNorm.y >= uBlurRect.y && vOutNorm.y <= uBlurRect.y + uBlurRect.w) {
                        coord = floor(coord / uBlurBlock) * uBlurBlock + uBlurBlock * 0.5;
                    }
                    vec4 color = texture2D(uTexture, coord);
                    gl_FragColor = vec4(color.rgb, color.a * uAlpha);
                }
            """.trimIndent()
            val vs = compileShader(GLES20.GL_VERTEX_SHADER, vertex)
            val fs = compileShader(GLES20.GL_FRAGMENT_SHADER, fragment)
            val program = GLES20.glCreateProgram()
            GLES20.glAttachShader(program, vs)
            GLES20.glAttachShader(program, fs)
            GLES20.glLinkProgram(program)
            val status = IntArray(1)
            GLES20.glGetProgramiv(program, GLES20.GL_LINK_STATUS, status, 0)
            if (status[0] == 0) {
                throw MediaException("Graphics shader link failed: ${GLES20.glGetProgramInfoLog(program)}")
            }
            GLES20.glDeleteShader(vs)
            GLES20.glDeleteShader(fs)
            return program
        }

        private fun compileShader(type: Int, source: String): Int {
            val shader = GLES20.glCreateShader(type)
            GLES20.glShaderSource(shader, source)
            GLES20.glCompileShader(shader)
            val status = IntArray(1)
            GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, status, 0)
            if (status[0] == 0) {
                throw MediaException("Graphics shader compile failed: ${GLES20.glGetShaderInfoLog(shader)}")
            }
            return shader
        }

        fun createExternalTexture(): Int {
            val ids = IntArray(1)
            GLES20.glGenTextures(1, ids, 0)
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, ids[0])
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE
            )
            return ids[0]
        }

        fun createBitmapTexture(): Int {
            val ids = IntArray(1)
            GLES20.glGenTextures(1, ids, 0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, ids[0])
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
            return ids[0]
        }

        fun uploadBitmap(textureId: Int, bitmap: Bitmap) {
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textureId)
            GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, bitmap, 0)
        }

        fun deleteTexture(textureId: Int) {
            if (textureId != 0) GLES20.glDeleteTextures(1, intArrayOf(textureId), 0)
        }

        fun setWatermark(bitmap: Bitmap?) {
            if (bitmap == null) return
            if (watermarkTexture == 0) watermarkTexture = createBitmapTexture()
            uploadBitmap(watermarkTexture, bitmap)
        }

        /** Uploads (or clears) the current subtitle bitmap, cached by cue key. */
        fun setSubtitle(key: String?, bitmap: Bitmap?) {
            if (key == overlayBitmapKey) return
            overlayBitmapKey = key
            if (bitmap == null) return
            if (overlayTexture == 0) overlayTexture = createBitmapTexture()
            uploadBitmap(overlayTexture, bitmap)
        }

        /**
         * Inverse-map one output-normalised point (top-left origin) to
         * source texture coordinates. Pipeline being inverted:
         * source display -> crop -> flip -> extra rotation -> output,
         * and coded frame -> source rotation -> source display.
         * [external] textures use bottom-left origin; bitmaps uploaded
         * with GLUtils have their top row at v=0.
         */
        private fun texCoordFor(
            outU: Double, outV: Double, opts: Opts, sourceRotation: Int, external: Boolean
        ): Pair<Float, Float> {
            var u = outU
            var v = outV
            // Undo additional clockwise rotation.
            when (opts.rotationDeg) {
                90 -> { val t = u; u = v; v = 1.0 - t }
                180 -> { u = 1.0 - u; v = 1.0 - v }
                270 -> { val t = u; u = 1.0 - v; v = t }
            }
            // Undo flips (self-inverse).
            if (opts.flipH) u = 1.0 - u
            if (opts.flipV) v = 1.0 - v
            // Crop window in source display space.
            if (opts.hasCrop) {
                u = opts.cropLeft + u * opts.cropWidth
                v = opts.cropTop + v * opts.cropHeight
            }
            // Undo source display rotation to reach coded orientation.
            when (sourceRotation) {
                90 -> { val t = u; u = v; v = 1.0 - t }
                180 -> { u = 1.0 - u; v = 1.0 - v }
                270 -> { val t = u; u = 1.0 - v; v = t }
            }
            val texV = if (external) 1.0 - v else v
            return Pair(u.toFloat(), texV.toFloat())
        }

        /**
         * Draw the main frame. [fitW]/[fitH] are the display size of this
         * segment; when its aspect differs from the output (merge), the
         * frame is letterboxed inside the output instead of stretched.
         */
        fun drawFrame(
            textureId: Int,
            external: Boolean,
            texMatrix: FloatArray,
            opts: Opts,
            sourceRotation: Int,
            fitW: Int,
            fitH: Int,
            watermarkBitmap: Bitmap?,
            subtitleBitmap: Bitmap?
        ) {
            GLES20.glViewport(0, 0, outW, outH)
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
            GLES20.glDisable(GLES20.GL_BLEND)

            // Letterbox viewport preserving this segment's aspect.
            var viewW = outW
            var viewH = outH
            if (fitW > 0 && fitH > 0) {
                val srcAspect = fitW.toDouble() / fitH
                val outAspect = outW.toDouble() / outH
                if (abs(srcAspect - outAspect) > 0.01) {
                    if (srcAspect > outAspect) {
                        viewH = max(2, (outW / srcAspect).roundToInt())
                    } else {
                        viewW = max(2, (outH * srcAspect).roundToInt())
                    }
                }
            }
            val viewX = (outW - viewW) / 2
            val viewY = (outH - viewH) / 2
            GLES20.glViewport(viewX, viewY, viewW, viewH)

            val program = if (external) externalProgram else tex2dProgram
            GLES20.glUseProgram(program)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(
                if (external) GLES11Ext.GL_TEXTURE_EXTERNAL_OES else GLES20.GL_TEXTURE_2D,
                textureId
            )
            GLES20.glUniform1i(GLES20.glGetUniformLocation(program, "uTexture"), 0)
            GLES20.glUniformMatrix4fv(
                GLES20.glGetUniformLocation(program, "uTexMatrix"), 1, false, texMatrix, 0
            )
            if (!external) {
                GLES20.glUniform1f(GLES20.glGetUniformLocation(program, "uAlpha"), 1f)
            }
            if (opts.hasBlur) {
                GLES20.glUniform4f(
                    GLES20.glGetUniformLocation(program, "uBlurRect"),
                    opts.blurX.toFloat(), opts.blurY.toFloat(),
                    opts.blurW.toFloat(), opts.blurH.toFloat()
                )
                val blockU = (16.0 / max(1, outW)).toFloat()
                val blockV = (16.0 / max(1, outH)).toFloat()
                GLES20.glUniform2f(
                    GLES20.glGetUniformLocation(program, "uBlurBlock"), blockU, blockV
                )
            } else {
                GLES20.glUniform4f(
                    GLES20.glGetUniformLocation(program, "uBlurRect"), 0f, 0f, 0f, 0f
                )
                GLES20.glUniform2f(
                    GLES20.glGetUniformLocation(program, "uBlurBlock"), 0.01f, 0.01f
                )
            }

            // Corners: bottom-left, bottom-right, top-left, top-right (NDC).
            val corners = arrayOf(
                doubleArrayOf(0.0, 1.0), doubleArrayOf(1.0, 1.0),
                doubleArrayOf(0.0, 0.0), doubleArrayOf(1.0, 0.0)
            )
            val positions = floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)
            val texCoords = FloatArray(8)
            val outNorm = FloatArray(8)
            for (i in corners.indices) {
                val tc = texCoordFor(corners[i][0], corners[i][1], opts, sourceRotation, external)
                texCoords[i * 2] = tc.first
                texCoords[i * 2 + 1] = tc.second
                outNorm[i * 2] = corners[i][0].toFloat()
                outNorm[i * 2 + 1] = corners[i][1].toFloat()
            }
            drawQuad(program, positions, texCoords, outNorm)

            // Overlays in full-output space.
            GLES20.glViewport(0, 0, outW, outH)
            if (watermarkBitmap != null && watermarkTexture != 0) {
                val margin = max(8, outW / 60)
                drawOverlay(
                    watermarkTexture, watermarkBitmap,
                    outW - watermarkBitmap.width - margin,
                    outH - watermarkBitmap.height - margin
                )
            }
            if (subtitleBitmap != null && overlayTexture != 0) {
                val margin = max(10, outH / 24)
                drawOverlay(
                    overlayTexture, subtitleBitmap,
                    (outW - subtitleBitmap.width) / 2,
                    outH - subtitleBitmap.height - margin
                )
            }
        }

        private fun drawOverlay(textureId: Int, bitmap: Bitmap, leftPx: Int, topPx: Int) {
            val program = tex2dProgram
            GLES20.glUseProgram(program)
            GLES20.glEnable(GLES20.GL_BLEND)
            GLES20.glBlendFunc(GLES20.GL_SRC_ALPHA, GLES20.GL_ONE_MINUS_SRC_ALPHA)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textureId)
            GLES20.glUniform1i(GLES20.glGetUniformLocation(program, "uTexture"), 0)
            val identity = floatArrayOf(
                1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f
            )
            GLES20.glUniformMatrix4fv(
                GLES20.glGetUniformLocation(program, "uTexMatrix"), 1, false, identity, 0
            )
            GLES20.glUniform1f(GLES20.glGetUniformLocation(program, "uAlpha"), 1f)
            GLES20.glUniform4f(GLES20.glGetUniformLocation(program, "uBlurRect"), 0f, 0f, 0f, 0f)
            GLES20.glUniform2f(GLES20.glGetUniformLocation(program, "uBlurBlock"), 0.01f, 0.01f)

            val x0 = (leftPx.toDouble() / outW * 2 - 1).toFloat()
            val x1 = ((leftPx + bitmap.width).toDouble() / outW * 2 - 1).toFloat()
            val yTop = (1 - topPx.toDouble() / outH * 2).toFloat()
            val yBottom = (1 - (topPx + bitmap.height).toDouble() / outH * 2).toFloat()
            // BL, BR, TL, TR. Bitmap top row is v=0 after GLUtils upload.
            val positions = floatArrayOf(x0, yBottom, x1, yBottom, x0, yTop, x1, yTop)
            val texCoords = floatArrayOf(0f, 1f, 1f, 1f, 0f, 0f, 1f, 0f)
            val outNorm = FloatArray(8)
            drawQuad(program, positions, texCoords, outNorm)
            GLES20.glDisable(GLES20.GL_BLEND)
        }

        private fun drawQuad(
            program: Int, positions: FloatArray, texCoords: FloatArray, outNorm: FloatArray
        ) {
            fun buffer(data: FloatArray): java.nio.FloatBuffer {
                val bb = ByteBuffer.allocateDirect(data.size * 4)
                bb.order(ByteOrder.nativeOrder())
                val fb = bb.asFloatBuffer()
                fb.put(data)
                fb.position(0)
                return fb
            }
            val posLoc = GLES20.glGetAttribLocation(program, "aPosition")
            val texLoc = GLES20.glGetAttribLocation(program, "aTexCoord")
            val normLoc = GLES20.glGetAttribLocation(program, "aOutNorm")
            GLES20.glEnableVertexAttribArray(posLoc)
            GLES20.glVertexAttribPointer(posLoc, 2, GLES20.GL_FLOAT, false, 0, buffer(positions))
            GLES20.glEnableVertexAttribArray(texLoc)
            GLES20.glVertexAttribPointer(texLoc, 2, GLES20.GL_FLOAT, false, 0, buffer(texCoords))
            if (normLoc >= 0) {
                GLES20.glEnableVertexAttribArray(normLoc)
                GLES20.glVertexAttribPointer(normLoc, 2, GLES20.GL_FLOAT, false, 0, buffer(outNorm))
            }
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            GLES20.glDisableVertexAttribArray(posLoc)
            GLES20.glDisableVertexAttribArray(texLoc)
            if (normLoc >= 0) GLES20.glDisableVertexAttribArray(normLoc)
        }

        fun release() {
            deleteTexture(overlayTexture)
            deleteTexture(watermarkTexture)
            overlayTexture = 0
            watermarkTexture = 0
            if (externalProgram != 0) GLES20.glDeleteProgram(externalProgram)
            if (tex2dProgram != 0) GLES20.glDeleteProgram(tex2dProgram)
            externalProgram = 0
            tex2dProgram = 0
        }
    }

    // ------------------------------------------------------------------
    // Text overlays + SRT
    // ------------------------------------------------------------------

    private fun makeWatermarkBitmap(text: String, outW: Int, outH: Int): Bitmap {
        val textSize = (outH * 0.04f).coerceIn(14f, 72f)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        paint.textSize = textSize
        val maxWidth = outW * 0.6f
        var shown = text
        while (paint.measureText(shown) > maxWidth && shown.length > 4) {
            shown = shown.dropLast(4)
        }
        if (shown != text) shown = shown.trimEnd() + "…"
        val pad = textSize * 0.45f
        val width = ceil(paint.measureText(shown) + pad * 2).toInt().coerceAtLeast(2)
        val height = ceil(textSize * 1.5f).toInt().coerceAtLeast(2)
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val bg = Paint(Paint.ANTI_ALIAS_FLAG)
        bg.color = 0x66000000
        canvas.drawRoundRect(
            RectF(0f, 0f, width.toFloat(), height.toFloat()),
            height * 0.25f, height * 0.25f, bg
        )
        val fm = paint.fontMetrics
        val baseline = height / 2f - (fm.ascent + fm.descent) / 2f
        paint.color = 0xE6FFFFFF.toInt()
        canvas.drawText(shown, pad, baseline, paint)
        return bitmap
    }

    private fun makeSubtitleBitmap(text: String, outW: Int, outH: Int): Bitmap {
        val textSize = (outH * 0.045f).coerceIn(16f, 80f)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        paint.textSize = textSize
        paint.textAlign = Paint.Align.CENTER
        val maxWidth = outW * 0.9f
        val lines = ArrayList<String>()
        for (rawLine in text.split("\n")) {
            var line = ""
            for (word in rawLine.split(" ")) {
                val candidate = if (line.isEmpty()) word else "$line $word"
                if (paint.measureText(candidate) > maxWidth && line.isNotEmpty()) {
                    lines.add(line)
                    line = word
                } else {
                    line = candidate
                }
            }
            if (line.isNotEmpty()) lines.add(line)
        }
        val shown = if (lines.isEmpty()) listOf(text) else lines.take(3)
        val pad = textSize * 0.5f
        val contentWidth = shown.maxOf { paint.measureText(it) }
        val width = ceil(contentWidth + pad * 2).toInt().coerceIn(2, max(2, outW))
        val lineHeight = textSize * 1.25f
        val height = ceil(lineHeight * shown.size + pad).toInt().coerceAtLeast(2)
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val bg = Paint(Paint.ANTI_ALIAS_FLAG)
        bg.color = 0x8C000000.toInt()
        canvas.drawRoundRect(
            RectF(0f, 0f, width.toFloat(), height.toFloat()),
            height * 0.18f, height * 0.18f, bg
        )
        paint.color = 0xFFFFFFFF.toInt()
        val fm = paint.fontMetrics
        var baseline = pad / 2f + lineHeight / 2f - (fm.ascent + fm.descent) / 2f
        for (line in shown) {
            canvas.drawText(line, width / 2f, baseline, paint)
            baseline += lineHeight
        }
        return bitmap
    }

    private class Cue(val startMs: Long, val endMs: Long, val text: String)

    private fun parseSrt(file: File): List<Cue> {
        val text = try {
            file.readText(Charsets.UTF_8)
        } catch (ignored: Throwable) {
            try {
                file.readText(Charsets.ISO_8859_1)
            } catch (ignored2: Throwable) {
                throw MediaException("Could not read the subtitles file")
            }
        }
        val timePattern = Regex(
            """(\d+):(\d{2}):(\d{2})[,.](\d{1,3})\s*-->\s*(\d+):(\d{2}):(\d{2})[,.](\d{1,3})"""
        )
        fun toMs(h: String, m: String, s: String, ms: String): Long =
            h.toLong() * 3600000 + m.toLong() * 60000 + s.toLong() * 1000 +
                ms.padEnd(3, '0').toLong()
        val cues = ArrayList<Cue>()
        val blocks = text.replace("\r\n", "\n").replace('\r', '\n').split(Regex("\n\\s*\n"))
        for (block in blocks) {
            val lines = block.lines().map { it.trim() }.filter { it.isNotEmpty() }
            if (lines.isEmpty()) continue
            val timeLineIndex = lines.indexOfFirst { timePattern.containsMatchIn(it) }
            if (timeLineIndex < 0) continue
            val match = timePattern.find(lines[timeLineIndex]) ?: continue
            val g = match.groupValues
            val start = toMs(g[1], g[2], g[3], g[4])
            val end = toMs(g[5], g[6], g[7], g[8])
            val cueText = lines.drop(timeLineIndex + 1)
                .joinToString("\n")
                .replace(Regex("<[^>]+>"), "")
                .replace(Regex("\\{[^}]+}"), "")
                .trim()
            if (cueText.isNotEmpty() && end > start) cues.add(Cue(start, end, cueText))
        }
        return cues.sortedBy { it.startMs }
    }

    private fun cueAt(cues: List<Cue>, timeMs: Long): Cue? {
        // Linear scan is fine: cues are checked once per rendered frame
        // and typical files have at most a few thousand cues.
        for (cue in cues) {
            if (timeMs < cue.startMs) return null
            if (timeMs < cue.endMs) return cue
        }
        return null
    }

    // ------------------------------------------------------------------
    // Video encoding
    // ------------------------------------------------------------------

    private class GifInfo(val width: Int, val height: Int, val durationMs: Long)

    private fun readGifInfo(path: String): GifInfo {
        val movie = try {
            @Suppress("DEPRECATION")
            Movie.decodeFile(path)
        } catch (t: Throwable) {
            null
        } ?: throw MediaException("Could not decode this GIF file")
        if (movie.width() <= 0 || movie.height() <= 0) {
            throw MediaException("Could not decode this GIF file")
        }
        if (movie.width() > MAX_OUT_W || movie.height() > MAX_OUT_H) {
            throw MediaException("This GIF is larger than 3840x2160, which is not supported")
        }
        val duration = movie.duration().toLong()
        if (duration <= 0) {
            throw MediaException("This GIF has no animation frames to convert")
        }
        return GifInfo(movie.width(), movie.height(), duration)
    }

    /** Display dims of a segment after crop + extra rotation (for letterboxing). */
    private fun segmentFitDims(seg: Segment, opts: Opts): Pair<Int, Int> {
        var w = max(2, seg.probe.width)
        var h = max(2, seg.probe.height)
        if (opts.hasCrop) {
            w = max(2, (w * opts.cropWidth).roundToInt())
            h = max(2, (h * opts.cropHeight).roundToInt())
        }
        if (opts.rotationDeg == 90 || opts.rotationDeg == 270) {
            val t = w; w = h; h = t
        }
        return Pair(w, h)
    }

    /**
     * Owns the video encoder, EGL and renderer for one job and presents
     * frames at output timestamps, applying fps drop/duplicate pacing
     * and overlay selection.
     */
    private class VideoPresenter(
        private val opts: Opts,
        private val outW: Int,
        private val outH: Int,
        targetFps: Int,
        private val cues: List<Cue>,
        outputFile: File,
        muxerFormat: Int,
        private val flag: AtomicBoolean
    ) {
        private val track: TrackEncoder
        private lateinit var egl: EglCore
        lateinit var renderer: GlRenderer
            private set
        val externalTextureId: Int
        val bitmapTextureId: Int
        private val watermarkBitmap: Bitmap?
        private var subtitleBitmap: Bitmap? = null
        private var subtitleKey: String? = null
        private var lastPtsUs = -1L
        private var nextDueUs = -1L
        private val frameIntervalUs: Long =
            if (opts.fps > 0) 1_000_000L / opts.fps else 0L
        var framesRendered = 0L
            private set
        private var released = false

        init {
            val mime = MediaEngine.videoMimeFor(opts.videoCodec)
            val format = MediaFormat.createVideoFormat(mime, outW, outH)
            format.setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface
            )
            val autoBitrate = (outW.toDouble() * outH * max(1, targetFps) * 0.1).roundToInt()
            val scaled = when (opts.videoCodec) {
                "hevc", "vp9" -> (autoBitrate * 0.65).roundToInt()
                "vp8" -> (autoBitrate * 0.8).roundToInt()
                else -> autoBitrate
            }
            val bitrate = if (opts.videoBitrate > 0) opts.videoBitrate.coerceIn(50_000, 50_000_000)
            else scaled.coerceIn(200_000, 25_000_000)
            format.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            format.setInteger(MediaFormat.KEY_FRAME_RATE, max(1, targetFps))
            format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
            try {
                format.setInteger(
                    MediaFormat.KEY_BITRATE_MODE,
                    MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_VBR
                )
            } catch (ignored: Throwable) {
            }
            track = TrackEncoder(mime, format, outputFile, muxerFormat, isVideo = true)
            try {
                track.start()
                val surface = track.inputSurface
                    ?: throw MediaException("Encoder did not provide an input surface")
                egl = EglCore(surface, outW, outH)
                renderer = GlRenderer(outW, outH)
                externalTextureId = renderer.createExternalTexture()
                bitmapTextureId = renderer.createBitmapTexture()
                watermarkBitmap = opts.watermarkText?.let {
                    MediaEngine.makeWatermarkBitmap(it, outW, outH)
                }
                if (watermarkBitmap != null) renderer.setWatermark(watermarkBitmap)
            } catch (t: Throwable) {
                if (::renderer.isInitialized) {
                    try { renderer.release() } catch (ignored: Throwable) {}
                }
                if (::egl.isInitialized) {
                    try { egl.release() } catch (ignored: Throwable) {}
                }
                track.abort()
                throw t
            }
        }

        fun checkDrainError() = track.checkDrainError()

        fun present(
            textureId: Int,
            external: Boolean,
            texMatrix: FloatArray,
            sourceRotation: Int,
            fitW: Int,
            fitH: Int,
            outPtsUs: Long,
            cueTimeMs: Long,
            applyFpsPacing: Boolean
        ) {
            if (flag.get()) throw CancelledException()
            track.checkDrainError()
            if (applyFpsPacing && frameIntervalUs > 0) {
                if (nextDueUs < 0) nextDueUs = outPtsUs
                if (outPtsUs < nextDueUs - frameIntervalUs / 2) return // drop
                var duplicates = 0
                while (nextDueUs <= outPtsUs + frameIntervalUs / 2) {
                    renderAt(
                        textureId, external, texMatrix, sourceRotation,
                        fitW, fitH, nextDueUs, cueTimeMs
                    )
                    nextDueUs += frameIntervalUs
                    duplicates++
                    if (duplicates > opts.fps * 2 + 2) {
                        // Long gap (e.g. sparse frames): jump the grid
                        // instead of flooding the encoder with duplicates.
                        nextDueUs = outPtsUs + frameIntervalUs
                        break
                    }
                }
            } else {
                renderAt(
                    textureId, external, texMatrix, sourceRotation,
                    fitW, fitH, outPtsUs, cueTimeMs
                )
            }
        }

        private fun renderAt(
            textureId: Int,
            external: Boolean,
            texMatrix: FloatArray,
            sourceRotation: Int,
            fitW: Int,
            fitH: Int,
            ptsUs: Long,
            cueTimeMs: Long
        ) {
            var pts = max(0L, ptsUs)
            if (pts <= lastPtsUs) pts = lastPtsUs + 1000
            lastPtsUs = pts

            val cue = if (cues.isEmpty()) null else MediaEngine.cueAt(cues, cueTimeMs)
            val key = cue?.let { "${it.startMs}:${it.text.hashCode()}" }
            if (key != subtitleKey) {
                subtitleKey = key
                val old = subtitleBitmap
                subtitleBitmap = cue?.let { MediaEngine.makeSubtitleBitmap(it.text, outW, outH) }
                renderer.setSubtitle(key, subtitleBitmap)
                old?.recycle()
            }

            val effectiveFitW = if (opts.reqWidth > 0 && opts.reqHeight > 0) outW else fitW
            val effectiveFitH = if (opts.reqWidth > 0 && opts.reqHeight > 0) outH else fitH
            egl.setPresentationTime(pts)
            renderer.drawFrame(
                textureId, external, texMatrix, opts, sourceRotation,
                effectiveFitW, effectiveFitH, watermarkBitmap, subtitleBitmap
            )
            egl.swapBuffers()
            framesRendered++
        }

        fun finish() {
            if (released) return
            released = true
            try {
                renderer.release()
            } catch (ignored: Throwable) {
            }
            try {
                egl.release()
            } catch (ignored: Throwable) {
            }
            subtitleBitmap?.recycle()
            watermarkBitmap?.recycle()
            track.finish()
        }

        fun abort() {
            if (released) return
            released = true
            try {
                renderer.release()
            } catch (ignored: Throwable) {
            }
            try {
                egl.release()
            } catch (ignored: Throwable) {
            }
            subtitleBitmap?.recycle()
            watermarkBitmap?.recycle()
            track.abort()
        }
    }

    private class FrameWaiter {
        private val lock = Object()
        private var available = false
        val thread = HandlerThread("vorinkit-frame-waiter")
        val handler: Handler

        init {
            thread.start()
            handler = Handler(thread.looper)
        }

        val listener = SurfaceTexture.OnFrameAvailableListener {
            synchronized(lock) {
                available = true
                lock.notifyAll()
            }
        }

        fun reset() {
            synchronized(lock) { available = false }
        }

        fun await() {
            synchronized(lock) {
                if (!available) {
                    try {
                        lock.wait(700)
                    } catch (ignored: InterruptedException) {
                    }
                }
                available = false
            }
        }

        fun release() {
            try {
                thread.quitSafely()
            } catch (ignored: Throwable) {
            }
        }
    }

    private fun encodeVideoTrack(
        segments: List<Segment>,
        opts: Opts,
        gifInfo: GifInfo?,
        outW: Int,
        outH: Int,
        targetFps: Int,
        cues: List<Cue>,
        outputFile: File,
        muxerFormat: Int,
        progress: ProgressTracker,
        flag: AtomicBoolean
    ) {
        val presenter = VideoPresenter(
            opts, outW, outH, targetFps, cues, outputFile, muxerFormat, flag
        )
        try {
            when {
                opts.gifInput && gifInfo != null ->
                    encodeGifFrames(segments[0], gifInfo, opts, presenter, targetFps, progress, flag)
                opts.reverse ->
                    encodeReverseFrames(segments[0], opts, presenter, targetFps, progress, flag)
                else ->
                    encodeNormalVideo(segments, opts, presenter, progress, flag)
            }
            if (presenter.framesRendered == 0L) {
                throw MediaException("No video frames could be decoded from this file")
            }
            presenter.finish()
        } catch (t: Throwable) {
            presenter.abort()
            throw t
        }
    }

    private fun encodeNormalVideo(
        segments: List<Segment>,
        opts: Opts,
        presenter: VideoPresenter,
        progress: ProgressTracker,
        flag: AtomicBoolean
    ) {
        val waiter = FrameWaiter()
        val surfaceTexture = SurfaceTexture(presenter.externalTextureId)
        surfaceTexture.setOnFrameAvailableListener(waiter.listener, waiter.handler)
        try {
            var offsetUs = 0L
            var doneSourceMs = 0.0
            for (loop in 0 until opts.loopCount) {
                for (seg in segments) {
                    checkCancelled(flag)
                    decodeVideoSegment(
                        seg, opts, presenter, surfaceTexture, waiter,
                        offsetUs, doneSourceMs, progress, flag
                    )
                    offsetUs += (seg.durationMs * 1000.0 / opts.speed).roundToLong()
                    doneSourceMs += seg.durationMs
                    progress.reportSource(doneSourceMs)
                }
            }
        } finally {
            try {
                surfaceTexture.release()
            } catch (ignored: Throwable) {
            }
            waiter.release()
        }
    }

    private fun decodeVideoSegment(
        seg: Segment,
        opts: Opts,
        presenter: VideoPresenter,
        surfaceTexture: SurfaceTexture,
        waiter: FrameWaiter,
        offsetUs: Long,
        doneSourceBaseMs: Double,
        progress: ProgressTracker,
        flag: AtomicBoolean
    ) {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var decoderSurface: Surface? = null
        try {
            extractor.setDataSource(seg.path)
            var trackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("video/")) {
                    trackIndex = i
                    format = f
                    break
                }
            }
            if (trackIndex < 0 || format == null) {
                throw MediaException("This file has no video track")
            }
            val mime = format.getString(MediaFormat.KEY_MIME)!!
            extractor.selectTrack(trackIndex)
            if (seg.trimStartMs > 0) {
                extractor.seekTo(seg.trimStartMs * 1000, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            }
            surfaceTexture.setDefaultBufferSize(
                max(2, seg.probe.codedWidth), max(2, seg.probe.codedHeight)
            )
            decoderSurface = Surface(surfaceTexture)
            decoder = try {
                MediaCodec.createDecoderByType(mime)
            } catch (t: Throwable) {
                throw MediaException("This device cannot decode $mime video")
            }
            decoder.configure(format, decoderSurface, null, 0)
            decoder.start()

            val fit = segmentFitDims(seg, opts)
            val trimStartUs = seg.trimStartMs * 1000
            val trimEndUs = seg.trimEndMs * 1000
            val maxInput = if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                max(64 * 1024, format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
            } else 4 * 1024 * 1024
            val sampleBuffer = ByteBuffer.allocate(maxInput)
            val info = MediaCodec.BufferInfo()
            val texMatrix = FloatArray(16)
            var inputDone = false
            var outputDone = false
            var lastActivity = System.currentTimeMillis()

            while (!outputDone) {
                checkCancelled(flag)
                presenter.checkDrainError()
                if (System.currentTimeMillis() - lastActivity > 20_000) {
                    throw MediaException("Video decoding stalled. The file may be corrupted or use an unsupported codec.")
                }
                if (!inputDone) {
                    val inIndex = decoder.dequeueInputBuffer(10_000)
                    if (inIndex >= 0) {
                        val sampleTime = extractor.sampleTime
                        if (sampleTime < 0 || sampleTime >= trimEndUs) {
                            decoder.queueInputBuffer(
                                inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputDone = true
                        } else {
                            val inputBuffer = decoder.getInputBuffer(inIndex)
                            sampleBuffer.clear()
                            val size = extractor.readSampleData(sampleBuffer, 0)
                            if (size < 0) {
                                decoder.queueInputBuffer(
                                    inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                )
                                inputDone = true
                            } else {
                                inputBuffer?.clear()
                                sampleBuffer.position(0)
                                sampleBuffer.limit(size)
                                inputBuffer?.put(sampleBuffer)
                                decoder.queueInputBuffer(inIndex, 0, size, sampleTime, 0)
                                extractor.advance()
                            }
                        }
                        lastActivity = System.currentTimeMillis()
                    }
                }
                val outIndex = decoder.dequeueOutputBuffer(info, 10_000)
                when {
                    outIndex >= 0 -> {
                        lastActivity = System.currentTimeMillis()
                        val eos = (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        val ptsUs = info.presentationTimeUs
                        // Note: BufferInfo.size is meaningless (often 0)
                        // for surface output; decide purely by timestamp.
                        val render = ptsUs >= trimStartUs - 40_000 &&
                            ptsUs < trimEndUs + 40_000
                        if (render) waiter.reset()
                        decoder.releaseOutputBuffer(outIndex, render)
                        if (render) {
                            waiter.await()
                            surfaceTexture.updateTexImage()
                            surfaceTexture.getTransformMatrix(texMatrix)
                            val relativeUs = max(0L, ptsUs - trimStartUs)
                            val outPtsUs = offsetUs + (relativeUs / opts.speed).roundToLong()
                            presenter.present(
                                presenter.externalTextureId, true, texMatrix,
                                seg.probe.rotation, fit.first, fit.second,
                                outPtsUs, ptsUs / 1000, applyFpsPacing = true
                            )
                            progress.reportSource(
                                doneSourceBaseMs +
                                    min(seg.durationMs.toDouble(), relativeUs / 1000.0)
                            )
                        }
                        if (eos) outputDone = true
                    }
                    outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        lastActivity = System.currentTimeMillis()
                    }
                }
            }
        } finally {
            try {
                decoder?.stop()
            } catch (ignored: Throwable) {
            }
            try {
                decoder?.release()
            } catch (ignored: Throwable) {
            }
            try {
                decoderSurface?.release()
            } catch (ignored: Throwable) {
            }
            try {
                extractor.release()
            } catch (ignored: Throwable) {
            }
        }
    }

    private fun encodeGifFrames(
        seg: Segment,
        gifInfo: GifInfo,
        opts: Opts,
        presenter: VideoPresenter,
        targetFps: Int,
        progress: ProgressTracker,
        flag: AtomicBoolean
    ) {
        @Suppress("DEPRECATION")
        val movie = Movie.decodeFile(seg.path)
            ?: throw MediaException("Could not decode this GIF file")
        val stepMs = max(10L, 1000L / max(1, targetFps))
        val framesPerLoop = ceil(seg.durationMs.toDouble() / stepMs).toLong()
        if (framesPerLoop * opts.loopCount > 36_000) {
            throw MediaException("This GIF is too long to convert at this frame rate")
        }
        // Cap the working bitmap; GL scales it to the output size.
        val scale = min(1.0, min(1920.0 / gifInfo.width, 1080.0 / gifInfo.height))
        val bmpW = even((gifInfo.width * scale).roundToInt())
        val bmpH = even((gifInfo.height * scale).roundToInt())
        val bitmap = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val fit = segmentFitDims(seg, opts)
        val identity = floatArrayOf(
            1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f
        )
        try {
            var offsetUs = 0L
            var doneSourceMs = 0.0
            for (loop in 0 until opts.loopCount) {
                var t = seg.trimStartMs
                while (t < seg.trimEndMs) {
                    checkCancelled(flag)
                    canvas.drawColor(0xFF000000.toInt())
                    canvas.save()
                    if (scale != 1.0) canvas.scale(scale.toFloat(), scale.toFloat())
                    @Suppress("DEPRECATION")
                    movie.setTime(t.toInt())
                    @Suppress("DEPRECATION")
                    movie.draw(canvas, 0f, 0f)
                    canvas.restore()
                    presenter.renderer.uploadBitmap(presenter.bitmapTextureId, bitmap)
                    val outPtsUs = offsetUs +
                        ((t - seg.trimStartMs) * 1000.0 / opts.speed).roundToLong()
                    presenter.present(
                        presenter.bitmapTextureId, false, identity, 0,
                        fit.first, fit.second, outPtsUs, t, applyFpsPacing = false
                    )
                    progress.reportSource(doneSourceMs + (t - seg.trimStartMs))
                    t += stepMs
                }
                offsetUs += (seg.durationMs * 1000.0 / opts.speed).roundToLong()
                doneSourceMs += seg.durationMs
                progress.reportSource(doneSourceMs)
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun encodeReverseFrames(
        seg: Segment,
        opts: Opts,
        presenter: VideoPresenter,
        targetFps: Int,
        progress: ProgressTracker,
        flag: AtomicBoolean
    ) {
        val fps = targetFps.coerceIn(1, 60)
        val frameCount = max(1, ceil(seg.durationMs.toDouble() * fps / 1000.0).toInt())
        if (frameCount.toLong() * opts.loopCount > 36_000) {
            throw MediaException("This clip is too long to reverse at this frame rate")
        }
        val retriever = MediaMetadataRetriever()
        val fit = segmentFitDims(seg, opts)
        val identity = floatArrayOf(
            1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f
        )
        // Extract at most 720p; GL scales to the requested output.
        val extractScale = min(
            1.0, min(1280.0 / max(1, seg.probe.width), 720.0 / max(1, seg.probe.height))
        )
        val extractW = even((seg.probe.width * extractScale).roundToInt())
        val extractH = even((seg.probe.height * extractScale).roundToInt())
        var lastBitmap: Bitmap? = null
        try {
            retriever.setDataSource(seg.path)
            var offsetUs = 0L
            var doneSourceMs = 0.0
            for (loop in 0 until opts.loopCount) {
                for (i in 0 until frameCount) {
                    checkCancelled(flag)
                    val srcMs = (seg.trimEndMs - (i + 0.5) * 1000.0 / fps)
                        .roundToLong().coerceIn(seg.trimStartMs, max(seg.trimStartMs, seg.trimEndMs - 1))
                    var bitmap: Bitmap? = null
                    try {
                        bitmap = if (Build.VERSION.SDK_INT >= 27) {
                            retriever.getScaledFrameAtTime(
                                srcMs * 1000,
                                MediaMetadataRetriever.OPTION_CLOSEST, extractW, extractH
                            )
                        } else {
                            retriever.getFrameAtTime(
                                srcMs * 1000, MediaMetadataRetriever.OPTION_CLOSEST
                            )
                        }
                    } catch (ignored: Throwable) {
                    }
                    if (bitmap == null) {
                        try {
                            bitmap = retriever.getFrameAtTime(
                                srcMs * 1000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC
                            )
                        } catch (ignored: Throwable) {
                        }
                    }
                    if (bitmap == null) {
                        bitmap = lastBitmap
                            ?: throw MediaException("Could not extract frames from this video to reverse it")
                    }
                    presenter.renderer.uploadBitmap(presenter.bitmapTextureId, bitmap)
                    val outPtsUs = offsetUs +
                        (i * 1_000_000.0 / fps / opts.speed).roundToLong()
                    presenter.present(
                        presenter.bitmapTextureId, false, identity, 0,
                        fit.first, fit.second, outPtsUs, srcMs, applyFpsPacing = false
                    )
                    if (bitmap !== lastBitmap) {
                        lastBitmap?.recycle()
                        lastBitmap = bitmap
                    }
                    progress.reportSource(
                        doneSourceMs + seg.durationMs.toDouble() * (i + 1) / frameCount
                    )
                }
                offsetUs += (seg.durationMs * 1000.0 / opts.speed).roundToLong()
                doneSourceMs += seg.durationMs
                progress.reportSource(doneSourceMs)
            }
        } finally {
            lastBitmap?.recycle()
            try {
                retriever.release()
            } catch (ignored: Throwable) {
            }
        }
    }

    // ------------------------------------------------------------------
    // Audio decoding / resampling / encoding
    // ------------------------------------------------------------------

    /**
     * Decode the first audio track of [path] to 16-bit PCM.
     * [trimEndMs] <= 0 means to the end. [onStart] fires once before the
     * first PCM chunk with the source timestamp of that chunk (so callers
     * can prepend silence when audio starts late). Returns frames emitted.
     */
    private fun decodePcm(
        path: String,
        trimStartMs: Long,
        trimEndMs: Long,
        flag: AtomicBoolean,
        onStart: (firstPtsUs: Long, sampleRate: Int, channels: Int) -> Unit,
        onPcm: (samples: ShortArray, frames: Int, sampleRate: Int, channels: Int) -> Unit
    ): Long {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            var trackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    trackIndex = i
                    format = f
                    break
                }
            }
            if (trackIndex < 0 || format == null) {
                throw MediaException("This file has no audio track")
            }
            val mime = format.getString(MediaFormat.KEY_MIME)!!
            extractor.selectTrack(trackIndex)
            if (trimStartMs > 0) {
                extractor.seekTo(trimStartMs * 1000, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            }
            decoder = try {
                MediaCodec.createDecoderByType(mime)
            } catch (t: Throwable) {
                throw MediaException("This device cannot decode $mime audio")
            }
            decoder.configure(format, null, null, 0)
            decoder.start()

            var sampleRate = if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else 44100
            var channels = if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else 2
            var pcmEncoding = android.media.AudioFormat.ENCODING_PCM_16BIT

            val trimStartUs = trimStartMs * 1000
            val trimEndUs = if (trimEndMs > 0) trimEndMs * 1000 else Long.MAX_VALUE
            val maxInput = if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                max(16 * 1024, format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
            } else 256 * 1024
            val sampleBuffer = ByteBuffer.allocate(maxInput)
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var started = false
            var skipFrames = -1L
            var emittedFrames = 0L
            var lastActivity = System.currentTimeMillis()

            while (!outputDone) {
                checkCancelled(flag)
                if (System.currentTimeMillis() - lastActivity > 20_000) {
                    throw MediaException("Audio decoding stalled. The file may be corrupted or use an unsupported codec.")
                }
                if (!inputDone) {
                    val inIndex = decoder.dequeueInputBuffer(10_000)
                    if (inIndex >= 0) {
                        val sampleTime = extractor.sampleTime
                        if (sampleTime < 0 || sampleTime >= trimEndUs) {
                            decoder.queueInputBuffer(
                                inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputDone = true
                        } else {
                            val inputBuffer = decoder.getInputBuffer(inIndex)
                            sampleBuffer.clear()
                            val size = extractor.readSampleData(sampleBuffer, 0)
                            if (size < 0) {
                                decoder.queueInputBuffer(
                                    inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                )
                                inputDone = true
                            } else {
                                inputBuffer?.clear()
                                sampleBuffer.position(0)
                                sampleBuffer.limit(size)
                                inputBuffer?.put(sampleBuffer)
                                decoder.queueInputBuffer(inIndex, 0, size, sampleTime, 0)
                                extractor.advance()
                            }
                        }
                        lastActivity = System.currentTimeMillis()
                    }
                }
                val outIndex = decoder.dequeueOutputBuffer(info, 10_000)
                when {
                    outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        lastActivity = System.currentTimeMillis()
                        val outFormat = decoder.outputFormat
                        if (outFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            sampleRate = outFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (outFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            channels = outFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                        if (outFormat.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                            pcmEncoding = outFormat.getInteger(MediaFormat.KEY_PCM_ENCODING)
                        }
                    }
                    outIndex >= 0 -> {
                        lastActivity = System.currentTimeMillis()
                        val eos = (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        if (info.size > 0 && channels > 0 && sampleRate > 0) {
                            val buffer = decoder.getOutputBuffer(outIndex)
                            if (buffer != null) {
                                buffer.position(info.offset)
                                buffer.limit(info.offset + info.size)
                                val samples = pcmToShorts(buffer, pcmEncoding)
                                var frames = samples.size / channels
                                if (skipFrames < 0) {
                                    skipFrames = if (info.presentationTimeUs < trimStartUs) {
                                        (trimStartUs - info.presentationTimeUs) *
                                            sampleRate / 1_000_000
                                    } else 0L
                                    val firstPts = max(info.presentationTimeUs, trimStartUs)
                                    if (!started) {
                                        started = true
                                        onStart(firstPts, sampleRate, channels)
                                    }
                                }
                                var frameOffset = 0
                                if (skipFrames > 0) {
                                    val skip = min(skipFrames, frames.toLong()).toInt()
                                    frameOffset += skip
                                    frames -= skip
                                    skipFrames -= skip
                                }
                                if (trimEndMs > 0) {
                                    val maxFrames =
                                        (trimEndMs - trimStartMs) * sampleRate / 1000
                                    val remaining = maxFrames - emittedFrames
                                    if (remaining <= 0) {
                                        frames = 0
                                        outputDone = true
                                    } else if (frames > remaining) {
                                        frames = remaining.toInt()
                                        outputDone = true
                                    }
                                }
                                if (frames > 0) {
                                    val chunk = if (frameOffset == 0 &&
                                        frames * channels == samples.size
                                    ) {
                                        samples
                                    } else {
                                        samples.copyOfRange(
                                            frameOffset * channels,
                                            (frameOffset + frames) * channels
                                        )
                                    }
                                    onPcm(chunk, frames, sampleRate, channels)
                                    emittedFrames += frames
                                }
                            }
                        }
                        decoder.releaseOutputBuffer(outIndex, false)
                        if (eos) outputDone = true
                    }
                }
            }
            return emittedFrames
        } finally {
            try {
                decoder?.stop()
            } catch (ignored: Throwable) {
            }
            try {
                decoder?.release()
            } catch (ignored: Throwable) {
            }
            try {
                extractor.release()
            } catch (ignored: Throwable) {
            }
        }
    }

    private fun pcmToShorts(buffer: ByteBuffer, encoding: Int): ShortArray {
        return when (encoding) {
            android.media.AudioFormat.ENCODING_PCM_FLOAT -> {
                val floats = buffer.order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
                val out = ShortArray(floats.remaining())
                for (i in out.indices) {
                    out[i] = (floats.get(i).coerceIn(-1f, 1f) * 32767f).roundToInt().toShort()
                }
                out
            }
            android.media.AudioFormat.ENCODING_PCM_8BIT -> {
                val out = ShortArray(buffer.remaining())
                for (i in out.indices) {
                    out[i] = (((buffer.get(buffer.position() + i).toInt() and 0xFF) - 128) * 256)
                        .toShort()
                }
                out
            }
            else -> {
                val shorts = buffer.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                val out = ShortArray(shorts.remaining())
                shorts.get(out)
                out
            }
        }
    }

    /**
     * Streaming linear-interpolation resampler: source rate/channels to
     * target rate/channels, with [speed] folding into the ratio (pitch
     * changes with speed, which the job note discloses).
     */
    private class Resampler(
        private val targetRate: Int,
        private val targetChannels: Int,
        private val speed: Double,
        private val emit: (ShortArray, Int) -> Unit
    ) {
        private var srcRate = 0
        private var srcChannels = 0
        private var pending = FloatArray(0)
        private var pendingFrames = 0
        private var readPos = 0.0
        private val outBatch = ShortArray(4096 * 2)
        private var outFrames = 0

        fun feed(samples: ShortArray, frames: Int, rate: Int, channels: Int) {
            if (srcRate == 0) {
                srcRate = rate
                srcChannels = channels
            } else if (rate != srcRate || channels != srcChannels) {
                throw MediaException("The audio format changes mid-file, which is not supported")
            }
            // Convert channels into pending (target channel layout).
            val needed = (pendingFrames + frames) * targetChannels
            if (pending.size < needed) {
                pending = pending.copyOf(max(needed, pending.size * 2 + 8192))
            }
            var dst = pendingFrames * targetChannels
            for (f in 0 until frames) {
                val src = f * channels
                when {
                    targetChannels == 1 -> {
                        var sum = 0f
                        for (c in 0 until channels) sum += samples[src + c]
                        pending[dst++] = sum / channels
                    }
                    channels == 1 -> {
                        pending[dst++] = samples[src].toFloat()
                        pending[dst++] = samples[src].toFloat()
                    }
                    else -> {
                        pending[dst++] = samples[src].toFloat()
                        pending[dst++] = samples[src + 1].toFloat()
                    }
                }
            }
            pendingFrames += frames
            drain(final = false)
        }

        fun flush() {
            if (srcRate != 0) drain(final = true)
            flushBatch()
            pendingFrames = 0
            readPos = 0.0
        }

        /** Reset stream state between segments (keeps source format). */
        fun resetSegment() {
            flush()
            srcRate = 0
            srcChannels = 0
        }

        private fun drain(final: Boolean) {
            if (pendingFrames == 0) return
            val step = srcRate * speed / targetRate
            while (true) {
                val index = floor(readPos).toInt()
                if (index >= pendingFrames) break
                if (index + 1 >= pendingFrames && !final) break
                val frac = (readPos - index).toFloat()
                val nextIndex = min(index + 1, pendingFrames - 1)
                for (c in 0 until targetChannels) {
                    val a = pending[index * targetChannels + c]
                    val b = pending[nextIndex * targetChannels + c]
                    val value = a + (b - a) * frac
                    outBatch[outFrames * targetChannels + c] =
                        value.roundToInt().coerceIn(-32768, 32767).toShort()
                }
                outFrames++
                if (outFrames >= 4096) flushBatch()
                readPos += step
                if (final && readPos >= pendingFrames) break
            }
            val consumed = min(pendingFrames, floor(readPos).toInt())
            if (consumed > 0) {
                val remaining = pendingFrames - consumed
                System.arraycopy(
                    pending, consumed * targetChannels,
                    pending, 0, remaining * targetChannels
                )
                pendingFrames = remaining
                readPos -= consumed
            }
        }

        private fun flushBatch() {
            if (outFrames > 0) {
                emit(outBatch.copyOf(outFrames * targetChannels), outFrames)
                outFrames = 0
            }
        }
    }

    private class AudioEncoderSession(
        opts: Opts,
        val sampleRate: Int,
        val channels: Int,
        outputFile: File,
        muxerFormat: Int,
        private val flag: AtomicBoolean
    ) {
        private val track: TrackEncoder
        var framesWritten = 0L
            private set
        var maxFrames = Long.MAX_VALUE
        private var finished = false

        init {
            val mime = MediaEngine.audioMimeFor(opts.audioCodec)
            val format = MediaFormat.createAudioFormat(mime, sampleRate, channels)
            val autoBitrate = when (opts.audioCodec) {
                "opus" -> if (channels == 1) 64_000 else 96_000
                else -> if (channels == 1) 64_000 else 128_000
            }
            val bitrate = if (opts.audioBitrate > 0) {
                opts.audioBitrate.coerceIn(16_000, 512_000)
            } else autoBitrate
            format.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            format.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 64 * 1024)
            if (opts.audioCodec == "aac") {
                format.setInteger(
                    MediaFormat.KEY_AAC_PROFILE,
                    MediaCodecInfo.CodecProfileLevel.AACObjectLC
                )
            }
            track = TrackEncoder(mime, format, outputFile, muxerFormat, isVideo = false)
            try {
                track.start()
            } catch (t: Throwable) {
                track.abort()
                throw t
            }
        }

        fun feed(samples: ShortArray, frames: Int) {
            var offsetFrames = 0
            var remaining = frames
            while (remaining > 0) {
                if (flag.get()) throw CancelledException()
                track.checkDrainError()
                if (framesWritten >= maxFrames) return
                val allowed = min(remaining.toLong(), maxFrames - framesWritten).toInt()
                val inIndex = track.encoder.dequeueInputBuffer(10_000)
                if (inIndex < 0) continue
                val buffer = track.encoder.getInputBuffer(inIndex)
                    ?: throw MediaException("Audio encoder gave no input buffer")
                buffer.clear()
                val capacityFrames = buffer.capacity() / (2 * channels)
                val chunkFrames = min(allowed, max(1, capacityFrames))
                buffer.order(ByteOrder.LITTLE_ENDIAN)
                val shorts = buffer.asShortBuffer()
                shorts.put(samples, offsetFrames * channels, chunkFrames * channels)
                val ptsUs = framesWritten * 1_000_000L / sampleRate
                track.encoder.queueInputBuffer(
                    inIndex, 0, chunkFrames * channels * 2, ptsUs, 0
                )
                framesWritten += chunkFrames
                offsetFrames += chunkFrames
                remaining -= chunkFrames
            }
        }

        fun feedSilence(frames: Long) {
            var remaining = frames
            val zeros = ShortArray(4096 * channels)
            while (remaining > 0) {
                val chunk = min(remaining, 4096L).toInt()
                feed(zeros, chunk)
                remaining -= chunk
                if (framesWritten >= maxFrames) return
            }
        }

        /** Pad with silence until [targetFrames] total have been written. */
        fun padTo(targetFrames: Long) {
            if (framesWritten < targetFrames) feedSilence(targetFrames - framesWritten)
        }

        fun finish() {
            if (finished) return
            finished = true
            try {
                finishInternal()
            } catch (t: Throwable) {
                track.abort()
                throw t
            }
        }

        private fun finishInternal() {
            // Queue EOS on an input buffer.
            var queued = false
            val deadline = System.currentTimeMillis() + 10_000
            while (!queued && System.currentTimeMillis() < deadline) {
                track.checkDrainError()
                val inIndex = track.encoder.dequeueInputBuffer(10_000)
                if (inIndex >= 0) {
                    val ptsUs = framesWritten * 1_000_000L / sampleRate
                    track.encoder.queueInputBuffer(
                        inIndex, 0, 0, ptsUs, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                    )
                    queued = true
                }
            }
            track.finish()
        }

        fun abort() {
            if (finished) return
            finished = true
            track.abort()
        }
    }

    private fun snapAacRate(rate: Int): Int {
        val supported = intArrayOf(8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000)
        return supported.minByOrNull { abs(it - rate) } ?: 44100
    }

    private fun encodeAudioTrack(
        segments: List<Segment>,
        opts: Opts,
        replaceProbe: ProbeInfo?,
        totalOutMs: Long,
        outputFile: File,
        muxerFormat: Int,
        progress: ProgressTracker,
        flag: AtomicBoolean
    ) {
        val baseProbe = replaceProbe ?: segments.firstOrNull { it.probe.hasAudio }?.probe
        val isMerge = segments.size > 1
        val channels = if (isMerge) 2
        else (baseProbe?.audioChannels?.takeIf { it > 0 } ?: 2).coerceIn(1, 2)
        val sampleRate = when {
            opts.audioCodec == "opus" -> 48000
            isMerge -> 44100
            else -> snapAacRate(
                (baseProbe?.audioSampleRate?.takeIf { it > 0 } ?: 44100).coerceIn(8000, 96000)
            )
        }
        val session = AudioEncoderSession(opts, sampleRate, channels, outputFile, muxerFormat, flag)
        try {
            when {
                opts.reverse && replaceProbe == null -> {
                    val seg = segments[0]
                    encodeReversedAudio(
                        seg.path, seg.trimStartMs, seg.trimEndMs,
                        opts.speed, session, channels, progress, seg.durationMs, flag
                    )
                    // Repeat for loops by re-decoding (bounded by the 60 s cap).
                    for (loop in 1 until opts.loopCount) {
                        encodeReversedAudio(
                            seg.path, seg.trimStartMs, seg.trimEndMs,
                            opts.speed, session, channels, progress, seg.durationMs, flag
                        )
                    }
                }
                replaceProbe != null -> {
                    val targetFrames = totalOutMs * sampleRate / 1000
                    session.maxFrames = targetFrames
                    if (opts.reverse) {
                        encodeReversedAudio(
                            opts.replaceAudioPath!!, 0, totalOutMs,
                            1.0, session, channels, progress, totalOutMs, flag
                        )
                    } else {
                        val resampler = Resampler(sampleRate, channels, 1.0) { samples, frames ->
                            session.feed(samples, frames)
                        }
                        var decodedMs = 0.0
                        decodePcm(
                            opts.replaceAudioPath!!, 0, totalOutMs, flag,
                            onStart = { _, _, _ -> },
                            onPcm = { samples, frames, rate, ch ->
                                resampler.feed(samples, frames, rate, ch)
                                decodedMs += frames * 1000.0 / rate
                                progress.reportSource(decodedMs)
                            }
                        )
                        resampler.flush()
                    }
                    session.padTo(targetFrames)
                }
                else -> {
                    val resampler = Resampler(sampleRate, channels, opts.speed) { samples, frames ->
                        session.feed(samples, frames)
                    }
                    var doneSourceMs = 0.0
                    var cumulativeTargetFrames = 0L
                    for (loop in 0 until opts.loopCount) {
                        for (seg in segments) {
                            checkCancelled(flag)
                            cumulativeTargetFrames +=
                                (seg.durationMs * sampleRate / 1000.0 / opts.speed).roundToLong()
                            if (!seg.probe.hasAudio) {
                                // Keep merge/loop timing: silence for this segment.
                                resampler.flush()
                                session.padTo(cumulativeTargetFrames)
                            } else {
                                var segDecodedMs = 0.0
                                val base = doneSourceMs
                                decodePcm(
                                    seg.path, seg.trimStartMs, seg.trimEndMs, flag,
                                    onStart = { firstPtsUs, _, _ ->
                                        val lateMs = firstPtsUs / 1000 - seg.trimStartMs
                                        if (lateMs > 50) {
                                            val silenceFrames =
                                                (lateMs * sampleRate / 1000.0 / opts.speed)
                                                    .roundToLong()
                                            resampler.flush()
                                            session.feedSilence(silenceFrames)
                                        }
                                    },
                                    onPcm = { samples, frames, rate, ch ->
                                        resampler.feed(samples, frames, rate, ch)
                                        segDecodedMs += frames * 1000.0 / rate
                                        progress.reportSource(
                                            base + min(seg.durationMs.toDouble(), segDecodedMs)
                                        )
                                    }
                                )
                                resampler.flush()
                                // AAC priming / short tracks: pad to nominal length.
                                session.padTo(cumulativeTargetFrames)
                            }
                            resampler.resetSegment()
                            doneSourceMs += seg.durationMs
                            progress.reportSource(doneSourceMs)
                        }
                    }
                }
            }
            if (session.framesWritten == 0L) {
                throw MediaException("No audio could be decoded from this file")
            }
            session.finish()
        } catch (t: Throwable) {
            session.abort()
            throw t
        }
    }

    private fun encodeReversedAudio(
        path: String,
        trimStartMs: Long,
        trimEndMs: Long,
        speed: Double,
        session: AudioEncoderSession,
        targetChannels: Int,
        progress: ProgressTracker,
        nominalDurationMs: Long,
        flag: AtomicBoolean
    ) {
        // Collect PCM (capped by the 60 s reverse limit / caller range),
        // reverse by frame, then resample into the encoder.
        val chunks = ArrayList<ShortArray>()
        var totalFrames = 0L
        var srcRate = 0
        var srcChannels = 0
        var decodedMs = 0.0
        decodePcm(
            path, trimStartMs, trimEndMs, flag,
            onStart = { _, rate, ch ->
                srcRate = rate
                srcChannels = ch
            },
            onPcm = { samples, frames, rate, ch ->
                if (srcRate == 0) {
                    srcRate = rate
                    srcChannels = ch
                }
                chunks.add(samples.copyOf(frames * ch))
                totalFrames += frames
                if (totalFrames > 192_000L * 70) {
                    throw MediaException("This audio is too long to reverse")
                }
                decodedMs += frames * 1000.0 / rate
                progress.reportSource(min(nominalDurationMs.toDouble(), decodedMs))
            }
        )
        if (totalFrames == 0L || srcRate == 0) {
            throw MediaException("No audio could be decoded from this file")
        }
        val all = ShortArray((totalFrames * srcChannels).toInt())
        var pos = 0
        for (chunk in chunks) {
            System.arraycopy(chunk, 0, all, pos, chunk.size)
            pos += chunk.size
        }
        chunks.clear()
        // Reverse frames in place.
        var left = 0L
        var right = totalFrames - 1
        val tmp = ShortArray(srcChannels)
        while (left < right) {
            val l = (left * srcChannels).toInt()
            val r = (right * srcChannels).toInt()
            System.arraycopy(all, l, tmp, 0, srcChannels)
            System.arraycopy(all, r, all, l, srcChannels)
            System.arraycopy(tmp, 0, all, r, srcChannels)
            left++
            right--
        }
        val resampler = Resampler(session.sampleRate, targetChannels, speed) { samples, frames ->
            session.feed(samples, frames)
        }
        var offset = 0L
        while (offset < totalFrames) {
            checkCancelled(flag)
            val chunkFrames = min(8192L, totalFrames - offset).toInt()
            val chunk = all.copyOfRange(
                (offset * srcChannels).toInt(),
                ((offset + chunkFrames) * srcChannels).toInt()
            )
            resampler.feed(chunk, chunkFrames, srcRate, srcChannels)
            offset += chunkFrames
        }
        resampler.flush()
    }

    // ------------------------------------------------------------------
    // Remux temp video + temp audio into the final container
    // ------------------------------------------------------------------

    private fun remux(
        videoFile: File,
        audioFile: File,
        outputFile: File,
        muxerFormat: Int,
        flag: AtomicBoolean
    ) {
        val videoExtractor = MediaExtractor()
        val audioExtractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        try {
            videoExtractor.setDataSource(videoFile.absolutePath)
            audioExtractor.setDataSource(audioFile.absolutePath)
            fun firstTrack(extractor: MediaExtractor, prefix: String): Int {
                for (i in 0 until extractor.trackCount) {
                    val mime = extractor.getTrackFormat(i)
                        .getString(MediaFormat.KEY_MIME) ?: continue
                    if (mime.startsWith(prefix)) return i
                }
                return -1
            }
            val videoTrack = firstTrack(videoExtractor, "video/")
            val audioTrack = firstTrack(audioExtractor, "audio/")
            if (videoTrack < 0) throw MediaException("Encoded video track is missing")
            if (audioTrack < 0) throw MediaException("Encoded audio track is missing")
            videoExtractor.selectTrack(videoTrack)
            audioExtractor.selectTrack(audioTrack)

            muxer = MediaMuxer(outputFile.absolutePath, muxerFormat)
            val outVideo = muxer.addTrack(videoExtractor.getTrackFormat(videoTrack))
            val outAudio = muxer.addTrack(audioExtractor.getTrackFormat(audioTrack))
            muxer.start()
            muxerStarted = true

            fun maxInput(extractor: MediaExtractor, track: Int): Int {
                val format = extractor.getTrackFormat(track)
                return if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                    max(256 * 1024, format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
                } else 1024 * 1024
            }
            val buffer = ByteBuffer.allocate(
                max(maxInput(videoExtractor, videoTrack), maxInput(audioExtractor, audioTrack))
            )
            val info = MediaCodec.BufferInfo()
            var samples = 0L
            while (true) {
                checkCancelled(flag)
                val videoTime = videoExtractor.sampleTime
                val audioTime = audioExtractor.sampleTime
                if (videoTime < 0 && audioTime < 0) break
                val useVideo = audioTime < 0 || (videoTime >= 0 && videoTime <= audioTime)
                val extractor = if (useVideo) videoExtractor else audioExtractor
                buffer.clear()
                val size = extractor.readSampleData(buffer, 0)
                if (size < 0) {
                    extractor.advance()
                    continue
                }
                info.offset = 0
                info.size = size
                info.presentationTimeUs = extractor.sampleTime
                info.flags = if (
                    (extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0
                ) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
                muxer.writeSampleData(if (useVideo) outVideo else outAudio, buffer, info)
                samples++
                extractor.advance()
            }
            if (samples == 0L) throw MediaException("Encoding produced no data")
        } finally {
            try {
                videoExtractor.release()
            } catch (ignored: Throwable) {
            }
            try {
                audioExtractor.release()
            } catch (ignored: Throwable) {
            }
            if (muxerStarted) {
                try {
                    muxer?.stop()
                } catch (ignored: Throwable) {
                }
            }
            try {
                muxer?.release()
            } catch (ignored: Throwable) {
            }
        }
    }

    // ------------------------------------------------------------------
    // Frames / thumbnail
    // ------------------------------------------------------------------

    private fun frameAt(retriever: MediaMetadataRetriever, timeMs: Long): Bitmap? {
        var bitmap: Bitmap? = null
        try {
            bitmap = retriever.getFrameAtTime(
                timeMs * 1000, MediaMetadataRetriever.OPTION_CLOSEST
            )
        } catch (ignored: Throwable) {
        }
        if (bitmap == null) {
            try {
                bitmap = retriever.getFrameAtTime(
                    timeMs * 1000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC
                )
            } catch (ignored: Throwable) {
            }
        }
        return bitmap
    }

    private fun extractFrames(
        id: String,
        args: Map<*, *>,
        flag: AtomicBoolean
    ): Map<String, Any?> {
        val input = args.str("input") ?: throw MediaException("Missing input path")
        requireFile(input)
        val outputDirPath = args.str("outputDir") ?: throw MediaException("Missing output folder")
        val everyMs = args.int("everyMs", 1000).let { if (it <= 0) 1000 else it }.toLong()
        val maxFrames = args.int("maxFrames", 100).let { if (it <= 0) 100 else it }
        if (maxFrames > 2000) {
            throw MediaException("Extracting more than 2000 frames at once is not supported")
        }
        val prefix = (args.str("prefix") ?: "frame")
            .replace(Regex("[^A-Za-z0-9_-]"), "_")
            .ifEmpty { "frame" }
        val info = probeFile(input)
        if (!info.hasVideo) throw MediaException("This file has no video track")
        if (info.durationMs <= 0) throw MediaException("Could not read this video's duration")
        val outputDir = File(outputDirPath)
        if (!outputDir.exists()) outputDir.mkdirs()
        if (!outputDir.isDirectory) throw MediaException("Output folder is not available")

        val expected = min(
            maxFrames.toLong(),
            ceil(info.durationMs.toDouble() / everyMs).toLong()
        ).coerceAtLeast(1)
        val files = ArrayList<String>()
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(input)
            var timeMs = 0L
            var index = 0
            while (timeMs < info.durationMs && files.size < maxFrames) {
                checkCancelled(flag)
                val bitmap = frameAt(retriever, timeMs)
                if (bitmap != null) {
                    index++
                    var outFile = File(
                        outputDir, "%s_%04d.jpg".format(prefix, index)
                    )
                    var suffix = 1
                    while (outFile.exists()) {
                        outFile = File(
                            outputDir, "%s_%04d_%d.jpg".format(prefix, index, suffix)
                        )
                        suffix++
                    }
                    FileOutputStream(outFile).use { stream ->
                        if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 90, stream)) {
                            throw MediaException("Could not save an extracted frame")
                        }
                    }
                    bitmap.recycle()
                    files.add(outFile.absolutePath)
                }
                sendProgress(id, files.size.toDouble() / expected)
                timeMs += everyMs
            }
        } catch (t: Throwable) {
            for (path in files) deleteQuietly(File(path))
            throw t
        } finally {
            try {
                retriever.release()
            } catch (ignored: Throwable) {
            }
        }
        if (files.isEmpty()) {
            throw MediaException("No frames could be extracted from this video")
        }
        return mapOf("files" to files)
    }

    private fun thumbnail(args: Map<*, *>): Map<String, Any?> {
        val input = args.str("input") ?: throw MediaException("Missing input path")
        requireFile(input)
        val outputPath = args.str("output") ?: throw MediaException("Missing output path")
        val atMs = max(0, args.int("atMs")).toLong()
        val reqWidth = args.int("width")
        if (reqWidth > MAX_OUT_W) {
            throw MediaException("Thumbnail width is larger than the 3840 limit")
        }
        val outputFile = File(outputPath)
        ensureParent(outputFile)
        val retriever = MediaMetadataRetriever()
        var bitmap: Bitmap? = null
        try {
            retriever.setDataSource(input)
            bitmap = frameAt(retriever, atMs) ?: frameAt(retriever, 0)
                ?: throw MediaException("Could not get a thumbnail from this file")
            var result = bitmap
            if (reqWidth > 0 && bitmap.width != reqWidth) {
                val scaledHeight = max(
                    1, (reqWidth.toDouble() * bitmap.height / bitmap.width).roundToInt()
                )
                result = Bitmap.createScaledBitmap(bitmap, reqWidth, scaledHeight, true)
            }
            FileOutputStream(outputFile).use { stream ->
                if (!result.compress(Bitmap.CompressFormat.JPEG, 90, stream)) {
                    throw MediaException("Could not save the thumbnail")
                }
            }
            val width = result.width
            val height = result.height
            if (result !== bitmap) result.recycle()
            return mapOf(
                "output" to outputFile.absolutePath,
                "width" to width,
                "height" to height
            )
        } catch (t: Throwable) {
            deleteQuietly(outputFile)
            throw t
        } finally {
            bitmap?.recycle()
            try {
                retriever.release()
            } catch (ignored: Throwable) {
            }
        }
    }

    // ------------------------------------------------------------------
    // decodeAudio (WAV) / encodeMp3
    // ------------------------------------------------------------------

    private fun decodeAudio(
        id: String,
        args: Map<*, *>,
        flag: AtomicBoolean
    ): Map<String, Any?> {
        val input = args.str("input") ?: throw MediaException("Missing input path")
        requireFile(input)
        val outputPath = args.str("output") ?: throw MediaException("Missing output path")
        val outputFile = File(outputPath)
        ensureParent(outputFile)
        val info = probeFile(input)
        if (!info.hasAudio) throw MediaException("This file has no audio track")

        var sampleRate = 0
        var channels = 0
        var totalFrames = 0L
        var dataBytes = 0L
        try {
            FileOutputStream(outputFile).use { stream ->
                stream.write(ByteArray(44)) // header placeholder, fixed below
                val byteBuffer = ByteBuffer.allocate(64 * 1024)
                    .order(ByteOrder.LITTLE_ENDIAN)
                decodePcm(
                    input, 0, 0, flag,
                    onStart = { _, rate, ch ->
                        sampleRate = rate
                        channels = ch
                    },
                    onPcm = { samples, frames, rate, ch ->
                        if (sampleRate == 0) {
                            sampleRate = rate
                            channels = ch
                        } else if (rate != sampleRate || ch != channels) {
                            throw MediaException(
                                "The audio format changes mid-file, which is not supported"
                            )
                        }
                        var offset = 0
                        val total = frames * ch
                        while (offset < total) {
                            byteBuffer.clear()
                            val chunk = min(total - offset, byteBuffer.capacity() / 2)
                            byteBuffer.asShortBuffer().put(samples, offset, chunk)
                            stream.write(byteBuffer.array(), 0, chunk * 2)
                            offset += chunk
                            dataBytes += chunk * 2L
                        }
                        totalFrames += frames
                        if (info.durationMs > 0 && sampleRate > 0) {
                            val doneMs = totalFrames * 1000.0 / sampleRate
                            sendProgress(id, doneMs / info.durationMs)
                        }
                    }
                )
            }
            if (totalFrames == 0L || sampleRate == 0 || channels == 0) {
                throw MediaException("No audio could be decoded from this file")
            }
            writeWavHeader(outputFile, sampleRate, channels, dataBytes)
        } catch (t: Throwable) {
            deleteQuietly(outputFile)
            throw t
        }
        return mapOf(
            "output" to outputFile.absolutePath,
            "sampleRate" to sampleRate,
            "channels" to channels,
            "durationMs" to (totalFrames * 1000 / sampleRate)
                .coerceIn(0, Int.MAX_VALUE.toLong()).toInt()
        )
    }

    private fun writeWavHeader(file: File, sampleRate: Int, channels: Int, dataBytes: Long) {
        val byteRate = sampleRate * channels * 2
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray(Charsets.US_ASCII))
        header.putInt((36 + dataBytes).coerceAtMost(0xFFFFFFFFL).toInt())
        header.put("WAVE".toByteArray(Charsets.US_ASCII))
        header.put("fmt ".toByteArray(Charsets.US_ASCII))
        header.putInt(16) // PCM fmt chunk size
        header.putShort(1) // PCM
        header.putShort(channels.toShort())
        header.putInt(sampleRate)
        header.putInt(byteRate)
        header.putShort((channels * 2).toShort()) // block align
        header.putShort(16) // bits per sample
        header.put("data".toByteArray(Charsets.US_ASCII))
        header.putInt(dataBytes.coerceAtMost(0xFFFFFFFFL).toInt())
        RandomAccessFile(file, "rw").use { raf ->
            raf.seek(0)
            raf.write(header.array())
        }
    }

    private fun encodeMp3(
        id: String,
        args: Map<*, *>,
        flag: AtomicBoolean
    ): Map<String, Any?> {
        val input = args.str("input") ?: throw MediaException("Missing input path")
        requireFile(input)
        val outputPath = args.str("output") ?: throw MediaException("Missing output path")
        val outputFile = File(outputPath)
        ensureParent(outputFile)
        val bitrateKbps = args.int("bitrateKbps", 128).let {
            if (it <= 0) 128 else it.coerceIn(32, 320)
        }
        try {
            Mp3Encoder.encode(
                input,
                outputFile.absolutePath,
                bitrateKbps,
                { progress -> sendProgress(id, progress) },
                { flag.get() }
            )
        } catch (t: Throwable) {
            deleteQuietly(outputFile)
            when {
                flag.get() -> throw CancelledException()
                t is UnsatisfiedLinkError || t is NoClassDefFoundError ->
                    throw MediaException("MP3 encoding is not available in this build")
                t is MediaException -> throw t
                else -> throw MediaException(
                    t.message?.takeIf { it.isNotBlank() } ?: "MP3 encoding failed"
                )
            }
        }
        if (!outputFile.isFile || outputFile.length() == 0L) {
            deleteQuietly(outputFile)
            throw MediaException("MP3 encoding produced no output")
        }
        return mapOf("output" to outputFile.absolutePath)
    }
}
