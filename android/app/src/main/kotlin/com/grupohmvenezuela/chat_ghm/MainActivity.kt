package com.grupohmvenezuela.chat_ghm

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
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
        // La app se actualiza sola (23 oct 2026): desde Android 8 cada app necesita el permiso «Instalar apps
        // desconocidas»; «puede» dice si GHM Chat ya lo tiene y «ajustes» abre ese ajuste, ya en GHM Chat.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/instalar")
            .setMethodCallHandler { llamada, resultado ->
                when (llamada.method) {
                    "puede" -> resultado.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()
                    )
                    "ajustes" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val ajuste = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                            ajuste.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(ajuste)
                        }
                        resultado.success(null)
                    }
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
