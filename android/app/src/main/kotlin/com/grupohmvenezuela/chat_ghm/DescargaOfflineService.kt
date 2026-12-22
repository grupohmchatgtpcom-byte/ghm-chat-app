package com.grupohmvenezuela.chat_ghm

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import java.util.Calendar

/**
 * Servicio en primer plano para la descarga de material sin conexión (estilo copia de seguridad de WhatsApp).
 * Mantiene el proceso, la CPU y el radio Wi-Fi despiertos aunque el usuario minimice GHM Chat o apague la pantalla,
 * mostrando una notificación silenciosa con barra de progreso y el botón «Detener».
 */
class DescargaOfflineService : Service() {

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var tituloActual = "Descargando material sin conexión"
    private var detalleActual = "Preparando datos…"
    private var porcentajeActual = -1
    private var ultimaNotificacionMs = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACCION_DETENER) {
            alPedirDetener?.invoke()
            detenerInterno()
            return START_NOT_STICKY
        }
        if (intent?.action == ACCION_TERMINAR) {
            detenerInterno()
            return START_NOT_STICKY
        }

        val nuevoTitulo = intent?.getStringExtra(EXTRA_TITULO)
        val nuevoDetalle = intent?.getStringExtra(EXTRA_DETALLE)
        if (!nuevoTitulo.isNullOrBlank()) tituloActual = nuevoTitulo
        if (!nuevoDetalle.isNullOrBlank()) detalleActual = nuevoDetalle
        if (intent != null && intent.hasExtra(EXTRA_PORCENTAJE)) {
            porcentajeActual = intent.getIntExtra(EXTRA_PORCENTAJE, -1)
        }

        val yaEstaba = activa
        if (!yaEstaba) {
            if (!ponerEnPrimerPlano()) {
                detenerInterno()
                return START_NOT_STICKY
            }
            activa = true
            adquirirCandados()
            ultimaNotificacionMs = SystemClock.elapsedRealtime()
        } else {
            val ahora = SystemClock.elapsedRealtime()
            // Evitar saturar NotificationManager si llegan actualizaciones muy seguidas.
            if (ahora - ultimaNotificacionMs >= 400L || porcentajeActual >= 100) {
                ultimaNotificacionMs = ahora
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                nm?.notify(ID_AVISO, construirAviso())
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        activa = false
        soltarCandados()
        super.onDestroy()
    }

    private fun ponerEnPrimerPlano(): Boolean = try {
        asegurarCanal()
        val notif = construirAviso()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(ID_AVISO, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(ID_AVISO, notif)
        }
        true
    } catch (_: Exception) {
        false
    }

    private fun asegurarCanal() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (nm.getNotificationChannel(CANAL) != null) return
        val canal = NotificationChannel(CANAL, "Descarga sin conexión", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Progreso al preparar material para trabajar sin internet"
            setShowBadge(false)
        }
        nm.createNotificationChannel(canal)
    }

    @Suppress("DEPRECATION")
    private fun construirAviso(): Notification {
        val abrirIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val detenerIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, DescargaOfflineService::class.java).setAction(ACCION_DETENER),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CANAL)
        } else {
            Notification.Builder(this)
        }
        val pct = porcentajeActual
        val tituloConPct = if (pct in 0..100) "$tituloActual ($pct%)" else tituloActual
        builder
            .setContentTitle(tituloConPct)
            .setContentText(detalleActual)
            .setSmallIcon(R.drawable.ic_notificacion)
            .setContentIntent(abrirIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(100, pct.coerceIn(0, 100), pct < 0)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val accion = Notification.Action.Builder(null, "Detener", detenerIntent).build()
            builder.addAction(accion)
        } else {
            builder.addAction(0, "Detener", detenerIntent)
        }
        return builder.build()
    }

    @Suppress("DEPRECATION")
    private fun adquirirCandados() {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ghm:descarga_offline")?.apply {
                    setReferenceCounted(false)
                    acquire(TOPE_CANDADO_MS)
                }
            }
        } catch (_: Exception) {
        }
        try {
            if (wifiLock == null) {
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                val modo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                } else {
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF
                }
                wifiLock = wm?.createWifiLock(modo, "ghm:wifi_offline")?.apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun soltarCandados() {
        try {
            wakeLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {
        }
        wakeLock = null
        try {
            wifiLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {
        }
        wifiLock = null
    }

    private fun detenerInterno() {
        activa = false
        soltarCandados()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
        stopSelf()
    }

    companion object {
        private const val CANAL = "descarga_offline"
        private const val ID_AVISO = 4729
        private const val TOPE_CANDADO_MS = 45L * 60L * 1000L

        private const val ACCION_PROGRESO = "com.grupohmvenezuela.chat_ghm.OFFLINE_PROGRESO"
        private const val ACCION_TERMINAR = "com.grupohmvenezuela.chat_ghm.OFFLINE_TERMINAR"
        private const val ACCION_DETENER = "com.grupohmvenezuela.chat_ghm.OFFLINE_DETENER"

        private const val EXTRA_TITULO = "titulo"
        private const val EXTRA_DETALLE = "detalle"
        private const val EXTRA_PORCENTAJE = "porcentaje"

        @Volatile
        var activa: Boolean = false
            private set

        @Volatile
        var alPedirDetener: (() -> Unit)? = null

        @Volatile
        var alDispararHorario: (() -> Unit)? = null

        private const val ACCION_ALARMA_HORARIO = "com.grupohmvenezuela.chat_ghm.OFFLINE_HORARIO_AUTO"
        private const val REQ_ALARMA_HORARIO = 4730
        private const val PREFS_OFFLINE = "ghm_offline_prefs"
        private const val PREF_DESFASE_MIN = "desfase_min"

        /**
         * Programa en AlarmManager el próximo turno automático (1:00 a. m. o 12:00 p. m.) con desfase escalonado
         * de 0..12 min por usuario para no concentrar peticiones simultáneas en el servidor.
         */
        fun programarProximaAlarma(ctx: Context, activar: Boolean, desfaseMin: Int? = null) {
            val prefs = ctx.getSharedPreferences(PREFS_OFFLINE, Context.MODE_PRIVATE)
            if (desfaseMin != null) {
                prefs.edit().putInt(PREF_DESFASE_MIN, desfaseMin.coerceIn(0, 12)).apply()
            }
            val minutoEfectivo = (desfaseMin ?: prefs.getInt(PREF_DESFASE_MIN, 0)).coerceIn(0, 12)

            val am = ctx.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val pi = PendingIntent.getBroadcast(
                ctx,
                REQ_ALARMA_HORARIO,
                Intent(ctx, DescargaOfflineHorarioReceiver::class.java).setAction(ACCION_ALARMA_HORARIO),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            am.cancel(pi)
            if (!activar) return

            val ahora = Calendar.getInstance()
            val candidatos = listOf(1, 12).map { hora ->
                Calendar.getInstance().apply {
                    set(Calendar.HOUR_OF_DAY, hora)
                    set(Calendar.MINUTE, minutoEfectivo)
                    set(Calendar.SECOND, 5 + (minutoEfectivo * 3))
                    set(Calendar.MILLISECOND, 0)
                    if (!after(ahora)) add(Calendar.DAY_OF_YEAR, 1)
                }
            }
            val proximo = candidatos.minByOrNull { it.timeInMillis } ?: return
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, proximo.timeInMillis, pi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, proximo.timeInMillis, pi)
                }
            } catch (_: Exception) {
            }
        }

        fun iniciarOActualizar(
            ctx: Context,
            titulo: String?,
            detalle: String?,
            porcentaje: Int,
            arrancarSiNoCorre: Boolean,
        ) {
            if (!activa && !arrancarSiNoCorre) return
            val i = Intent(ctx, DescargaOfflineService::class.java).apply {
                action = ACCION_PROGRESO
                if (!titulo.isNullOrBlank()) putExtra(EXTRA_TITULO, titulo)
                if (!detalle.isNullOrBlank()) putExtra(EXTRA_DETALLE, detalle)
                putExtra(EXTRA_PORCENTAJE, porcentaje)
            }
            try {
                if (!activa && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    ctx.startForegroundService(i)
                } else {
                    ctx.startService(i)
                }
            } catch (_: Exception) {
                // Si Android 12+ rechaza iniciar en fondo, Dart igual sigue mientras el proceso viva.
            }
        }

        fun terminar(ctx: Context) {
            if (!activa) return
            try {
                ctx.stopService(Intent(ctx, DescargaOfflineService::class.java))
            } catch (_: Exception) {
            }
        }
    }
}

/** Receptor silencioso que despierta el sincronizador a la 1:00 a. m. y 12:00 p. m. cuando la app está en memoria. */
class DescargaOfflineHorarioReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        DescargaOfflineService.programarProximaAlarma(context, true)
        DescargaOfflineService.alDispararHorario?.invoke()
    }
}
