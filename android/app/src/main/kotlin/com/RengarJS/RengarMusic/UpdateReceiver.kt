package com.RengarJS.RengarMusic

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.os.Build
import android.widget.Toast
import androidx.core.content.pm.PackageInfoCompat
import java.io.File
import java.security.DigestInputStream
import java.security.MessageDigest

@Suppress("DEPRECATION")
fun Context.installUpdate(file: File, expectedHash: String) {
    check("arm64-v8a" in Build.SUPPORTED_ABIS) { "此安装包仅支持 ARM64 设备" }
    val apk = packageManager.getPackageArchiveInfo(file.path, PackageManager.GET_SIGNATURES)
    val current = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
    check(apk != null && apk.packageName == packageName &&
        file.name == "RengarMusic-${apk.versionName}-android-arm64.apk") { "安装包与当前应用不匹配" }
    check(PackageInfoCompat.getLongVersionCode(apk) > PackageInfoCompat.getLongVersionCode(current)) {
        "安装包构建号必须高于当前版本"
    }
    check(!apk.signatures.isNullOrEmpty() && apk.signatures.contentEquals(current.signatures)) {
        "安装包签名与当前应用不一致，无法覆盖安装"
    }

    val installer = packageManager.packageInstaller
    for (previous in installer.mySessions.filter { it.appPackageName == packageName }) {
        check(!previous.isActive) { "更新正在进行，请勿重复安装" }
        // A killed process or dismissed confirmation can leave a session behind.
        installer.abandonSession(previous.sessionId)
    }
    val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
        setAppPackageName(packageName)
        setSize(file.length())
        if (Build.VERSION.SDK_INT >= 31) {
            setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
    }
    val id = installer.createSession(params)
    try {
        installer.openSession(id).use { session ->
            val digest = MessageDigest.getInstance("SHA-256")
            session.openWrite("base.apk", 0, file.length()).use { output ->
                DigestInputStream(file.inputStream(), digest).use { it.copyTo(output) }
                session.fsync(output)
            }
            check(digest.digest().joinToString("") { "%02x".format(it) } == expectedHash) {
                "安装包校验失败，请重新下载"
            }
            val flags = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            val callback = PendingIntent.getBroadcast(this, id, Intent(this, UpdateReceiver::class.java), flags)
            session.commit(callback.intentSender)
        }
    } catch (error: Exception) {
        runCatching { installer.abandonSession(id) }
        throw error
    }
}

class UpdateReceiver : BroadcastReceiver() {
    @Suppress("DEPRECATION")
    override fun onReceive(context: Context, intent: Intent) {
        fun notify(message: String) = Toast.makeText(context, message, Toast.LENGTH_LONG).show()
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                runCatching {
                    context.startActivity(requireNotNull(confirm).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                }.onFailure { notify("无法打开系统安装确认，请前往发布页手动安装") }
            }
            PackageInstaller.STATUS_SUCCESS -> {
                val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
                runCatching { context.startActivity(launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                    .onFailure { notify("更新成功，请从桌面重新打开") }
            }
            PackageInstaller.STATUS_FAILURE_ABORTED -> notify("已取消更新")
            PackageInstaller.STATUS_FAILURE_STORAGE -> notify("存储空间不足，请清理后重试")
            else -> notify("系统安装失败，请重试或前往发布页手动安装")
        }
    }
}
