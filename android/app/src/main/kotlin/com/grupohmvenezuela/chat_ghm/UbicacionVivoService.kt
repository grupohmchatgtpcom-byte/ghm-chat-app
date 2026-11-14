package com.grupohmvenezuela.chat_ghm

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import kotlin.math.abs

/**
 * La ubicación en tiempo real del chat (14 nov 2026, el usuario: «igual a Telegram», y que siga con la app cerrada). Antes la
 * mandaba Flutter y moría con la app: deslizada fuera de Recientes, o cerrada por Android, el mensaje se quedaba «en vivo» y
 * quieto hasta su hora. Va aquí, en Kotlin, como el GPS de la ruta (`RutaGpsService`), pero aparte: los dos pueden ir a la vez,
 * cada uno con su aviso fijo y su oyente del GPS, sin que uno se quede con los ajustes del otro.
 *
 * Android solo lo deja con el aviso fijo a la vista: «Compartiendo tu ubicación en tiempo real», con quién, y «Detener», que las
 * detiene todas. Cada punto bueno va a cada mensaje (`POST ajax/ubicacion`, `accion=mover`): como mucho cada 15 s si se movió 25 m
 * o más, y cada 2 min si está quieto, siempre con un punto de AHORA: sin señal del GPS no se manda nada (antes se reenviaba el
 * último y el servidor lo daba por «actualizada ahora mismo»). Un mensaje sale de la lista al vencer, o cuando el servidor dice que
 * ya no se mueve (409 o `terminada`, 403, 404) o que el token no vale (401); sin ninguno, se apaga. Un rechazo del anti-bots del
 * hosting (un 403 que lo nombra, o su página en HTML) no apaga nada: es la red en que está el teléfono, y con el siguiente punto se
 * vuelve a intentar. Sin red, igual.
 *
 * Lo que se comparte queda en un archivo fuera de las copias de seguridad, para seguir tras reiniciar el teléfono o actualizar la
 * app. Cada mensaje lleva el token con que se mandó: al cambiar de cuenta en la app (el Admin que entra en la de otro,
 * `Suplantacion`), el servicio sigue con SU token, porque es la ubicación de quien la mandó, no de la cuenta que se vea ahora.
 * Cuándo vence se cuenta con lo que le quedaba según el SERVIDOR (su `hasta` menos su hora, `restante`), desde que empezó aquí y
 * con el reloj del arranque: así no importa que el reloj del teléfono vaya adelantado o atrasado.
 */
class UbicacionVivoService : Service() {
    /** Un mensaje que este teléfono mueve, con la cuenta (y el token) con que se mandó. */
    private class Compartida(
        val mensaje: Int,
        val conv: Int,
        val titulo: String,
        val usuario: Int,
        val token: String,
        /** Cuándo vence, en el reloj del teléfono (ms): sirve tras reiniciar, cuando el del arranque volvió a empezar. */
        val vence: Long,
    )

    /** Lo del archivo: adónde se manda (lo mismo que usa la app) y lo que se comparte. */
    private class Lista(val url: String, val version: String, val agente: String, val compartidas: List<Compartida>)

    /** Lo que contestó el servidor de un mensaje. */
    private enum class Respuesta { SIGUE, TERMINADA, SIN_SESION }

    private val principal = Handler(Looper.getMainLooper())
    private val red = Executors.newSingleThreadExecutor()
    private var lista: Lista? = null

    /** Cuándo vence cada mensaje en el reloj del arranque (`elapsedRealtime`): no lo mueve un cambio de la hora del teléfono. */
    private val fines = HashMap<Int, Long>()

    /** Los mensajes con un envío en camino: no sale otro del mismo hasta que vuelva. */
    private val enCamino = HashSet<Int>()
    private var candado: PowerManager.WakeLock? = null
    private var escuchando = false
    private var vigilando = false

    /** «Detener» del aviso: mandando `detener` de cada una antes de apagarse. */
    private var deteniendo = false
    private var cerrado = false
    private var ultimoEnvio = SystemClock.elapsedRealtime()

    /** El último punto que se mandó: sin moverse, no hace falta mandar otro (salvo cada [QUIETO]). */
    private var ultimoPunto: Location? = null
    private var ultimoGpsBueno = -RECIENTE
    private var ultimoBueno = -RECIENTE

