package com.example.rengar_music

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private var permissionResult: MethodChannel.Result? = null
    private val folder = "${Environment.DIRECTORY_DOWNLOADS}/RengarMusic/"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rengar_music/download_storage")
            .setMethodCallHandler { call, result ->
                if (call.method == "hasAccess") {
                    result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ||
                        checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED)
                    return@setMethodCallHandler
                }
                if (call.method == "ensureAccess") {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ||
                        checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED) {
                        result.success(true)
                    } else if (permissionResult != null) {
                        result.error("busy", "正在等待存储权限", null)
                    } else {
                        permissionResult = result
                        requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 9014)
                    }
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")
                if (name == null || !name.matches(Regex("[0-9]+\\.(?:[a-z0-9]+|lyrics\\.json)"))) {
                    result.error("invalid_name", "无效的文件名", null)
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                executor.execute {
                    try {
                        val value: Any? = when (call.method) {
                            "exists" -> find(name) != null
                            "read" -> {
                                val source = find(name)
                                if (source == null || path == null) false else {
                                    openInput(source).use { input -> File(path).outputStream().use { input.copyTo(it) } }
                                    true
                                }
                            }
                            "write" -> {
                                requireNotNull(path)
                                write(name, File(path))
                                true
                            }
                            "delete" -> { find(name)?.let { delete(it) }; true }
                            else -> throw IllegalArgumentException("Unknown method")
                        }
                        Handler(Looper.getMainLooper()).post { result.success(value) }
                    } catch (error: Exception) {
                        Handler(Looper.getMainLooper()).post { result.error("storage_error", error.message, null) }
                    }
                }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 9014) {
            permissionResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permissionResult = null
        }
    }

    private fun find(name: String): Uri? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            val file = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "RengarMusic/$name")
            return if (file.isFile) Uri.fromFile(file) else null
        }
        val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val selection = "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?"
        contentResolver.query(collection, arrayOf(MediaStore.MediaColumns._ID), selection, arrayOf(name, folder), null)?.use {
            if (it.moveToFirst()) return Uri.withAppendedPath(collection, it.getLong(0).toString())
        }
        return null
    }

    private fun openInput(uri: Uri) = if (uri.scheme == "file") File(requireNotNull(uri.path)).inputStream()
        else requireNotNull(contentResolver.openInputStream(uri))

    private fun delete(uri: Uri) {
        if (uri.scheme == "file") File(requireNotNull(uri.path)).delete()
        else contentResolver.delete(uri, null, null)
    }

    private fun write(name: String, source: File) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "RengarMusic")
            check(dir.mkdirs() || dir.isDirectory)
            source.inputStream().use { input -> File(dir, name).outputStream().use { input.copyTo(it) } }
            return
        }
        val existing = find(name)
        if (existing != null) {
            source.inputStream().use { input -> requireNotNull(contentResolver.openOutputStream(existing, "wt")).use { input.copyTo(it) } }
            return
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
            put(MediaStore.MediaColumns.MIME_TYPE, when {
                name.endsWith(".json") -> "application/json"
                name.endsWith(".mp3") -> "audio/mpeg"
                name.endsWith(".flac") -> "audio/flac"
                name.endsWith(".m4a") -> "audio/mp4"
                name.endsWith(".ogg") -> "audio/ogg"
                name.endsWith(".wav") -> "audio/wav"
                else -> "application/octet-stream"
            })
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = requireNotNull(contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
        try {
            source.inputStream().use { input -> requireNotNull(contentResolver.openOutputStream(uri)).use { input.copyTo(it) } }
            contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (error: Exception) {
            contentResolver.delete(uri, null, null)
            throw error
        }
    }
}
