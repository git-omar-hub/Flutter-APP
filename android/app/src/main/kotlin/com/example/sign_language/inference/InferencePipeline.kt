package com.example.sign_language.inference

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.util.Base64
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import org.tensorflow.lite.Interpreter
import org.tensorflow.lite.TensorFlowLite
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import java.util.zip.ZipInputStream
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * InferencePipeline — complete self-contained inference engine.
 *
 * This is a direct port of the original working LocalInferenceService.kt
 * with clean architecture separation. All logic is in one file to eliminate
 * any cross-file issues.
 *
 * Key decisions matching the ORIGINAL working code:
 *   - Detector normalisation:  [0, 1]   (normalize01 = true)
 *   - Landmark normalisation:  [-1, 1]  (normalize01 = false)
 *   - CNN normalisation:       [0, 1]   (normalize01 = true)
 *   - Score threshold:         sigmoid(logit) >= 0.5
 *   - Presence threshold:      sigmoid(logit) >= 0.5
 *   - NO FlexDelegate instance (TensorFlowLite.init() auto-registers ops)
 *   - Models extracted from hand_landmarker.task at runtime
 */
class InferencePipeline(private val context: Context) {

    companion object {
        private const val TAG         = "InferencePipeline"

        // Assets
        private const val TASK_ASSET  = "hand_landmarker.task"
        private const val DET_MODEL   = "hand_detector.tflite"
        private const val LM_MODEL    = "hand_landmarks_detector.tflite"
        private const val CNN_ASSET   = "cnn8grps_rad1.tflite"

        // Model input sizes
        private const val DET_SIZE    = 192
        private const val LM_SIZE     = 224
        private const val CNN_SIZE    = 400
        private const val CNN_GROUPS  = 8

        // Thresholds
        private const val SCORE_THRESHOLD = 0.5f   // applied to sigmoid(detector logit)
        private const val PRESENCE_THRESH = 0.5f   // applied to sigmoid(landmark logit)
        private const val ROI_PAD         = 29

        // Stability
        private const val CHAR_STABLE   = 5
        private const val ACTION_STABLE = 8
        private val EDGE_TRIGGERED = setOf("Backspace", " ", "next")

        // Skeleton connections for CNN canvas
        private val CONNECTIONS = listOf(
            0 to 1, 1 to 2, 2 to 3, 3 to 4,
            0 to 5, 5 to 6, 6 to 7, 7 to 8,
            5 to 9, 9 to 10, 10 to 11, 11 to 12,
            9 to 13, 13 to 14, 14 to 15, 15 to 16,
            13 to 17, 17 to 18, 18 to 19, 19 to 20,
            0 to 17
        )

        // BlazePalm anchors for 192×192
        private val ANCHORS: Array<FloatArray> by lazy {
            val anchors = mutableListOf<FloatArray>()
            for (y in 0 until 24) for (x in 0 until 24) repeat(2) {
                anchors.add(floatArrayOf((x + 0.5f) / 24f, (y + 0.5f) / 24f))
            }
            for (y in 0 until 12) for (x in 0 until 12) repeat(6) {
                anchors.add(floatArrayOf((x + 0.5f) / 12f, (y + 0.5f) / 12f))
            }
            anchors.toTypedArray()
        }
    }

    // ── Model handles ─────────────────────────────────────────────────────────

    private var detectorInterp: Interpreter? = null
    private var landmarkInterp: Interpreter? = null
    private var cnnInterp:      Interpreter? = null

    // ── Session state ─────────────────────────────────────────────────────────

    private var sentence      = ""
    private var pendingLetter = ""
    private var currentChar   = ""
    private var stableCandidate = ""
    private var stableCount     = 0

    private var frameIdx = 0

    // ── Lifecycle ──────────────────────────────────────────────────────────────

