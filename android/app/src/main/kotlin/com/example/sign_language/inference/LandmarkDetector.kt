package com.example.sign_language.inference

import android.graphics.Bitmap
import android.graphics.RectF
import android.util.Log
import org.tensorflow.lite.Interpreter
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.exp
import kotlin.math.roundToInt

/**
 * LandmarkDetector — 21-point hand landmark regression.
 *
 * Input normalisation: [-1, 1]  (pixel / 255f * 2 - 1)
 * Matches the original working implementation exactly.
 *
 * Input:  224×224 RGB float32 in [-1, 1]
 * Output 0: landmarks [1, 63]  (x,y,z × 21, normalised 0–1 within crop)
 * Output 2: presence  [1, 1]   (raw logit → apply sigmoid → compare 0.5)
 */
internal class LandmarkDetector(private val interpreter: Interpreter) {

    companion object {
        private const val TAG             = "LandmarkDetector"
        private const val INPUT_SIZE      = 224
        private const val N_LM            = 21
        private const val PRESENCE_THRESH = 0.5f
    }

    private val landmarksOut = Array(1) { FloatArray(N_LM * 3) }
    private val presenceOut  = Array(1) { FloatArray(1) }
    private val inputBuf     = ByteBuffer
        .allocateDirect(INPUT_SIZE * INPUT_SIZE * 3 * 4)
        .order(ByteOrder.nativeOrder())
    private val pixels = IntArray(INPUT_SIZE * INPUT_SIZE)

    data class Result(val landmarks: Array<IntArray>)

    fun detect(bitmap: Bitmap, handBox: RectF, fw: Int, fh: Int): Result? {
        // Crop exactly as the original — no expansion
        val cropX = (handBox.left   * fw).toInt().coerceIn(0, fw - 1)
        val cropY = (handBox.top    * fh).toInt().coerceIn(0, fh - 1)
        val cropW = ((handBox.right  - handBox.left) * fw)
            .toInt().coerceAtLeast(1).coerceAtMost(fw - cropX)
        val cropH = ((handBox.bottom - handBox.top)  * fh)
            .toInt().coerceAtLeast(1).coerceAtMost(fh - cropY)

        val crop   = Bitmap.createBitmap(bitmap, cropX, cropY, cropW, cropH)
        val scaled = Bitmap.createScaledBitmap(crop, INPUT_SIZE, INPUT_SIZE, true)
        crop.recycle()
        scaled.getPixels(pixels, 0, INPUT_SIZE, 0, 0, INPUT_SIZE, INPUT_SIZE)
        scaled.recycle()

        // Normalise to [-1, 1]
        inputBuf.rewind()
        for (px in pixels) {
            val r = ((px shr 16) and 0xFF) / 255f
            val g = ((px shr  8) and 0xFF) / 255f
            val b = (px          and 0xFF) / 255f
            inputBuf.putFloat(r * 2f - 1f)
            inputBuf.putFloat(g * 2f - 1f)
            inputBuf.putFloat(b * 2f - 1f)
        }
        inputBuf.rewind()

        landmarksOut[0].fill(0f)
        presenceOut[0][0] = 0f

        try {
            interpreter.runForMultipleInputsOutputs(
                arrayOf(inputBuf),
                mapOf(0 to landmarksOut, 2 to presenceOut)
            )
        } catch (e: Exception) {
            Log.e(TAG, "Inference error: ${e.message}", e)
            return null
        }

        val presence = sigmoid(presenceOut[0][0])
        Log.d(TAG, "Presence=${"%.3f".format(presence)}")

        if (presence < PRESENCE_THRESH) {
            Log.d(TAG, "Presence too low: ${"%.3f".format(presence)}")
            return null
        }

        // Map normalised 0-1 landmark coords → absolute pixel coords in full frame
        val pts = Array(N_LM) { i ->
            val nx = landmarksOut[0][i * 3    ]
            val ny = landmarksOut[0][i * 3 + 1]
            val px = (cropX + nx * cropW).roundToInt().coerceIn(0, fw - 1)
            val py = (cropY + ny * cropH).roundToInt().coerceIn(0, fh - 1)
            intArrayOf(px, py)
        }

        Log.d(TAG, "Wrist=[${pts[0][0]},${pts[0][1]}] Index=[${pts[8][0]},${pts[8][1]}]")
        return Result(pts)
    }

    private fun sigmoid(x: Float) = 1f / (1f + exp(-x))
    fun close() { runCatching { interpreter.close() } }
}
