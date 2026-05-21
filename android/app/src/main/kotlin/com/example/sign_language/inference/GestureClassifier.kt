package com.example.sign_language.inference

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.util.Log
import org.tensorflow.lite.Interpreter
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.hypot
import kotlin.math.roundToInt

/**
 * GestureClassifier
 *
 * Two-stage ASL gesture classification:
 *   Stage 1 — CNN  (cnn8grps_rad1.tflite, 8 letter groups, 400×400 skeleton canvas)
 *   Stage 2 — Geometry rules applied on top of CNN output using 21 landmark coords
 *
 * The 8 CNN groups map roughly to:
 *   0 → A/E/M/N/S/T
 *   1 → B/D/F/I/K/R/U/V/W
 *   2 → C/O
 *   3 → G/H
 *   4 → L
 *   5 → P/Q/Z
 *   6 → X
 *   7 → J/Y
 *
 * Geometry rules then disambiguate within each group based on finger
 * positions and relative distances, producing a single character output.
 */
internal class GestureClassifier(private val interpreter: Interpreter) {

    companion object {
        private const val TAG        = "GestureClassifier"
        private const val INPUT_SIZE = 400
        private const val NUM_GROUPS = 8

        // MediaPipe 21-point skeleton connections
        private val CONNECTIONS = listOf(
            0 to 1,  1 to 2,  2 to 3,  3 to 4,
            0 to 5,  5 to 6,  6 to 7,  7 to 8,
            5 to 9,  9 to 10, 10 to 11, 11 to 12,
            9 to 13, 13 to 14, 14 to 15, 15 to 16,
            13 to 17, 17 to 18, 18 to 19, 19 to 20,
            0 to 17
        )
    }

    private val inputBuffer = ByteBuffer
        .allocateDirect(INPUT_SIZE * INPUT_SIZE * 3 * 4)
        .order(ByteOrder.nativeOrder())
    private val outputBuffer = Array(1) { FloatArray(NUM_GROUPS) }
    private val pixels = IntArray(INPUT_SIZE * INPUT_SIZE)

    /**
     * Classify a hand gesture from 21 landmark pixel coordinates.
     *
     * @param pts    21 × [x, y] absolute pixel coordinates in the camera frame
     * @param roiX   Left edge of the hand ROI in the frame
     * @param roiY   Top edge of the hand ROI
     * @param roiW   ROI width
     * @param roiH   ROI height
     * @return Single character string, or "Backspace" / " " / "next" for control gestures
     */
    fun classify(pts: Array<IntArray>, roiX: Int, roiY: Int, roiW: Int, roiH: Int): String {
        // Build skeleton canvas
        val canvas = buildSkeletonCanvas(pts, roiX, roiY, roiW, roiH)

        // Run CNN
        encodeToBuffer(canvas)
        canvas.recycle()
        outputBuffer[0].fill(0f)

        try {
            interpreter.run(inputBuffer, outputBuffer)
        } catch (e: Exception) {
            Log.e(TAG, "CNN inference failed: ${e.message}")
            return ""
        }

        val probs = outputBuffer[0].copyOf()
        val group1 = probs.indices.maxByOrNull { probs[it] } ?: 0
        probs[group1] = -Float.MAX_VALUE
        val group2 = probs.indices.maxByOrNull { probs[it] } ?: 0

        return applyGeometryRules(pts, group1, group2)
    }

    // ── Skeleton canvas ────────────────────────────────────────────────────────