    fun initialize() {
        Log.i(TAG, "initialize()")

        try { TensorFlowLite.init(); Log.i(TAG, "TFLite.init() OK") }
        catch (e: Exception) { Log.w(TAG, "TFLite.init(): ${e.message}") }

        val detBytes = extractFromTask(DET_MODEL)
        val lmBytes  = extractFromTask(LM_MODEL)
        Log.i(TAG, "$DET_MODEL: ${detBytes.size / 1024} KB")
        Log.i(TAG, "$LM_MODEL:  ${lmBytes.size / 1024} KB")

        fun makeInterp(buf: ByteBuffer) =
            Interpreter(buf, Interpreter.Options().apply { setNumThreads(2) })

        detectorInterp = makeInterp(toDirectBuffer(detBytes))
        landmarkInterp = makeInterp(toDirectBuffer(lmBytes))
        cnnInterp      = makeInterp(mmapAsset(CNN_ASSET))

        Log.i(TAG, "Detector input: ${detectorInterp!!.getInputTensor(0).shape().toList()}")
        Log.i(TAG, "Landmark input: ${landmarkInterp!!.getInputTensor(0).shape().toList()}")
        Log.i(TAG, "CNN input:      ${cnnInterp!!.getInputTensor(0).shape().toList()}")
        Log.i(TAG, "✅ Pipeline ready")
    }

    fun dispose() {
        runCatching { detectorInterp?.close() }
        runCatching { landmarkInterp?.close() }
        runCatching { cnnInterp?.close() }
        detectorInterp = null; landmarkInterp = null; cnnInterp = null
        resetSession()
    }

    fun clear(): JSONObject {
        resetSession()
        return noHandJson()
    }

    fun applySuggestion(word: String): JSONObject {
        val i = sentence.lastIndexOf(' ')
        sentence = if (i < 0) word.uppercase() else sentence.substring(0, i + 1) + word.uppercase()
        return stateJson(currentChar)
    }

    // ── Main pipeline ──────────────────────────────────────────────────────────

    fun processFrame(base64Jpeg: String): JSONObject {
        val det = detectorInterp ?: return errorJson("MODEL_NOT_LOADED", "Call initialize() first")
        val lm  = landmarkInterp ?: return errorJson("MODEL_NOT_LOADED", "Call initialize() first")
        val cnn = cnnInterp      ?: return errorJson("MODEL_NOT_LOADED", "Call initialize() first")

        val bitmap = decodeJpeg(base64Jpeg)
            ?: return errorJson("DECODE_FAILED", "BitmapFactory returned null")

        val fw = bitmap.width
        val fh = bitmap.height
        frameIdx++
        val verbose = (frameIdx % 30 == 1)
        if (verbose) Log.d(TAG, "Frame #$frameIdx  ${fw}x${fh}")

        // 1. Detect hand bounding box
        val handBox = detectHand(det, bitmap)
        if (handBox == null) {
            bitmap.recycle()
            updateStability("")
            if (verbose) Log.d(TAG, "No hand detected")
            return noHandJson()
        }
        if (verbose) Log.d(TAG, "Hand box: $handBox")

        // 2. Regress 21 landmarks
        val landmarks = detectLandmarks(lm, bitmap, handBox, fw, fh)
        bitmap.recycle()
        if (landmarks == null) {
            updateStability("")
            if (verbose) Log.d(TAG, "No landmarks")
            return noHandJson()
        }
        val pts = landmarks

        // 3. Compute ROI from landmarks + padding
        val minX = pts.minOf { it[0] }; val minY = pts.minOf { it[1] }
        val maxX = pts.maxOf { it[0] }; val maxY = pts.maxOf { it[1] }
        val x1   = max(0, minX - ROI_PAD);  val y1 = max(0, minY - ROI_PAD)
        val x2   = min(fw, maxX + ROI_PAD); val y2 = min(fh, maxY + ROI_PAD)
        val roiW = (x2 - x1).coerceAtLeast(1)
        val roiH = (y2 - y1).coerceAtLeast(1)

        // 4. Build skeleton canvas & run CNN
        val skelBmp = buildSkeletonCanvas(pts, x1, y1, roiW, roiH)
        val (ch1, ch2) = runCnn(cnn, skelBmp)
        skelBmp.recycle()

        // 5. Rule-based classification
        val rawChar    = classify(pts, ch1, ch2)
        val stableChar = updateStability(rawChar)
        if (verbose) Log.d(TAG, "raw='$rawChar' stable='$stableChar'")
        if (stableChar.isNotEmpty()) {
            applyStableChar(stableChar)
            Log.i(TAG, "CONFIRMED: '$stableChar'  sentence='$sentence'")
        }

        // 6. Build JSON result
        val normLm = normaliseLandmarks(pts, x1, y1, roiW, roiH)
        val bboxObj = JSONObject().apply {
            put("x", (x1.toDouble() / fw).round4())
            put("y", (y1.toDouble() / fh).round4())
            put("w", (roiW.toDouble() / fw).round4())
            put("h", (roiH.toDouble() / fh).round4())
        }

        return JSONObject().apply {
            put("type",          "ok")
            put("char",          stableChar)
            put("raw_char",      rawChar)
            put("sentence",      sentence)
            put("suggestions",   JSONArray(listOf("", "", "", "")))
            put("hand_detected", true)
            put("landmarks",     normLm)
            put("bbox",          bboxObj)
        }
    }

