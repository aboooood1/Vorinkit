package com.vorinkit.vorinkit

import ai.onnxruntime.OnnxJavaType
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtException
import ai.onnxruntime.OrtSession
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.FloatBuffer
import java.util.concurrent.Executors
import kotlin.math.min

/**
 * Vorinkit on-device AI engine (ONNX Runtime, contract 1.3.0).
 *
 * Channel: MethodChannel `vorinkit/ai`, method `runModel` with
 * {modelPath: String, inputName: String, input: Float32List,
 *  shape: List<Int>}. Returns {data: Float32List, shape: List<Int>}
 * for the model's first output tensor, which must be float.
 * Errors are PlatformException("ai_error", plainMessage, null).
 *
 * Models are files the user downloaded in an AI pack; nothing here
 * touches the network. Sessions are cached (max 2, keyed by path +
 * file size + modification time, so a re-downloaded model is never
 * served stale) and all inference runs on one background thread, so
 * the UI never blocks and sessions are never used concurrently.
 * NNAPI is tried first and any failure to create that session falls
 * back to a plain CPU session; a corrupt model fails both and is
 * reported in plain language.
 */
object AiEngine {

    private const val MAX_CACHED_SESSIONS = 2

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    // Touched only on the executor thread.
    private val sessions = LinkedHashMap<String, OrtSession>(4, 0.75f, true)

    @Volatile
    private var environment: OrtEnvironment? = null

