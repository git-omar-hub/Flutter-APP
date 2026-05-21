package com.example.sign_language

import android.util.Log
import com.example.sign_language.inference.InferencePipeline
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject

/**
 * MainActivity
 *
 * Flutter ↔ Kotlin bridge via MethodChannel "sign_language/inference".
 *
 * MethodChannel API (unchanged from previous versions — Flutter UI compatible):
 *   initialize()                → Boolean   (true on success)
 *   processFrame({image: b64}) → String    (JSON)
 *   applySuggestion({word: w}) → String    (JSON)
 *   clear()                    → String    (JSON)
 *   dispose()                  → null
 *
 * Architecture:
 *   - All inference runs on Dispatchers.Default (background thread pool)
 *   - All MethodChannel results returned on Dispatchers.Main (required by Flutter)
 *   - SupervisorJob: one failed coroutine doesn't cancel others
 *   - InferencePipeline is the only Android class the Activity knows about
 */
class MainActivity : FlutterActivity() {

    companion object {
        private const val TAG     = "MainActivity"
        private const val CHANNEL = "sign_language/inference"
    }

    // SupervisorJob ensures one failed inference doesn't cancel the whole scope
    private val scope    = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val pipeline = InferencePipeline(this)  // lazy init — safe to construct here

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {

                    // ── initialize ────────────────────────────────────────────
                    "initialize" -> scope.launch {
                        try {
                            pipeline.initialize()
                            withContext(Dispatchers.Main) { result.success(true) }
                        } catch (e: Exception) {
                            Log.e(TAG, "initialize failed: ${e.message}", e)
                            withContext(Dispatchers.Main) {
                                result.error("INIT_FAILED", e.message?.sanitize() ?: "Unknown", null)
                            }
                        }
                    }

                    // ── processFrame ──────────────────────────────────────────
                    "processFrame" -> {
                        val b64 = call.argument<String>("image")
                        if (b64.isNullOrBlank()) {
                            result.error("MISSING_IMAGE", "No image argument", null)
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            val json = try {
                                pipeline.processFrame(b64).toString()
                            } catch (e: Exception) {
                                Log.e(TAG, "processFrame: ${e.message}", e)
                                buildErrorJson("INFERENCE_ERROR", e.message ?: "Unknown")
                            }
                            withContext(Dispatchers.Main) { result.success(json) }
                        }
                    }

                    // ── applySuggestion ───────────────────────────────────────
                    "applySuggestion" -> {
                        val word = call.argument<String>("word") ?: ""
                        scope.launch {
                            val json = try {
                                pipeline.applySuggestion(word).toString()
                            } catch (e: Exception) {
                                buildErrorJson("SUGGEST_ERROR", e.message ?: "Unknown")
                            }
                            withContext(Dispatchers.Main) { result.success(json) }
                        }
                    }

                    // ── clear ─────────────────────────────────────────────────
                    "clear" -> scope.launch {
                        val json = try {
                            pipeline.clear().toString()
                        } catch (e: Exception) {
                            buildErrorJson("CLEAR_ERROR", e.message ?: "Unknown")
                        }
                        withContext(Dispatchers.Main) { result.success(json) }
                    }

                    // ── dispose ───────────────────────────────────────────────
                    "dispose" -> {
                        pipeline.dispose()
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        scope.cancel()          // cancel all pending coroutines
        pipeline.dispose()
        super.onDestroy()
    }

    private fun buildErrorJson(code: String, msg: String): String =
        JSONObject().apply {
            put("type",    "error")
            put("code",    code.sanitize())
            put("message", msg.sanitize())
        }.toString()

    private fun String.sanitize() =
        replace("\\", "/").replace("\"", "'")
            .replace("\n", " ").replace("\r", "").replace("\t", " ")
            .filter { it.code >= 32 }
}
