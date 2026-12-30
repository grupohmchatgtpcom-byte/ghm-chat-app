package com.grupohmvenezuela.chat_ghm

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Trabajo programado con [JobScheduler] (`NETWORK_TYPE_ANY`) para vaciar automáticamente todas las colas offline
 * apenas el teléfono recupere conexión (Wi-Fi o datos móviles), incluso con la pantalla apagada en el bolsillo
 * o tras reiniciar el dispositivo.
 *
 * - Si [MainActivity] sigue viva en memoria, reutiliza su motor Flutter principal sin levantar otro motor.
 * - Si el proceso estaba cerrado, levanta un [FlutterEngine] ligero en segundo plano ejecutando `sincronizarColasEnFondo`
 *   y lo destruye al terminar.
 */
class SincronizarColasJobService : JobService() {

    private val handler = Handler(Looper.getMainLooper())
    private var motorEnFondo: FlutterEngine? = null
    private var terminado = false
    private var vigilante: Runnable? = null

    override fun onStartJob(params: JobParameters?): Boolean {
        terminado = false
        val tope = Runnable { finalizar(params, reintentar = true) }
        vigilante = tope
        handler.postDelayed(tope, TOPE_EJECUCION_MS)

        val enVivo = alPedirSincronizarEnVivo
        if (enVivo != null) {
            try {
                enVivo { reintentar ->
                    handler.post { finalizar(params, reintentar) }
                }
                return true
            } catch (_: Exception) {
                // Si el motor principal acababa de cerrarse, cae al motor de segundo plano.
            }
        }

        return try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)

            val motor = FlutterEngine(applicationContext)
            motorEnFondo = motor
            MethodChannel(motor.dartExecutor.binaryMessenger, CANAL_JOB)
                .setMethodCallHandler { llamada, resultado ->
                    if (llamada.method == "listo") {
                        val reintentar = llamada.argument<Boolean>("reintentar") == true
                        resultado.success(null)
                        finalizar(params, reintentar)
                    } else {
                        resultado.notImplemented()
                    }
                }

            val entrada = DartExecutor.DartEntrypoint(
                loader.findAppBundlePath(),
                "sincronizarColasEnFondo",
            )
            motor.dartExecutor.executeDartEntrypoint(entrada)
            true
        } catch (_: Exception) {
            limpiarMotor()
            vigilante?.let { handler.removeCallbacks(it) }
            vigilante = null
            false
        }
    }

    override fun onStopJob(params: JobParameters?): Boolean {
        terminado = true
        vigilante?.let { handler.removeCallbacks(it) }
        vigilante = null
        limpiarMotor()
        // Si Android cortó el trabajo porque se volvió a ir la señal a mitad, pide reprogramarlo.
        return true
    }

    override fun onDestroy() {
        vigilante?.let { handler.removeCallbacks(it) }
        vigilante = null
        limpiarMotor()
        super.onDestroy()
    }

    private fun finalizar(params: JobParameters?, reintentar: Boolean) {
        if (terminado) return
        terminado = true
        vigilante?.let { handler.removeCallbacks(it) }
        vigilante = null
        limpiarMotor()
        if (params != null) {
            try {
                jobFinished(params, reintentar)
            } catch (_: Exception) {
            }
        }
    }

    private fun limpiarMotor() {
        val m = motorEnFondo ?: return
        motorEnFondo = null
        try {
            m.destroy()
        } catch (_: Exception) {
        }
    }

    companion object {
        private const val JOB_ID = 4731
        private const val CANAL_JOB = "ghm.chat/job_colas"
        private const val TOPE_EJECUCION_MS = 45_000L

        @Volatile
        var alPedirSincronizarEnVivo: (((Boolean) -> Unit) -> Unit)? = null

        fun programar(ctx: Context, hayPendientes: Boolean) {
            val js = ctx.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
            if (!hayPendientes) {
                try {
                    js.cancel(JOB_ID)
                } catch (_: Exception) {
                }
                return
            }
            try {
                if (js.allPendingJobs.any { it.id == JOB_ID }) return
            } catch (_: Exception) {
            }

            val comp = ComponentName(ctx, SincronizarColasJobService::class.java)
            try {
                val info = JobInfo.Builder(JOB_ID, comp)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setBackoffCriteria(15_000L, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
                    .setPersisted(true)
                    .build()
                js.schedule(info)
            } catch (_: Exception) {
                try {
                    val infoSinPersistir = JobInfo.Builder(JOB_ID, comp)
                        .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                        .setBackoffCriteria(15_000L, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
                        .build()
                    js.schedule(infoSinPersistir)
                } catch (_: Exception) {
                }
            }
        }
    }
}
