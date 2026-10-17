package com.grupohmvenezuela.chat_ghm

import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Marca y modelo del teléfono («samsung SM-A515F»): el administrador lo ve
        // en Usuarios › Dispositivos. Sin un plugin para algo tan pequeño.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/dispositivo")
            .setMethodCallHandler { llamada, resultado ->
                when (llamada.method) {
                    "modelo" -> resultado.success("${Build.MANUFACTURER} ${Build.MODEL}".trim())
                    else -> resultado.notImplemented()
                }
            }
    }
}
