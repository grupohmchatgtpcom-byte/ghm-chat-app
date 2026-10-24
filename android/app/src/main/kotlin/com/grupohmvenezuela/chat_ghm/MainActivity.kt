package com.grupohmvenezuela.chat_ghm

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        crearCanalDeMensajes()
        relojDelArranque(flutterEngine)
        permisoDeCamara(flutterEngine)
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
                    // Mientras baja la versión nueva: apagada, Android corta la red de la app (24 oct 2026).
                    "pantalla" -> {
                        if (llamada.argument<Boolean>("encendida") == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        resultado.success(null)
                    }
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

    /**
     * El reloj del arranque para la asistencia sin conexión (24 oct 2026): lo que cuenta desde que se encendió el
     * teléfono, aunque duerma, y que nadie mueve a mano; y cuántas veces se ha encendido, para saber si volvió a
     * empezar. Con él la app lleva la hora del servidor sin señal (`lib/asistencia/reloj_servidor.dart`).
     */
    private fun relojDelArranque(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/reloj")
            .setMethodCallHandler { llamada, resultado ->
                when (llamada.method) {
                    "arranque" -> {
                        // BOOT_COUNT es de Android 7; antes, 0 (la app nota el reinicio porque el reloj vuelve atrás).
                        val arranques = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            try {
                                Settings.Global.getInt(contentResolver, Settings.Global.BOOT_COUNT)
                            } catch (e: Exception) {
                                0
                            }
                        } else {
                            0
                        }
                        resultado.success(mapOf("transcurrido" to SystemClock.elapsedRealtime(), "arranques" to arranques))
                    }
                    else -> resultado.notImplemented()
                }
            }
    }

    /** El pedido del permiso de la cámara que espera respuesta (uno a la vez). */
    private var pedidoCamara: MethodChannel.Result? = null

    /**
     * El permiso de la cámara para «Tomar asistencia» (24 oct 2026): la cámara va DENTRO de la pantalla, en el
     * WebView del reconocimiento, y la página solo la recibe si la app ya tiene el permiso de Android.
     */
    private fun permisoDeCamara(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/camara")
            .setMethodCallHandler { llamada, resultado ->
                when (llamada.method) {
                    "pedir" -> {
                        if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
                            resultado.success(true)
                        } else {
                            pedidoCamara?.success(false)
                            pedidoCamara = resultado
                            requestPermissions(arrayOf(Manifest.permission.CAMERA), PEDIDO_CAMARA)
                        }
                    }
                    else -> resultado.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == PEDIDO_CAMARA) {
            pedidoCamara?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            pedidoCamara = null
        }
    }

    companion object {
        private const val PEDIDO_CAMARA = 4711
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