    private fun buildSkeletonCanvas(
        pts: Array<IntArray>, roiX: Int, roiY: Int, roiW: Int, roiH: Int
    ): Bitmap {
        val bmp = Bitmap.createBitmap(INPUT_SIZE, INPUT_SIZE, Bitmap.Config.ARGB_8888)
        val cv  = Canvas(bmp)
        cv.drawColor(Color.WHITE)

        // Fit ROI into canvas while preserving aspect ratio (centred)
        val scale = if (roiW >= roiH) INPUT_SIZE.toFloat() / roiW
                    else              INPUT_SIZE.toFloat() / roiH
        val offX  = ((INPUT_SIZE - roiW * scale) / 2f).roundToInt()
        val offY  = ((INPUT_SIZE - roiH * scale) / 2f).roundToInt()

        fun sx(i: Int) = (pts[i][0] - roiX) * scale + offX
        fun sy(i: Int) = (pts[i][1] - roiY) * scale + offY

        val linePaint = Paint().apply {
            color       = Color.BLACK
            strokeWidth = 3f
            style       = Paint.Style.STROKE
            isAntiAlias = true
        }
        val dotPaint = Paint().apply {
            color       = Color.BLACK
            style       = Paint.Style.FILL
            isAntiAlias = true
        }

        for ((a, b) in CONNECTIONS) cv.drawLine(sx(a), sy(a), sx(b), sy(b), linePaint)
        for (i in 0 until 21)       cv.drawCircle(sx(i), sy(i), 4f, dotPaint)

        return bmp
    }

    private fun encodeToBuffer(bitmap: Bitmap) {
        bitmap.getPixels(pixels, 0, INPUT_SIZE, 0, 0, INPUT_SIZE, INPUT_SIZE)
        inputBuffer.rewind()
        for (px in pixels) {
            inputBuffer.putFloat(((px shr 16) and 0xFF) / 255f)
            inputBuffer.putFloat(((px shr  8) and 0xFF) / 255f)
            inputBuffer.putFloat((px          and 0xFF) / 255f)
        }
        inputBuffer.rewind()
    }

    // ── Geometry rules ─────────────────────────────────────────────────────────