    // Hay que escribirlos todos: hasta Android 10 no traen cuerpo, y faltando uno la app se cae al apagar el GPS.
    private val oyente = object : LocationListener {
        override fun onLocationChanged(punto: Location) = alMoverse(punto)
        override fun onProviderEnabled(proveedor: String) {}
        override fun onProviderDisabled(proveedor: String) {}

        @Deprecated("Lo llama Android 9 y anteriores")
        override fun onStatusChanged(proveedor: String?, estado: Int, datos: Bundle?) {
        }
    }

    // Sin puntos (sin señal) nadie quitaría lo vencido, y el aviso seguiría diciendo que se comparte.
    private val vigia = object : Runnable {
        override fun run() {
            if (cerrado) return
            if (quitarVencidas()) ponerAlDia()
            if (!cerrado) principal.postDelayed(this, REPASO)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        releer()
        if (intent?.action == ACCION_DETENER) {
            // «Detener» del aviso: llega con `startService` (sin los 5 segundos para el aviso) y con el servicio ya a la vista. No
            // se vuelve a pedir el primer plano: de fondo, Android 14 podría negarlo, y entonces no se detendría ninguna. Dos
            // toques seguidos: el segundo no lo apaga mientras el primero todavía manda los `detener`.
            vivo = this
            if (!deteniendo) detenerTodas()
            return START_NOT_STICKY
        }
        // Primero el aviso, aunque luego no haya nada que hacer: Android cierra la app si no sale en 5 segundos.
        if (!aLaVista()) {
            // Ya corría (a la vista, o deteniéndolas): sigue como estaba.
            if (vivo === this) return if (deteniendo) START_NOT_STICKY else START_STICKY
            soltar()
            return START_NOT_STICKY
        }
        vivo = this
        // Al acabar de detenerlas se relee el archivo: lo que se haya sumado mientras tanto sigue entonces.
        if (deteniendo) return START_STICKY
        if (vacia()) {
            terminar()
            return START_NOT_STICKY
        }
        if (!escuchar()) {
            sinGps()
            return START_NOT_STICKY
        }
        mantenerDespierto()
        if (!vigilando) {
            vigilando = true
            principal.postDelayed(vigia, REPASO)
        }
        return START_STICKY
    }

    override fun onDestroy() {
        cerrado = true
        if (vivo === this) vivo = null
        principal.removeCallbacks(vigia)
        (getSystemService(Context.LOCATION_SERVICE) as LocationManager).removeUpdates(oyente)
        candado?.let { if (it.isHeld) it.release() }
        candado = null
        red.shutdown()
        super.onDestroy()
    }

    private fun aLaVista(): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val canal = NotificationChannel(CANAL, "Ubicación en tiempo real", NotificationManager.IMPORTANCE_LOW)
            canal.setShowBadge(false)
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(canal)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(AVISO, aviso(), ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            startForeground(AVISO, aviso())
        }
        true
    } catch (e: RuntimeException) {
        // Sin permiso de ubicación, o arrancado de fondo sin «Permitir todo el tiempo» (Android 14).
        false
    }

    /** «Compartiendo tu ubicación en tiempo real», con quién y «Detener». Tocarlo abre la app. */
    private fun aviso(): Notification {
        val abrir = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val b = constructor()
            .setContentTitle("Compartiendo tu ubicación en tiempo real")
            .setContentText(if (deteniendo) "Dejando de compartirla…" else conQuien())
            .setSmallIcon(R.drawable.ic_notificacion)
            .setContentIntent(abrir)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        if (!deteniendo) {
            val detener = PendingIntent.getService(
                this, PEDIDO_DETENER,
                Intent(this, UbicacionVivoService::class.java).setAction(ACCION_DETENER),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            b.addAction(Notification.Action.Builder(Icon.createWithResource(this, R.drawable.ic_notificacion), "Detener", detener).build())
        }
        return b.build()
    }

    @Suppress("DEPRECATION")
    private fun constructor(): Notification.Builder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CANAL) else Notification.Builder(this)

    /** «con Ventas Maturín», o «con 3 chats». */
    private fun conQuien(): String {
        val c = lista?.compartidas ?: emptyList()
        val chats = c.map { it.conv }.distinct().size
        val titulo = c.firstOrNull()?.titulo?.trim() ?: ""
        return when {
            chats > 1 -> "con $chats chats"
            titulo.isNotEmpty() -> "con $titulo"
            else -> "con un chat"
        }
    }

