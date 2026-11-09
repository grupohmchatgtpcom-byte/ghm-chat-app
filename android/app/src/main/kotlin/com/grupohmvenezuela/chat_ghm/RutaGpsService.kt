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
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * El GPS de una ruta en curso (6 nov 2026): manda por dónde va el chofer aunque cierre la app. Va aquí, en Kotlin, porque lo de
 * Flutter muere con la app: antes el carro se quedaba quieto en el mapa y parecía que seguía ahí.
 *
 * Android solo lo deja con el aviso fijo a la vista. Se apaga solo cuando el servidor dice que al chofer no le queda ninguna ruta
 * en curso (`sigue`), o cuando el token ya no vale. Un rechazo del anti-bots del hosting (403, o una página en HTML) no lo apaga:
 * es por la red en que está el teléfono, y con el siguiente punto se vuelve a intentar.
 *
 * Adónde mandar queda en un archivo fuera de las copias de seguridad, para seguir tras reiniciar el teléfono.
 */
class RutaGpsService : Service() {
    private class Destino(val url: String, val token: String, val version: String, val agente: String)

    private val principal = Handler(Looper.getMainLooper())
    private val red = Executors.newSingleThreadExecutor()
    private val enviando = AtomicBoolean(false)
    private var destino: Destino? = null
    private var candado: PowerManager.WakeLock? = null
    private var escuchando = false
    private var ultimoEnvio = 0L

    /** El último punto que se mandó: sin moverse, no hace falta mandar otro (9 nov 2026). */
    private var ultimoPunto: Location? = null
    private var ultimoGps = -GPS_RECIENTE

    // Hay que escribirlos todos: hasta Android 10 no traen cuerpo, y faltando uno la app se cae al apagar el GPS.
    private val oyente = object : LocationListener {
        override fun onLocationChanged(punto: Location) = alMoverse(punto)
        override fun onProviderEnabled(proveedor: String) {}
        override fun onProviderDisabled(proveedor: String) {}

        @Deprecated("Lo llama Android 9 y anteriores")
        override fun onStatusChanged(proveedor: String?, estado: Int, datos: Bundle?) {
        }
    }