    // ── Stage 1: Hand detection ────────────────────────────────────────────────

    private fun detectHand(interp: Interpreter, bitmap: Bitmap): RectF? {
        val scaled = Bitmap.createScaledBitmap(bitmap, DET_SIZE, DET_SIZE, true)
        // Detector: normalise [0, 1]
        val buf = bitmapToBuffer(scaled, DET_SIZE, normalize01 = true)
        if (scaled !== bitmap) scaled.recycle()

        val boxes  = Array(1) { Array(2016) { FloatArray(18) } }
        val scores = Array(1) { Array(2016) { FloatArray(1)  } }

        try {
            interp.runForMultipleInputsOutputs(arrayOf(buf), mapOf(0 to boxes, 1 to scores))
        } catch (e: Exception) {
            Log.e(TAG, "Detector error: ${e.message}", e)
            return null
        }

        var bestScore = SCORE_THRESHOLD
        var bestBox: RectF? = null
        val anchorCount = min(ANCHORS.size, 2016)

        for (i in 0 until anchorCount) {
            val score = sigmoid(scores[0][i][0])
            if (score < bestScore) continue
            val anchor = ANCHORS[i]
            val cx = anchor[0] + boxes[0][i][0] / DET_SIZE
            val cy = anchor[1] + boxes[0][i][1] / DET_SIZE
            val w  = boxes[0][i][2] / DET_SIZE
            val h  = boxes[0][i][3] / DET_SIZE
            bestScore = score
            bestBox = RectF(
                (cx - w / 2f).coerceIn(0f, 1f), (cy - h / 2f).coerceIn(0f, 1f),
                (cx + w / 2f).coerceIn(0f, 1f), (cy + h / 2f).coerceIn(0f, 1f)
            )
        }
        return bestBox
    }

    // ── Stage 2: Landmark regression ──────────────────────────────────────────

    private fun detectLandmarks(
        interp: Interpreter, bitmap: Bitmap, handBox: RectF, fw: Int, fh: Int
    ): Array<IntArray>? {
        val cropX = (handBox.left   * fw).toInt().coerceIn(0, fw - 1)
        val cropY = (handBox.top    * fh).toInt().coerceIn(0, fh - 1)
        val cropW = ((handBox.right  - handBox.left) * fw).toInt().coerceAtLeast(1).coerceAtMost(fw - cropX)
        val cropH = ((handBox.bottom - handBox.top)  * fh).toInt().coerceAtLeast(1).coerceAtMost(fh - cropY)

        val crop   = Bitmap.createBitmap(bitmap, cropX, cropY, cropW, cropH)
        val scaled = Bitmap.createScaledBitmap(crop, LM_SIZE, LM_SIZE, true)
        crop.recycle()
        // Landmark: normalise [-1, 1]
        val buf = bitmapToBuffer(scaled, LM_SIZE, normalize01 = false)
        scaled.recycle()

        val landmarksOut = Array(1) { FloatArray(63) }
        val presenceOut  = Array(1) { FloatArray(1)  }

        try {
            interp.runForMultipleInputsOutputs(arrayOf(buf), mapOf(0 to landmarksOut, 2 to presenceOut))
        } catch (e: Exception) {
            Log.e(TAG, "Landmark error: ${e.message}", e)
            return null
        }

        val presence = sigmoid(presenceOut[0][0])
        Log.d(TAG, "Presence: ${"%.3f".format(presence)}")
        if (presence < PRESENCE_THRESH) return null

        return Array(21) { i ->
            val nx = landmarksOut[0][i * 3    ]
            val ny = landmarksOut[0][i * 3 + 1]
            intArrayOf(
                (cropX + nx * cropW).roundToInt().coerceIn(0, fw - 1),
                (cropY + ny * cropH).roundToInt().coerceIn(0, fh - 1)
            )
        }
    }

    // ── Stage 3: Skeleton canvas ───────────────────────────────────────────────

