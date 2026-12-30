package com.grupohmvenezuela.chat_ghm

import android.Manifest
import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.media.RingtoneManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity() {
    /** La voz de la navegación de una ruta. Se enciende la primera vez que hace falta. */
    private var voz: TextToSpeech? = null

    override fun onDestroy() {
        voz?.shutdown()
        voz = null
        // Lo compartido sigue copiándose; lo leerá la próxima (`estado`), no este motor que se va.
        if (Compartidos.alCambiar === avisoCompartido) Compartidos.alCambiar = null
        if (DescargaOfflineService.alPedirDetener === avisoDetenerDescarga) DescargaOfflineService.alPedirDetener = null
        if (DescargaOfflineService.alDispararHorario === avisoHorarioDescarga) DescargaOfflineService.alDispararHorario = null
        if (SincronizarColasJobService.alPedirSincronizarEnVivo === avisoSincronizarColas) {
            SincronizarColasJobService.alPedirSincronizarEnVivo = null
        }
        escucharRed(false)
        super.onDestroy()
    }

    /**
     * La app a la vista (14 nov 2026): la ubicación en tiempo real solo se enciende de fondo con «Permitir todo el tiempo»; si no,
     * Android no le daría la ubicación (`UbicacionVivoService.puedeDeFondo`). Con la app a la vista, sí.
     */
    override fun onStart() {
        super.onStart()
        UbicacionVivoService.appALaVista = true
        escucharRed(true)
    }

    override fun onStop() {
        UbicacionVivoService.appALaVista = false
        // Si hay una descarga sin conexión activa en segundo plano, seguimos escuchando la red para cortarla si pasa a datos móviles.
        if (!DescargaOfflineService.activa) escucharRed(false)
        super.onStop()
    }

    /** Lo que espera a que vuelva de elegir «Permitir todo el tiempo». */
    private var pedidoGps: MethodChannel.Result? = null

    private fun gpsSiempre() = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
        checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED

    private fun sinLimiteDeBateria() =
        (getSystemService(Context.POWER_SERVICE) as PowerManager).isIgnoringBatteryOptimizations(packageName)

    /** El GPS de la ruta en curso (`RutaGpsService`), que `RastreoDeRuta` enciende y sigue solo con la app cerrada. */
    private fun gpsDeRuta(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/gps")
            .setMethodCallHandler { llamada, resultado ->
                when (llamada.method) {
                    "iniciar" -> resultado.success(
                        RutaGpsService.iniciar(
                            this,
                            llamada.argument<String>("url") ?: "",
                            llamada.argument<String>("token") ?: "",
                            llamada.argument<String>("version") ?: "",
                            llamada.argument<String>("agente") ?: "",
                        ),
                    )
                    "comprobar" -> {
                        RutaGpsService.comprobar()
                        resultado.success(null)
                    }
                    "permisos" -> resultado.success(mapOf("siempre" to gpsSiempre(), "bateria" to sinLimiteDeBateria()))
                    "pedirSiempre" -> {
                        if (gpsSiempre()) {
                            resultado.success(true)
                        } else {
                            pedidoGps?.success(false)
                            pedidoGps = resultado
                            requestPermissions(arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION), PEDIDO_GPS)
                        }
                    }
                    "pedirBateria" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
                        } catch (e: RuntimeException) {
                            // Hay teléfonos que no traen esa pantalla.
                        }
                        resultado.success(null)
                    }
                    else -> resultado.notImplemented()
                }
            }
    }

    /**
     * La ubicación en tiempo real del chat (`UbicacionVivoService`, 14 nov 2026): `CompartirUbicacion` le dice qué mover y sigue
     * sola con la app cerrada. «Permitir todo el tiempo» y la batería se piden por el canal de la ruta (`ghm.chat/gps`): son los
     * mismos permisos de Android. `esperar` lo enciende al mandarla, con la app a la vista, aunque el mensaje todavía no llegue.
     */
    private fun ubicacionEnVivo(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/ubicacion_vivo")
            .setMethodCallHandler { llamada, resultado ->
                when (llamada.method) {
                    "iniciar" -> resultado.success(
                        UbicacionVivoService.iniciar(
                            this,
                            llamada.argument<String>("url") ?: "",
                            llamada.argument<String>("token") ?: "",
                            llamada.argument<String>("version") ?: "",
                            llamada.argument<String>("agente") ?: "",
                            llamada.argument<Number>("usuario")?.toInt() ?: 0,
                            llamada.argument<List<*>>("mensajes") ?: emptyList<Any>(),
                            llamada.argument<String>("clave") ?: "",
                        ),
                    )
                    "esperar" -> resultado.success(
                        UbicacionVivoService.esperar(
                            this,
                            llamada.argument<String>("clave") ?: "",
                            llamada.argument<Number>("conv")?.toInt() ?: 0,
                            llamada.argument<String>("titulo") ?: "",
                        ),
                    )
                    "quitarEspera" -> {
                        UbicacionVivoService.quitarEspera(llamada.argument<String>("clave") ?: "")
                        resultado.success(null)
                    }
                    "quitar" -> {
                        UbicacionVivoService.quitar(this, llamada.argument<Number>("mensaje")?.toInt() ?: 0)
                        resultado.success(null)
                    }
                    "parar" -> {
                        UbicacionVivoService.parar(this)
                        resultado.success(null)
                    }
                    "activas" -> resultado.success(UbicacionVivoService.activas(this, llamada.argument<Boolean>("arrancar") == true))
                    else -> resultado.notImplemented()
                }
            }
    }

    private fun vozDeNavegacion(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/voz")
            .setMethodCallHandler { llamada, resultado ->
                when (llamada.method) {
                    "decir" -> {
                        val texto = llamada.argument<String>("texto") ?: ""
                        val lista = voz
                        if (lista != null) {
                            lista.speak(texto, TextToSpeech.QUEUE_FLUSH, null, "ruta")
                        } else {
                            var nueva: TextToSpeech? = null
                            nueva = TextToSpeech(this) { estado ->
                                if (estado == TextToSpeech.SUCCESS) {
                                    nueva?.language = Locale("es")
                                    voz = nueva
                                    nueva?.speak(texto, TextToSpeech.QUEUE_FLUSH, null, "ruta")
                                }
                            }
                        }
                        resultado.success(null)
                    }
                    "callar" -> {
                        voz?.stop()
                        resultado.success(null)
                    }
                    else -> resultado.notImplemented()
                }
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        sobreElBloqueo(intent)
        super.onCreate(savedInstanceState)
        // Rehecha por Android (savedInstanceState), lo compartido ya se recibió la primera vez.
        if (savedInstanceState == null) recibirCompartido(intent)
    }

    /** Lo que otra app compartió con GHM Chat (18 nov 2026, [CompartirActivity]): a copiarlo, y Dart elige el chat. */
    private fun recibirCompartido(pedido: Intent?) {
        if (pedido == null || pedido.action != Compartidos.ACCION) return
        Compartidos.recibir(this, pedido)
        // Que no se vuelva a recibir si alguien vuelve a leer el intent de la actividad.
        pedido.action = Intent.ACTION_MAIN
    }

    /** Quien le avisa a Dart de lo compartido (ver [Compartidos.alCambiar]). */
    private var avisoCompartido: ((Map<String, Any?>) -> Unit)? = null

    /**
     * El canal de lo compartido (18 nov 2026): `estado` (lo último que llegó y cuánto va copiado), `olvidar` y `cancelar`;
     * `recientes` publica los chats recientes como atajos de compartir y `quitarRecientes` los quita (al cerrar sesión).
     */
    private fun compartir(flutterEngine: FlutterEngine) {
        val canal = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/compartir")
        canal.setMethodCallHandler { llamada, resultado ->
            when (llamada.method) {
                "estado" -> resultado.success(Compartidos.estado())
                "olvidar" -> {
                    Compartidos.olvidar(llamada.argument<Number>("lote")?.toInt() ?: 0)
                    resultado.success(null)
                }
                "cancelar" -> {
                    Compartidos.cancelar(llamada.argument<Number>("lote")?.toInt() ?: 0)
                    resultado.success(null)
                }
                "recientes" -> resultado.success(publicarRecientes(llamada))
                "quitarRecientes" -> {
                    quitarRecientes()
                    resultado.success(null)
                }
                else -> resultado.notImplemented()
            }
        }
        val aviso: (Map<String, Any?>) -> Unit = { e -> canal.invokeMethod("cambio", e) }
        avisoCompartido = aviso
        Compartidos.alCambiar = aviso
    }

    /**
     * Los chats recientes como atajos de compartir (18 nov 2026): el «Compartir» de Android los enseña arriba, con su foto,
     * y tocar uno manda directo a ese chat (llega a [CompartirActivity] con `conv_N`). Son los atajos de un chat de siempre
     * (`conv_N`, como el acceso directo fijado, que así se pone al día con ellos), y el teléfono también los enseña al
     * mantener pulsado el icono de la app: tocarlo abre ese chat. Devuelve si Android los tomó.
     */
    private fun publicarRecientes(llamada: MethodCall): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val gestor = getSystemService(ShortcutManager::class.java) ?: return false
        val chats = llamada.argument<List<Map<String, Any?>>>("chats") ?: return false
        return try {
            val tope = minOf(chats.size, 10, gestor.maxShortcutCountPerActivity)
            val atajos = ArrayList<ShortcutInfo>()
            for (i in 0 until tope) {
                val c = chats[i]
                val conv = (c["conv"] as? Number)?.toInt() ?: continue
                if (conv <= 0) continue
                val titulo = ((c["titulo"] as? String) ?: "").ifBlank { "Chat" }
                val abrir = Intent(this, MainActivity::class.java).apply {
                    action = Intent.ACTION_VIEW
                    putExtra(EXTRA_CONV, conv)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                }
                val datos = ShortcutInfo.Builder(this, "conv_$conv")
                    .setShortLabel(titulo.take(24))
                    .setLongLabel(titulo.take(60))
                    .setIntent(abrir)
                    .setRank(i)
                    .setCategories(setOf(Compartidos.CATEGORIA))
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) datos.setLongLived(true)
                val png = c["icono"] as? ByteArray
                if (png != null) {
                    val bitmap = BitmapFactory.decodeByteArray(png, 0, png.size)
                    if (bitmap != null) datos.setIcon(Icon.createWithAdaptiveBitmap(bitmap))
                }
                atajos.add(datos.build())
            }
            gestor.setDynamicShortcuts(atajos)
        } catch (e: Exception) {
            false
        }
    }

    private fun quitarRecientes() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        try {
            getSystemService(ShortcutManager::class.java)?.removeAllDynamicShortcuts()
        } catch (e: Exception) {
            // Sin atajos que quitar.
        }
    }

    /**
     * La llamada de una ruta nueva sale con el teléfono bloqueado y enciende la pantalla. Solo ella: con esto en el manifiesto
     * el chat entero se vería encima del bloqueo, sin desbloquear. La marca es la carga del aviso (`BandejaAvisos`).
     */
    private fun sobreElBloqueo(pedido: Intent?) {
        if (pedido?.getStringExtra("payload")?.contains("\"ruta\"") != true) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1) return
        setShowWhenLocked(true)
        setTurnScreenOn(true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        crearCanalDeMensajes()
        crearCanalDeAgenda()
        relojDelArranque(flutterEngine)
        permisoDeCamara(flutterEngine)
        accesosDirectos(flutterEngine)
        compartir(flutterEngine)
        vozDeNavegacion(flutterEngine)
        gpsDeRuta(flutterEngine)
        ubicacionEnVivo(flutterEngine)
        tonos(flutterEngine)
        redDelTelefono(flutterEngine)
        descargaEnSegundoPlano(flutterEngine)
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
                    "finLlamada" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                            if (llamada.argument<Boolean>("desbloquear") == true) {
                                (getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).requestDismissKeyguard(this, null)
                            }
                            setShowWhenLocked(false)
                            setTurnScreenOn(false)
                        }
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
                    "abi" -> resultado.success(Build.SUPPORTED_ABIS.firstOrNull() ?: "")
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
        if (requestCode == PEDIDO_GPS) {
            pedidoGps?.success(gpsSiempre())
            pedidoGps = null
        }
    }

    companion object {
        private const val PEDIDO_GPS = 4713
        private const val PEDIDO_CAMARA = 4711
        private const val PEDIDO_TONO = 4712
        private const val EXTRA_CONV = "ghm_conv"
    }

    /** El canal de los accesos directos: avisa a Dart cuando un acceso abre la app que ya estaba abierta. */
    private var accesos: MethodChannel? = null

    /**
     * Los accesos directos de un chat en la pantalla de inicio (26 oct 2026, como Telegram): «crear» pide a Android
     * fijar uno con la foto del chat; tocarlo abre la app en ese chat («inicial» si estaba cerrada, «abrir» si no).
     */
    private fun accesosDirectos(flutterEngine: FlutterEngine) {
        val canal = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/accesos")
        accesos = canal
        canal.setMethodCallHandler { llamada, resultado ->
            when (llamada.method) {
                "crear" -> resultado.success(crearAcceso(llamada))
                "inicial" -> {
                    val conv = convDe(intent)
                    intent?.removeExtra(EXTRA_CONV)
                    resultado.success(conv)
                }
                else -> resultado.notImplemented()
            }
        }
    }

    private fun convDe(i: Intent?): Int = i?.getIntExtra(EXTRA_CONV, 0) ?: 0

    /** «ok» (Android lo fija), «ya» (estaba: se pone al día) o «no_soportado». */
    private fun crearAcceso(llamada: MethodCall): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return "no_soportado"
        val gestor = getSystemService(ShortcutManager::class.java) ?: return "no_soportado"
        val conv = llamada.argument<Number>("conv")?.toInt() ?: return "no_soportado"
        val titulo = (llamada.argument<String>("titulo") ?: "").ifBlank { "Chat" }
        val abrir = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            putExtra(EXTRA_CONV, conv)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val id = "conv_$conv"
        val datos = ShortcutInfo.Builder(this, id)
            .setShortLabel(titulo.take(24))
            .setLongLabel(titulo.take(60))
            .setIntent(abrir)
        val png = llamada.argument<ByteArray>("icono")
        if (png != null) {
            BitmapFactory.decodeByteArray(png, 0, png.size)?.let { datos.setIcon(Icon.createWithAdaptiveBitmap(it)) }
        }
        return try {
            val acceso = datos.build()
            if (gestor.pinnedShortcuts.any { it.id == id }) {
                gestor.updateShortcuts(listOf(acceso))
                "ya"
            } else if (gestor.isRequestPinShortcutSupported && gestor.requestPinShortcut(acceso, null)) {
                "ok"
            } else {
                "no_soportado"
            }
        } catch (e: Exception) {
            "no_soportado"
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        sobreElBloqueo(intent)
        setIntent(intent)
        recibirCompartido(intent)
        val conv = convDe(intent)
        if (conv > 0) {
            intent.removeExtra(EXTRA_CONV)
            accesos?.invokeMethod("abrir", conv)
        }
    }

    /** El pedido del selector de sonidos que espera respuesta (uno a la vez). */
    private var pedidoTono: MethodChannel.Result? = null

    /**
     * El sonido de los avisos de un chat (26 oct 2026): el selector de sonidos de Android, con «Predeterminado» y
     * «Ninguno». Contesta {uri, nombre} (uri vacía = ninguno), {predeterminado}, {cancelado} o {error}.
     */
    private fun tonos(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/tonos")
            .setMethodCallHandler { llamada, resultado ->
                when (llamada.method) {
                    "elegir" -> {
                        pedidoTono?.success(mapOf("cancelado" to true))
                        pedidoTono = resultado
                        val actual = llamada.argument<String>("actual")
                        val marcado: Uri? = when {
                            actual == null -> Settings.System.DEFAULT_NOTIFICATION_URI
                            actual.isEmpty() -> null
                            else -> Uri.parse(actual)
                        }
                        val elegir = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
                            putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_NOTIFICATION)
                            putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, llamada.argument<String>("titulo") ?: "Sonido de notificación")
                            putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
                            putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, true)
                            putExtra(RingtoneManager.EXTRA_RINGTONE_DEFAULT_URI, Settings.System.DEFAULT_NOTIFICATION_URI)
                            putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, marcado)
                        }
                        try {
                            startActivityForResult(elegir, PEDIDO_TONO)
                        } catch (e: Exception) {
                            pedidoTono = null
                            resultado.success(mapOf("error" to "Este teléfono no tiene el selector de sonidos."))
                        }
                    }
                    else -> resultado.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun tonoElegido(datos: Intent?): Uri? =
        if (Build.VERSION.SDK_INT >= 33) {
            datos?.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI, Uri::class.java)
        } else {
            datos?.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
        }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PEDIDO_TONO) return
        val r = pedidoTono ?: return
        pedidoTono = null
        if (resultCode != RESULT_OK) {
            r.success(mapOf("cancelado" to true))
            return
        }
        val uri = tonoElegido(data)
        when {
            uri == null -> r.success(mapOf("uri" to "", "nombre" to "Ninguno"))
            uri == Settings.System.DEFAULT_NOTIFICATION_URI -> r.success(mapOf("predeterminado" to true))
            else -> {
                val nombre = try {
                    RingtoneManager.getRingtone(this, uri)?.getTitle(this)
                } catch (e: Exception) {
                    null
                }
                r.success(mapOf("uri" to uri.toString(), "nombre" to (nombre ?: "Sonido")))
            }
        }
    }

    private var canalRed: MethodChannel? = null
    private var callbackRed: ConnectivityManager.NetworkCallback? = null

    /** Estado actual de red para el sincronizador offline en Wi-Fi (`ghm.chat/red`). */
    private fun estadoDeRed(capsOverride: NetworkCapabilities? = null): Map<String, Boolean> {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val caps = capsOverride ?: cm?.getNetworkCapabilities(cm.activeNetwork)
        val conectado = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
        val wifi = caps != null && (
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
            )
        val sinMedir = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == true
        return mapOf("conectado" to conectado, "wifi" to wifi, "sinMedir" to sinMedir)
    }

    private fun escucharRed(activar: Boolean) {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        if (!activar) {
            val cb = callbackRed ?: return
            callbackRed = null
            try {
                cm.unregisterNetworkCallback(cb)
            } catch (_: Exception) {
            }
            return
        }
        if (callbackRed != null || canalRed == null) return
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                runOnUiThread { canalRed?.invokeMethod("cambio", estadoDeRed()) }
            }

            override fun onLost(network: Network) {
                runOnUiThread { canalRed?.invokeMethod("cambio", estadoDeRed()) }
            }

            override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                runOnUiThread { canalRed?.invokeMethod("cambio", estadoDeRed(networkCapabilities)) }
            }
        }
        try {
            cm.registerDefaultNetworkCallback(cb)
            callbackRed = cb
        } catch (_: Exception) {
        }
    }

    private fun redDelTelefono(flutterEngine: FlutterEngine) {
        val canal = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/red")
        canalRed = canal
        canal.setMethodCallHandler { llamada, resultado ->
            when (llamada.method) {
                "estado" -> resultado.success(estadoDeRed())
                else -> resultado.notImplemented()
            }
        }
        escucharRed(true)
    }

    private var avisoDetenerDescarga: (() -> Unit)? = null
    private var avisoHorarioDescarga: (() -> Unit)? = null
    private var avisoSincronizarColas: (((Boolean) -> Unit) -> Unit)? = null

    /** Servicio en primer plano estilo copia de seguridad de WhatsApp (`ghm.chat/descarga_offline`). */
    private fun descargaEnSegundoPlano(flutterEngine: FlutterEngine) {
        val canal = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ghm.chat/descarga_offline")
        val aviso: () -> Unit = { runOnUiThread { canal.invokeMethod("detener", null) } }
        val avisoHorario: () -> Unit = { runOnUiThread { canal.invokeMethod("horario", null) } }
        val avisoColas: ((Boolean) -> Unit) -> Unit = { alTerminar ->
            runOnUiThread {
                canal.invokeMethod("sincronizarColas", null, object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        alTerminar(result == true)
                    }

                    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                        alTerminar(true)
                    }

                    override fun notImplemented() {
                        alTerminar(false)
                    }
                })
            }
        }
        avisoDetenerDescarga = aviso
        avisoHorarioDescarga = avisoHorario
        avisoSincronizarColas = avisoColas
        DescargaOfflineService.alPedirDetener = aviso
        DescargaOfflineService.alDispararHorario = avisoHorario
        SincronizarColasJobService.alPedirSincronizarEnVivo = avisoColas
        canal.setMethodCallHandler { llamada, resultado ->
            when (llamada.method) {
                "programarSyncColas" -> {
                    val activar = llamada.argument<Boolean>("activo") == true
                    SincronizarColasJobService.programar(this, activar)
                    resultado.success(null)
                }
                "programarHorario" -> {
                    val activar = llamada.argument<Boolean>("activo") != false
                    val desfase = llamada.argument<Number>("desfaseMin")?.toInt()
                    DescargaOfflineService.programarProximaAlarma(this, activar, desfase)
                    resultado.success(null)
                }
                "iniciar" -> {
                    escucharRed(true)
                    DescargaOfflineService.iniciarOActualizar(
                        this,
                        llamada.argument<String>("titulo"),
                        llamada.argument<String>("detalle"),
                        llamada.argument<Number>("porcentaje")?.toInt() ?: -1,
                        arrancarSiNoCorre = true,
                    )
                    resultado.success(null)
                }
                "progreso" -> {
                    DescargaOfflineService.iniciarOActualizar(
                        this,
                        llamada.argument<String>("titulo"),
                        llamada.argument<String>("detalle"),
                        llamada.argument<Number>("porcentaje")?.toInt() ?: -1,
                        arrancarSiNoCorre = false,
                    )
                    resultado.success(null)
                }
                "terminar" -> {
                    DescargaOfflineService.terminar(this)
                    if (!UbicacionVivoService.appALaVista) escucharRed(false)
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

    /** Canal sonoro de alta prioridad para alertas y recordatorios programados en «Mi agenda» (incluso sin internet). */
    private fun crearCanalDeAgenda() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val avisos = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (avisos.getNotificationChannel("agenda_alertas") != null) return
        val canal = NotificationChannel("agenda_alertas", "Alertas de Mi Agenda", NotificationManager.IMPORTANCE_HIGH)
        canal.description = "Recordatorios, alarmas y reuniones programadas en tu agenda personal"
        canal.enableVibration(true)
        avisos.createNotificationChannel(canal)
    }
}
