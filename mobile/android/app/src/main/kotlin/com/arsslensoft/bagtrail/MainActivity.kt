package com.arsslensoft.bagtrail

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // Registers the plugins.
        super.configureFlutterEngine(flutterEngine)
        // The app's own channels: the text on photos (ocr.dart), and the app
        // lock's cover for the recent apps screen (privacy_cover.dart).
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        TextReaderChannel(this).register(messenger)
        MethodChannel(messenger, PRIVACY_COVER).setMethodCallHandler { call, result ->
            when (call.method) {
                "setProtected" -> {
                    // While the lock is on, the recent apps screen shows a blank window,
                    // and screenshots and screen recordings of the app are blocked.
                    if (call.argument<Boolean>("protected") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    companion object {
        const val PRIVACY_COVER = "com.arsslensoft.bagtrail/privacy_cover"
    }
}
