package com.qispine.mediapipe_pose

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import android.os.Build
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
    private val analyses = mutableMapOf<Int, VideoAnalysis>()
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
            analyses.values.forEach { it.close() }
            analyses.clear()
        }
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> runOnWorker(result) { open(call) }
            "detect" -> runOnWorker(result) { detect(call) }
            "close" -> runOnWorker(result) { close(call) }
            "openVideo" -> runOnWorker(result) { openVideo(call) }
            "analyseFrames" -> runOnWorker(result) { analyseFrames(call) }
            "closeVideo" -> runOnWorker(result) { closeVideo(call) }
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
        val handle = nextHandle++
        sessions[handle] = PoseSession(createLandmarker(call))
        return handle
    }

    /** A landmarker for [call]'s model, processor and confidence. */
    private fun createLandmarker(call: MethodCall): PoseLandmarker {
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
        return PoseLandmarker.createFromOptions(context, options)
    }

    /** Opens a local video file for frame-by-frame analysis (a test lab's
     *  reference pass) with its own landmarker. */
    private fun openVideo(call: MethodCall): Map<String, Any?> {
        val path = call.argument<String>("path")
            ?: throw IllegalArgumentException("path is required")
        val analysis = VideoAnalysis(path, createLandmarker(call))
        val handle = nextHandle++
        analyses[handle] = analysis
        return mapOf(
            "handle" to handle,
            "frameCount" to analysis.frameCount,
            "durationMs" to analysis.durationMs,
        )
    }

    private fun analyseFrames(call: MethodCall): List<Map<String, Any?>> {
        val analysis = analyses[requireHandle(call)]
            ?: throw IllegalStateException("Unknown or closed video handle")
        val start = call.argument<Int>("start") ?: 0
        val count = call.argument<Int>("count") ?: 1
        return analysis.analyse(start, count)
    }

    private fun closeVideo(call: MethodCall): Any? {
        analyses.remove(requireHandle(call))?.close()
        return null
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

/** Landmarks of a detection result as 33 × (x, y, z, visibility), or null. */
private fun flatten(result: com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult): FloatArray? {
    val points = result.landmarks().firstOrNull() ?: return null
    return FloatArray(points.size * VALUES_PER_LANDMARK).also { out ->
        points.forEachIndexed { i, point ->
            val base = i * VALUES_PER_LANDMARK
            out[base] = point.x()
            out[base + 1] = point.y()
            out[base + 2] = point.z()
            out[base + 3] = point.visibility().orElse(0f)
        }
    }
}

private const val VALUES_PER_LANDMARK = 4

/**
 * Every frame of a local video, one at a time, at the same half size the
 * live path uses. Slow by design: it is the reference ("where each joint
 * really is") that a test lab scores live tracking against.
 */
private class VideoAnalysis(path: String, private val landmarker: PoseLandmarker) {
    private val retriever = MediaMetadataRetriever().apply { setDataSource(path) }
    val durationMs: Int =
        retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toIntOrNull() ?: 0
    val frameCount: Int = (
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_FRAME_COUNT)?.toIntOrNull()
        } else {
            null
        }
        ) ?: (durationMs * FALLBACK_FPS / 1000)
    private val rotation: Int =
        retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
    private var lastTimestampMs = -1L

    fun analyse(start: Int, count: Int): List<Map<String, Any?>> {
        val end = minOf(frameCount, start + count)
        return (start until end).mapNotNull { index -> analyseFrame(index) }
    }

    private fun analyseFrame(index: Int): Map<String, Any?>? {
        val timeMs = if (frameCount > 0) index.toLong() * durationMs / frameCount else 0L
        val frame = frameAt(index, timeMs) ?: return null
        val image = halfSizeUpright(frame)
        // VIDEO mode needs increasing timestamps.
        val timestamp = maxOf(timeMs, lastTimestampMs + 1)
        lastTimestampMs = timestamp
        val result = landmarker.detectForVideo(BitmapImageBuilder(image).build(), timestamp)
        return mapOf(
            "timeMs" to timeMs.toInt(),
            "imageWidth" to image.width,
            "imageHeight" to image.height,
            "landmarks" to flatten(result),
        )
    }

    private fun frameAt(index: Int, timeMs: Long): Bitmap? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            retriever.getFrameAtIndex(index)
        } else {
            retriever.getFrameAtTime(timeMs * 1000, MediaMetadataRetriever.OPTION_CLOSEST)
        }

    /** Half size like the live path, turned upright if the file is stored
     *  sideways and the decoder handed the frame over unrotated. */
    private fun halfSizeUpright(frame: Bitmap): Bitmap {
        val isSideways = rotation == 90 || rotation == 270
        val needsTurning = isSideways && frame.width > frame.height
        val matrix = Matrix().apply {
            postScale(0.5f, 0.5f)
            if (needsTurning) postRotate(rotation.toFloat())
        }
        return Bitmap.createBitmap(frame, 0, 0, frame.width, frame.height, matrix, true)
    }

    fun close() {
        landmarker.close()
        retriever.release()
    }

    private companion object {
        const val FALLBACK_FPS = 30
    }
}