    // Sin puntos no hay quien pregunte si la ruta sigue: se quedaría encendido de más.
    private val vigia = object : Runnable {
        override fun run() {
            if (SystemClock.elapsedRealtime() - ultimoEnvio >= PREGUNTAR) preguntar()
            principal.postDelayed(this, PREGUNTAR)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Primero el aviso, aunque luego no haya nada que hacer: Android cierra la app si no sale en 5 segundos.
        if (!aLaVista()) {
            stopSelf()
            return START_NOT_STICKY
        }
        destino = leer(this)
        if (destino == null || !escuchar()) {
            terminar()
            return START_NOT_STICKY
        }
        vivo = this
        if (candado == null) {
            candado = (getSystemService(Context.POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ghm:ruta")
                .apply { acquire(TOPE_CANDADO) }
            principal.postDelayed(vigia, PREGUNTAR)
        }
        return START_STICKY
    }

    override fun onDestroy() {
        vivo = null
        principal.removeCallbacks(vigia)
        (getSystemService(Context.LOCATION_SERVICE) as LocationManager).removeUpdates(oyente)
        candado?.let { if (it.isHeld) it.release() }
        candado = null
        red.shutdown()
        super.onDestroy()
    }

    private fun aLaVista(): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val canal = NotificationChannel(CANAL, "Ruta en curso", NotificationManager.IMPORTANCE_LOW)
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
        // Sin permiso de ubicación, o arrancado de fondo sin «Permitir todo el tiempo».
        false
    }

    private fun aviso(): Notification {
        val abrir = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return constructor()
            .setContentTitle("Ruta en curso")
            .setContentText("GHM Chat enseña por dónde vas mientras haces la ruta.")
            .setSmallIcon(R.drawable.ic_notificacion)
            .setContentIntent(abrir)
            .setOngoing(true)
            .build()
    }

    @Suppress("DEPRECATION")
    private fun constructor(): Notification.Builder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CANAL) else Notification.Builder(this)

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

    private fun alMoverse(punto: Location) {
        if (punto.hasAccuracy() && punto.accuracy > PRECISION) return
        val ahora = SystemClock.elapsedRealtime()
        if (punto.provider == LocationManager.GPS_PROVIDER) {
            ultimoGps = ahora
        } else if (ahora - ultimoGps < GPS_RECIENTE) {
            return
        }
        // Medio segundo de holgura: el GPS no llega exacto, y por unos milisegundos se perdería un punto de cada dos.
        if (ahora - ultimoEnvio < CADA_CUANTO - 500) return
        // Quieto (menos de MOVIMIENTO desde el último), uno cada QUIETO: una sola ruta mandó 2.611 posiciones el 9 nov 2026.
        val antes = ultimoPunto
        if (antes != null && punto.distanceTo(antes) < MOVIMIENTO && ahora - ultimoEnvio < QUIETO) return
        ultimoEnvio = ahora
        ultimoPunto = punto
        var campos = "lat=${punto.latitude}&lng=${punto.longitude}"
        // Parado, el rumbo del GPS no vale: el mapa se queda con el que traía.
        if (punto.hasBearing() && punto.hasSpeed() && punto.speed > 1f) {
            campos += "&rumbo=" + URLEncoder.encode(punto.bearing.toString(), "UTF-8")
        }
        mandar(campos)
    }

    /** Sin punto: solo pregunta si la ruta sigue. */
    private fun preguntar() {
        ultimoEnvio = SystemClock.elapsedRealtime()
        mandar("")
    }

    private fun mandar(campos: String) {
        val d = destino ?: return
        if (!enviando.compareAndSet(false, true)) return
        red.execute {
            try {
                val c = URL(d.url).openConnection() as HttpURLConnection
                c.requestMethod = "POST"
                c.connectTimeout = ESPERA
                c.readTimeout = ESPERA
                c.doOutput = true
                c.setRequestProperty("Accept", "application/json")
                c.setRequestProperty("X-Requested-With", "XMLHttpRequest")
                c.setRequestProperty("X-App-Version", d.version)
                c.setRequestProperty("Authorization", "Bearer ${d.token}")
                c.setRequestProperty("User-Agent", d.agente)
                c.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
                c.outputStream.use { it.write(campos.toByteArray()) }
                val codigo = c.responseCode
                val cuerpo = if (codigo in 200..299) c.inputStream.bufferedReader().use { it.readText() } else ""
                c.disconnect()
                if (codigo == 401 || codigo == 404 || !sigue(cuerpo)) principal.post { terminar() }
            } catch (e: Exception) {
                // Sin red: con el siguiente punto se vuelve a intentar.
            } finally {
                enviando.set(false)
            }
        }
    }

    private fun sigue(cuerpo: String): Boolean = try {
        JSONObject(cuerpo).optBoolean("sigue", true)
    } catch (e: JSONException) {
        true
    }

    private fun terminar() {
        archivo(this).delete()
        stopSelf()
    }

    companion object {
        private const val AVISO = 7301
        private const val CANAL = "ruta_gps"
        private const val ARCHIVO = "ruta_gps.json"
        /**
         * Como mucho un punto cada 15 s (antes 5): el servidor se cayó el 9 nov 2026 con el ruido de las peticiones, y con 15 s
         * el carro se sigue viendo avanzar en el mapa en vivo (el usuario lo quiso así, no 30).
         */
        private const val CADA_CUANTO = 15_000L
        private const val MOVIMIENTO = 25f
        private const val QUIETO = 120_000L
        private const val PRECISION = 500f
        private const val GPS_RECIENTE = 30_000L
        private const val PREGUNTAR = 120_000L
        private const val ESPERA = 15_000
        private const val TOPE_CANDADO = 16 * 60 * 60 * 1000L

        @Volatile
        private var vivo: RutaGpsService? = null

        private fun archivo(c: Context) = File(c.noBackupFilesDir, ARCHIVO)

        private fun leer(c: Context): Destino? = try {
            val j = JSONObject(archivo(c).readText())
            Destino(j.getString("url"), j.getString("token"), j.getString("version"), j.getString("agente"))
        } catch (e: Exception) {
            null
        }

        fun hayRuta(c: Context) = archivo(c).exists()

        /** Deja dicho adónde mandar y arranca. Si ya corre, sigue con el destino nuevo. */
        fun iniciar(c: Context, url: String, token: String, version: String, agente: String): Boolean = try {
            archivo(c).writeText(JSONObject().put("url", url).put("token", token).put("version", version).put("agente", agente).toString())
            arrancar(c)
            true
        } catch (e: Exception) {
            false
        }

        fun arrancar(c: Context) {
            val i = Intent(c, RutaGpsService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) c.startForegroundService(i) else c.startService(i)
        }

        /** Una ruta terminó: el servidor dice si le queda otra. */
        fun comprobar() {
            vivo?.preguntar()
        }
    }
}

/** Tras reiniciar el teléfono o actualizarse la app, sigue con la ruta que llevaba. */
class RutaGpsArranque : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action != Intent.ACTION_BOOT_COMPLETED && i.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (!RutaGpsService.hayRuta(c)) return
        try {
            RutaGpsService.arrancar(c)
        } catch (e: RuntimeException) {
            // Android no lo deja de fondo: seguirá cuando abra la ruta.
        }
    }
}
