package com.qispine.mediapipe_pose

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import kotlin.random.Random

class I420ConverterTest {

    /** The plain per-pixel conversion the fast one replaced: the reference. */
    private fun reference(frame: I420Frame): IntArray {
        val srcW = frame.width / 2
        val srcH = frame.height / 2
        val sideways = frame.rotation == 90 || frame.rotation == 270
        val outW = if (sideways) srcH else srcW
        val outH = if (sideways) srcW else srcH
        fun argbAt(sx: Int, sy: Int): Int {
            val c = 298 * ((frame.y[(sy * 2) * frame.yStride + sx * 2].toInt() and 0xFF) - 16)
            val d = (frame.u[sy * frame.uStride + sx].toInt() and 0xFF) - 128
            val e = (frame.v[sy * frame.vStride + sx].toInt() and 0xFF) - 128
            val r = ((c + 409 * e + 128) shr 8).coerceIn(0, 255)
            val g = ((c - 100 * d - 208 * e + 128) shr 8).coerceIn(0, 255)
            val b = ((c + 516 * d + 128) shr 8).coerceIn(0, 255)
            return (0xFF shl 24) or (r shl 16) or (g shl 8) or b
        }
        return IntArray(outW * outH) { i ->
            val ox = i % outW
            val oy = i / outW
            when (frame.rotation) {
                90 -> argbAt(oy, srcH - 1 - ox)
                180 -> argbAt(srcW - 1 - ox, srcH - 1 - oy)
                270 -> argbAt(srcW - 1 - oy, ox)
                else -> argbAt(ox, oy)
            }
        }
    }

    /** Random pixels, with rows padded past the picture like real frames. */
    private fun randomFrame(width: Int, height: Int, rotation: Int, padding: Int): I420Frame {
        val random = Random(width * 31 + height * 7 + rotation + padding)
        val yStride = width + padding
        val cStride = width / 2 + padding / 2
        return I420Frame(
            width = width,
            height = height,
            y = random.nextBytes(yStride * height),
            u = random.nextBytes(cStride * (height / 2)),
            v = random.nextBytes(cStride * (height / 2)),
            yStride = yStride,
            uStride = cStride,
            vStride = cStride,
            rotation = rotation,
        )
    }

    private fun convert(frame: I420Frame): IntArray {
        val out = IntArray(I420Converter.outputWidth(frame) * I420Converter.outputHeight(frame))
        I420Converter.convert(frame, out)
        return out
    }

    @Test
    fun matchesThePerPixelConversionForEveryRotationAndStride() {
        for (rotation in listOf(0, 90, 180, 270)) {
            for ((width, height) in listOf(16 to 8, 64 to 36, 18 to 30, 2 to 2)) {
                for (padding in listOf(0, 8)) {
                    val frame = randomFrame(width, height, rotation, padding)
                    assertArrayEquals(
                        "rotation $rotation, ${width}x$height, padding $padding",
                        reference(frame),
                        convert(frame),
                    )
                }
            }
        }
    }

    @Test
    fun sidewaysFramesComeOutUpright() {
        val frame = randomFrame(64, 36, 90, 0)

        assertEquals(18, I420Converter.outputWidth(frame))
        assertEquals(32, I420Converter.outputHeight(frame))
    }

    @Test
    fun videoBlackAndWhiteAreFullBlackAndWhite() {
        fun flat(luma: Int) = I420Frame(
            width = 2, height = 2,
            y = ByteArray(4) { luma.toByte() },
            u = byteArrayOf(128.toByte()), v = byteArrayOf(128.toByte()),
            yStride = 2, uStride = 1, vStride = 1, rotation = 0,
        )

        assertEquals(0xFF000000.toInt(), convert(flat(16)).single())
        assertEquals(0xFFFFFFFF.toInt(), convert(flat(235)).single())
    }
}
