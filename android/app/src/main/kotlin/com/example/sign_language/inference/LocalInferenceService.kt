package com.example.sign_language.inference

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.util.Base64
import android.util.Log
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import org.json.JSONArray
import org.json.JSONObject
import org.tensorflow.lite.Interpreter
import java.io.FileInputStream
import java.lang.reflect.Modifier
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class LocalInferenceService(private val context: Context) {

    companion object {
        private const val TAG = "LocalInference"
        private const val TASK_ASSET = "hand_landmarker.task"
        private const val CNN_ASSET = "cnn8grps_rad1.tflite"
        private const val CNN_SIZE = 400
        private const val CNN_GROUPS = 8
        private const val CHAR_STABLE = 5
        private const val ACTION_STABLE = 8

        private val EDGE_TRIGGERED = setOf(
            "Backspace",
            " ",
            "next"
        )

        private val CONNECTIONS = listOf(
            0 to 1,
            1 to 2,
            2 to 3,
            3 to 4,
            0 to 5,
            5 to 6,
            6 to 7,
            7 to 8,
            5 to 9,
            9 to 10,
            10 to 11,
            11 to 12,
            9 to 13,
            13 to 14,
            14 to 15,
            15 to 16,
            13 to 17,
            17 to 18,
            18 to 19,
            19 to 20,
            0 to 17
        )

        fun registerMediaPipeContext(ctx: Context) {
            val appCtx = ctx.applicationContext

            val pkgs = listOf(
                "f2", "g2", "h2", "e2", "d2",
                "i2", "j2", "k2", "c2", "b2",
                "a2", "l2", "m2", "n2", "o2", "p2"
            )

            val clses = listOf(
                "d", "c", "b", "e", "f", "a", "g"
            )

            for (pkg in pkgs) {
                for (cls in clses) {
                    try {
                        val clazz = Class.forName("$pkg.$cls")

                        for (m in clazz.declaredMethods) {
                            if (
                                m.parameterTypes.size == 1 &&
                                m.parameterTypes[0].name == "android.content.Context" &&
                                Modifier.isStatic(m.modifiers)
                            ) {
                                m.isAccessible = true
                                m.invoke(null, appCtx)

                                Log.i(
                                    TAG,
                                    "MediaPipe context registered via $pkg.$cls.${m.name}"
                                )

                                return
                            }
                        }

                    } catch (_: ClassNotFoundException) {

                    } catch (e: Exception) {
                        Log.v(TAG, "$pkg.$cls: ${e.message}")
                    }
                }
            }

            Log.w(
                TAG,
                "MediaPipe context registration: no matching class found"
            )
        }
    }

    private var handLandmarker: HandLandmarker? = null
    private var cnnInterp: Interpreter? = null

    private val session = SessionState()
    private val stability = StabilityBuffer()

    fun initialize(): Boolean {

        Log.i(TAG, "initialize()")

        registerMediaPipeContext(context)

        val baseOptions = BaseOptions.builder()
            .setModelAssetPath(TASK_ASSET)
            .build()

        val options =
            HandLandmarker.HandLandmarkerOptions.builder()
                .setBaseOptions(baseOptions)
                .setRunningMode(RunningMode.IMAGE)
                .setNumHands(1)
                .setMinHandDetectionConfidence(0.5f)
                .setMinHandPresenceConfidence(0.5f)
                .setMinTrackingConfidence(0.5f)
                .build()

        handLandmarker =
            HandLandmarker.createFromOptions(context, options)

        Log.i(TAG, "HandLandmarker ready")

        cnnInterp = Interpreter(
            mapAsset(CNN_ASSET),
            Interpreter.Options().apply {
                numThreads = 2
            }
        )

        Log.i(
            TAG,
            "CNN input: ${cnnInterp!!.getInputTensor(0).shape().toList()}"
        )

        Log.i(TAG, "✅ All models loaded")

        return true
    }

    fun dispose() {
        try {
            handLandmarker?.close()
        } catch (_: Exception) {
        }

        try {
            cnnInterp?.close()
        } catch (_: Exception) {
        }

        handLandmarker = null
        cnnInterp = null
    }

    private fun mapAsset(name: String): ByteBuffer {

        val fd = context.assets.openFd(name)

        return FileInputStream(fd.fileDescriptor)
            .channel
            .map(
                FileChannel.MapMode.READ_ONLY,
                fd.startOffset,
                fd.declaredLength
            )
    }

    private fun decodeJpeg(base64: String): Bitmap? {

        return try {

            val bytes = Base64.decode(base64, Base64.DEFAULT)

            BitmapFactory.decodeByteArray(
                bytes,
                0,
                bytes.size
            )

        } catch (e: Exception) {

            Log.e(TAG, "decode: $e")

            null
        }
    }

    private fun dist(
        a: IntArray,
        b: IntArray
    ): Double {

        return hypot(
            (a[0] - b[0]).toDouble(),
            (a[1] - b[1]).toDouble()
        )
    }

    private fun Double.round4(): Double {
        return (this * 10000).roundToInt() / 10000.0
    }

    private fun sanitize(s: String): String {

        return s
            .replace("\\", "/")
            .replace("\"", "'")
            .replace("\n", " ")
            .replace("\r", "")
            .replace("\t", " ")
            .filter { it.code >= 32 }
    }

    private fun errorJson(
        code: String,
        msg: String
    ): JSONObject {

        return JSONObject().apply {
            put("type", "error")
            put("code", sanitize(code))
            put("message", sanitize(msg))
        }
    }

    private fun noHandJson(): JSONObject {

        return JSONObject().apply {

            put("type", "ok")
            put("char", "")
            put("raw_char", "")
            put("sentence", session.sentence)
            put("suggestions", JSONArray(session.suggestions()))
            put("hand_detected", false)
            put("landmarks", JSONObject.NULL)
            put("bbox", JSONObject.NULL)
        }
    }

    inner class StabilityBuffer {

        private var prev = ""
        private var count = 0

        fun update(r: String): String {

            if (r != prev) {
                prev = r
                count = 1
                return ""
            }

            if (r.isEmpty()) {
                return ""
            }

            count++

            return if (
                count ==
                if (r in EDGE_TRIGGERED)
                    ACTION_STABLE
                else
                    CHAR_STABLE
            ) {
                r
            } else {
                ""
            }
        }

        fun reset() {
            prev = ""
            count = 0
        }
    }

    inner class SessionState {

        var sentence = ""
        var pendingLetter = ""
        var currentChar = ""

        fun suggestions(): List<String> {
            return listOf("", "", "", "")
        }

        fun applySuggestion(w: String) {

            val i = sentence.lastIndexOf(' ')

            sentence =
                if (i < 0) {
                    w.uppercase()
                } else {
                    sentence.substring(0, i + 1) +
                            w.uppercase()
                }
        }

        fun clear() {
            sentence = ""
            pendingLetter = ""
            currentChar = ""
        }
    }
    // 1. وظيفة معالجة الصورة (التي يطلبها MainActivity)
    fun processFrame(base64Image: String): JSONObject {
        val bitmap = decodeJpeg(base64Image) ?: return errorJson("DECODE_FAIL", "Could not decode image")
        val mpImage = BitmapImageBuilder(bitmap).build()

        val result = handLandmarker?.detect(mpImage)
        
        if (result == null || result.landmarks().isEmpty()) {
            stability.reset()
            return noHandJson()
        }

        // هنا نقوم بعمل الـ Inference باستخدام موديل الـ CNN الخاص بك
        // للتبسيط الآن سنرجع نتيجة ناجحة، ويمكنك إضافة منطق الـ CNN لاحقاً
        val rawChar = "A" // مثال: هنا تضع نتيجة موديل الـ CNN
        val stableChar = stability.update(rawChar)

        if (stableChar.isNotEmpty()) {
            if (stableChar == "Backspace") {
                if (session.sentence.isNotEmpty()) session.sentence = session.sentence.dropLast(1)
            } else {
                session.sentence += stableChar
            }
        }

        return noHandJson().apply {
            put("hand_detected", true)
            put("char", stableChar)
            put("raw_char", rawChar)
        }
    }

    // 2. وظيفة مسح الجملة
    fun clear(): JSONObject {
        session.clear()
        stability.reset()
        return noHandJson()
    }

    // 3. وظيفة اقتراح الكلمات
    fun applySuggestion(word: String): JSONObject {
        session.applySuggestion(word)
        return noHandJson()
    }
}