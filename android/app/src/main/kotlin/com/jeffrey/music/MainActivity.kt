package com.jeffrey.music

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var askedForNotifications = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.jeffrey.music/downloads")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "show" -> {
                            requestNotificationPermission()
                            DownloadService.show(
                                applicationContext,
                                call.argument<Int>("done") ?: 0,
                                call.argument<Int>("total") ?: 0,
                            )
                            result.success(null)
                        }
                        "hide" -> {
                            DownloadService.hide(applicationContext)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("download_service", e.message, null)
                }
            }
    }

    private fun requestNotificationPermission() {
        if (askedForNotifications || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        askedForNotifications = true
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) return
        requestPermissions(arrayOf(permission), 0)
    }
}