    private fun buildSkeletonCanvas(
        pts: Array<IntArray>, x1: Int, y1: Int, roiW: Int, roiH: Int
    ): Bitmap {
        val bmp = Bitmap.createBitmap(CNN_SIZE, CNN_SIZE, Bitmap.Config.ARGB_8888)
        val cv  = Canvas(bmp); cv.drawColor(Color.WHITE)
        val sc  = if (roiW >= roiH) CNN_SIZE.toFloat() / roiW else CNN_SIZE.toFloat() / roiH
        val ox  = ((CNN_SIZE - roiW * sc) / 2f).roundToInt()
        val oy  = ((CNN_SIZE - roiH * sc) / 2f).roundToInt()
        fun sx(i: Int) = (pts[i][0] - x1) * sc + ox
        fun sy(i: Int) = (pts[i][1] - y1) * sc + oy
        val lp = Paint().apply { color = Color.BLACK; strokeWidth = 3f; style = Paint.Style.STROKE; isAntiAlias = true }
        val dp = Paint().apply { color = Color.BLACK; style = Paint.Style.FILL; isAntiAlias = true }
        for ((a, b) in CONNECTIONS) cv.drawLine(sx(a), sy(a), sx(b), sy(b), lp)
        for (i in 0 until 21) cv.drawCircle(sx(i), sy(i), 4f, dp)
        return bmp
    }

    // ── Stage 4: CNN ──────────────────────────────────────────────────────────

    private fun runCnn(interp: Interpreter, bitmap: Bitmap): Pair<Int, Int> {
        // CNN: normalise [0, 1]
        val buf    = bitmapToBuffer(bitmap, CNN_SIZE, normalize01 = true)
        val output = Array(1) { FloatArray(CNN_GROUPS) }
        interp.run(buf, output)
        val probs = output[0].copyOf()
        val ch1   = probs.indices.maxByOrNull { probs[it] } ?: 0
        probs[ch1] = 0f
        val ch2   = probs.indices.maxByOrNull { probs[it] } ?: 0
        return ch1 to ch2
    }

    // ── Stage 5: Rule classifier (original logic preserved) ───────────────────

