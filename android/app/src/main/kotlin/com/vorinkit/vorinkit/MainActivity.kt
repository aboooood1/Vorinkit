package com.vorinkit.vorinkit

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * Handles entry points from outside the app:
 *  - home-screen widget and app shortcuts (extra [EXTRA_ACTION]:
 *    "search" or "tool:<toolId>"),
 *  - share-to-Vorinkit (ACTION_SEND / ACTION_SEND_MULTIPLE for images,
 *    PDFs and plain text). Shared streams are copied into the app cache
 *    directory on a background thread; Dart only ever sees plain file paths.
 *
 * Payload contract with lib/core/incoming.dart:
 *   {action: String?, shareType: 'image'|'pdf'|'text'|null,
 *    text: String?, files: List<String>, names: List<String>}
 * Cold start: Dart calls method 'getInitial' on 'vorinkit/incoming'.
 * Warm start (onNewIntent): payloads are pushed on the
 * 'vorinkit/incoming_events' EventChannel. A payload is delivered exactly
 * once: to a held getInitial call if one is waiting, else to the event
 * sink if Dart is listening, else it is kept pending until Dart either
 * calls getInitial or subscribes to the event stream.
 */
class MainActivity : FlutterActivity() {

    companion object {
        const val EXTRA_ACTION = "vorinkit_action"
        private const val MAX_FILE_BYTES = 50L * 1024L * 1024L
        private const val MAX_FILES = 10
        private const val MAX_TEXT_CHARS = 100_000
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()

    // All of the state below is touched on the main thread only.
    private var eventSink: EventChannel.EventSink? = null
    private var pendingPayload: Map<String, Any?>? = null
    private var heldInitialResult: MethodChannel.Result? = null
    private var processingCount = 0
    private var initialIntentHandled = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MediaEngine.register(messenger)
        AiEngine.register(messenger)

        MethodChannel(messenger, "vorinkit/incoming").setMethodCallHandler { call, result ->
            if (call.method == "getInitial") {
                handleGetInitial(result)
            } else {
                result.notImplemented()
            }
        }

        EventChannel(messenger, "vorinkit/incoming_events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    flushPending()
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            }
        )

        // The launching intent is available here, before Dart can call
        // getInitial, so a share copy started now can be awaited by that call.
        if (!initialIntentHandled) {
            initialIntentHandled = true
            handleIntent(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun handleGetInitial(result: MethodChannel.Result) {
        val pending = pendingPayload
        when {
            pending != null -> {
                pendingPayload = null
                result.success(pending)
            }
            // A share copy is still running: hold the reply until the
            // payload is ready instead of answering null and losing it.
            processingCount > 0 -> {
                heldInitialResult?.success(null)
                heldInitialResult = result
            }
            else -> result.success(null)
        }
    }

    private fun deliver(payload: Map<String, Any?>) {
        val held = heldInitialResult
        if (held != null) {
            heldInitialResult = null
            held.success(payload)
            return
        }
        val sink = eventSink
        if (sink != null) {
            sink.success(payload)
        } else {
            pendingPayload = payload
        }
    }

    private fun flushPending() {
        val pending = pendingPayload
        val sink = eventSink
        if (pending != null && sink != null) {
            pendingPayload = null
            sink.success(pending)
        }
    }

    private fun handleIntent(intent: Intent?) {
        if (intent == null) return

        val action = intent.getStringExtra(EXTRA_ACTION)
            ?.takeIf { it == "search" || it.startsWith("tool:") }
        val isSend = intent.action == Intent.ACTION_SEND
        val isSendMultiple = intent.action == Intent.ACTION_SEND_MULTIPLE
        if (action == null && !isSend && !isSendMultiple) return

        // Strip the extras we consumed so an activity recreation does not
        // deliver the same widget/shortcut/share payload twice.
        intent.removeExtra(EXTRA_ACTION)

        if (!isSend && !isSendMultiple) {
            deliver(payload(action, null, null, emptyList(), emptyList()))
            return
        }

        val mimeType = intent.type
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)
            ?.toString()
            ?.take(MAX_TEXT_CHARS)
        val uris = extractUris(intent, isSendMultiple)
        intent.removeExtra(Intent.EXTRA_STREAM)
        intent.removeExtra(Intent.EXTRA_TEXT)

        val shareType = shareTypeFor(mimeType, uris.firstOrNull())
        if (uris.isEmpty()) {
            // Text-only share (or a share whose stream could not be read):
            // still deliver so Dart can react / show an error.
            deliver(payload(action, shareType, text, emptyList(), emptyList()))
            return
        }

        processingCount++
        ioExecutor.execute {
            val files = ArrayList<String>()
            val names = ArrayList<String>()
            for ((index, uri) in uris.take(MAX_FILES).withIndex()) {
                val copied = copySharedFile(uri, index) ?: continue
                files.add(copied.first)
                names.add(copied.second)
            }
            val result = payload(action, shareType, text, files, names)
            mainHandler.post {
                processingCount--
                deliver(result)
            }
        }
    }

    private fun extractUris(intent: Intent, multiple: Boolean): List<Uri> {
        val uris = ArrayList<Uri>()
        if (multiple) {
            val list: ArrayList<Uri>? = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
            }
            if (list != null) uris.addAll(list)
        }
        if (uris.isEmpty()) {
            val single: Uri? = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (single != null) uris.add(single)
        }
        if (uris.isEmpty()) {
            // Some senders only attach the stream via ClipData.
            val clipData = intent.clipData
            if (clipData != null) {
                for (i in 0 until clipData.itemCount) {
                    val uri = clipData.getItemAt(i)?.uri
                    if (uri != null) uris.add(uri)
                }
            }
        }
        return uris
    }

