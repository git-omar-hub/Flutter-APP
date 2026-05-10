package com.example.sign_language

import android.os.Bundle
import android.util.Log
import com.example.sign_language.inference.LocalInferenceService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : FlutterActivity() {

    companion object {
        private const val TAG = "MainActivity"
        private const val CHANNEL = "sign_language/inference"

        init {
            try {
                System.loadLibrary("mediapipe_tasks_vision_jni")
                Log.i(TAG, "mediapipe_tasks_vision_jni loaded")
            } catch (e: UnsatisfiedLinkError) {
                Log.e(
                    TAG,
                    "Failed to load MediaPipe JNI: ${e.message}",
                    e
                )
            }
        }
    }

    private val scope =
        CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private var inferenceService: LocalInferenceService? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        try {
            inferenceService =
                LocalInferenceService(applicationContext)

            Log.i(TAG, "LocalInferenceService created")

        } catch (e: Exception) {

            Log.e(
                TAG,
                "Failed to create LocalInferenceService",
                e
            )
        }
    }

    override fun configureFlutterEngine(
        flutterEngine: FlutterEngine
    ) {

        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->

            when (call.method) {

                "initialize" -> {
                    initialize(result)
                }

                "processFrame" -> {
                    processFrame(call, result)
                }

                "applySuggestion" -> {
                    applySuggestion(call, result)
                }

                "clear" -> {
                    clear(result)
                }

                "dispose" -> {
                    disposeService()
                    result.success(true)
                }

                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    private fun initialize(
        result: MethodChannel.Result
    ) {

        val service = inferenceService

        if (service == null) {
            result.error(
                "SERVICE_NULL",
                "Inference service is null",
                null
            )
            return
        }

        scope.launch {

            try {

                val initialized =
                    withContext(Dispatchers.Main) {
                        service.initialize()
                    }

                withContext(Dispatchers.Main) {
                    result.success(initialized)
                }

            } catch (e: Exception) {

                Log.e(TAG, "initialize error", e)

                withContext(Dispatchers.Main) {
                    result.error(
                        "INIT_ERROR",
                        sanitize(e.message ?: "Unknown"),
                        null
                    )
                }
            }
        }
    }

    private fun processFrame(
        call: MethodCall,
        result: MethodChannel.Result
    ) {

        val service = inferenceService

        if (service == null) {
            result.error(
                "SERVICE_NULL",
                "Inference service is null",
                null
            )
            return
        }

        val image =
            call.argument<String>("image")

        if (image.isNullOrBlank()) {

            result.error(
                "INVALID_IMAGE",
                "Image is null or empty",
                null
            )

            return
        }

        scope.launch {

            try {

                val json =
                    service.processFrame(image).toString()

                withContext(Dispatchers.Main) {
                    result.success(json)
                }

            } catch (e: Exception) {

                Log.e(TAG, "processFrame error", e)

                val errorJson =
                    """
                    {
                        "type":"error",
                        "code":"PROCESS_ERROR",
                        "message":"${sanitize(e.message ?: "Unknown")}"
                    }
                    """.trimIndent()

                withContext(Dispatchers.Main) {
                    result.success(errorJson)
                }
            }
        }
    }

    private fun applySuggestion(
        call: MethodCall,
        result: MethodChannel.Result
    ) {

        val service = inferenceService

        if (service == null) {
            result.error(
                "SERVICE_NULL",
                "Inference service is null",
                null
            )
            return
        }

        val word =
            call.argument<String>("word") ?: ""

        scope.launch {

            try {

                val json =
                    service.applySuggestion(word).toString()

                withContext(Dispatchers.Main) {
                    result.success(json)
                }

            } catch (e: Exception) {

                Log.e(TAG, "applySuggestion error", e)

                val errorJson =
                    """
                    {
                        "type":"error",
                        "code":"SUGGESTION_ERROR",
                        "message":"${sanitize(e.message ?: "Unknown")}"
                    }
                    """.trimIndent()

                withContext(Dispatchers.Main) {
                    result.success(errorJson)
                }
            }
        }
    }

    private fun clear(
        result: MethodChannel.Result
    ) {

        val service = inferenceService

        if (service == null) {
            result.error(
                "SERVICE_NULL",
                "Inference service is null",
                null
            )
            return
        }

        scope.launch {

            try {

                val json =
                    service.clear().toString()

                withContext(Dispatchers.Main) {
                    result.success(json)
                }

            } catch (e: Exception) {

                Log.e(TAG, "clear error", e)

                val errorJson =
                    """
                    {
                        "type":"error",
                        "code":"CLEAR_ERROR",
                        "message":"${sanitize(e.message ?: "Unknown")}"
                    }
                    """.trimIndent()

                withContext(Dispatchers.Main) {
                    result.success(errorJson)
                }
            }
        }
    }

    private fun disposeService() {

        try {

            inferenceService?.dispose()
            inferenceService = null

            Log.i(TAG, "Inference service disposed")

        } catch (e: Exception) {

            Log.e(TAG, "dispose error", e)
        }
    }

    override fun onDestroy() {

        disposeService()

        scope.cancel()

        super.onDestroy()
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
}