package com.grupohmvenezuela.chat_ghm

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        crearCanalDeMensajes()
        // Quitar de la bandeja el aviso de un chat al abrirlo (el servidor lo pone con la etiqueta «conv-N», y FCM
        // lo muestra con el id 0), y todos al cerrar sesión.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/avisos")
            .setMethodCallHandler { llamada, resultado ->
                val avisos = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                when (llamada.method) {
                    "quitar" -> {
                        avisos.cancel(llamada.argument<String>("etiqueta"), 0)
                        resultado.success(null)
                    }
                    "quitarTodos" -> {
                        avisos.cancelAll()
                        resultado.success(null)
                    }
                    else -> resultado.notImplemented()
                }
            }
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

    /** El canal «Mensajes» de los avisos del chat (con sonido y que se ve encima), el que pide el servidor. */
    private fun crearCanalDeMensajes() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val avisos = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (avisos.getNotificationChannel("mensajes") != null) return
        val canal = NotificationChannel("mensajes", "Mensajes del chat", NotificationManager.IMPORTANCE_HIGH)
        canal.description = "Los mensajes nuevos de tus chats y grupos"
        avisos.createNotificationChannel(canal)
    }
}
