package com.example.sign_language

import android.app.Application
import android.util.Log

class MyApplication : Application() {

    override fun onCreate() {
        super.onCreate()

        // MediaPipe Tasks SDK has an internal ContextHolder class (obfuscated)
        // that must be populated with the Application context before Graph loads.
        // We find and call it via reflection because there is no public API.
        //
        // The class is always in the same package as Graph:
        //   com.google.mediapipe.framework.Graph
        // and the setter is a static void/boolean method taking one Context arg.

        try {
            // Step 1: load the .so so JNI_OnLoad runs first
            System.loadLibrary("mediapipe_tasks_vision_jni")
        } catch (e: UnsatisfiedLinkError) {
            Log.w(TAG, "JNI preload: ${e.message}")
        }

        // Step 2: find and call the context registration method
        // Known obfuscated class names across tasks-vision versions:
        // 0.10.8  → f2.d   0.10.10 → g2.d   0.10.14 → h2.d (varies by build)
        // We scan all single-letter packages (a-z + numbers) to find it reliably.
        val appCtx = applicationContext
        var registered = false

        outer@ for (pkg in listOf("f2","g2","h2","e2","d2","i2","j2","k2","c2","b2","a2","l2","m2")) {
            for (cls in listOf("d","c","b","e","f","a")) {
                val className = "$pkg.$cls"
                try {
                    val clazz = Class.forName(className)
                    for (method in clazz.declaredMethods) {
                        val params = method.parameterTypes
                        if (params.size == 1 &&
                            params[0].name == "android.content.Context" &&
                            java.lang.reflect.Modifier.isStatic(method.modifiers)) {
                            method.isAccessible = true
                            method.invoke(null, appCtx)
                            Log.i(TAG, "Registered MediaPipe context via $className.${method.name}")
                            registered = true
                            break@outer
                        }
                    }
                } catch (_: ClassNotFoundException) {}
                  catch (e: Exception) { Log.w(TAG, "$className: ${e.message}") }
            }
        }

        if (!registered) {
            Log.w(TAG, "Could not register MediaPipe context via reflection — will try at initialize() time")
        }
    }

    companion object {
        private const val TAG = "MyApplication"
    }
}
