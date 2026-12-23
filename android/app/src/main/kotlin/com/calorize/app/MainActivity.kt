package com.calorize.app

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.calorize.app/widget"
    private val THEME_CHANNEL = "com.calorize.app/theme"
    private val IMAGES_CHANNEL = "com.calorize.app/images"
    private var methodChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        val sharedPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val themeMode = sharedPrefs.getString("flutter.themeMode", "")
        if (themeMode == "ThemeMode.light" || themeMode == "light" || themeMode == "VGhlbWVNb2RlLmxpZ2h0") {
            setTheme(R.style.LaunchThemeLight)
        } else if (themeMode == "ThemeMode.dark" || themeMode == "dark" || themeMode == "VGhlbWVNb2RlLmRhcms=") {
            setTheme(R.style.LaunchThemeDark)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val uiManager = getSystemService(Context.UI_MODE_SERVICE) as android.app.UiModeManager
            if (themeMode == "ThemeMode.light" || themeMode == "light" || themeMode == "VGhlbWVNb2RlLmxpZ2h0") {
                uiManager.setApplicationNightMode(android.app.UiModeManager.MODE_NIGHT_NO)
            } else if (themeMode == "ThemeMode.dark" || themeMode == "dark" || themeMode == "VGhlbWVNb2RlLmRhcms=") {
                uiManager.setApplicationNightMode(android.app.UiModeManager.MODE_NIGHT_YES)
            } else {
                uiManager.setApplicationNightMode(android.app.UiModeManager.MODE_NIGHT_AUTO)
            }
        }
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent?.data?.toString()?.let { action ->
            methodChannel?.invokeMethod("onWidgetClick", action)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, IMAGES_CHANNEL).setMethodCallHandler { call, result ->
            val pixels = call.argument<ByteArray>("pixels")
            val size = call.argument<Int>("size")
            if (call.method != "encodeWebp") {
                result.notImplemented()
            } else if (pixels == null || size == null || pixels.size != size * size * 4) {
                result.error("bad_image", "Expected size * size RGBA pixels", null)
            } else {
                result.success(encodeWebp(pixels, size))
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, THEME_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "setThemeMode") {
                val themeMode = call.argument<String>("themeMode")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val uiManager = getSystemService(Context.UI_MODE_SERVICE) as android.app.UiModeManager
                    when (themeMode) {
                        "light" -> uiManager.setApplicationNightMode(android.app.UiModeManager.MODE_NIGHT_NO)
                        "dark" -> uiManager.setApplicationNightMode(android.app.UiModeManager.MODE_NIGHT_YES)
                        else -> uiManager.setApplicationNightMode(android.app.UiModeManager.MODE_NIGHT_AUTO)
                    }
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    /** Encodes a square of RGBA pixels as a small WebP file. */
    private fun encodeWebp(pixels: ByteArray, size: Int): ByteArray {
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(pixels))
        val format = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Bitmap.CompressFormat.WEBP_LOSSY
        } else {
            @Suppress("DEPRECATION")
            Bitmap.CompressFormat.WEBP
        }
        val output = ByteArrayOutputStream()
        bitmap.compress(format, 75, output)
        bitmap.recycle()
        return output.toByteArray()
    }

    override fun onDestroy() {
        methodChannel = null
        super.onDestroy()
    }
}
