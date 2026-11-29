package com.zaskarstartup.zaskia

import android.content.Intent
import android.net.Uri
import java.io.File
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import java.util.concurrent.Executors
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val documents = Executors.newSingleThreadExecutor()
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PDFBoxResourceLoader.init(applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.zaskarstartup.zaskia/documents").setMethodCallHandler { call, result ->
            if (call.method != "extractPdf") { result.notImplemented() }
            else {
                val path = call.argument<String>("path")
                if (path == null) { result.error("PDF", "Falta el archivo.", null) }
                else documents.execute {
                    try {
                        val file = File(path)
                        require(file.length() <= 10L * 1024 * 1024) { "El PDF supera 10 MB." }
                        val pages = mutableListOf<String>()
                        PDDocument.load(file).use { document ->
                            require(!document.isEncrypted) { "El PDF está protegido." }
                            val stripper = PDFTextStripper()
                            var length = 0
                            for (page in 1..minOf(document.numberOfPages, 100)) {
                                stripper.startPage = page; stripper.endPage = page
                                val text = stripper.getText(document)
                                length += text.length
                                require(length <= 1000000) { "Demasiado texto. Divide el documento." }
                                pages.add(text)
                            }
                        }
                        runOnUiThread { result.success(pages) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("PDF", e.message ?: "No se pudo leer el PDF.", null) }
                    }
                }
            }
        }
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