    @Suppress("LocalVariableName")
    private fun classify(pts: Array<IntArray>, ch1In: Int, ch2In: Int): String {
        var ch1 = ch1In; val ch2 = ch2In; var pl = listOf(ch1, ch2)

        val allUp   = pts[6][1]<pts[8][1]  && pts[10][1]<pts[12][1] && pts[14][1]<pts[16][1] && pts[18][1]<pts[20][1]
        val allDown = pts[6][1]>pts[8][1]  && pts[10][1]>pts[12][1] && pts[14][1]>pts[16][1] && pts[18][1]>pts[20][1]
        val wR = pts[0][0]>pts[8][0] && pts[0][0]>pts[4][0] && pts[0][0]>pts[12][0] && pts[0][0]>pts[16][0] && pts[0][0]>pts[20][0] && pts[5][0]>pts[4][0]
        val wL = pts[0][0]<pts[8][0] && pts[0][0]<pts[12][0] && pts[0][0]<pts[16][0] && pts[0][0]<pts[20][0]

        val l0=listOf(listOf(5,2),listOf(5,3),listOf(3,5),listOf(3,6),listOf(3,0),listOf(3,2),listOf(6,4),listOf(6,1),listOf(6,2),listOf(6,6),listOf(6,7),listOf(6,0),listOf(6,5),listOf(4,1),listOf(1,0),listOf(1,1),listOf(6,3),listOf(1,6),listOf(5,6),listOf(5,1),listOf(4,5),listOf(1,4),listOf(1,5),listOf(2,0),listOf(2,6),listOf(4,6),listOf(1,0),listOf(5,7),listOf(1,6),listOf(6,1),listOf(7,6),listOf(2,5),listOf(7,1),listOf(5,4),listOf(7,0),listOf(7,5),listOf(7,2))
        if (pl in l0 && allUp) ch1=0
        if (pl in listOf(listOf(2,2),listOf(2,1)) && pts[5][0]<pts[4][0]) ch1=0; pl=listOf(ch1,ch2)
        if (pl in listOf(listOf(0,0),listOf(0,6),listOf(0,2),listOf(0,5),listOf(0,1),listOf(0,7),listOf(5,2),listOf(7,6),listOf(7,1)) && wR) ch1=2
        if (pl in listOf(listOf(6,0),listOf(6,6),listOf(6,2)) && dist(pts[8],pts[16])<52) ch1=2
        if (pl in listOf(listOf(1,4),listOf(1,5),listOf(1,6),listOf(1,3),listOf(1,0)) && pts[6][1]>pts[8][1] && pts[14][1]<pts[16][1] && pts[18][1]<pts[20][1] && wL) ch1=3
        if (pl in listOf(listOf(4,6),listOf(4,1),listOf(4,5),listOf(4,3),listOf(4,7)) && pts[4][0]>pts[0][0]) ch1=3
        if (pl in listOf(listOf(5,3),listOf(5,0),listOf(5,7),listOf(5,4),listOf(5,2),listOf(5,1),listOf(5,5)) && pts[2][1]+15<pts[16][1]) ch1=3
        if (pl in listOf(listOf(6,4),listOf(6,1),listOf(6,2)) && dist(pts[4],pts[11])>55) ch1=4
        if (pl in listOf(listOf(1,4),listOf(1,6),listOf(1,1)) && dist(pts[4],pts[11])>50 && pts[6][1]>pts[8][1] && pts[10][1]<pts[12][1] && pts[14][1]<pts[16][1] && pts[18][1]<pts[20][1]) ch1=4
        if (pl in listOf(listOf(3,6),listOf(3,4)) && pts[4][0]<pts[0][0]) ch1=4
        if (pl in listOf(listOf(2,2),listOf(2,5),listOf(2,4)) && pts[1][0]<pts[12][0]) ch1=4
        if (pl in listOf(listOf(3,6),listOf(3,5),listOf(3,4)) && pts[6][1]>pts[8][1] && pts[10][1]<pts[12][1] && pts[14][1]<pts[16][1] && pts[18][1]<pts[20][1] && pts[4][1]>pts[10][1]) ch1=5
        if (pl in listOf(listOf(3,2),listOf(3,1),listOf(3,6)) && pts[4][1]+17>pts[8][1] && pts[4][1]+17>pts[12][1] && pts[4][1]+17>pts[16][1] && pts[4][1]+17>pts[20][1]) ch1=5
        if (pl in listOf(listOf(4,4),listOf(4,5),listOf(4,2),listOf(7,5),listOf(7,6),listOf(7,0)) && pts[4][0]>pts[0][0]) ch1=5
        if (pl in listOf(listOf(0,2),listOf(0,6),listOf(0,1),listOf(0,5),listOf(0,0),listOf(0,7),listOf(0,4),listOf(0,3),listOf(2,7)) && wL) ch1=5
        if (pl in listOf(listOf(5,7),listOf(5,2),listOf(5,6)) && pts[3][0]<pts[0][0]) ch1=7
        if (pl in listOf(listOf(4,6),listOf(4,2),listOf(4,4),listOf(4,1),listOf(4,5),listOf(4,7)) && pts[6][1]<pts[8][1]) ch1=7
        if (pl in listOf(listOf(6,7),listOf(0,7),listOf(0,1),listOf(0,0),listOf(6,4),listOf(6,6),listOf(6,5),listOf(6,1)) && pts[18][1]>pts[20][1]) ch1=7
        if (pl in listOf(listOf(0,4),listOf(0,2),listOf(0,3),listOf(0,1),listOf(0,6)) && pts[5][0]>pts[16][0]) ch1=6
        if (pl==listOf(7,2) && pts[18][1]<pts[20][1] && pts[8][1]<pts[10][1]) ch1=6
        if (pl in listOf(listOf(2,1),listOf(2,2),listOf(2,6),listOf(2,7),listOf(2,0)) && dist(pts[8],pts[16])>50) ch1=6
        if (pl in listOf(listOf(4,6),listOf(4,2),listOf(4,1),listOf(4,4)) && dist(pts[4],pts[11])<60) ch1=6
        if (pl in listOf(listOf(1,4),listOf(1,6),listOf(1,0),listOf(1,2)) && pts[5][0]-pts[4][0]-15>0) ch1=6
        val g1a=listOf(listOf(5,0),listOf(5,1),listOf(5,4),listOf(5,5),listOf(5,6),listOf(6,1),listOf(7,6),listOf(0,2),listOf(7,1),listOf(7,4),listOf(6,6),listOf(7,2),listOf(6,3),listOf(6,4),listOf(7,5))
        if (pl in g1a && allDown) ch1=1
        val g1b=listOf(listOf(6,1),listOf(6,0),listOf(0,3),listOf(6,4),listOf(2,2),listOf(0,6),listOf(6,2),listOf(7,6),listOf(4,6),listOf(4,1),listOf(4,2),listOf(0,2),listOf(7,1),listOf(7,4),listOf(6,6),listOf(7,2),listOf(7,5))
        if (pl in g1b && pts[6][1]<pts[8][1] && pts[10][1]>pts[12][1] && pts[14][1]>pts[16][1] && pts[18][1]>pts[20][1]) ch1=1
        if (pl in listOf(listOf(6,1),listOf(6,0),listOf(4,2),listOf(4,1),listOf(4,6),listOf(4,4)) && pts[10][1]>pts[12][1] && pts[14][1]>pts[16][1] && pts[18][1]>pts[20][1]) ch1=1
        if (pl in listOf(listOf(5,0),listOf(3,4),listOf(3,0),listOf(3,1),listOf(3,5),listOf(5,5),listOf(5,4),listOf(5,1),listOf(7,6)) && pts[6][1]>pts[8][1] && pts[10][1]<pts[12][1] && pts[14][1]<pts[16][1] && pts[18][1]<pts[20][1] && pts[2][0]<pts[0][0] && pts[4][1]>pts[14][1]) ch1=1
        if (pl in listOf(listOf(4,1),listOf(4,2),listOf(4,4)) && dist(pts[4],pts[11])<50 && pts[6][1]>pts[8][1] && pts[10][1]<pts[12][1] && pts[14][1]<pts[16][1] && pts[18][1]<pts[20][1]) ch1=1
        if (pl in listOf(listOf(3,4),listOf(3,0),listOf(3,1),listOf(3,5),listOf(3,6)) && pts[6][1]>pts[8][1] && pts[10][1]<pts[12][1] && pts[14][1]<pts[16][1] && pts[18][1]<pts[20][1] && pts[2][0]<pts[0][0] && pts[14][1]<pts[4][1]) ch1=1
        if (pl in listOf(listOf(6,6),listOf(6,4),listOf(6,1),listOf(6,2)) && pts[5][0]-pts[4][0]-15<0) ch1=1
        if (pl in listOf(listOf(5,4),listOf(5,5),listOf(5,1),listOf(0,3),listOf(0,7),listOf(5,0),listOf(0,2),listOf(6,2),listOf(7,5),listOf(7,1),listOf(7,6),listOf(7,7)) && pts[6][1]<pts[8][1] && pts[10][1]<pts[12][1] && pts[14][1]<pts[16][1] && pts[18][1]>pts[20][1]) ch1=1
        if (pl in listOf(listOf(5,5),listOf(5,0),listOf(5,4),listOf(5,1),listOf(4,6),listOf(4,1),listOf(7,6),listOf(3,0),listOf(3,5)) && pts[6][1]>pts[8][1] && pts[10][1]>pts[12][1] && pts[14][1]<pts[16][1] && pts[18][1]<pts[20][1] && pts[4][1]>pts[14][1]) ch1=1
        val lE=pts[0][0]+13<pts[8][0]&&pts[0][0]+13<pts[12][0]&&pts[0][0]+13<pts[16][0]&&pts[0][0]+13<pts[20][0]
        val rE=pts[0][0]>pts[8][0]&&pts[0][0]>pts[12][0]&&pts[0][0]>pts[16][0]&&pts[0][0]>pts[20][0]
        if (pl in listOf(listOf(3,5),listOf(3,0),listOf(3,6),listOf(5,1),listOf(4,1),listOf(2,0),listOf(5,0),listOf(5,5)) && !lE && !rE && dist(pts[4],pts[11])<50) ch1=1
        if (pl in listOf(listOf(5,0),listOf(5,5),listOf(0,1)) && pts[6][1]>pts[8][1] && pts[10][1]>pts[12][1] && pts[14][1]>pts[16][1]) ch1=1
        if (pl in listOf(listOf(1,5),listOf(1,7),listOf(1,1),listOf(1,6),listOf(1,3),listOf(1,0)) && pts[4][0]<pts[5][0]+15 && pts[6][1]<pts[8][1] && pts[10][1]<pts[12][1] && pts[14][1]<pts[16][1] && pts[18][1]>pts[20][1]) ch1=7

        pl=listOf(ch1,ch2); var result: Any=ch1
        when(ch1){
            0->{result='S';if(pts[4][0]<pts[6][0]&&pts[4][0]<pts[10][0]&&pts[4][0]<pts[14][0]&&pts[4][0]<pts[18][0])result='A';if(pts[4][0]>pts[6][0]&&pts[4][0]<pts[10][0]&&pts[4][0]<pts[14][0]&&pts[4][0]<pts[18][0]&&pts[4][1]<pts[14][1]&&pts[4][1]<pts[18][1])result='T';if(pts[4][1]>pts[8][1]&&pts[4][1]>pts[12][1]&&pts[4][1]>pts[16][1]&&pts[4][1]>pts[20][1])result='E';if(pts[4][0]>pts[6][0]&&pts[4][0]>pts[10][0]&&pts[4][0]>pts[14][0]&&pts[4][1]<pts[18][1])result='M';if(pts[4][0]>pts[6][0]&&pts[4][0]>pts[10][0]&&pts[4][1]<pts[18][1]&&pts[4][1]<pts[14][1])result='N'}
            2->result=if(dist(pts[12],pts[4])>42)'C' else 'O'
            3->result=if(dist(pts[8],pts[12])>72)'G' else 'H'
            7->result=if(dist(pts[8],pts[4])>42)'Y' else 'J'
            4->result='L'; 6->result='X'
            5->result=if(pts[4][0]>pts[12][0]&&pts[4][0]>pts[16][0]&&pts[4][0]>pts[20][0]){if(pts[8][1]<pts[5][1])'Z' else 'Q'} else 'P'
            1->{result='B';if(allDown)result='B';if(pts[6][1]>pts[8][1]&&pts[10][1]<pts[12][1]&&pts[14][1]<pts[16][1]&&pts[18][1]<pts[20][1])result='D';if(pts[6][1]<pts[8][1]&&pts[10][1]>pts[12][1]&&pts[14][1]>pts[16][1]&&pts[18][1]>pts[20][1])result='F';if(pts[6][1]<pts[8][1]&&pts[10][1]<pts[12][1]&&pts[14][1]<pts[16][1]&&pts[18][1]<pts[20][1])result='I';if(pts[6][1]>pts[8][1]&&pts[10][1]>pts[12][1]&&pts[14][1]>pts[16][1]&&pts[18][1]<pts[20][1])result='W';if(pts[6][1]>pts[8][1]&&pts[10][1]>pts[12][1]&&pts[14][1]<pts[16][1]&&pts[18][1]<pts[20][1]&&pts[4][1]<pts[9][1])result='K';val sp=dist(pts[8],pts[12])-dist(pts[6],pts[10]);if(sp<8&&pts[6][1]>pts[8][1]&&pts[10][1]>pts[12][1]&&pts[14][1]<pts[16][1]&&pts[18][1]<pts[20][1])result='U';if(sp>=8&&pts[6][1]>pts[8][1]&&pts[10][1]>pts[12][1]&&pts[14][1]<pts[16][1]&&pts[18][1]<pts[20][1]&&pts[4][1]>pts[9][1])result='V';if(pts[8][0]>pts[12][0]&&pts[6][1]>pts[8][1]&&pts[10][1]>pts[12][1]&&pts[14][1]<pts[16][1]&&pts[18][1]<pts[20][1])result='R'}
        }
        if(result in listOf(1,'E','S','X','Y','B')&&pts[6][1]>pts[8][1]&&pts[10][1]<pts[12][1]&&pts[14][1]<pts[16][1]&&pts[18][1]>pts[20][1])result=' '
        if(result in listOf('E','Y','B')&&pts[4][0]<pts[5][0]&&allDown)result="next"
        if(result in listOf("next",'B','C','H','F','X')&&pts[0][0]>pts[8][0]&&pts[0][0]>pts[12][0]&&pts[0][0]>pts[16][0]&&pts[0][0]>pts[20][0]&&pts[4][1]<pts[8][1]&&pts[4][1]<pts[12][1]&&pts[4][1]<pts[16][1]&&pts[4][1]<pts[20][1]&&pts[4][1]<pts[6][1]&&pts[4][1]<pts[10][1]&&pts[4][1]<pts[14][1]&&pts[4][1]<pts[18][1])result="Backspace"
        return result.toString()
    }

