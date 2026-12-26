package com.arsslensoft.bagtrail

import android.content.Context
import android.net.Uri
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

/**
 * Reads the text on a photo, for lib/features/tag_guard/ocr.dart: a scale's
 * display, a bag tag. ML Kit does it on the phone, with the model built into
 * the app. Its usage figures go nowhere: the app has no internet permission.
 */
class TextReaderChannel(private val context: Context) : MethodChannel.MethodCallHandler {
    fun register(messenger: BinaryMessenger) = MethodChannel(messenger, NAME).setMethodCallHandler(this)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        if (call.method != "readText" || path == null) {
            result.notImplemented()
            return
        }
        val image = try {
            InputImage.fromFilePath(context, Uri.fromFile(File(path)))
        } catch (err: IOException) {
            result.error("unreadable", err.message, null)
            return
        }
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        recognizer.process(image)
            .addOnSuccessListener { text ->
                val lines = text.textBlocks.flatMap { it.lines }
                result.success(lines.map { mapOf("text" to it.text, "confidence" to it.confidence.toDouble()) })
            }
            .addOnFailureListener { result.error("unreadable", it.message, null) }
            .addOnCompleteListener { recognizer.close() }
    }

    companion object {
        const val NAME = "com.arsslensoft.bagtrail/text_reader"
    }
}
