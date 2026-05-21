package com.example.sign_language.inference

import android.graphics.Bitmap
import android.graphics.RectF
import android.util.Log
import org.tensorflow.lite.Interpreter
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.exp
import kotlin.math.min

/**
 * HandDetector — BlazePalm SSD hand detection.
 *
 * Input normalisation: [0, 1]  (pixel / 255f)
 * This matches the original working implementation exactly.
 *
 * Score decoding: sigmoid(raw_logit) compared against 0.5 threshold.
 *
 * Input:  192×192 RGB float32 in [0, 1]
 * Output 0: regressors [1, 2016, 18]
 * Output 1: scores     [1, 2016, 1]   (raw logits)
 */
internal class HandDetector(private val interpreter: Interpreter) {

    companion object {
        private const val TAG            = "HandDetector"
        private const val INPUT_SIZE     = 192
        private const val N_ANCHORS      = 2016
        private const val SCORE_THRESHOLD = 0.5f   // applied to sigmoid(logit)

        // BlazePalm anchors for 192×192
        // Layer 1: stride 8  → 24×24 × 2 = 1152
        // Layer 2: stride 16 → 12×12 × 6 = 864   → total 2016
        val ANCHORS: Array<FloatArray> by lazy {
            val list = ArrayList<FloatArray>(N_ANCHORS)
            for (row in 0 until 24) for (col in 0 until 24) repeat(2) {
                list.add(floatArrayOf((col + 0.5f) / 24f, (row + 0.5f) / 24f))
            }
            for (row in 0 until 12) for (col in 0 until 12) repeat(6) {
                list.add(floatArrayOf((col + 0.5f) / 12f, (row + 0.5f) / 12f))
            }
            list.toTypedArray()
        }
    }

    private val boxes   = Array(1) { Array(N_ANCHORS) { FloatArray(18) } }
    private val scores  = Array(1) { Array(N_ANCHORS) { FloatArray(1) } }
    private val inputBuf = ByteBuffer
        .allocateDirect(INPUT_SIZE * INPUT_SIZE * 3 * 4)
        .order(ByteOrder.nativeOrder())
    private val pixels = IntArray(INPUT_SIZE * INPUT_SIZE)

    fun detect(bitmap: Bitmap): RectF? {
        val scaled = Bitmap.createScaledBitmap(bitmap, INPUT_SIZE, INPUT_SIZE, true)
        scaled.getPixels(pixels, 0, INPUT_SIZE, 0, 0, INPUT_SIZE, INPUT_SIZE)
        if (scaled !== bitmap) scaled.recycle()

        // Normalise to [0, 1]
        inputBuf.rewind()
        for (px in pixels) {
            inputBuf.putFloat(((px shr 16) and 0xFF) / 255f)
            inputBuf.putFloat(((px shr  8) and 0xFF) / 255f)
            inputBuf.putFloat((px          and 0xFF) / 255f)
        }
        inputBuf.rewind()

        for (i in 0 until N_ANCHORS) { boxes[0][i].fill(0f); scores[0][i][0] = 0f }

        try {
            interpreter.runForMultipleInputsOutputs(
                arrayOf(inputBuf),
                mapOf(0 to boxes, 1 to scores)
            )
        } catch (e: Exception) {
            Log.e(TAG, "Inference error: ${e.message}", e)
            return null
        }

        var bestScore = SCORE_THRESHOLD
        var bestBox: RectF? = null
        val n = min(ANCHORS.size, N_ANCHORS)

        for (i in 0 until n) {
            val score = sigmoid(scores[0][i][0])
            if (score < bestScore) continue

            val anchor = ANCHORS[i]
            val cx = anchor[0] + boxes[0][i][0] / INPUT_SIZE
            val cy = anchor[1] + boxes[0][i][1] / INPUT_SIZE
            val w  =             boxes[0][i][2] / INPUT_SIZE
            val h  =             boxes[0][i][3] / INPUT_SIZE

            bestScore = score
            bestBox = RectF(
                (cx - w / 2f).coerceIn(0f, 1f),
                (cy - h / 2f).coerceIn(0f, 1f),
                (cx + w / 2f).coerceIn(0f, 1f),
                (cy + h / 2f).coerceIn(0f, 1f)
            )
        }

        if (bestBox != null) Log.d(TAG, "Hand detected score=$bestScore box=$bestBox")
        else                 Log.d(TAG, "No hand (bestScore=$bestScore)")
        return bestBox
    }

    private fun sigmoid(x: Float) = 1f / (1f + exp(-x))
    fun close() { runCatching { interpreter.close() } }
}