    // ── Session management ────────────────────────────────────────────────────

    private fun updateStability(rawChar: String): String {
        if (rawChar != stableCandidate) { stableCandidate = rawChar; stableCount = 1; return "" }
        if (rawChar.isEmpty()) return ""
        stableCount++
        val thresh = if (rawChar in EDGE_TRIGGERED) ACTION_STABLE else CHAR_STABLE
        return if (stableCount == thresh) rawChar else ""
    }

    private fun applyStableChar(symbol: String) {
        currentChar = symbol
        when (symbol) {
            "Backspace" -> { if (sentence.isNotEmpty()) sentence = sentence.dropLast(1); pendingLetter = "" }
            " "         -> { sentence += " "; pendingLetter = "" }
            "next"      -> { if (pendingLetter.isNotEmpty() && pendingLetter !in EDGE_TRIGGERED) sentence += pendingLetter; pendingLetter = "" }
            else        -> pendingLetter = symbol
        }
    }

    private fun resetSession() { sentence=""; pendingLetter=""; currentChar=""; stableCandidate=""; stableCount=0 }

    // ── Helpers ───────────────────────────────────────────────────────────────

    private fun bitmapToBuffer(bitmap: Bitmap, size: Int, normalize01: Boolean): ByteBuffer {
        val buf    = ByteBuffer.allocateDirect(size * size * 3 * 4).order(ByteOrder.nativeOrder())
        val pixels = IntArray(size * size)
        bitmap.getPixels(pixels, 0, size, 0, 0, size, size)
        for (px in pixels) {
            val r = ((px shr 16) and 0xFF) / 255f
            val g = ((px shr  8) and 0xFF) / 255f
            val b = (px          and 0xFF) / 255f
            if (normalize01) { buf.putFloat(r); buf.putFloat(g); buf.putFloat(b) }
            else { buf.putFloat(r*2f-1f); buf.putFloat(g*2f-1f); buf.putFloat(b*2f-1f) }
        }
        buf.rewind(); return buf
    }