    private fun rehacerAviso() {
        try {
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(AVISO, aviso())
        } catch (e: RuntimeException) {
            // Sin el aviso al día no pasa nada: el de antes sigue a la vista.
        }
    }

    /** La lista cambió: el aviso dice con quién, y despierto hasta la última. Sin ninguna, se apaga. */
    private fun ponerAlDia() {
        if (cerrado || deteniendo) return
        if (vacia()) {
            terminar()
            return
        }
        rehacerAviso()
        mantenerDespierto()
    }

    /** El GPS, y la red para cuando no llega, como dentro de un local. */
    private fun escuchar(): Boolean {
        if (escuchando) return true
        val gestor = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        for (proveedor in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
            if (!gestor.allProviders.contains(proveedor)) continue
            try {
                gestor.requestLocationUpdates(proveedor, CADA_CUANTO, 0f, oyente, Looper.getMainLooper())
                escuchando = true
            } catch (e: SecurityException) {
                // Le quitaron el permiso: sin ningún proveedor, se apaga.
            } catch (e: IllegalArgumentException) {
                // Ese proveedor no existe en este teléfono.
            }
        }
        return escuchando
    }

    private fun dejarDeEscuchar() {
        (getSystemService(Context.LOCATION_SERVICE) as LocationManager).removeUpdates(oyente)
        escuchando = false
    }