    /**
     * Applies landmark geometry rules on top of CNN group output.
     *
     * Landmark index map (MediaPipe standard):
     *   0=WRIST  1=CMC1  2=MCP1  3=IP1  4=TIP1(thumb)
     *   5=MCP2   6=PIP2  7=DIP2  8=TIP2(index)
     *   9=MCP3  10=PIP3 11=DIP3 12=TIP3(middle)
     *  13=MCP4  14=PIP4 15=DIP4 16=TIP4(ring)
     *  17=MCP5  18=PIP5 19=DIP5 20=TIP5(pinky)
     */
    private fun applyGeometryRules(pts: Array<IntArray>, g1: Int, g2: Int): String {
        // ── Derived geometry features ──────────────────────────────────────────
        // Finger extended = tip higher than pip (lower y = higher on screen)
        val indexUp  = pts[8][1]  < pts[6][1]
        val middleUp = pts[12][1] < pts[10][1]
        val ringUp   = pts[16][1] < pts[14][1]
        val pinkyUp  = pts[20][1] < pts[18][1]

        val indexDown  = !indexUp
        val middleDown = !middleUp
        val ringDown   = !ringUp
        val pinkyDown  = !pinkyUp

        val allFingersUp   = indexUp   && middleUp   && ringUp   && pinkyUp
        val allFingersDown = indexDown && middleDown && ringDown && pinkyDown

        val thumbX = pts[4][0]
        val wristX = pts[0][0]

        // Wrist is to the right of all fingertips → palm facing camera, right hand
        val wristRightOfFingers = wristX > pts[8][0] && wristX > pts[12][0] &&
                                  wristX > pts[16][0] && wristX > pts[20][0]
        // Wrist is to the left of all fingertips
        val wristLeftOfFingers  = wristX < pts[8][0] && wristX < pts[12][0] &&
                                  wristX < pts[16][0] && wristX < pts[20][0]

        val thumbAboveFingers = pts[4][1] < pts[8][1] && pts[4][1] < pts[12][1] &&
                                pts[4][1] < pts[16][1] && pts[4][1] < pts[20][1]

        val distThumbMiddle = dist(pts[4], pts[11])
        val distIndexMiddle = dist(pts[8], pts[12])
        val distPipSpread   = dist(pts[8], pts[12]) - dist(pts[6], pts[10])
        val distThumbIndex  = dist(pts[4], pts[8])
        val distThumbWrist  = dist(pts[4], pts[0])

        // ── Group 0: A / E / M / N / S / T (closed fist variants) ─────────────
        if (g1 == 0) {
            // A: thumb alongside fist, tip left of all fingers
            if (thumbX < pts[6][0] && thumbX < pts[10][0] &&
                thumbX < pts[14][0] && thumbX < pts[18][0]) return "A"
            // E: thumb below all fingertips (curled under)
            if (pts[4][1] > pts[8][1] && pts[4][1] > pts[12][1] &&
                pts[4][1] > pts[16][1] && pts[4][1] > pts[20][1]) return "E"
            // M: thumb over three fingers (between ring and pinky)
            if (thumbX > pts[6][0] && thumbX > pts[10][0] &&
                thumbX > pts[14][0] && pts[4][1] < pts[18][1]) return "M"
            // N: thumb over two fingers
            if (thumbX > pts[6][0] && thumbX > pts[10][0] &&
                pts[4][1] < pts[18][1] && pts[4][1] < pts[14][1]) return "N"
            // T: thumb between index and middle
            if (thumbX > pts[6][0] && thumbX < pts[10][0] &&
                thumbX < pts[14][0] && thumbX < pts[18][0] &&
                pts[4][1] < pts[14][1] && pts[4][1] < pts[18][1]) return "T"
            return "S"  // default closed fist
        }

        // ── Group 1: B / D / F / I / K / R / U / V / W ────────────────────────
        if (g1 == 1) {
            // B: all fingers up, thumb folded (palm facing camera)
            if (allFingersUp && pts[4][0] < pts[5][0]) return "B"
            // I: only pinky up
            if (indexDown && middleDown && ringDown && pinkyUp) return "I"
            // W: index + middle + ring up, pinky down
            if (indexUp && middleUp && ringUp && pinkyDown) return "W"
            // D: index up, middle + ring + pinky down
            if (indexUp && middleDown && ringDown && pinkyDown) return "D"
            // F: index + middle bent, ring + pinky up
            if (indexDown && middleUp && ringUp && pinkyDown) return "F"
            // K: index + middle up with thumb between them
            if (indexUp && middleUp && ringDown && pinkyDown && pts[4][1] < pts[9][1]) return "K"
            // R / U / V: index + middle up
            if (indexUp && middleUp && ringDown && pinkyDown) {
                if (pts[8][0] > pts[12][0]) return "R"         // fingers crossed
                if (distPipSpread < 8)      return "U"          // fingers together
                return "V"                                       // fingers spread
            }
            return "B"
        }

        // ── Group 2: C / O ─────────────────────────────────────────────────────
        if (g1 == 2) {
            return if (dist(pts[12], pts[4]) > 42) "C" else "O"
        }

        // ── Group 3: G / H ─────────────────────────────────────────────────────
        if (g1 == 3) {
            return if (distIndexMiddle > 72) "G" else "H"
        }

        // ── Group 4: L ────────────────────────────────────────────────────────
        if (g1 == 4) return "L"

        // ── Group 5: P / Q / Z ────────────────────────────────────────────────
        if (g1 == 5) {
            if (thumbX > pts[12][0] && thumbX > pts[16][0] && thumbX > pts[20][0]) {
                return if (pts[8][1] < pts[5][1]) "Z" else "Q"
            }
            return "P"
        }

        // ── Group 6: X ────────────────────────────────────────────────────────
        if (g1 == 6) return "X"

        // ── Group 7: J / Y ────────────────────────────────────────────────────
        if (g1 == 7) {
            return if (distThumbIndex > 42) "Y" else "J"
        }

        // ── Special gestures (override any group) ─────────────────────────────

        // SPACE: index + ring + pinky up, middle down (ILY variant)
        if (indexUp && middleDown && ringUp && pinkyUp) return " "

        // NEXT: open palm flat, all fingers down and thumb left of index
        if (allFingersDown && thumbX < pts[5][0]) return "next"

        // BACKSPACE: thumb pointing up, all other fingertips below thumb tip
        if (wristRightOfFingers && thumbAboveFingers &&
            pts[4][1] < pts[6][1] && pts[4][1] < pts[10][1] &&
            pts[4][1] < pts[14][1] && pts[4][1] < pts[18][1]) return "Backspace"

        return g1.toString()  // fallback — should not reach here
    }

    // ── Helpers ────────────────────────────────────────────────────────────────

    private fun dist(a: IntArray, b: IntArray) =
        hypot((a[0] - b[0]).toDouble(), (a[1] - b[1]).toDouble())

    fun close() = interpreter.close()
}