    private fun sigmoid(x: Float) = 1f / (1f + exp(-x))
    private fun dist(a: IntArray, b: IntArray) = hypot((a[0]-b[0]).toDouble(), (a[1]-b[1]).toDouble())

    private fun normaliseLandmarks(pts: Array<IntArray>, x1: Int, y1: Int, roiW: Int, roiH: Int): JSONArray {
        val arr = JSONArray()
        for (pt in pts) {
            arr.put(JSONArray().apply {
                put(if (roiW > 0) (pt[0]-x1).toDouble()/roiW else 0.0)
                put(if (roiH > 0) (pt[1]-y1).toDouble()/roiH else 0.0)
                put(0.0)
            })
        }
        return arr
    }

    private fun decodeJpeg(b64: String): Bitmap? = try {
        val bytes = Base64.decode(b64, Base64.DEFAULT)
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
    } catch (e: Exception) { Log.e(TAG, "JPEG decode: ${e.message}"); null }

    private fun extractFromTask(filename: String): ByteArray {
        context.assets.open(TASK_ASSET).use { s ->
            ZipInputStream(s).use { z ->
                var e = z.nextEntry
                while (e != null) { if (e.name == filename) return z.readBytes(); z.closeEntry(); e = z.nextEntry }
            }
        }
        throw IllegalStateException("'$filename' not found in $TASK_ASSET")
    }