    private class AiException(message: String) : Exception(message)

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "vorinkit/ai").setMethodCallHandler { call, result ->
            if (call.method != "runModel") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
            executor.execute {
                try {
                    val value = runModel(args)
                    mainHandler.post {
                        try {
                            result.success(value)
                        } catch (ignored: Throwable) {
                        }
                    }
                } catch (t: Throwable) {
                    val message = when (t) {
                        is AiException -> t.message ?: "AI processing failed."
                        is OutOfMemoryError ->
                            "Not enough memory for this AI task. Try a smaller image."
                        is UnsatisfiedLinkError, is NoClassDefFoundError ->
                            "The AI engine is not available in this build."
                        else -> {
                            val detail = t.message?.lineSequence()?.firstOrNull()
                                ?.takeIf { it.isNotBlank() }?.take(200)
                            if (detail != null) "AI processing failed: $detail"
                            else "AI processing failed (${t.javaClass.simpleName})."
                        }
                    }
                    mainHandler.post {
                        try {
                            result.error("ai_error", message, null)
                        } catch (ignored: Throwable) {
                        }
                    }
                }
            }
        }
    }

    private fun env(): OrtEnvironment =
        environment ?: synchronized(this) {
            environment ?: OrtEnvironment.getEnvironment().also { environment = it }
        }

    private fun runModel(args: Map<*, *>): Map<String, Any?> {
        val modelPath = (args["modelPath"] as? String)?.takeIf { it.isNotBlank() }
            ?: throw AiException("No AI model was given.")
        val inputName = (args["inputName"] as? String)?.takeIf { it.isNotBlank() }
            ?: throw AiException("No AI model input was given.")
        val input = args["input"] as? FloatArray
            ?: throw AiException("No AI input data was given.")
        val shapeList = args["shape"] as? List<*>
            ?: throw AiException("No AI input shape was given.")
        val shape = LongArray(shapeList.size)
        var product = 1L
        for ((i, dim) in shapeList.withIndex()) {
            val value = (dim as? Number)?.toLong()
                ?: throw AiException("AI input shape is not valid.")
            if (value <= 0L) throw AiException("AI input shape is not valid.")
            shape[i] = value
            product = try {
                Math.multiplyExact(product, value)
            } catch (e: ArithmeticException) {
                throw AiException("AI input is too large.")
            }
        }
        if (product != input.size.toLong()) {
            throw AiException(
                "AI input size (${input.size}) does not match its shape " +
                    shapeList.joinToString("x") + "."
            )
        }

        val modelFile = File(modelPath)
        if (!modelFile.isFile || modelFile.length() == 0L) {
            throw AiException(
                "The AI model file is missing. Download the AI pack again."
            )
        }

        val session = sessionFor(modelFile)
        if (inputName !in session.inputNames) {
            throw AiException("This AI model has no input named \"$inputName\".")
        }

        val tensor = try {
            OnnxTensor.createTensor(env(), FloatBuffer.wrap(input), shape)
        } catch (e: OrtException) {
            throw AiException("The AI input could not be prepared.")
        }
        try {
            val result = try {
                session.run(mapOf(inputName to tensor))
            } catch (e: OrtException) {
                val detail = e.message?.lineSequence()?.firstOrNull()
                    ?.takeIf { it.isNotBlank() }?.take(200)
                throw AiException(
                    if (detail != null) "The AI model could not process this: $detail"
                    else "The AI model could not process this."
                )
            }
            try {
                if (result.size() == 0) {
                    throw AiException("The AI model produced no output.")
                }
                val output = result.get(0) as? OnnxTensor
                    ?: throw AiException("The AI model output is not a tensor.")
                val info = output.info
                if (info.type != OnnxJavaType.FLOAT) {
                    throw AiException("The AI model output is not float data.")
                }
                val outShape = info.shape.map { dim ->
                    if (dim < 0L || dim > Int.MAX_VALUE.toLong()) {
                        throw AiException("The AI model output shape is not valid.")
                    }
                    dim.toInt()
                }
                val buffer = output.floatBuffer.duplicate()
                val data = FloatArray(buffer.remaining())
                buffer.get(data)
                return mapOf("data" to data, "shape" to outShape)
            } finally {
                try {
                    result.close()
                } catch (ignored: Throwable) {
                }
            }
        } finally {
            try {
                tensor.close()
            } catch (ignored: Throwable) {
            }
        }
    }

    /** Executor-thread only: returns a cached session or creates one. */
    private fun sessionFor(modelFile: File): OrtSession {
        val path = modelFile.absolutePath
        val key = "$path|${modelFile.length()}|${modelFile.lastModified()}"
        sessions[key]?.let { return it }
        // A re-downloaded model at the same path replaces the old session.
        val staleKeys = sessions.keys.filter { it.startsWith("$path|") }
        for (stale in staleKeys) {
            sessions.remove(stale)?.let { closeQuietly(it) }
        }
        val session = createSession(path)
        sessions[key] = session
        while (sessions.size > MAX_CACHED_SESSIONS) {
            val eldest = sessions.entries.first()
            sessions.remove(eldest.key)
            closeQuietly(eldest.value)
        }
        return session
    }

    private fun createSession(path: String): OrtSession {
        val threads = min(4, Runtime.getRuntime().availableProcessors()).coerceAtLeast(1)
        // NNAPI first (phone NPU/GPU when present); any failure creating
        // that session retries on plain CPU before giving up.
        try {
            val options = OrtSession.SessionOptions()
            try {
                options.setIntraOpNumThreads(threads)
                options.addNnapi()
                return env().createSession(path, options)
            } finally {
                closeQuietly(options)
            }
        } catch (t: Throwable) {
            if (t is OutOfMemoryError || t is UnsatisfiedLinkError ||
                t is NoClassDefFoundError
            ) {
                throw t
            }
            // Fall through to CPU.
        }
        try {
            val options = OrtSession.SessionOptions()
            try {
                options.setIntraOpNumThreads(threads)
                return env().createSession(path, options)
            } finally {
                closeQuietly(options)
            }
        } catch (e: OrtException) {
            throw AiException(
                "The AI model could not be loaded. It may be damaged — " +
                    "download the AI pack again."
            )
        }
    }

    private fun closeQuietly(closeable: AutoCloseable) {
        try {
            closeable.close()
        } catch (ignored: Throwable) {
        }
    }
}