    private fun shareTypeFor(mimeType: String?, firstUri: Uri?): String? {
        val effective = mimeType ?: firstUri?.let {
            try {
                contentResolver.getType(it)
            } catch (e: Exception) {
                null
            }
        } ?: return null
        return when {
            effective.startsWith("image/") -> "image"
            effective == "application/pdf" -> "pdf"
            effective.startsWith("text/") -> "text"
            else -> null
        }
    }

    /** Copies one shared stream into cacheDir/incoming. Returns (path, displayName). */
    private fun copySharedFile(uri: Uri, index: Int): Pair<String, String>? {
        var dest: File? = null
        try {
            val displayName = queryDisplayName(uri) ?: fallbackName(uri, index)
            val safeName = displayName
                .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
                .trim()
                .ifEmpty { "shared_file" }
                .take(120)

            val dir = File(cacheDir, "incoming")
            if (!dir.exists()) dir.mkdirs()
            var candidate = File(dir, "${System.currentTimeMillis()}_${index}_$safeName")
            var suffix = 1
            while (candidate.exists()) {
                candidate = File(dir, "${System.currentTimeMillis()}_${index}_${suffix}_$safeName")
                suffix++
            }
            dest = candidate

            val input = contentResolver.openInputStream(uri) ?: return null
            var total = 0L
            var tooBig = false
            input.use { stream ->
                FileOutputStream(candidate).use { out ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val read = stream.read(buffer)
                        if (read < 0) break
                        total += read
                        if (total > MAX_FILE_BYTES) {
                            tooBig = true
                            break
                        }
                        out.write(buffer, 0, read)
                    }
                }
            }
            if (tooBig) {
                candidate.delete()
                return null
            }
            return Pair(candidate.absolutePath, displayName)
        } catch (e: Exception) {
            try {
                dest?.delete()
            } catch (ignored: Exception) {
                // Nothing useful to do; the partial file sits in cache.
            }
            return null
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (column >= 0) cursor.getString(column) else null
                } else {
                    null
                }
            }
        } catch (e: Exception) {
            null
        }
    }

    private fun fallbackName(uri: Uri, index: Int): String {
        val extension = try {
            contentResolver.getType(uri)?.let {
                MimeTypeMap.getSingleton().getExtensionFromMimeType(it)
            }
        } catch (e: Exception) {
            null
        }
        return if (extension.isNullOrEmpty()) {
            "shared_$index"
        } else {
            "shared_$index.$extension"
        }
    }

    private fun payload(
        action: String?,
        shareType: String?,
        text: String?,
        files: List<String>,
        names: List<String>
    ): Map<String, Any?> {
        return mapOf(
            "action" to action,
            "shareType" to shareType,
            "text" to text,
            "files" to ArrayList(files),
            "names" to ArrayList(names)
        )
    }
}
