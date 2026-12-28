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
import android.provider.Settings
import android.view.DragEvent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private var permissionResult: MethodChannel.Result? = null
    private var pendingUpdate: (() -> Unit)? = null
    private var directoryResult: MethodChannel.Result? = null
    private val folder = "${Environment.DIRECTORY_DOWNLOADS}/RengarMusic/"

    private val sourceFiles = linkedSetOf<Uri>()
    private lateinit var sourceChannel: MethodChannel

    private val dropReleases = mutableMapOf<Uri, () -> Unit>()

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT < 24) return
        window.decorView.setOnDragListener { _, event ->
            when (event.action) {
                DragEvent.ACTION_DRAG_STARTED -> event.localState == null
                DragEvent.ACTION_DROP -> {
                    val clip = event.clipData ?: return@setOnDragListener false
                    val uris = (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
                        .filter { it.scheme == "content" && it !in sourceFiles }.distinct()
                    if (uris.isEmpty()) return@setOnDragListener false
                    val grant = requestDragAndDropPermissions(event)
                    var remaining = uris.size
                    for (uri in uris) {
                        sourceFiles.add(uri)
                        dropReleases[uri] = { if (--remaining == 0) grant?.release() }
                    }
                    sourceChannel.invokeMethod("available", null)
                    true
                }
                else -> true
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receiveSource(intent)
    }

    @Suppress("DEPRECATION")
    private fun receiveSource(request: Intent) {
        val uri = when (request.action) {
            Intent.ACTION_VIEW -> request.data
            Intent.ACTION_SEND -> request.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            else -> null
        } ?: return
        if (uri.scheme != "content" || request.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        setIntent(Intent(this, MainActivity::class.java))
        if (sourceFiles.add(uri)) sourceChannel.invokeMethod("available", null)
    }

    private fun takeSource(result: MethodChannel.Result) {
        val uri = sourceFiles.firstOrNull() ?: return result.success(null)
        sourceFiles.remove(uri)
        val release = dropReleases.remove(uri)
        executor.execute {
            try {
                val column = android.provider.OpenableColumns.DISPLAY_NAME
                val name = contentResolver.query(uri, arrayOf(column), null, null, null)?.use {
                    if (it.moveToFirst()) it.getString(0) else null
                } ?: uri.lastPathSegment
                require(name?.endsWith(".js", ignoreCase = true) == true)
                val bytes = requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                    val output = java.io.ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    val limit = 4 * 1024 * 1024 + 1
                    while (output.size() < limit) {
                        val count = input.read(buffer, 0, minOf(buffer.size, limit - output.size()))
                        if (count <= 0) break
                        output.write(buffer, 0, count)
                    }
                    output.toByteArray()
                }
                result.success(bytes)
            } catch (error: Exception) {
                result.error("read_failed", error.message, null)
            } finally {
                release?.invoke()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        sourceChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rengar_music/source_files")
        sourceChannel.setMethodCallHandler { call, result ->
            if (call.method == "take") takeSource(result) else result.notImplemented()
        }
        receiveSource(intent)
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rengar_music/app_update")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersion" -> {
                        try {
                            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getPackageInfo(packageName, 0)
                            }
                            val buildNumber = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                info.longVersionCode.toString()
                            } else {
                                @Suppress("DEPRECATION")
                                info.versionCode.toString()
                            }
                            result.success(mapOf(
                                "version" to (info.versionName ?: ""),
                                "buildNumber" to buildNumber
                            ))
                        } catch (error: Exception) {
                            result.error("version_error", error.message, null)
                        }
                    }
                    "installUpdate" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("invalid_path", "安装包路径无效", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val file = File(path).canonicalFile
                            val cacheUpdates = File(cacheDir, "updates").canonicalFile
                            val filesUpdates = File(filesDir, "updates").canonicalFile
                            val inAllowedDir = file.path.startsWith("${cacheUpdates.path}${File.separator}") ||
                                file.path.startsWith("${filesUpdates.path}${File.separator}")
                            if (!file.isFile || !inAllowedDir || !file.name.endsWith(".apk", ignoreCase = true)) {
                                result.error("invalid_file", "无效的安装包文件", null)
                                return@setMethodCallHandler
                            }
                            val digest = requireNotNull(call.argument<String>("sha256")) { "缺少安装包校验信息" }
                            check(pendingUpdate == null) { "正在等待安装授权" }
                            val install = {
                                if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                                    result.success(mapOf("status" to "permission_required",
                                        "message" to "未允许此来源安装应用，请点击“安装更新”重试"))
                                } else {
                                    executor.execute {
                                        val outcome = runCatching { applicationContext.installUpdate(file, digest) }
                                        runOnUiThread {
                                            outcome.fold(
                                                { result.success(mapOf("status" to "started")) },
                                                { result.error("install_failed", it.message ?: "安装更新失败", null) }
                                            )
                                        }
                                    }
                                }
                            }
                            if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                                startActivityForResult(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")), 9016)
                                pendingUpdate = install
                            } else {
                                install()
                            }
                        } catch (error: Exception) {
                            result.error("install_failed", error.message ?: "无法启动安装程序", null)
                        }
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        val uri = url?.let { Uri.parse(it) }
                        if (uri == null || (uri.scheme != "https" && uri.scheme != "http")) {
                            result.error("invalid_url", "不支持的链接地址", null)
                            return@setMethodCallHandler
                        }
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("open_url_failed", error.message ?: "无法打开链接", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rengar_music/local_audio")
            .setMethodCallHandler { call, result ->
                executor.execute {
                    try {
                        val value = when (call.method) {
                            "list" -> listAudioDocuments(Uri.parse(call.arguments as String))
                            "copy" -> {
                                val args = call.arguments as List<*>
                                val uri = Uri.parse(args[0] as String)
                                requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                                    File(args[1] as String).outputStream().use { input.copyTo(it) }
                                }
                                null
                            }
                            else -> error("Unknown method")
                        }
                        runOnUiThread { result.success(value) }
                    } catch (error: Exception) {
                        runOnUiThread { result.error("local_audio", error.message, null) }
                    }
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
                if (call.method == "openDirectory") {
                    try {
                        openDownloadDirectory(directory)
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("open_directory", error.message ?: "无法打开下载目录", null)
                    }
                    return@setMethodCallHandler
                }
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

    private fun listAudioDocuments(tree: Uri): Map<String, String> {
        val pending = mutableListOf(DocumentsContract.getTreeDocumentId(tree))
        val visited = mutableSetOf<String>()
        val files = linkedMapOf<String, String>()
        val columns = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE)
        while (pending.isNotEmpty()) {
            val parent = pending.removeAt(pending.lastIndex)
            if (!visited.add(parent)) continue
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parent)
            requireNotNull(contentResolver.query(children, columns, null, null, null)).use { cursor ->
                while (cursor.moveToNext()) {
                    val id = cursor.getString(0) ?: continue
                    if (cursor.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) {
                        pending.add(id)
                    } else {
                        val name = cursor.getString(1) ?: continue
                        files[DocumentsContract.buildDocumentUriUsingTree(tree, id).toString()] = name
                    }
                }
            }
        }
        return files
    }

    @Deprecated("Android activity result callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 9016) {
            val install = pendingUpdate
            pendingUpdate = null
            install?.invoke()
            return
        }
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

    private fun openDownloadDirectory(directory: String?) {
        val target = if (directory != null) {
            val tree = Uri.parse(directory)
            if (DocumentsContract.isTreeUri(tree)) {
                DocumentsContract.buildDocumentUriUsingTree(
                    tree,
                    DocumentsContract.getTreeDocumentId(tree)
                )
            } else {
                tree
            }
        } else {
            val appFolder = DocumentsContract.buildDocumentUri(
                "com.android.externalstorage.documents",
                "primary:Download/RengarMusic"
            )
            if (isDirectoryDocument(appFolder)) {
                appFolder
            } else {
                DocumentsContract.buildDocumentUri(
                    "com.android.externalstorage.documents",
                    "primary:Download"
                )
            }
        }
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(target, DocumentsContract.Document.MIME_TYPE_DIR)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(intent)
    }

    private fun isDirectoryDocument(uri: Uri): Boolean = try {
        contentResolver.query(
            uri,
            arrayOf(DocumentsContract.Document.COLUMN_MIME_TYPE),
            null,
            null,
            null
        )?.use { cursor ->
            cursor.moveToFirst() &&
                cursor.getString(0) == DocumentsContract.Document.MIME_TYPE_DIR
        } ?: false
    } catch (_: Exception) {
        false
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
