package com.RengarJS.RengarMusic

import android.Manifest
import android.content.ContentValues
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.DocumentsContract
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private var permissionResult: MethodChannel.Result? = null
    private var directoryResult: MethodChannel.Result? = null
    private val folder = "${Environment.DIRECTORY_DOWNLOADS}/RengarMusic/"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rengar_music/device_info")
            .setMethodCallHandler { call, result ->
                if (call.method != "getInfo") {
                    result.notImplemented()
                } else {
                    val type = if (packageManager.hasSystemFeature("android.hardware.type.pc")) "pc" else "unknown"
                    result.success(mapOf(
                        "type" to type,
                        "model" to Build.MODEL,
                        "smallestWidthDp" to resources.configuration.smallestScreenWidthDp
                    ))
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rengar_music/download_storage")
            .setMethodCallHandler { call, result ->
                if (call.method == "chooseDirectory") {
                    if (directoryResult != null) {
                        result.error("busy", "正在选择目录", null)
                    } else {
                        directoryResult = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                            )
                            startActivityForResult(intent, 9015)
                        } catch (error: Exception) {
                            directoryResult = null
                            result.error("directory_picker", error.message, null)
                        }
                    }
                    return@setMethodCallHandler
                }
                val directory = call.argument<String>("directory")
                if (call.method == "hasAccess") {
                    if (directory != null) {
                        val uri = Uri.parse(directory)
                        result.success(contentResolver.persistedUriPermissions.any {
                            it.uri == uri && it.isReadPermission && it.isWritePermission
                        })
                        return@setMethodCallHandler
                    }
                    result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ||
                        checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED)
                    return@setMethodCallHandler
                }
                if (call.method == "ensureAccess") {
                    if (directory != null) {
                        val uri = Uri.parse(directory)
                        result.success(contentResolver.persistedUriPermissions.any {
                            it.uri == uri && it.isReadPermission && it.isWritePermission
                        })
                        return@setMethodCallHandler
                    }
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
                if (name == null || name.startsWith(".") || name.toByteArray(Charsets.UTF_8).size > 220 ||
                    !name.matches(Regex("""[^<>:"/\\|?*\x00-\x1F\x7F-\x9F]+\.(?:[a-z0-9]+|lyrics\.json)"""))) {
                    result.error("invalid_name", "无效的文件名", null)
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                executor.execute {
                    try {
                        val value: Any? = when (call.method) {
                            "exists" -> find(name, directory) != null
                            "read" -> {
                                val source = find(name, directory)
                                if (source == null || path == null) false else {
                                    openInput(source).use { input -> File(path).outputStream().use { input.copyTo(it) } }
                                    true
                                }
                            }
                            "write" -> {
                                requireNotNull(path)
                                write(name, File(path), directory)
                                true
                            }
                            "delete" -> { find(name, directory)?.let { delete(it) }; true }
                            else -> throw IllegalArgumentException("Unknown method")
                        }
                        Handler(Looper.getMainLooper()).post { result.success(value) }
                    } catch (error: Exception) {
                        Handler(Looper.getMainLooper()).post { result.error("storage_error", error.message, null) }
                    }
                }
            }
    }

    @Deprecated("Android activity result callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 9015) return
        val result = directoryResult ?: return
        directoryResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            result.success(uri.toString())
        } catch (error: Exception) {
            result.error("directory_access", error.message, null)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 9014) {
            permissionResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permissionResult = null
        }
    }

    private fun find(name: String, directory: String?): Uri? {
        if (directory != null) {
            val tree = Uri.parse(directory)
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
            contentResolver.query(children, arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use {
                while (it.moveToNext()) {
                    if (it.getString(1) == name) return DocumentsContract.buildDocumentUriUsingTree(tree, it.getString(0))
                }
            }
            return null
        }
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
        else if (DocumentsContract.isDocumentUri(this, uri)) DocumentsContract.deleteDocument(contentResolver, uri)
        else contentResolver.delete(uri, null, null)
    }

    private fun mimeType(name: String) = when {
        name.endsWith(".json") -> "application/json"
        name.endsWith(".mp3") -> "audio/mpeg"
        name.endsWith(".flac") -> "audio/flac"
        name.endsWith(".m4a") -> "audio/mp4"
        name.endsWith(".ogg") -> "audio/ogg"
        name.endsWith(".wav") -> "audio/wav"
        name.endsWith(".aac") -> "audio/aac"
        name.endsWith(".opus") -> "audio/opus"
        else -> "application/octet-stream"
    }

    private fun write(name: String, source: File, directory: String?) {
        if (directory != null) {
            val tree = Uri.parse(directory)
            val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
            check(find(name, directory) == null) { "文件已存在" }
            val target = requireNotNull(DocumentsContract.createDocument(contentResolver, parent, mimeType(name), name))
            try {
                val actualName = contentResolver.query(target, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) it.getString(0) else null
                }
                check(actualName == name) { "无法使用指定的文件名" }
                source.inputStream().use { input -> requireNotNull(contentResolver.openOutputStream(target, "wt")).use { input.copyTo(it) } }
            } catch (error: Exception) {
                DocumentsContract.deleteDocument(contentResolver, target)
                throw error
            }
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "RengarMusic")
            check(dir.mkdirs() || dir.isDirectory)
            val target = File(dir, name)
            check(target.createNewFile()) { "文件已存在" }
            try {
                source.inputStream().use { input -> target.outputStream().use { input.copyTo(it) } }
            } catch (error: Exception) {
                target.delete()
                throw error
            }
            return
        }
        check(find(name, null) == null) { "文件已存在" }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType(name))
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
