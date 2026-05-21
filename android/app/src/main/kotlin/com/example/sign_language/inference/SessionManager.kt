package com.example.sign_language.inference

/**
 * SessionManager
 *
 * Manages inference session state:
 *   - Stability buffer: confirms a character after N consecutive identical frames
 *   - Sentence accumulation: pending letter, space, backspace, next
 *   - Suggestion tracking (word completion hook)
 *
 * Thread-safe: all public methods are called from the inference thread.
 */
internal class SessionManager {

    companion object {
        /** Frames a regular character must be held to be confirmed */
        private const val STABLE_FRAMES = 5
        /** Frames a control gesture (space / backspace / next) must be held */
        private const val ACTION_FRAMES = 8
        /** Characters that trigger on the stable frame and then reset */
        private val EDGE_TRIGGERS = setOf("Backspace", " ", "next")
    }

    // ── Public state ──────────────────────────────────────────────────────────
    var sentence      = ""
        private set
    var pendingLetter = ""
        private set
    var currentChar   = ""
        private set

    // ── Stability buffer ──────────────────────────────────────────────────────

    private var stableCandidate = ""
    private var stableCount     = 0

    /**
     * Feed a raw classification result each frame.
     * Returns the confirmed character when stability threshold is reached,
     * otherwise returns an empty string.
     */
    fun update(rawChar: String): String {
        if (rawChar != stableCandidate) {
            stableCandidate = rawChar
            stableCount     = 1
            return ""
        }
        if (rawChar.isEmpty()) return ""

        stableCount++
        val threshold = if (rawChar in EDGE_TRIGGERS) ACTION_FRAMES else STABLE_FRAMES
        if (stableCount != threshold) return ""

        // Confirmed — apply action
        applyChar(rawChar)
        return rawChar
    }

    /**
     * Apply a confirmed character to the session state.
     */
    private fun applyChar(symbol: String) {
        currentChar = symbol
        when (symbol) {
            "Backspace" -> {
                if (sentence.isNotEmpty()) sentence = sentence.dropLast(1)
                pendingLetter = ""
            }
            " " -> {
                sentence += " "
                pendingLetter = ""
            }
            "next" -> {
                if (pendingLetter.isNotEmpty() && pendingLetter !in EDGE_TRIGGERS) {
                    sentence += pendingLetter
                }
                pendingLetter = ""
            }
            else -> pendingLetter = symbol
        }
    }

    /**
     * Apply a word suggestion (replaces the current in-progress word).
     */
    fun applySuggestion(word: String) {
        val lastSpace = sentence.lastIndexOf(' ')
        sentence = if (lastSpace < 0) word.uppercase()
                   else sentence.substring(0, lastSpace + 1) + word.uppercase()
    }

    /**
     * Current in-progress word (last token of the sentence).
     */
    fun currentWord(): String {
        val i = sentence.lastIndexOf(' ')
        return if (i < 0) sentence else sentence.substring(i + 1)
    }

    /**
     * Returns placeholder suggestions (4 empty strings).
     * Replace this method body with a real word-completion engine if desired.
     */
    fun suggestions(): List<String> = listOf("", "", "", "")

    fun reset() {
        sentence      = ""
        pendingLetter = ""
        currentChar   = ""
        stableCandidate = ""
        stableCount     = 0
    }
}
