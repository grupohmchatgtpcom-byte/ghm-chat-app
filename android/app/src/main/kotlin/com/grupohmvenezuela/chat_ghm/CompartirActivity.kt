package com.grupohmvenezuela.chat_ghm

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.os.Bundle

/**
 * La puerta del «Compartir» de Android (18 nov 2026): la galería, el gestor de archivos o la música mandan aquí (con un
 * archivo, varios o un texto) y, si se tocó un chat reciente del «Compartir», su atajo (`conv_N`). No se ve ni guarda nada:
 * le pasa lo recibido a [MainActivity] con el permiso de leer cada archivo y se cierra. Así GHM Chat abre en su propia
 * tarea, la de siempre, y no una segunda copia de la app metida dentro de la galería.
 */
class CompartirActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val recibido: Intent? = intent
        val accion = recibido?.action
        if (recibido != null && (accion == Intent.ACTION_SEND || accion == Intent.ACTION_SEND_MULTIPLE)) {
            try {
                startActivity(reenvio(recibido, conPermiso = true))
            } catch (e: Exception) {
                // Un archivo que la otra app no dejó leer: sin él, al menos el texto y el chat del atajo.
                try {
                    startActivity(reenvio(recibido, conPermiso = false))
                } catch (e2: Exception) {
                    // Nada que hacer: mejor no cerrar la app de quien comparte.
                }
            }
        }
        finish()
    }

    private fun reenvio(recibido: Intent, conPermiso: Boolean): Intent {
        val r = Intent(recibido)
        r.setClass(this, MainActivity::class.java)
        r.putExtra(Compartidos.EXTRA_ACCION, recibido.action ?: "")
        r.action = Compartidos.ACCION
        if (conPermiso) {
            val uris = Compartidos.urisDe(recibido)
            if (uris.isNotEmpty()) {
                val clip = ClipData.newRawUri("", uris[0])
                for (k in 1 until uris.size) clip.addItem(ClipData.Item(uris[k]))
                r.clipData = clip
            }
            r.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_GRANT_READ_URI_PERMISSION
        } else {
            r.clipData = null
            r.removeExtra(Intent.EXTRA_STREAM)
            r.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return r
    }
}
