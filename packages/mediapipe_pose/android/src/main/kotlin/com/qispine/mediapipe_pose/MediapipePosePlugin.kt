package com.qispine.mediapipe_pose

import android.content.Context
import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Method-channel bridge to Google's MediaPipe Pose Landmarker.
 *
 * All model work runs on one background thread (the landmarker is not
 * thread-safe and VIDEO mode needs frames in order); replies go back on
 * the main thread as Flutter requires.
 */
class MediapipePosePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private lateinit var assets: FlutterPlugin.FlutterAssets
    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private val sessions = mutableMapOf<Int, PoseSession>()
    private var nextHandle = 1

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        assets = binding.flutterAssets
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        worker.execute {
            sessions.values.forEach { it.close() }
            sessions.clear()
        }
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> runOnWorker(result) { open(call) }
            "detect" -> runOnWorker(result) { detect(call) }
            "close" -> runOnWorker(result) { close(call) }
            else -> result.notImplemented()
        }
    }

    private fun runOnWorker(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val value = work()
                mainHandler.post { result.success(value) }
            } catch (error: Throwable) {
                Log.e(TAG, "MediaPipe pose call failed", error)
                val detail = describe(error)
                mainHandler.post { result.error("mediapipe-pose", detail, null) }
            }
        }
    }

    private fun open(call: MethodCall): Int {
        val modelAsset = call.argument<String>("modelAsset")
            ?: throw IllegalArgumentException("modelAsset is required")
        val delegate = when (call.argument<String>("delegate")) {
            "gpu" -> Delegate.GPU
            else -> Delegate.CPU
        }
        val minConfidence = (call.argument<Double>("minConfidence") ?: 0.5).toFloat()

        val baseOptions = BaseOptions.builder()
            .setModelAssetBuffer(readAsset(modelAsset))
            .setDelegate(delegate)
            .build()
        val options = PoseLandmarker.PoseLandmarkerOptions.builder()
            .setBaseOptions(baseOptions)
            .setRunningMode(RunningMode.VIDEO)
            .setNumPoses(1)
            .setMinPoseDetectionConfidence(minConfidence)
            .setMinPosePresenceConfidence(minConfidence)
            .setMinTrackingConfidence(minConfidence)
            .setOutputSegmentationMasks(false)
            .build()
        val handle = nextHandle++
        sessions[handle] = PoseSession(PoseLandmarker.createFromOptions(context, options))
        return handle
    }

    private fun detect(call: MethodCall): Map<String, Any?> {
        val session = sessions[requireHandle(call)]
            ?: throw IllegalStateException("Unknown or closed pose handle")
        val frame = I420Frame(
            width = call.argument<Int>("width")!!,
            height = call.argument<Int>("height")!!,
            y = call.argument<ByteArray>("y")!!,
            u = call.argument<ByteArray>("u")!!,
            v = call.argument<ByteArray>("v")!!,
            yStride = call.argument<Int>("yStride")!!,
            uStride = call.argument<Int>("uStride")!!,
            vStride = call.argument<Int>("vStride")!!,
            rotation = call.argument<Int>("rotation") ?: 0,
        )
        return session.detect(frame, call.argument<Number>("timestampMs")!!.toLong())
    }

    private fun close(call: MethodCall): Any? {
        sessions.remove(requireHandle(call))?.close()
        return null
    }

    private fun requireHandle(call: MethodCall): Int =
        call.argument<Int>("handle") ?: throw IllegalArgumentException("handle is required")

    /** MediaPipe needs a direct buffer; reading it ourselves also works
     *  whether or not the build compressed the asset. */
    private fun readAsset(flutterAssetKey: String): ByteBuffer {
        val path = assets.getAssetFilePathByName(flutterAssetKey)
        val bytes = context.assets.open(path).use { it.readBytes() }
        return ByteBuffer.allocateDirect(bytes.size)
            .order(ByteOrder.nativeOrder())
            .put(bytes)
            .apply { rewind() }
    }

    /** The whole cause chain: wrapper errors like ExceptionInInitializerError
     *  say nothing on their own. */
    private fun describe(error: Throwable): String =
        generateSequence(error) { it.cause }
            .take(MAX_CAUSES)
            .joinToString(" <- ") { "${it.javaClass.simpleName}: ${it.message}" }

    private companion object {
        const val CHANNEL = "qispine/mediapipe_pose"
        const val TAG = "MediapipePose"
        const val MAX_CAUSES = 5
    }
}

