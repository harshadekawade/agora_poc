package com.qispine.mediapipe_pose

/** One I420 frame (YUV 4:2:0, three planes) as sent from Dart. */
internal class I420Frame(
    val width: Int,
    val height: Int,
    val y: ByteArray,
    val u: ByteArray,
    val v: ByteArray,
    val yStride: Int,
    val uStride: Int,
    val vStride: Int,
    /** Clockwise rotation that shows the frame upright (0/90/180/270). */
    val rotation: Int,
)

/**
 * I420 → upright ARGB at half size, BT.601 limited range. The model's input
 * is 256×256, so full resolution would only cost time; halving also lines
 * each output pixel up with exactly one chroma sample.
 *
 * Built for speed (it ran for a quarter of every detection): the source is
 * read row by row in memory order, the destination index follows the
 * rotation by fixed steps, and the colour terms come from tables. The
 * integer maths and rounding are the same as the plain per-pixel formula,
 * so the output is identical (see the unit test).
 */
internal object I420Converter {
    // 298·(Y−16) with the rounding (+128) folded in; the chroma terms of
    // R = (c + 409e) >> 8, G = (c − 100d − 208e) >> 8, B = (c + 516d) >> 8.
    private val lumaTerm = IntArray(256) { 298 * (it - 16) + 128 }
    private val redFromCr = IntArray(256) { 409 * (it - 128) }
    private val greenFromCb = IntArray(256) { -100 * (it - 128) }
    private val greenFromCr = IntArray(256) { -208 * (it - 128) }
    private val blueFromCb = IntArray(256) { 516 * (it - 128) }
    private const val OPAQUE = 0xFF shl 24

    fun isSideways(frame: I420Frame) = frame.rotation == 90 || frame.rotation == 270

    /** Width of the upright half-size picture. */
    fun outputWidth(frame: I420Frame) = if (isSideways(frame)) frame.height / 2 else frame.width / 2

    /** Height of the upright half-size picture. */
    fun outputHeight(frame: I420Frame) = if (isSideways(frame)) frame.width / 2 else frame.height / 2

    /** Writes the picture into [out], at least [outputWidth] × [outputHeight] long. */
    fun convert(frame: I420Frame, out: IntArray) {
        val srcW = frame.width / 2
        val srcH = frame.height / 2
        val outW = outputWidth(frame)
        require(out.size >= outW * outputHeight(frame)) { "Output buffer too small" }

        // Where source pixel (sx, sy) lands: start + sx·stepX + sy·stepY,
        // after turning the picture clockwise by frame.rotation.
        val start: Int
        val stepX: Int
        val stepY: Int
        when (frame.rotation) {
            90 -> { start = srcH - 1; stepX = outW; stepY = -1 }
            180 -> { start = (srcH - 1) * outW + srcW - 1; stepX = -1; stepY = -outW }
            270 -> { start = (srcW - 1) * outW; stepX = -outW; stepY = 1 }
            else -> { start = 0; stepX = 1; stepY = outW }
        }

        val y = frame.y
        val u = frame.u
        val v = frame.v
        for (sy in 0 until srcH) {
            val yRow = sy * 2 * frame.yStride
            val uRow = sy * frame.uStride
            val vRow = sy * frame.vStride
            var index = start + sy * stepY
            for (sx in 0 until srcW) {
                val c = lumaTerm[y[yRow + sx * 2].toInt() and 0xFF]
                val cb = u[uRow + sx].toInt() and 0xFF
                val cr = v[vRow + sx].toInt() and 0xFF
                val r = clamp((c + redFromCr[cr]) shr 8)
                val g = clamp((c + greenFromCb[cb] + greenFromCr[cr]) shr 8)
                val b = clamp((c + blueFromCb[cb]) shr 8)
                out[index] = OPAQUE or (r shl 16) or (g shl 8) or b
                index += stepX
            }
        }
    }

    private fun clamp(value: Int) = if (value < 0) 0 else if (value > 255) 255 else value
}