    /** Despierto hasta que venza la última (con un tope): con la pantalla apagada, el teléfono se dormiría a mitad de un envío. */
    private fun mantenerDespierto() {
        val ahora = SystemClock.elapsedRealtime()
        val falta = (fines.values.maxOrNull() ?: ahora) - ahora
        val c = candado ?: (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ghm:ubicacion")
            .also {
                // Sin contar: cada `acquire` vuelve a poner el plazo, y un solo `release` lo suelta.
                it.setReferenceCounted(false)
                candado = it
            }
        c.acquire(falta.coerceIn(MINIMO_CANDADO, TOPE_CANDADO))
    }

    private fun alMoverse(punto: Location) {
        if (cerrado || deteniendo) return
        val ahora = SystemClock.elapsedRealtime()
        // Solo lo de ahora: la red a veces entrega el último que tenía guardado, y eso no es dónde está.
        if (SystemClock.elapsedRealtimeNanos() - punto.elapsedRealtimeNanos > RECIENTE * 1_000_000L) return
        // El 0,0 de un GPS sin fijar: el servidor tampoco lo acepta.
        if (abs(punto.latitude) < 0.000001 && abs(punto.longitude) < 0.000001) return
        val precision = if (punto.hasAccuracy()) punto.accuracy else Float.MAX_VALUE
        if (precision > PEOR) return
        if (precision <= PRECISION) {
            if (punto.provider == LocationManager.GPS_PROVIDER) {
                ultimoGpsBueno = ahora
            } else if (ahora - ultimoGpsBueno < GPS_RECIENTE) {
                // El GPS ya da puntos buenos: la red solo movería el pin de un lado a otro.
                return
            }
            ultimoBueno = ahora
        } else if (ahora - ultimoBueno < RECIENTE) {
            // Hace nada hubo uno de 100 m o menos: este, peor, no suma. Sin ninguno, sirve el mejor que haya.
            return
        }
        if (quitarVencidas()) ponerAlDia()
        val l = lista ?: return
        if (cerrado || l.compartidas.isEmpty()) return
        // Medio segundo de holgura: el GPS no llega exacto, y por unos milisegundos se perdería un punto de cada dos.
        if (ahora - ultimoEnvio < CADA_CUANTO - 500) return
        // Quieto (menos de MOVIMIENTO desde el último), uno cada QUIETO: siempre este, que es de ahora.
        val antes = ultimoPunto
        if (antes != null && punto.distanceTo(antes) < MOVIMIENTO && ahora - ultimoEnvio < QUIETO) return
        ultimoEnvio = ahora
        ultimoPunto = punto
        val campos = StringBuilder()
        campos.append("&lat=").append(String.format(Locale.US, "%.7f", punto.latitude))
        campos.append("&lng=").append(String.format(Locale.US, "%.7f", punto.longitude))
        if (punto.hasAccuracy()) campos.append("&precision=").append(String.format(Locale.US, "%.1f", punto.accuracy))
        // Parado, el rumbo del GPS no vale: el mapa se queda con el que traía. Entero, como lo guarda el servidor.
        if (punto.hasBearing() && punto.hasSpeed() && punto.speed > 1f) campos.append("&rumbo=").append(Math.round(punto.bearing))
        val texto = campos.toString()
        for (c in l.compartidas) mover(l, c, texto)
    }

    private fun mover(l: Lista, c: Compartida, campos: String) {
        // Sin dos a la vez del mismo mensaje: con la red lenta, el siguiente punto espera a que vuelva este.
        if (!enCamino.add(c.mensaje)) return
        val salio = enviar(l, c.token, "accion=mover&id=${c.mensaje}$campos") { r ->
            enCamino.remove(c.mensaje)
            atender(c, r)
        }
        if (!salio) enCamino.remove(c.mensaje)
    }

    /** En el hilo de la red y, de vuelta en el principal, [luego] con lo que contestó. False si ya no se puede mandar. */
    private fun enviar(l: Lista, token: String, cuerpo: String, luego: (Respuesta) -> Unit): Boolean = try {
        red.execute {
            val r = pedir(l, token, cuerpo)
            principal.post { luego(r) }
        }
        true
    } catch (e: RejectedExecutionException) {
        false
    }

    private fun atender(c: Compartida, r: Respuesta) {
        if (cerrado || deteniendo || r == Respuesta.SIGUE) return
        val quitar = if (r == Respuesta.SIN_SESION) {
            // El token ya no vale: ninguna de las que se mandaron con él se puede mover.
            (lista?.compartidas ?: emptyList()).filter { it.token == c.token }.map { it.mensaje }.toSet() + c.mensaje
        } else {
            setOf(c.mensaje)
        }
        guardarSin(quitar)
        ponerAlDia()
    }

    /** «Detener» del aviso: cada una se detiene en el servidor (con su cuenta), y al terminar se apaga. */
    private fun detenerTodas() {
        val l = lista
        val todas = l?.compartidas ?: emptyList()
        archivo(this).delete()
        lista = null
        fines.clear()
        dejarDeEscuchar()
        if (l == null || todas.isEmpty()) {
            terminar()
            return
        }
        deteniendo = true
        rehacerAviso()
        val salio = try {
            red.execute {
                for (c in todas) pedir(l, c.token, "accion=detener&id=${c.mensaje}")
                principal.post { alDetenerTodas() }
            }
            true
        } catch (e: RejectedExecutionException) {
            false
        }
        if (!salio) terminar()
    }

    /** Ya se detuvieron. Si mientras tanto se empezó otra desde la app, sigue con esa, otra vez a la vista; si no, se apaga. */
    private fun alDetenerTodas() {
        deteniendo = false
        if (cerrado) return
        releer()
        if (vacia()) {
            terminar()
            return
        }
        if (!aLaVista()) {
            soltar()
            return
        }
        if (!escuchar()) {
            sinGps()
            return
        }
        ponerAlDia()
        if (!vigilando) {
            vigilando = true
            principal.postDelayed(vigia, REPASO)
        }
    }

    /** La app cambió el archivo (`iniciar` o `quitar`). [nuevas]: las que se acaban de mandar, con su `vence` nuevo. */
    private fun alCambiar(nuevas: Set<Int>) {
        if (cerrado) return
        releer(nuevas)
        if (deteniendo) return
        if (vacia()) {
            terminar()
            return
        }
        if (!escuchar()) {
            sinGps()
            return
        }
        ponerAlDia()
    }

    /**
     * Sin ningún proveedor que escuchar (le quitaron el permiso de ubicación): no hay qué mandar. Se detienen en el servidor, como
     * con «Detener», para que no se queden «en vivo» y quietas hasta su hora.
     */
    private fun sinGps() {
        detenerTodas()
    }

    /**
     * Lo del archivo, sin lo vencido. Lo que ya se movía conserva su fin en el reloj del arranque; lo nuevo (y lo que se volvió a
     * mandar, [nuevas]) lo toma de su `vence`.
     */
    private fun releer(nuevas: Set<Int> = emptySet()) {
        val l = leer(this)
        val ahora = SystemClock.elapsedRealtime()
        val reloj = System.currentTimeMillis()
        val antes = HashMap<Int, Long>(fines)
        fines.clear()
        for (c in l?.compartidas ?: emptyList()) {
            val fin = if (c.mensaje in nuevas) null else antes[c.mensaje]
            fines[c.mensaje] = fin ?: (ahora + (c.vence - reloj))
        }
        lista = l
        quitarVencidas()
    }

    private fun vacia(): Boolean = lista?.compartidas.isNullOrEmpty()

    /** Lo vencido sale solo, sin avisar al servidor: allí también venció. True si quitó algo. */
    private fun quitarVencidas(): Boolean {
        val l = lista ?: return false
        val ahora = SystemClock.elapsedRealtime()
        val vencidas = l.compartidas.filter { (fines[it.mensaje] ?: 0L) <= ahora }.map { it.mensaje }.toSet()
        if (vencidas.isEmpty()) return false
        guardarSin(vencidas)
        return true
    }

    /** Deja de mover esos mensajes: el archivo queda sin ellos (sin ninguno, se borra), y cada `vence` al día con su fin. */
    private fun guardarSin(ids: Set<Int>) {
        val l = lista ?: return
        val ahora = SystemClock.elapsedRealtime()
        val reloj = System.currentTimeMillis()
        ids.forEach { fines.remove(it) }
        val quedan = l.compartidas.filter { it.mensaje !in ids }.map { c ->
            val fin = fines[c.mensaje]
            if (fin == null) c else Compartida(c.mensaje, c.conv, c.titulo, c.usuario, c.token, reloj + (fin - ahora))
        }
        val nueva = Lista(l.url, l.version, l.agente, quedan)
        lista = nueva
        escribir(this, nueva)
    }

    private fun terminar() {
        archivo(this).delete()
        lista = null
        fines.clear()
        cerrado = true
        if (vivo === this) vivo = null
        quitarAviso()
        stopSelf()
    }

    /**
     * Se apaga SIN borrar el archivo: Android no lo deja a la vista ahora (arrancado de fondo, desde Android 14 sin «Permitir todo
     * el tiempo»), y sigue al abrir la app (`activas`).
     */
    private fun soltar() {
        cerrado = true
        if (vivo === this) vivo = null
        quitarAviso()
        stopSelf()
    }

    /** Fuera de primer plano (un «Detener» que encontró el servicio recién creado), el aviso se quedaría puesto: se quita a mano. */
    private fun quitarAviso() {
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(AVISO)
        } catch (e: RuntimeException) {
            // Ya no estaba.
        }
    }