    private fun toDirectBuffer(bytes: ByteArray): ByteBuffer {
        val buf = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        buf.put(bytes); buf.rewind(); return buf
    }

    private fun mmapAsset(name: String): ByteBuffer {
        val fd = context.assets.openFd(name)
        return FileInputStream(fd.fileDescriptor).channel
            .map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
    }

    private fun Double.round4() = (this * 10000).roundToInt() / 10000.0

    private fun noHandJson() = JSONObject().apply {
        put("type","ok"); put("char",""); put("raw_char","")
        put("sentence",sentence); put("suggestions",JSONArray(listOf("","","","")))
        put("hand_detected",false); put("landmarks",JSONObject.NULL); put("bbox",JSONObject.NULL)
    }
    private fun stateJson(c: String) = JSONObject().apply {
        put("type","ok"); put("char",c); put("raw_char",c)
        put("sentence",sentence); put("suggestions",JSONArray(listOf("","","","")))
        put("hand_detected",false); put("landmarks",JSONObject.NULL); put("bbox",JSONObject.NULL)
    }
    internal fun errorJson(code: String, msg: String) = JSONObject().apply {
        put("type","error"); put("code",code.clean()); put("message",msg.clean())
    }
    private fun String.clean() = replace("\\","/").replace("\"","'")
        .replace("\n"," ").replace("\r","").replace("\t"," ").filter{it.code>=32}
}
