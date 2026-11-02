package es.ugr.healthytracker.healthy_tracker

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File
import java.io.IOException

/**
 * Copia archivos de la app a Descargas/healthy_tracker, que se ve al conectar
 * el móvil al ordenador por cable (modo «Transferencia de archivos»).
 */
object Downloads {
    private const val FOLDER = "healthy_tracker"

    /** Copia [source] como [name] y devuelve dónde ha quedado. */
    fun save(context: Context, source: File, name: String, mime: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            // Antes de Android 10, Descargas pide un permiso: la carpeta de
            // la app en el almacenamiento compartido también se ve por cable.
            val dir = File(context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), FOLDER)
            if (!dir.isDirectory && !dir.mkdirs()) throw IOException("No se pudo crear $dir")
            val target = File(dir, name)
            source.copyTo(target, overwrite = true)
            return target.absolutePath
        }
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/$FOLDER")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("Android no ha creado $name en Descargas")
        try {
            val out = resolver.openOutputStream(uri) ?: throw IOException("No se puede escribir $name")
            out.use { stream -> source.inputStream().use { it.copyTo(stream) } }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        // Si ya había uno con ese nombre, Android le añade un número.
        val saved = resolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        } ?: name
        return "${Environment.DIRECTORY_DOWNLOADS}/$FOLDER/$saved"
    }
}