    companion object {
        private const val AVISO = 7302
        private const val CANAL = "ubicacion_vivo"
        private const val ARCHIVO = "ubicacion_vivo.json"
        private const val ACCION_DETENER = "com.grupohmvenezuela.chat_ghm.DETENER_UBICACION"
        private const val PEDIDO_DETENER = 7302

        /** Como mucho un punto cada 15 s, como la ruta (el servidor no guarda uno a menos de 10 s del anterior). */
        private const val CADA_CUANTO = 15_000L
        private const val MOVIMIENTO = 25f
        private const val QUIETO = 120_000L

        /** Un punto bueno es de 100 m o menos; uno peor sirve si no hay otro, pero no más allá de [PEOR]: eso no es dónde está. */
        private const val PRECISION = 100f
        private const val PEOR = 5_000f

        /** Un punto de hace más de un minuto ya no es de ahora. */
        private const val RECIENTE = 60_000L
        private const val GPS_RECIENTE = 30_000L
        private const val REPASO = 30_000L
        private const val ESPERA = 15_000

        /** Lo más que se comparte son 8 horas (15 min, 1 h u 8 h), y un poco más por si el servidor tardó en contestar. */
        private const val TOPE = 8 * 60 * 60 * 1000L + 5 * 60 * 1000L
        private const val MINIMO_CANDADO = 60_000L
        private const val TOPE_CANDADO = 9 * 60 * 60 * 1000L

        @Volatile
        private var vivo: UbicacionVivoService? = null

        private fun archivo(c: Context) = File(c.noBackupFilesDir, ARCHIVO)

        private fun leer(c: Context): Lista? = try {
            val j = JSONObject(archivo(c).readText())
            val a = j.optJSONArray("compartidas") ?: JSONArray()
            val compartidas = ArrayList<Compartida>()
            for (i in 0 until a.length()) {
                val o = a.optJSONObject(i) ?: continue
                val id = o.optInt("mensaje", 0)
                val token = o.optString("token", "")
                if (id <= 0 || token.isEmpty()) continue
                compartidas.add(Compartida(id, o.optInt("conv", 0), o.optString("titulo", ""), o.optInt("usuario", 0), token, o.optLong("vence", 0L)))
            }
            Lista(j.getString("url"), j.optString("version", ""), j.optString("agente", ""), compartidas)
        } catch (e: Exception) {
            null
        }

        /** Sin ninguna, el archivo se borra. Se escribe aparte y se cambia de nombre: cortado a la mitad, no queda roto. */
        private fun escribir(c: Context, l: Lista): Boolean = try {
            val f = archivo(c)
            if (l.compartidas.isEmpty()) {
                f.delete()
            } else {
                val a = JSONArray()
                for (x in l.compartidas) {
                    a.put(
                        JSONObject().put("mensaje", x.mensaje).put("conv", x.conv).put("titulo", x.titulo)
                            .put("usuario", x.usuario).put("token", x.token).put("vence", x.vence),
                    )
                }
                val t = File(c.noBackupFilesDir, "$ARCHIVO.tmp")
                t.writeText(JSONObject().put("url", l.url).put("version", l.version).put("agente", l.agente).put("compartidas", a).toString())
                if (!t.renameTo(f)) {
                    f.writeText(t.readText())
                    t.delete()
                }
            }
            true
        } catch (e: Exception) {
            false
        }

        /** Un `POST ajax/ubicacion` con el token de esa cuenta y las cabeceras de la app (`Api`). Lo llama el hilo de la red. */
        private fun pedir(l: Lista, token: String, cuerpo: String): Respuesta = try {
            val c = URL(l.url).openConnection() as HttpURLConnection
            try {
                c.requestMethod = "POST"
                c.connectTimeout = ESPERA
                c.readTimeout = ESPERA
                c.doOutput = true
                c.setRequestProperty("Accept", "application/json")
                c.setRequestProperty("X-Requested-With", "XMLHttpRequest")
                c.setRequestProperty("X-App-Version", l.version)
                c.setRequestProperty("Authorization", "Bearer $token")
                c.setRequestProperty("User-Agent", l.agente)
                c.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
                c.outputStream.use { it.write(cuerpo.toByteArray()) }
                val codigo = c.responseCode
                val texto = try {
                    (if (codigo in 200..299) c.inputStream else c.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
                } catch (e: IOException) {
                    ""
                }
                juzgar(codigo, texto)
            } finally {
                c.disconnect()
            }
        } catch (e: Exception) {
            // Sin red: con el siguiente punto se vuelve a intentar.
            Respuesta.SIGUE
        }

        /**
         * Qué hacer con lo que contestó, como lo lee la app (`Api._leer`). El anti-bots del hosting no apaga nada: su 403 de unos
         * 107 bytes que lo nombra, o su página en HTML con cualquier código, son por la red en que está el teléfono.
         */
        private fun juzgar(codigo: Int, texto: String): Respuesta {
            val t = texto.trimStart('\uFEFF', ' ', '\t', '\n', '\r')
            if (codigo == 403 && t.lowercase(Locale.ROOT).contains("imunify360")) return Respuesta.SIGUE
            if (codigo < 500 && t.startsWith("<")) return Respuesta.SIGUE
            if (codigo == 401) return Respuesta.SIN_SESION
            // Ya terminó (409), no es suya o ya no es del chat (403), o ya no existe (404).
            if (codigo == 403 || codigo == 404 || codigo == 409) return Respuesta.TERMINADA
            return if (terminada(t)) Respuesta.TERMINADA else Respuesta.SIGUE
        }

        private fun terminada(t: String): Boolean = try {
            JSONObject(t).optBoolean("terminada", false)
        } catch (e: JSONException) {
            false
        }

        /**
         * Suma [mensajes] (`{mensaje, conv, titulo, restante}`: lo que le queda a cada uno según el servidor, en ms) a lo que ya se
         * comparte, con la cuenta [usuario] y su [token], y arranca; si ya corre, sigue con todos. False si no quedó guardado.
         */
        fun iniciar(c: Context, url: String, token: String, version: String, agente: String, usuario: Int, mensajes: List<*>): Boolean {
            if (url.isEmpty() || token.isEmpty()) return false
            return try {
                val reloj = System.currentTimeMillis()
                val nuevas = ArrayList<Compartida>()
                for (m in mensajes) {
                    val d = m as? Map<*, *> ?: continue
                    val id = (d["mensaje"] as? Number)?.toInt() ?: 0
                    val restante = (d["restante"] as? Number)?.toLong() ?: 0L
                    if (id <= 0 || restante <= 0L) continue
                    val conv = (d["conv"] as? Number)?.toInt() ?: 0
                    nuevas.add(Compartida(id, conv, d["titulo"] as? String ?: "", usuario, token, reloj + minOf(restante, TOPE)))
                }
                if (nuevas.isEmpty()) return false
                val ids = nuevas.map { it.mensaje }.toSet()
                val antes = leer(c)?.compartidas ?: emptyList()
                if (!escribir(c, Lista(url, version, agente, antes.filter { it.mensaje !in ids } + nuevas))) return false
                val s = vivo
                if (s != null) {
                    s.alCambiar(ids)
                } else {
                    try {
                        arrancar(c)
                    } catch (e: RuntimeException) {
                        // Android no lo deja encender ahora (un reintento del envío que llegó con la app ya en el fondo): queda en
                        // el archivo y sigue al abrir la app (`activas`), como tras reiniciar el teléfono.
                    }
                }
                true
            } catch (e: Exception) {
                false
            }
        }

        /** La app la detuvo en el servidor (o allí ya había terminado): deja de moverla. */
        fun quitar(c: Context, mensaje: Int) {
            val l = leer(c) ?: return
            if (l.compartidas.none { it.mensaje == mensaje }) return
            escribir(c, Lista(l.url, l.version, l.agente, l.compartidas.filter { it.mensaje != mensaje }))
            vivo?.alCambiar(emptySet())
        }

        /** Todo fuera, sin avisar al servidor (al salir de la sesión): borra el archivo y apaga el servicio. */
        fun parar(c: Context) {
            archivo(c).delete()
            vivo?.terminar()
        }

        /**
         * Lo que se está compartiendo, para la app: `{mensaje, conv, titulo, usuario, restante}` (ms). Con [encender], si hay algo
         * y el servicio no corre (Android no lo dejó tras reiniciar el teléfono), lo enciende: la app está a la vista.
         */
        fun activas(c: Context, encender: Boolean): List<Map<String, Any>> {
            val ahora = SystemClock.elapsedRealtime()
            val reloj = System.currentTimeMillis()
            val s = vivo
            val quedan: List<Pair<Compartida, Long>> = if (s != null) {
                (s.lista?.compartidas ?: emptyList()).map { it to ((s.fines[it.mensaje] ?: ahora) - ahora) }
            } else {
                val l = leer(c) ?: return emptyList()
                val vigentes = l.compartidas.filter { it.vence > reloj }
                if (vigentes.size != l.compartidas.size) escribir(c, Lista(l.url, l.version, l.agente, vigentes))
                if (encender && vigentes.isNotEmpty()) {
                    try {
                        arrancar(c)
                    } catch (e: RuntimeException) {
                        // Android no lo deja ahora: se vuelve a intentar al abrir la app otra vez.
                    }
                }
                vigentes.map { it to (it.vence - reloj) }
            }
            return quedan.filter { it.second > 0L }.map { (x, falta) ->
                mapOf<String, Any>("mensaje" to x.mensaje, "conv" to x.conv, "titulo" to x.titulo, "usuario" to x.usuario, "restante" to falta)
            }
        }

        /** ¿Queda algo que compartir? (al reiniciar el teléfono o actualizarse la app) */
        fun hay(c: Context): Boolean = activas(c, false).isNotEmpty()

        fun arrancar(c: Context) {
            val i = Intent(c, UbicacionVivoService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) c.startForegroundService(i) else c.startService(i)
        }
    }
}

/** Tras reiniciar el teléfono o actualizarse la app, sigue con la ubicación en tiempo real que se estaba compartiendo. */
class UbicacionVivoArranque : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action != Intent.ACTION_BOOT_COMPLETED && i.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (!UbicacionVivoService.hay(c)) return
        try {
            UbicacionVivoService.arrancar(c)
        } catch (e: RuntimeException) {
            // Android no lo deja de fondo (desde Android 14, sin «Permitir todo el tiempo»): seguirá al abrir la app.
        }
    }
}
