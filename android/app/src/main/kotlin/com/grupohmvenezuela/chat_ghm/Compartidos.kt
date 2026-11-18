package com.grupohmvenezuela.chat_ghm

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReferenceArray
import kotlin.math.max
import kotlin.math.min

/**
 * Lo que otra app comparte con GHM Chat (18 nov 2026: «que si estoy en la galería pueda seleccionar GHM Chat para compartir
 * y elegir el chat»). [CompartirActivity] recibe el «Compartir» de Android y se lo pasa a [MainActivity], que llama a
 * [recibir]: cada archivo se copia a la caché de la app mientras Android todavía deja leerlo, y las fotos se achican a
 * 1600 px por su lado mayor en JPEG 80 (en PNG si traen transparencia), como las de la galería del chat
 * (`MediosDelTelefono.paraEnviar`). Dart lee el estado con `ghm.chat/compartir` → `estado` y recibe cada cambio por
 * `cambio`: cada mensaje lleva el estado entero, así que perder uno no deja nada a medias.
 */
object Compartidos {
    /** La acción con que [CompartirActivity] abre [MainActivity]. */
    const val ACCION = "com.grupohmvenezuela.chat_ghm.COMPARTIR"

    /** `SEND` o `SEND_MULTIPLE`: lo que pidió la otra app. */
    const val EXTRA_ACCION = "ghm_accion_original"

    /** La categoría de los atajos de compartir (`res/xml/shortcuts.xml`). */
    const val CATEGORIA = "com.grupohmvenezuela.chat_ghm.category.COMPARTIR"

    /** El atajo que se tocó en el «Compartir» de Android (`Intent.EXTRA_SHORTCUT_ID`, de Android 10). */
    private const val EXTRA_ATAJO = "android.intent.extra.shortcut.ID"

    /** Los que se dejan de una vez (los de la galería del chat, `maximoDeUnaVez`). */
    const val MAXIMO = 500

    /** El tope de `ajax/upload` (30 MB): lo que pase de ahí no se copia, se dice. */
    private const val MAX_BYTES = 30L * 1024 * 1024

    /** Una foto se copia aunque pese más (luego se achica), pero no sin límite. */
    private const val MAX_FOTO = 200L * 1024 * 1024

    private const val LADO = 1600

    private val FOTOS = setOf("image/jpeg", "image/jpg", "image/pjpeg", "image/png", "image/webp", "image/heic", "image/heif")

    private val principal = Handler(Looper.getMainLooper())

    /** Dos a la vez: achicar es trabajo del procesador, y con más se arriesga la memoria de un teléfono sencillo. */
    private val trabajo = Executors.newFixedThreadPool(2)

    /** El número del último lote: uno nuevo (o cancelar) deja sin efecto lo que quedaba del anterior. */
    private val lotes = AtomicInteger(0)

    /** Hasta qué lote ya se usó o se descartó: no se vuelve a ofrecer aunque llegue un aviso atrasado. */
    @Volatile
    private var olvidado = 0

    @Volatile
    private var actual: Map<String, Any?>? = null

    /** Quien escucha en Dart (null mientras el motor no está). Siempre en el hilo principal. */
    var alCambiar: ((Map<String, Any?>) -> Unit)? = null

    fun estado(): Map<String, Any?>? = actual

    /** Ya se usó (o se descartó): no se vuelve a ofrecer. */
    fun olvidar(lote: Int) {
        if (lote > olvidado) olvidado = lote
        val n = actual?.get("lote") as? Int
        if (n != null && n <= olvidado) actual = null
    }

    /** «Cancelar» mientras se prepara: lo que falta ya no se copia. */
    fun cancelar(lote: Int) {
        lotes.compareAndSet(lote, lote + 1)
        olvidar(lote)
    }

