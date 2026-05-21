package com.example.sign_language.inference

import android.content.Context
import android.util.Log
import org.tensorflow.lite.Interpreter
import org.tensorflow.lite.TensorFlowLite
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import java.util.zip.ZipInputStream

/**
 * ModelLoader
 *
 * Loads all three TFLite models exactly as the original working code did:
 *   - Extracts hand models FROM hand_landmarker.task at runtime (no prepare script needed)
 *   - Uses NO FlexDelegate (select-tf-ops auto-registers via TensorFlowLite.init())
 *   - Uses NO resetVariableTensors()
 *   - Interpreter.Options has only setNumThreads(2)
 *
 * This matches the original LocalInferenceService.kt initialize() exactly.
 */
internal object ModelLoader {

    private const val TAG            = "ModelLoader"
    private const val TASK_ASSET     = "hand_landmarker.task"
    private const val DET_MODEL      = "hand_detector.tflite"
    private const val LM_MODEL       = "hand_landmarks_detector.tflite"
    private const val CNN_ASSET      = "cnn8grps_rad1.tflite"

    data class Models(
        val detector:   HandDetector,
        val landmarks:  LandmarkDetector,
        val classifier: GestureClassifier
    ) {
        fun close() {
            runCatching { detector.close() }
            runCatching { landmarks.close() }
            runCatching { classifier.close() }
        }
    }

    fun load(context: Context): Models {
        Log.i(TAG, "Loading models from $TASK_ASSET …")

        // select-tf-ops auto-registers flex ops (ReadVariable, VarHandle, etc.)
        // No FlexDelegate instance needed — just call init() once
        try {
            TensorFlowLite.init()
            Log.i(TAG, "TFLite.init() OK")
        } catch (e: Exception) {
            Log.w(TAG, "TFLite.init(): ${e.message}")
        }

        // Extract hand models from .task zip at runtime
        val detBytes = extractFromTask(context, DET_MODEL)
        val lmBytes  = extractFromTask(context, LM_MODEL)
        Log.i(TAG, "$DET_MODEL: ${detBytes.size / 1024} KB")
        Log.i(TAG, "$LM_MODEL:  ${lmBytes.size / 1024} KB")

        // Plain interpreter options — NO FlexDelegate, just threads
        fun makeInterp(buf: ByteBuffer): Interpreter =
            Interpreter(buf, Interpreter.Options().apply { setNumThreads(2) })

        val detInterp = makeInterp(toDirectBuffer(detBytes))
        val lmInterp  = makeInterp(toDirectBuffer(lmBytes))
        val cnnInterp = makeInterp(mmapAsset(context, CNN_ASSET))

        // Log shapes for diagnosis
        Log.i(TAG, "Detector input:  ${detInterp.getInputTensor(0).shape().toList()}")
        Log.i(TAG, "Landmark input:  ${lmInterp.getInputTensor(0).shape().toList()}")
        Log.i(TAG, "CNN input:       ${cnnInterp.getInputTensor(0).shape().toList()}")
        Log.i(TAG, "Detector outputs: ${detInterp.outputTensorCount}")
        Log.i(TAG, "Landmark outputs: ${lmInterp.outputTensorCount}")

        Log.i(TAG, "✅ All models loaded")
        return Models(
            detector   = HandDetector(detInterp),
            landmarks  = LandmarkDetector(lmInterp),
            classifier = GestureClassifier(cnnInterp)
        )
    }

    /**
     * Extract a named .tflite file from the hand_landmarker.task zip archive.
     * Identical to the original extractFromTask() in LocalInferenceService.kt.
     */
    private fun extractFromTask(context: Context, filename: String): ByteArray {
        context.assets.open(TASK_ASSET).use { assetStream ->
            ZipInputStream(assetStream).use { zip ->
                var entry = zip.nextEntry
                while (entry != null) {
                    if (entry.name == filename) {
                        return zip.readBytes()
                    }
                    zip.closeEntry()
                    entry = zip.nextEntry
                }
            }
        }
        throw IllegalStateException("'$filename' not found in $TASK_ASSET")
    }

    /**
     * Copy byte array into a direct native-order ByteBuffer (required by TFLite).
     * Identical to bytesToDirectBuffer() in the original.
     */
    private fun toDirectBuffer(bytes: ByteArray): ByteBuffer {
        val buf = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        buf.put(bytes)
        buf.rewind()
        return buf
    }

    /**
     * Memory-map an asset file (zero-copy). Do NOT close fd — TFLite holds a reference.
     * Identical to loadAssetToBuffer() in the original.
     */
    private fun mmapAsset(context: Context, name: String): ByteBuffer {
        val fd      = context.assets.openFd(name)
        val channel = FileInputStream(fd.fileDescriptor).channel
        return channel.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
    }
}
