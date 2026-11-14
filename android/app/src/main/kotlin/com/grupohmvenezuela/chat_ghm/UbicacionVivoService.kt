package com.grupohmvenezuela.chat_ghm

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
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
 * Detenerla («Detener» del aviso, o sin permiso de ubicación) no se da por hecho hasta que el servidor contesta de verdad (revisión
 * del 14 nov 2026): antes se borraba todo ANTES de mandar nada, y sin red, o con el anti-bots, se quedaba «en vivo» y quieta hasta
 * su hora sin que nadie lo volviera a intentar. Ahora la que no llegó queda «por detener» en el archivo, ya sin moverse, y su
 * `detener` se reintenta en cada repaso mientras siga a la vista («Dejando de compartir tu ubicación · Sin conexión…»), y al abrir
 * la app.
 *
 * Desde Android 11, encendido de fondo y sin «Permitir todo el tiempo» (tras reiniciar el teléfono o actualizarse la app, o al
 * reiniciarlo el sistema), Android no le da la ubicación aunque el aviso esté a la vista: decía «Compartiendo» sin mandar nada. Así
 * no se enciende: queda en el archivo, con un aviso «en pausa», y sigue al abrir la app. Con la app a la vista se vuelve a
 * encender aunque ya corra, que es lo que hace a Android darle la ubicación «mientras se usa». Sin ningún permiso de ubicación (lo
 * quitaron en Ajustes, o caducó «Solo esta vez») no hay nada que mover: se detienen en el servidor, también en Android 14, donde
 * ni siquiera puede pasar al primer plano.
 *
 * Al mandarla, la app lo enciende ya (`esperar`), a la vista: si el envío se reintenta sin red y llega con la app atrás, Android
 * no dejaría encenderlo de fondo; así ya corre, y `iniciar` solo le suma el mensaje.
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
        /**
         * Por detener: se pidió dejar de compartirla («Detener» del aviso, o sin permiso de ubicación) y el servidor todavía no lo
         * contestó (sin red, o el anti-bots). Ya no se mueve, y su `detener` se reintenta hasta que llegue o venza.
         */
        val detener: Boolean = false,
    ) {
        fun conVence(v: Long) = Compartida(mensaje, conv, titulo, usuario, token, v, detener)

        fun porDetener() = Compartida(mensaje, conv, titulo, usuario, token, vence, true)
    }

    /** Lo del archivo: adónde se manda (lo mismo que usa la app) y lo que se comparte. */
    private class Lista(val url: String, val version: String, val agente: String, val compartidas: List<Compartida>)

    /** Una que la app acaba de mandar y todavía va camino del servidor (`esperar`), hasta cuándo se la espera (reloj del arranque). */
    private class Espera(val conv: Int, val titulo: String, val hasta: Long)

    /** Lo que contestó el servidor de un mensaje. */
    private enum class Respuesta {
        /** La movió, o la detuvo. */
        BIEN,

        /** Ya no se mueve: terminó (409 o `terminada`), no es suya o ya no es del chat (403), o ya no existe (404). */
        TERMINADA,

        /** El token ya no vale (401). */
        SIN_SESION,

        /** Contestó que así no (400, 422: un punto que no vale): moverla sigue con el siguiente; detenerla, ya no hay qué. */
        RECHAZADA,

        /** No llegó al servidor del chat: sin red, se agotó la espera, un 5xx, el anti-bots o su página en HTML. */
        SIN_RESPUESTA,
    }

    private val principal = Handler(Looper.getMainLooper())
    private val red = Executors.newSingleThreadExecutor()
    private var lista: Lista? = null

    /** Cuándo vence cada mensaje en el reloj del arranque (`elapsedRealtime`): no lo mueve un cambio de la hora del teléfono. */
    private val fines = HashMap<Int, Long>()

    /** Los mensajes con un envío en camino (un punto o su `detener`): no sale otro del mismo hasta que vuelva. */
    private val enCamino = HashSet<Int>()
    private var candado: PowerManager.WakeLock? = null
    private var escuchando = false
    private var vigilando = false

    /** Con el aviso a la vista (`startForeground`). Sin él (Android no lo dejó), solo manda los `detener` que esperan y se apaga. */
    private var enPrimerPlano = false

    /** El último `detener` no llegó (sin red, o el anti-bots): el aviso lo dice. */
    private var sinConexion = false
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

    // Sin puntos (sin señal) nadie quitaría lo vencido, el aviso seguiría diciendo que se comparte, y el `detener` que no llegó no
    // se volvería a mandar.
    private val vigia = object : Runnable {
        override fun run() {
            if (cerrado) return
            val cambio = quitarVencidas()
            repasarPendientes()
            if (cambio) ponerAlDia()
            if (!cerrado) principal.postDelayed(this, REPASO)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (cerrado) {
            // Llegó mientras se apagaba (lo pidieron justo antes): se vuelve a pedir para la instancia que viene, que lo atiende
            // con lo que haya en el archivo.
            repetirDespues(intent)
            return START_NOT_STICKY
        }
        releer()
        when (intent?.action) {
            ACCION_DETENER -> {
                // «Detener» del aviso: llega con `startService`, con el servicio ya a la vista (o recién creado). Dos toques
                // seguidos no lo cortan a mitad: cada una sale de la lista solo cuando el servidor contesta.
                vivo = this
                detenerTodas()
                return if (cerrado || !enPrimerPlano) START_NOT_STICKY else START_STICKY
            }
            ACCION_REPASAR -> {
                // La app, sin permiso de ubicación: no hay nada que mover. Sin pasar al primer plano (Android 14 no lo dejaría),
                // cada una se detiene en el servidor con su cuenta; lo que no llegue, al volver a la app.
                vivo = this
                if (!hayPermiso(this)) {
                    marcarTodasPorDetener()
                    dejarDeEscuchar()
                }
                repasarPendientes()
                ponerAlDia()
                return if (cerrado || !enPrimerPlano) START_NOT_STICKY else START_STICKY
            }
        }
        val yaCorria = enPrimerPlano
        // Sin permiso de ubicación no hay nada que mover: lo que se compartía se detiene en el servidor. En Android 14, sin él, ni
        // siquiera pasa al primer plano: antes se apagaba callado y se quedaba «en vivo» y quieta hasta su hora.
        val conPermiso = hayPermiso(this)
        if (!conPermiso) marcarTodasPorDetener()
        // Primero el aviso, aunque luego no haya nada que hacer: Android cierra la app si no sale en 5 segundos.
        if (!aLaVista() && !yaCorria) {
            vivo = this
            fueraDeVista(conPermiso)
            return START_NOT_STICKY
        }
        vivo = this
        enPrimerPlano = true
        quitarPausa(this)
        // Encendido de fondo sin «Permitir todo el tiempo» (Android 11+: al reiniciarlo el sistema tras matarlo): Android no le
        // daría la ubicación, y el aviso diría que se comparte sin mandar nada. Sigue al abrir la app.
        if (!yaCorria && hayActivas() && !puedeMover(this, intent)) {
            salirDeLaVista()
            fueraDeVista(true)
            return START_NOT_STICKY
        }
        repasarPendientes()
        if (nadaQueHacer()) {
            terminar()
            return START_NOT_STICKY
        }
        if (hayActivas() && !escuchar()) {
            sinGps()
            return if (cerrado) START_NOT_STICKY else START_STICKY
        }
        ponerAlDia()
        vigilar()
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
        crearCanal(this)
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

    /**
     * «Compartiendo tu ubicación en tiempo real», con quién y «Detener»; o, si ya solo queda avisar al servidor, «Dejando de
     * compartir tu ubicación». Tocarlo abre la app.
     */
    private fun aviso(): Notification {
        val moviendo = lista?.compartidas?.filter { !it.detener } ?: emptyList()
        val chats = moviendo.map { it.conv to it.titulo } + esperas.values.map { it.conv to it.titulo }
        val b = nuevoAviso(this)
            .setSmallIcon(R.drawable.ic_notificacion)
            .setContentIntent(abrirLaApp(this))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        if (chats.isEmpty()) {
            b.setContentTitle("Dejando de compartir tu ubicación")
            b.setContentText(if (sinConexion) "Sin conexión: se avisará al chat en cuanto vuelva." else "Avisando al chat…")
            return b.build()
        }
        b.setContentTitle("Compartiendo tu ubicación en tiempo real")
        b.setContentText(if (moviendo.isEmpty()) "${conQuien(chats)} · enviándola…" else conQuien(chats))
        val detener = PendingIntent.getService(
            this, PEDIDO_DETENER,
            Intent(this, UbicacionVivoService::class.java).setAction(ACCION_DETENER),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        b.addAction(Notification.Action.Builder(Icon.createWithResource(this, R.drawable.ic_notificacion), "Detener", detener).build())
        return b.build()
    }

    private fun rehacerAviso() {
        if (!enPrimerPlano) return
        try {
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(AVISO, aviso())
        } catch (e: RuntimeException) {
            // Sin el aviso al día no pasa nada: el de antes sigue a la vista.
        }
    }

    /**
     * La lista cambió: el aviso dice con quién, y despierto hasta la última. Sin nada que hacer, se apaga; de fondo, al acabar los
     * `detener` en camino.
     */
    private fun ponerAlDia() {
        if (cerrado) return
        if (!enPrimerPlano) {
            soltarSiTermino()
            return
        }
        if (nadaQueHacer()) {
            terminar()
            return
        }
        // Lo que queda ya no se mueve (solo espera su `detener`, o va camino del servidor): sin GPS.
        if (!hayActivas()) dejarDeEscuchar()
        rehacerAviso()
        mantenerDespierto()
    }

    private fun vigilar() {
        if (vigilando || cerrado) return
        vigilando = true
        principal.postDelayed(vigia, REPASO)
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
                // Le quitaron el permiso: sin ningún proveedor, se detienen.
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
        val ultimo = maxOf(fines.values.maxOrNull() ?: ahora, esperas.values.map { it.hasta }.maxOrNull() ?: ahora)
        val c = candado ?: (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ghm:ubicacion")
            .also {
                // Sin contar: cada `acquire` vuelve a poner el plazo, y un solo `release` lo suelta.
                it.setReferenceCounted(false)
                candado = it
            }
        c.acquire((ultimo - ahora).coerceIn(MINIMO_CANDADO, TOPE_CANDADO))
    }

    private fun alMoverse(punto: Location) {
        if (cerrado || !enPrimerPlano) return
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
        val activas = l.compartidas.filter { !it.detener }
        if (cerrado || activas.isEmpty()) return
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
        for (c in activas) mover(l, c, texto)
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

    /** Lo que contestó el servidor a un punto. Sin red, el anti-bots o un punto que no valía: con el siguiente se vuelve a intentar. */
    private fun atender(c: Compartida, r: Respuesta) {
        if (cerrado) return
        when (r) {
            Respuesta.TERMINADA -> guardarSin(setOf(c.mensaje))
            // El token ya no vale: ninguna de las que se mandaron con él se puede mover (ni detener).
            Respuesta.SIN_SESION -> guardarSin(conToken(c.token) + c.mensaje)
            else -> {
                // Mientras iba este punto se pidió detenerla («Detener» del aviso): su `detener`, ya.
                if (lista?.compartidas?.any { it.mensaje == c.mensaje && it.detener } == true) repasarPendientes()
                return
            }
        }
        ponerAlDia()
    }

    /** Manda el `detener` de cada una que lo espera y no tiene ya otro envío en camino, cada una con su cuenta. */
    private fun repasarPendientes() {
        val l = lista ?: return
        for (c in l.compartidas) {
            if (!c.detener || !enCamino.add(c.mensaje)) continue
            val salio = enviar(l, c.token, "accion=detener&id=${c.mensaje}") { r ->
                enCamino.remove(c.mensaje)
                alDetener(c, r)
            }
            if (!salio) enCamino.remove(c.mensaje)
        }
    }

    /**
     * Lo que contestó el servidor a un `detener`. Si contestó de verdad (la detuvo, ya había terminado, no es suya, ya no existe, o
     * el token no vale), sale del archivo. Si no llegó (sin red, un 5xx, el anti-bots o su página), se queda «por detener» y se
     * reintenta: en el siguiente repaso a la vista, o al abrir la app.
     */
    private fun alDetener(c: Compartida, r: Respuesta) {
        if (cerrado) return
        if (r == Respuesta.SIN_RESPUESTA) {
            if (!sinConexion) {
                sinConexion = true
                rehacerAviso()
            }
            if (!enPrimerPlano) soltarSiTermino()
            return
        }
        sinConexion = false
        guardarSin(if (r == Respuesta.SIN_SESION) conToken(c.token) + c.mensaje else setOf(c.mensaje))
        ponerAlDia()
    }

    /**
     * «Detener» del aviso (o sin ningún proveedor del GPS): deja de mover todas y manda el `detener` de cada una, con su cuenta. El
     * archivo NO se borra antes: cada una sale de él cuando el servidor contesta; las demás quedan «por detener». Lo que todavía
     * iba camino del servidor (`esperar`) queda anulado: si llega, `iniciar` dice que no y la app la detiene allí.
     */
    private fun detenerTodas() {
        val recordar = SystemClock.elapsedRealtime() + ESPERA_MAXIMA
        for (clave in esperas.keys) canceladas[clave] = recordar
        esperas.clear()
        marcarTodasPorDetener()
        dejarDeEscuchar()
        sinConexion = false
        // Recién creado por el «Detener» (sin el aviso): al tocar un aviso, Android deja pasar al primer plano, y así se reintenta
        // lo que no llegue. Si no lo deja, se manda de fondo una vez, y lo demás al abrir la app.
        if (!enPrimerPlano) enPrimerPlano = aLaVista()
        repasarPendientes()
        ponerAlDia()
        if (enPrimerPlano) vigilar()
    }

    /** La app cambió el archivo o lo que espera (`iniciar`, `quitar`, `esperar`). [nuevas]: las recién mandadas, con su `vence` nuevo. */
    private fun alCambiar(nuevas: Set<Int>) {
        if (cerrado) return
        releer(nuevas)
        repasarPendientes()
        if (enPrimerPlano && hayActivas() && !escuchar()) {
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
     * Android no lo deja a la vista ahora (encendido de fondo: desde Android 14 sin «Permitir todo el tiempo», o sin permiso de
     * ubicación), o no le daría la ubicación. Lo que espera su `detener` se manda igual, de fondo, y se apaga sin borrar el archivo:
     * lo que se compartía sigue al abrir la app (`activas`), con un aviso «en pausa» que lo dice.
     */
    private fun fueraDeVista(conPermiso: Boolean) {
        enPrimerPlano = false
        if (conPermiso) avisarPausa(this, lista?.compartidas ?: emptyList())
        repasarPendientes()
        soltarSiTermino()
    }

    /** De fondo, cuando ya no queda ningún `detener` en camino: se apaga (sin nada que hacer, borra el archivo). */
    private fun soltarSiTermino() {
        if (cerrado || enPrimerPlano || enCamino.isNotEmpty()) return
        if (nadaQueHacer()) terminar() else soltar()
    }

    /** Todo lo que se movía pasa a «por detener», en el archivo también: si se apaga a mitad, se sigue al volver. */
    private fun marcarTodasPorDetener() {
        val l = lista ?: return
        if (l.compartidas.all { it.detener }) return
        guardar(l.compartidas.map { if (it.detener) it else it.porDetener() })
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

    /** ¿Queda alguna que mover (y no solo por detener)? */
    private fun hayActivas(): Boolean = lista?.compartidas?.any { !it.detener } == true

    private fun nadaQueHacer(): Boolean = vacia() && esperas.isEmpty()

    private fun conToken(token: String): Set<Int> = (lista?.compartidas ?: emptyList()).filter { it.token == token }.map { it.mensaje }.toSet()

    /**
     * Lo vencido sale solo, sin avisar al servidor: allí también venció (también lo que esperaba su `detener`). Y lo que iba camino
     * del servidor y nadie retomó (la app se cerró a mitad). True si quitó algo.
     */
    private fun quitarVencidas(): Boolean {
        val ahora = SystemClock.elapsedRealtime()
        val sinEsperas = esperas.values.removeAll { it.hasta <= ahora }
        canceladas.values.removeAll { it <= ahora }
        val l = lista ?: return sinEsperas
        val vencidas = l.compartidas.filter { (fines[it.mensaje] ?: 0L) <= ahora }.map { it.mensaje }.toSet()
        if (vencidas.isEmpty()) return sinEsperas
        guardarSin(vencidas)
        return true
    }

    private fun guardarSin(ids: Set<Int>) {
        val l = lista ?: return
        guardar(l.compartidas.filter { it.mensaje !in ids })
    }

    /** Deja [compartidas] como lo que hay, en el archivo también (sin ninguna, se borra), con cada `vence` al día con su fin. */
    private fun guardar(compartidas: List<Compartida>) {
        val l = lista ?: return
        val ahora = SystemClock.elapsedRealtime()
        val reloj = System.currentTimeMillis()
        val ids = compartidas.map { it.mensaje }.toSet()
        fines.keys.retainAll(ids)
        val nueva = Lista(l.url, l.version, l.agente, compartidas.map { c ->
            val fin = fines[c.mensaje]
            if (fin == null) c else c.conVence(reloj + (fin - ahora))
        })
        lista = nueva
        escribir(this, nueva)
    }

    /** Ya no queda nada: sin archivo y sin avisos, y se apaga. */
    private fun terminar() {
        archivo(this).delete()
        lista = null
        fines.clear()
        quitarPausa(this)
        apagar()
    }

    /** Se apaga SIN borrar el archivo: lo que quede sigue al abrir la app (`activas`). */
    private fun soltar() {
        apagar()
    }

    private fun apagar() {
        cerrado = true
        if (vivo === this) vivo = null
        principal.removeCallbacks(vigia)
        dejarDeEscuchar()
        salirDeLaVista()
        stopSelf()
    }

    /** Fuera del primer plano, y el aviso a mano: uno que se puso al día con `notify` se quedaría. */
    private fun salirDeLaVista() {
        enPrimerPlano = false
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(AVISO)
        } catch (e: RuntimeException) {
            // Ya no estaba.
        }
    }

    /** Un arranque que llegó a la instancia que se está apagando: se vuelve a pedir, ya para la que venga. */
    private fun repetirDespues(intent: Intent?) {
        val c = applicationContext
        val accion = intent?.action
        val deLaApp = intent?.getBooleanExtra(DE_LA_APP, false) == true
        principal.post {
            try {
                if (accion == null) arrancar(c, deLaApp) else c.startService(Intent(c, UbicacionVivoService::class.java).setAction(accion))
            } catch (e: RuntimeException) {
                // Android no lo deja ahora: sigue al abrir la app.
            }
        }
    }

    companion object {
        private const val AVISO = 7302

        /** «En pausa»: aparte del de primer plano, que Android quita con el servicio. */
        private const val AVISO_PAUSA = 7303
        private const val CANAL = "ubicacion_vivo"
        private const val ARCHIVO = "ubicacion_vivo.json"
        private const val ACCION_DETENER = "com.grupohmvenezuela.chat_ghm.DETENER_UBICACION"

        /** Desde la app, sin permiso de ubicación: manda los `detener` sin pasar al primer plano. */
        private const val ACCION_REPASAR = "com.grupohmvenezuela.chat_ghm.REPASAR_UBICACION"

        /** Lo encendió la app a la vista: así Android le da la ubicación «mientras se usa», sin «Permitir todo el tiempo». */
        private const val DE_LA_APP = "de_la_app"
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

        /** Lo que se espera a que llegue al servidor una que se acaba de mandar: la app la reintenta unos 4 minutos. */
        private const val ESPERA_MAXIMA = 6 * 60 * 1000L

        @Volatile
        private var vivo: UbicacionVivoService? = null

        /** La app está a la vista (`MainActivity`, entre onStart y onStop). */
        @Volatile
        var appALaVista = false

        /** Las que van camino del servidor, por su `cliente_uuid` (solo en memoria: si se cierra la app, nadie las reintenta). */
        private val esperas = HashMap<String, Espera>()

        /** Las que «Detener» anuló mientras iban camino del servidor, y hasta cuándo se recuerdan (reloj del arranque). */
        private val canceladas = HashMap<String, Long>()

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
                compartidas.add(
                    Compartida(
                        id, o.optInt("conv", 0), o.optString("titulo", ""), o.optInt("usuario", 0), token, o.optLong("vence", 0L),
                        o.optBoolean("detener", false),
                    ),
                )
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
                            .put("usuario", x.usuario).put("token", x.token).put("vence", x.vence).put("detener", x.detener),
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
            // Sin red, o se agotó la espera: no llegó.
            Respuesta.SIN_RESPUESTA
        }

        /**
         * Qué contestó, como lo lee la app (`Api._leer`). Lo que no viene del servidor del chat no cuenta como respuesta: el 403 del
         * anti-bots del hosting (unos 107 bytes que lo nombran), su página en HTML con cualquier código, un 5xx, o un 2xx que no es
         * el `ok` del chat. Moverla sigue igual con el siguiente punto; un `detener` así se reintenta.
         */
        private fun juzgar(codigo: Int, texto: String): Respuesta {
            val t = texto.trimStart('\uFEFF', ' ', '\t', '\n', '\r')
            if (codigo == 403 && t.lowercase(Locale.ROOT).contains("imunify360")) return Respuesta.SIN_RESPUESTA
            if (t.startsWith("<") || codigo >= 500 || codigo == 408 || codigo == 415 || codigo == 429) return Respuesta.SIN_RESPUESTA
            if (codigo == 401) return Respuesta.SIN_SESION
            // Ya terminó (409), no es suya o ya no es del chat (403), o ya no existe (404).
            if (codigo == 403 || codigo == 404 || codigo == 409 || terminada(t)) return Respuesta.TERMINADA
            if (codigo in 200..299) return if (ok(t)) Respuesta.BIEN else Respuesta.SIN_RESPUESTA
            return Respuesta.RECHAZADA
        }

        private fun terminada(t: String): Boolean = try {
            JSONObject(t).optBoolean("terminada", false)
        } catch (e: JSONException) {
            false
        }

        private fun ok(t: String): Boolean = try {
            JSONObject(t).optBoolean("ok", false)
        } catch (e: JSONException) {
            false
        }

        /** ¿Tiene la app algún permiso de ubicación? Sin ninguno no hay nada que mover. */
        fun hayPermiso(c: Context): Boolean =
            c.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                c.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

        /**
         * ¿Le daría Android la ubicación encendido de fondo? Desde Android 11 (R), solo con «Permitir todo el tiempo»: sin él, un
         * servicio de ubicación encendido de fondo no la recibe, y no falla nada (ni `startForeground` antes de Android 14, ni
         * `requestLocationUpdates`): solo no llegan puntos.
         */
        fun puedeDeFondo(c: Context): Boolean =
            hayPermiso(c) && (
                Build.VERSION.SDK_INT < Build.VERSION_CODES.R ||
                    c.checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED
                )

        /**
         * ¿Recibirá puntos este arranque? De fondo, solo con [puedeDeFondo]. Si lo pidió la app a la vista ([DE_LA_APP]), también
         * «mientras se usa». Lo que cuenta es quién lo encendió, no si ahora hay una pantalla abierta: reiniciado por el sistema,
         * Android no se la da aunque la app esté a la vista, y entonces lo vuelve a encender la app (`activas`).
         */
        private fun puedeMover(c: Context, intent: Intent?): Boolean =
            puedeDeFondo(c) || intent?.getBooleanExtra(DE_LA_APP, false) == true

        private fun crearCanal(c: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val canal = NotificationChannel(CANAL, "Ubicación en tiempo real", NotificationManager.IMPORTANCE_LOW)
            canal.setShowBadge(false)
            (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(canal)
        }

        @Suppress("DEPRECATION")
        private fun nuevoAviso(c: Context): Notification.Builder =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(c, CANAL) else Notification.Builder(c)

        private fun abrirLaApp(c: Context): PendingIntent = PendingIntent.getActivity(
            c, 0,
            Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        /** «con Ventas Maturín», o «con 3 chats». */
        private fun conQuien(chats: List<Pair<Int, String>>): String {
            val distintos = chats.map { it.first }.distinct().size
            val titulo = chats.firstOrNull()?.second?.trim() ?: ""
            return when {
                distintos > 1 -> "con $distintos chats"
                titulo.isNotEmpty() -> "con $titulo"
                else -> "con un chat"
            }
        }

        /**
         * «Tu ubicación en tiempo real está en pausa»: Android no deja moverla ahora (encendida de fondo sin «Permitir todo el
         * tiempo»), y sin esto nadie lo sabría. Tocarlo abre la app, y con ella a la vista sigue (`activas`). Se quita solo al
         * vencer la última, o al volver a compartirla.
         */
        private fun avisarPausa(c: Context, compartidas: List<Compartida>) {
            val reloj = System.currentTimeMillis()
            val pausadas = compartidas.filter { !it.detener && it.vence > reloj }
            if (pausadas.isEmpty()) return
            try {
                crearCanal(c)
                val b = nuevoAviso(c)
                    .setContentTitle("Tu ubicación en tiempo real está en pausa")
                    .setContentText("Abre GHM Chat para seguir compartiéndola ${conQuien(pausadas.map { it.conv to it.titulo })}.")
                    .setSmallIcon(R.drawable.ic_notificacion)
                    .setContentIntent(abrirLaApp(c))
                    .setAutoCancel(true)
                    .setOnlyAlertOnce(true)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    b.setTimeoutAfter((pausadas.map { it.vence }.maxOrNull() ?: reloj) - reloj)
                }
                (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(AVISO_PAUSA, b.build())
            } catch (e: RuntimeException) {
                // Sin el aviso (sin permiso de avisos): sigue igual al abrir la app.
            }
        }

        private fun quitarPausa(c: Context) {
            try {
                (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(AVISO_PAUSA)
            } catch (e: RuntimeException) {
                // Ya no estaba.
            }
        }

        /** El aviso «en pausa» con lo que hay en el archivo (el receptor, cuando no puede encenderlo de fondo). */
        fun pausar(c: Context) {
            if (hayPermiso(c)) avisarPausa(c, leer(c)?.compartidas ?: emptyList())
        }

        /**
         * Suma [mensajes] (`{mensaje, conv, titulo, restante}`: lo que le queda a cada uno según el servidor, en ms) a lo que ya se
         * comparte, con la cuenta [usuario] y su [token], y lo enciende (o lo vuelve a encender, si ya corre: con la app a la vista,
         * Android le da así la ubicación «mientras se usa»). [clave] es el `cliente_uuid` del envío: deja de esperarlo. False si no
         * quedó guardado, o si «Detener» del aviso lo anuló mientras iba camino del servidor: entonces la app la detiene allí.
         */
        fun iniciar(c: Context, url: String, token: String, version: String, agente: String, usuario: Int, mensajes: List<*>, clave: String): Boolean {
            if (clave.isNotEmpty()) {
                esperas.remove(clave)
                if (canceladas.remove(clave) != null) {
                    vivo?.alCambiar(emptySet())
                    return false
                }
            }
            val guardada = if (url.isEmpty() || token.isEmpty()) null else guardarNuevas(c, url, token, version, agente, usuario, mensajes)
            vivo?.alCambiar(guardada ?: emptySet())
            if (guardada == null) return false
            // De fondo y sin «Permitir todo el tiempo» (Android 11+, un reintento del envío que llegó con la app atrás), Android no
            // le daría la ubicación: si ya corre (la app lo encendió al mandarla, `esperar`) le basta lo de arriba; si no, queda en
            // el archivo y sigue al abrir la app.
            if (appALaVista || puedeDeFondo(c)) {
                try {
                    arrancar(c, appALaVista)
                } catch (e: RuntimeException) {
                    // Android no lo deja encender ahora: sigue al abrir la app (`activas`), como tras reiniciar el teléfono.
                }
            }
            return true
        }

        /** Escribe [mensajes] en el archivo; devuelve sus ids, o null si no quedó nada guardado. */
        private fun guardarNuevas(c: Context, url: String, token: String, version: String, agente: String, usuario: Int, mensajes: List<*>): Set<Int>? = try {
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
            val ids = nuevas.map { it.mensaje }.toSet()
            val antes = leer(c)?.compartidas ?: emptyList()
            if (nuevas.isEmpty() || !escribir(c, Lista(url, version, agente, antes.filter { it.mensaje !in ids } + nuevas))) null else ids
        } catch (e: Exception) {
            null
        }

        /**
         * La app acaba de mandar una en tiempo real y todavía va camino del servidor ([clave] es su `cliente_uuid`): el aviso sale ya,
         * con la app a la vista. Si el envío se reintenta sin red y llega con la app atrás, Android no dejaría encenderlo de fondo;
         * así ya corre, y `iniciar` solo le suma el mensaje. Si nadie la retoma, sale sola a los [ESPERA_MAXIMA]. False si Android
         * no lo dejó encender.
         */
        fun esperar(c: Context, clave: String, conv: Int, titulo: String): Boolean {
            if (clave.isEmpty()) return false
            canceladas.remove(clave)
            esperas[clave] = Espera(conv, titulo, SystemClock.elapsedRealtime() + ESPERA_MAXIMA)
            vivo?.alCambiar(emptySet())
            return try {
                arrancar(c, appALaVista)
                true
            } catch (e: RuntimeException) {
                esperas.remove(clave)
                vivo?.alCambiar(emptySet())
                false
            }
        }

        /** La app ya no la manda (no llegó, el servidor la rechazó, o ya la movía `iniciar`): deja de esperarla. */
        fun quitarEspera(clave: String) {
            val habia = esperas.remove(clave) != null
            canceladas.remove(clave)
            if (habia) vivo?.alCambiar(emptySet())
        }

        /** La app la detuvo en el servidor (o allí ya había terminado): deja de moverla, y de reintentar su `detener`. */
        fun quitar(c: Context, mensaje: Int) {
            val l = leer(c) ?: return
            if (l.compartidas.none { it.mensaje == mensaje }) return
            escribir(c, Lista(l.url, l.version, l.agente, l.compartidas.filter { it.mensaje != mensaje }))
            vivo?.alCambiar(emptySet())
        }

        /** Todo fuera, sin avisar al servidor (al salir de la sesión): borra el archivo y apaga el servicio. */
        fun parar(c: Context) {
            esperas.clear()
            canceladas.clear()
            archivo(c).delete()
            quitarPausa(c)
            vivo?.terminar()
        }

        /**
         * Lo que hay en el archivo, para la app: `{mensaje, conv, titulo, usuario, restante, detener}` (ms); `detener` = ya no se
         * mueve, espera que el servidor conteste su `detener`. Con [encender] (la app, a la vista) lo enciende aunque ya corra: si
         * Android no lo dejó tras reiniciar el teléfono, o si lo encendió de fondo y no le daba la ubicación, ahora sí. Sin permiso
         * de ubicación, en cambio, lo pone a detenerlas en el servidor.
         */
        fun activas(c: Context, encender: Boolean): List<Map<String, Any>> {
            val ahora = SystemClock.elapsedRealtime()
            val reloj = System.currentTimeMillis()
            val s = vivo
            val todas: List<Pair<Compartida, Long>> = if (s != null) {
                (s.lista?.compartidas ?: emptyList()).map { it to ((s.fines[it.mensaje] ?: ahora) - ahora) }
            } else {
                val l = leer(c)
                if (l == null) {
                    emptyList()
                } else {
                    val vigentes = l.compartidas.filter { it.vence > reloj }
                    if (vigentes.size != l.compartidas.size) escribir(c, Lista(l.url, l.version, l.agente, vigentes))
                    vigentes.map { it to (it.vence - reloj) }
                }
            }
            val quedan = todas.filter { it.second > 0L }
            val sinPermiso = !hayPermiso(c)
            if (encender && quedan.isNotEmpty()) {
                try {
                    if (sinPermiso) {
                        c.startService(Intent(c, UbicacionVivoService::class.java).setAction(ACCION_REPASAR))
                    } else {
                        arrancar(c, appALaVista)
                    }
                } catch (e: RuntimeException) {
                    // Android no lo deja ahora: se vuelve a intentar al volver a la app.
                }
            }
            return quedan.map { (x, falta) ->
                mapOf<String, Any>(
                    "mensaje" to x.mensaje, "conv" to x.conv, "titulo" to x.titulo, "usuario" to x.usuario, "restante" to falta,
                    "detener" to (x.detener || sinPermiso),
                )
            }
        }

        /** ¿Queda algo en el archivo, que mover o que detener? (al reiniciar el teléfono o actualizarse la app) */
        fun hay(c: Context): Boolean = activas(c, false).isNotEmpty()

        /** ¿Hay algo que solo espera su `detener`? Eso no necesita la ubicación: se intenta aunque Android no la dé de fondo. */
        fun hayPorDetener(c: Context): Boolean = !hayPermiso(c) || activas(c, false).any { it["detener"] == true }

        fun arrancar(c: Context, deLaApp: Boolean = false) {
            val i = Intent(c, UbicacionVivoService::class.java).putExtra(DE_LA_APP, deLaApp)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) c.startForegroundService(i) else c.startService(i)
        }
    }
}

/**
 * Tras reiniciar el teléfono o actualizarse la app, sigue con la ubicación en tiempo real que se estaba compartiendo. Desde Android
 * 11, sin «Permitir todo el tiempo», encendido así Android no le daría la ubicación (y el aviso diría que se comparte sin mandar
 * nada): no se enciende, sale el aviso «en pausa» y sigue al abrir la app. Lo que espera su `detener` sí se intenta.
 */
class UbicacionVivoArranque : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action != Intent.ACTION_BOOT_COMPLETED && i.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (!UbicacionVivoService.hay(c)) return
        if (!UbicacionVivoService.puedeDeFondo(c) && !UbicacionVivoService.hayPorDetener(c)) {
            UbicacionVivoService.pausar(c)
            return
        }
        try {
            UbicacionVivoService.arrancar(c)
        } catch (e: RuntimeException) {
            // Android no lo deja de fondo: seguirá al abrir la app.
            UbicacionVivoService.pausar(c)
        }
    }
}