    /** Las direcciones de lo compartido: un archivo (`SEND`), varios (`SEND_MULTIPLE`) y lo que traiga su `ClipData`. */
    @Suppress("DEPRECATION")
    fun urisDe(pedido: Intent): List<Uri> {
        val out = LinkedHashSet<Uri>()
        try {
            val varios: ArrayList<Uri>? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pedido.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                pedido.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
            }
            if (varios != null) {
                for (u in varios) {
                    if (u != null) out.add(u)
                }
            }
        } catch (e: Exception) {
            // Era uno solo: va abajo.
        }
        if (out.isEmpty()) {
            try {
                val uno: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    pedido.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    pedido.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                if (uno != null) out.add(uno)
            } catch (e: Exception) {
                // Una app que manda otra cosa en EXTRA_STREAM (un texto con la ruta): no se lee.
            }
        }
        val clip = pedido.clipData
        if (clip != null) {
            for (k in 0 until clip.itemCount) {
                val u = clip.getItemAt(k)?.uri
                if (u != null) out.add(u)
            }
        }
        return out.toList()
    }

    /**
     * Nunca lo de la propia app: con un `content://` de un proveedor nuestro o un `file://` de nuestra carpeta, otra app nos
     * haría leer (y mandar al chat) lo que es privado de GHM Chat.
     */
    @Suppress("DEPRECATION")
    private fun seguro(c: Context, u: Uri): Boolean {
        val esquema = (u.scheme ?: "").lowercase()
        if (esquema == "content") {
            val autoridad = u.authority ?: return false
            val duenio: String? = try {
                c.packageManager.resolveContentProvider(autoridad, 0)?.packageName
            } catch (e: Exception) {
                null
            }
            return duenio != c.packageName
        }
        if (esquema == "file") {
            val camino = u.path ?: return false
            val ruta: String = try {
                File(camino).canonicalPath
            } catch (e: Exception) {
                return false
            }
            return ruta.startsWith("/storage/") && !ruta.contains("/Android/data/") && !ruta.contains("/Android/obb/")
        }
        return false
    }

    /** Lo que llegó: se publica ya (cuántos son) y se copia en el hilo de trabajo. */
    fun recibir(contexto: Context, pedido: Intent) {
        val app = contexto.applicationContext
        val lote = lotes.incrementAndGet()
        val uris = urisDe(pedido).filter { seguro(app, it) }.take(MAXIMO)
        val texto = pedido.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.trim() ?: ""
        val asunto = pedido.getStringExtra(Intent.EXTRA_SUBJECT)?.trim() ?: ""
        val atajo = pedido.getStringExtra(EXTRA_ATAJO) ?: ""
        val tipo = pedido.type ?: ""
        val total = uris.size
        val resultados = AtomicReferenceArray<Map<String, Any?>?>(total)
        val hechos = AtomicInteger(0)

        // En el hilo principal. «listo» sale de la cuenta del momento, no de quien avisa: un aviso atrasado de un archivo
        // anterior no puede volver a decir «preparando» después del último.
        fun publicar() {
            if (lotes.get() != lote || lote <= olvidado) return
            val n = hechos.get()
            val listo = n >= total
            val archivos = ArrayList<Map<String, Any?>>()
            val grandes = ArrayList<Map<String, Any?>>()
            var fallidos = 0
            if (listo) {
                for (k in 0 until total) {
                    val r = resultados.get(k)
                    if (r == null) {
                        fallidos++
                    } else if (r["grande"] == true) {
                        grandes.add(r)
                    } else {
                        archivos.add(r)
                    }
                }
            }
            val e: Map<String, Any?> = mapOf(
                "lote" to lote,
                "total" to total,
                "hechos" to n,
                "listo" to listo,
                "texto" to texto,
                "asunto" to asunto,
                "atajo" to atajo,
                "tipo" to tipo,
                "archivos" to archivos,
                "grandes" to grandes,
                "fallidos" to fallidos,
            )
            actual = e
            alCambiar?.invoke(e)
        }

        if (total == 0) {
            publicar()
            return
        }
        publicar()
        val raiz = File(app.cacheDir, "compartido")
        val dir = File(raiz, "${System.currentTimeMillis()}_$lote")
        trabajo.execute { limpiarViejos(raiz, dir) }
        val siguiente = AtomicInteger(0)
        repeat(min(2, total)) {
            trabajo.execute {
                dir.mkdirs()
                while (lotes.get() == lote) {
                    val i = siguiente.getAndIncrement()
                    if (i >= total) break
                    val r: Map<String, Any?>? = try {
                        copiar(app, uris[i], dir, i, tipo)
                    } catch (t: Throwable) {
                        null
                    }
                    resultados.set(i, r)
                    hechos.incrementAndGet()
                    principal.post { publicar() }
                }
            }
        }
    }

    /** Lo de lotes de hace más de dos días (la caché la vacía Android, pero no siempre). */
    private fun limpiarViejos(raiz: File, menos: File) {
        try {
            val antes = System.currentTimeMillis() - 2L * 24 * 60 * 60 * 1000
            val viejos = raiz.listFiles() ?: return
            for (d in viejos) {
                if (d != menos && d.lastModified() < antes) d.deleteRecursively()
            }
        } catch (e: Exception) {
            // Se intenta la próxima vez.
        }
    }

    /** Un archivo a la caché: {ruta, nombre, mime, bytes, ancho, alto}; {grande: true} si pasa de 30 MB; null si no se leyó. */
    private fun copiar(c: Context, uri: Uri, dir: File, i: Int, tipoDelPedido: String): Map<String, Any?>? {
        val cr = c.contentResolver
        var nombre: String? = null
        var bytes = -1L
        if (uri.scheme == "content") {
            try {
                val cur = cr.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)
                if (cur != null) {
                    cur.use {
                        if (it.moveToFirst()) {
                            val iNombre = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            val iTamanio = it.getColumnIndex(OpenableColumns.SIZE)
                            if (iNombre >= 0 && !it.isNull(iNombre)) nombre = it.getString(iNombre)
                            if (iTamanio >= 0 && !it.isNull(iTamanio)) bytes = it.getLong(iTamanio)
                        }
                    }
                }
            } catch (e: Exception) {
                // Sin nombre: sale del final de la dirección.
            }
        } else {
            val f = File(uri.path ?: "")
            nombre = f.name
            bytes = f.length()
        }
        val limpio = limpiarNombre(nombre ?: uri.lastPathSegment ?: "", i)
        val delProveedor: String? = try {
            cr.getType(uri)
        } catch (e: Exception) {
            null
        }
        var mime = delProveedor ?: ""
        if (mime.isBlank() || mime == "application/octet-stream") mime = mimeDeNombre(limpio) ?: mime
        if (mime.isBlank() && tipoDelPedido.isNotBlank() && !tipoDelPedido.contains('*')) mime = tipoDelPedido
        if (mime.isBlank()) mime = "application/octet-stream"
        mime = mime.lowercase()
        val esFoto = mime in FOTOS
        if (!esFoto && bytes > MAX_BYTES) {
            return mapOf("nombre" to limpio, "mime" to mime, "bytes" to bytes, "grande" to true)
        }

        val destino = File(dir, "${i + 1}_$limpio")
        val tope = if (esFoto) MAX_FOTO else MAX_BYTES
        val copiados: Long = try {
            val entrada: InputStream = (if (uri.scheme == "content") cr.openInputStream(uri) else FileInputStream(File(uri.path ?: "")))
                ?: return null
            entrada.use { copiarConTope(it, destino, tope) }
        } catch (e: Exception) {
            destino.delete()
            return null
        }
        if (copiados < 0) {
            destino.delete()
            return mapOf("nombre" to limpio, "mime" to mime, "bytes" to max(bytes, MAX_BYTES + 1), "grande" to true)
        }
        if (esFoto) {
            val base = limpio.substringBeforeLast('.', limpio)
            val temporal = File(dir, "${i + 1}_${base}_1600.tmp")
            val medidas = achicar(destino, temporal)
            if (medidas != null) {
                val png = medidas[2] == 1
                val ext = if (png) "png" else "jpg"
                val hecho = File(dir, "${i + 1}_${base}_1600.$ext")
                if (temporal.renameTo(hecho)) {
                    destino.delete()
                    val mimeHecho = if (png) "image/png" else "image/jpeg"
                    return mapOf(
                        "ruta" to hecho.path,
                        "nombre" to "$base.$ext",
                        "mime" to mimeHecho,
                        "bytes" to hecho.length(),
                        "ancho" to medidas[0],
                        "alto" to medidas[1],
                    )
                }
            }
            temporal.delete()
        }
        return mapOf("ruta" to destino.path, "nombre" to limpio, "mime" to mime, "bytes" to destino.length())
    }

    /** Copia hasta [tope] bytes; -1 si había más (no se manda: el servidor no lo aceptaría). */
    private fun copiarConTope(entrada: InputStream, destino: File, tope: Long): Long {
        var total = 0L
        var demasiado = false
        FileOutputStream(destino).use { salida ->
            val trozo = ByteArray(64 * 1024)
            while (true) {
                val n = entrada.read(trozo)
                if (n < 0) break
                total += n
                if (total > tope) {
                    demasiado = true
                    break
                }
                salida.write(trozo, 0, n)
            }
        }
        return if (demasiado) -1L else total
    }

    /**
     * La foto a 1600 px por su lado mayor, derecha (con la orientación de su EXIF, que al volver a guardarla se pierde), en
     * JPEG 80 o, si trae transparencia, en PNG. Devuelve {ancho, alto, 1 si es PNG}; null si no se pudo (va la original).
     */
    private fun achicar(origen: File, destino: File): IntArray? {
        var leida: Bitmap? = null
        var girada: Bitmap? = null
        try {
            val medidas = BitmapFactory.Options()
            medidas.inJustDecodeBounds = true
            BitmapFactory.decodeFile(origen.path, medidas)
            val w = medidas.outWidth
            val h = medidas.outHeight
            if (w <= 0 || h <= 0) return null
            var muestra = 1
            while (max(w, h) / (muestra * 2) >= LADO) muestra *= 2
            val opciones = BitmapFactory.Options()
            opciones.inSampleSize = muestra
            val bitmap = BitmapFactory.decodeFile(origen.path, opciones) ?: return null
            leida = bitmap
            val escala = min(1f, LADO.toFloat() / max(bitmap.width, bitmap.height).toFloat())
            val matriz = Matrix()
            if (escala < 1f) matriz.postScale(escala, escala)
            when (orientacion(origen)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> matriz.postRotate(90f)
                ExifInterface.ORIENTATION_ROTATE_180 -> matriz.postRotate(180f)
                ExifInterface.ORIENTATION_ROTATE_270 -> matriz.postRotate(270f)
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matriz.postScale(-1f, 1f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> matriz.postScale(1f, -1f)
                ExifInterface.ORIENTATION_TRANSPOSE -> {
                    matriz.postRotate(90f)
                    matriz.postScale(-1f, 1f)
                }
                ExifInterface.ORIENTATION_TRANSVERSE -> {
                    matriz.postRotate(270f)
                    matriz.postScale(-1f, 1f)
                }
                else -> {}
            }
            val lista: Bitmap = if (matriz.isIdentity) bitmap else Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matriz, true)
            girada = lista
            val png = lista.hasAlpha()
            val formato = if (png) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
            var bien = false
            FileOutputStream(destino).use { salida -> bien = lista.compress(formato, 80, salida) }
            if (!bien) return null
            return intArrayOf(lista.width, lista.height, if (png) 1 else 0)
        } catch (t: Throwable) {
            // Sin memoria, o un formato que este Android no lee (HEIC antes de Android 9): va la original.
            return null
        } finally {
            val g = girada
            val l = leida
            if (g != null && g !== l) g.recycle()
            l?.recycle()
        }
    }

    private fun orientacion(f: File): Int {
        return try {
            ExifInterface(f.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        } catch (e: Exception) {
            ExifInterface.ORIENTATION_NORMAL
        }
    }

    private fun mimeDeNombre(nombre: String): String? {
        val ext = nombre.substringAfterLast('.', "").lowercase()
        if (ext.isEmpty()) return null
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
    }

    /** Sin barras ni caracteres raros, y no más de 120 letras (con su extensión). */
    private fun limpiarNombre(nombre: String, i: Int): String {
        var n = nombre.substringAfterLast('/').replace(Regex("[\\\\:*?\"<>|\\u0000-\\u001f]"), "_").trim()
        if (n.isEmpty() || n == "." || n == "..") n = "archivo_${i + 1}"
        if (n.length > 120) {
            val ext = n.substringAfterLast('.', "")
            n = if (ext.isNotEmpty() && ext.length <= 8) n.take(119 - ext.length) + "." + ext else n.take(120)
        }
        return n
    }
}
