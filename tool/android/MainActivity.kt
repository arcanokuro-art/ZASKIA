package com.zaskarstartup.zaskia

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.zaskarstartup.zaskia/uninstall").setMethodCallHandler { call, result ->
            if (call.method == "uninstall") {
                try {
                    val intent = Intent(Intent.ACTION_DELETE,
                        Uri.parse("package:$packageName"))
                    startActivity(intent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("UNINSTALL", "No se pudo abrir el desinstalador de Android.", null)
                }
            } else result.notImplemented()
        }
    }
}
