# ── TFLite runtime ───────────────────────────────────────────────────────────
-keep class org.tensorflow.lite.** { *; }
-dontwarn org.tensorflow.lite.**

# ── FlexDelegate (select-tf-ops) ─────────────────────────────────────────────
# The flex delegate uses native JNI registration; keep all its classes.
-keep class org.tensorflow.lite.flex.** { *; }
-dontwarn org.tensorflow.lite.flex.**

# ── FlatBuffers (TFLite dependency) ──────────────────────────────────────────
-keep class com.google.flatbuffers.** { *; }
-dontwarn com.google.flatbuffers.**

# ── AutoValue / JavaPoet annotation processors ───────────────────────────────
# These are compile-time tools that end up referenced in the AAR at runtime.
# They don't exist on Android; suppress R8 missing-class errors.
-dontwarn javax.lang.model.**
-dontwarn javax.lang.model.element.**
-dontwarn javax.lang.model.type.**
-dontwarn javax.lang.model.util.**
-dontwarn autovalue.shaded.**
-dontwarn com.google.auto.value.**
-dontwarn com.squareup.javapoet.**

# ── Native JNI methods ────────────────────────────────────────────────────────
-keepclasseswithmembernames class * {
    native <methods>;
}

# ── App classes ───────────────────────────────────────────────────────────────
-keep class com.example.sign_language.** { *; }

# ── Flutter engine ────────────────────────────────────────────────────────────
-keep class io.flutter.** { *; }
-dontwarn io.flutter.**

# ── Kotlin coroutines ─────────────────────────────────────────────────────────
-keep class kotlinx.coroutines.** { *; }
-dontwarn kotlinx.coroutines.**

# ── Suppress all other missing-class warnings from transitive deps ────────────
-ignorewarnings