private class I420Frame(
    val width: Int,
    val height: Int,
    val y: ByteArray,
    val u: ByteArray,
    val v: ByteArray,
    val yStride: Int,
    val uStride: Int,
    val vStride: Int,
    val rotation: Int,
)

/** One landmarker plus the reusable pixel buffer for its frame size. */
private class PoseSession(private val landmarker: PoseLandmarker) {
    private var pixels = IntArray(0)
    private var lastTimestampMs = Long.MIN_VALUE

    fun detect(frame: I420Frame, timestampMs: Long): Map<String, Any?> {
        val startedAt = SystemClock.elapsedRealtime()
        val bitmap = toUprightBitmap(frame)
        // VIDEO mode rejects timestamps that do not increase.
        val timestamp = maxOf(timestampMs, lastTimestampMs + 1)
        lastTimestampMs = timestamp
        val result = landmarker.detectForVideo(BitmapImageBuilder(bitmap).build(), timestamp)
        val pose = result.landmarks().firstOrNull()
        val landmarks = pose?.let { points ->
            FloatArray(points.size * VALUES_PER_LANDMARK).also { out ->
                points.forEachIndexed { i, point ->
                    val base = i * VALUES_PER_LANDMARK
                    out[base] = point.x()
                    out[base + 1] = point.y()
                    out[base + 2] = point.z()
                    out[base + 3] = point.visibility().orElse(0f)
                }
            }
        }
        return mapOf(
            "imageWidth" to bitmap.width,
            "imageHeight" to bitmap.height,
            "inferenceMs" to (SystemClock.elapsedRealtime() - startedAt).toInt(),
            "landmarks" to landmarks,
        )
    }

    fun close() = landmarker.close()

    /**
     * I420 → upright ARGB at half size. The model's input is 256×256, so
     * full resolution would only cost time; halving also lines each output
     * pixel up with exactly one chroma sample.
     */
    private fun toUprightBitmap(frame: I420Frame): Bitmap {
        val srcW = frame.width / 2
        val srcH = frame.height / 2
        val isSideways = frame.rotation == 90 || frame.rotation == 270
        val outW = if (isSideways) srcH else srcW
        val outH = if (isSideways) srcW else srcH
        if (pixels.size != outW * outH) pixels = IntArray(outW * outH)

        for (oy in 0 until outH) {
            for (ox in 0 until outW) {
                // Source pixel (in half-size space) that lands at (ox, oy)
                // after rotating clockwise by frame.rotation.
                val sx: Int
                val sy: Int
                when (frame.rotation) {
                    90 -> { sx = oy; sy = srcH - 1 - ox }
                    180 -> { sx = srcW - 1 - ox; sy = srcH - 1 - oy }
                    270 -> { sx = srcW - 1 - oy; sy = ox }
                    else -> { sx = ox; sy = oy }
                }
                val luma = frame.y[(sy * 2) * frame.yStride + sx * 2].toInt() and 0xFF
                val cb = frame.u[sy * frame.uStride + sx].toInt() and 0xFF
                val cr = frame.v[sy * frame.vStride + sx].toInt() and 0xFF
                pixels[oy * outW + ox] = yuvToArgb(luma, cb, cr)
            }
        }
        return Bitmap.createBitmap(pixels, outW, outH, Bitmap.Config.ARGB_8888)
    }

    /** BT.601 limited-range YUV → ARGB, integer maths. */
    private fun yuvToArgb(luma: Int, cb: Int, cr: Int): Int {
        val c = 298 * (luma - 16)
        val d = cb - 128
        val e = cr - 128
        val r = ((c + 409 * e + 128) shr 8).coerceIn(0, 255)
        val g = ((c - 100 * d - 208 * e + 128) shr 8).coerceIn(0, 255)
        val b = ((c + 516 * d + 128) shr 8).coerceIn(0, 255)
        return (0xFF shl 24) or (r shl 16) or (g shl 8) or b
    }

    private companion object {
        const val VALUES_PER_LANDMARK = 4
    }
}