/** One landmarker plus the reusable pixel buffer and bitmap for its frame size. */
private class PoseSession(private val landmarker: PoseLandmarker) {
    private var pixels = IntArray(0)
    private var bitmap: Bitmap? = null
    private var lastTimestampMs = Long.MIN_VALUE

    fun detect(frame: I420Frame, timestampMs: Long): Map<String, Any?> {
        val startedAt = SystemClock.elapsedRealtime()
        val image = toUprightBitmap(frame)
        val convertMs = (SystemClock.elapsedRealtime() - startedAt).toInt()
        // VIDEO mode rejects timestamps that do not increase.
        val timestamp = maxOf(timestampMs, lastTimestampMs + 1)
        lastTimestampMs = timestamp
        // Synchronous: the bitmap is free to reuse once this returns.
        val result = landmarker.detectForVideo(BitmapImageBuilder(image).build(), timestamp)
        val landmarks = flatten(result)
        return mapOf(
            "imageWidth" to image.width,
            "imageHeight" to image.height,
            "inferenceMs" to (SystemClock.elapsedRealtime() - startedAt).toInt(),
            "convertMs" to convertMs,
            "landmarks" to landmarks,
        )
    }

    fun close() {
        landmarker.close()
        bitmap?.recycle()
        bitmap = null
    }

    /**
     * I420 → upright ARGB at half size. The model's input is 256×256, so
     * full resolution would only cost time; halving also lines each output
     * pixel up with exactly one chroma sample.
     *
     * The rotation is chosen once per frame, not per pixel, and the pixel
     * buffer and bitmap are reused while the frame size stays the same.
     */
    private fun toUprightBitmap(frame: I420Frame): Bitmap {
        val srcW = frame.width / 2
        val srcH = frame.height / 2
        val isSideways = frame.rotation == 90 || frame.rotation == 270
        val outW = if (isSideways) srcH else srcW
        val outH = if (isSideways) srcW else srcH
        if (pixels.size != outW * outH) pixels = IntArray(outW * outH)

        // (sx, sy): the half-size source pixel that lands at (ox, oy) after
        // rotating clockwise by frame.rotation.
        when (frame.rotation) {
            90 -> for (oy in 0 until outH) {
                val row = oy * outW
                for (ox in 0 until outW) pixels[row + ox] = argbAt(frame, oy, srcH - 1 - ox)
            }
            180 -> for (oy in 0 until outH) {
                val row = oy * outW
                for (ox in 0 until outW) pixels[row + ox] = argbAt(frame, srcW - 1 - ox, srcH - 1 - oy)
            }
            270 -> for (oy in 0 until outH) {
                val row = oy * outW
                for (ox in 0 until outW) pixels[row + ox] = argbAt(frame, srcW - 1 - oy, ox)
            }
            else -> for (oy in 0 until outH) {
                val row = oy * outW
                for (ox in 0 until outW) pixels[row + ox] = argbAt(frame, ox, oy)
            }
        }
        val reusable = bitmap?.takeIf { it.width == outW && it.height == outH }
            ?: Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888).also {
                bitmap?.recycle()
                bitmap = it
            }
        reusable.setPixels(pixels, 0, outW, 0, 0, outW, outH)
        return reusable
    }

    /** Colour of half-size source pixel (sx, sy). */
    private fun argbAt(frame: I420Frame, sx: Int, sy: Int): Int {
        val luma = frame.y[(sy * 2) * frame.yStride + sx * 2].toInt() and 0xFF
        val cb = frame.u[sy * frame.uStride + sx].toInt() and 0xFF
        val cr = frame.v[sy * frame.vStride + sx].toInt() and 0xFF
        return yuvToArgb(luma, cb, cr)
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
}
