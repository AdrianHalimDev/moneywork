package com.moneywork.moneywork

import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "moneywork/update")
            .setMethodCallHandler { call, result ->
                if (call.method != "readApk") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                @Suppress("DEPRECATION")
                val archive = path?.let { packageManager.getPackageArchiveInfo(it, 0) }
                if (archive == null) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                @Suppress("DEPRECATION")
                val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    archive.longVersionCode
                } else {
                    archive.versionCode.toLong()
                }
                result.success(
                    mapOf(
                        "packageName" to archive.packageName,
                        "versionCode" to code,
                        "versionName" to archive.versionName,
                    ),
                )
            }
    }
}
