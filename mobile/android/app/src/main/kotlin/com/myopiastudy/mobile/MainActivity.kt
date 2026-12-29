package com.myopiastudy.mobile

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val UPDATER_CHANNEL = "com.myopiastudy.mobile/app_updater"
        private const val UPDATES_SUBDIR = "updates"
    }

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            UPDATER_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppVersion" -> handleGetAppVersion(result)
                "getUpdateCacheDir" -> handleGetUpdateCacheDir(result)
                "computeFileSha256" -> {
                    val path = call.argument<String>("path")
                    handleComputeFileSha256(path, result)
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    handleInstallApk(path, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun getUpdatesDir(): File {
        val dir = File(cacheDir, UPDATES_SUBDIR)
        if (!dir.exists()) {
            dir.mkdirs()
        }
        return dir
    }

    private fun resolveSafeUpdateFile(rawPath: String?): File? {
        if (rawPath.isNullOrBlank()) return null
        val updatesRoot = getUpdatesDir().canonicalFile
        val candidate = File(rawPath).canonicalFile
        val rootPath = updatesRoot.path
        val candidatePath = candidate.path
        if (candidatePath != rootPath && !candidatePath.startsWith(rootPath + File.separator)) {
            return null
        }
        return candidate
    }

    private fun handleGetAppVersion(result: MethodChannel.Result) {
        try {
            val packageInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, 0)
            }
            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                packageInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                packageInfo.versionCode.toLong()
            }
            result.success(
                mapOf(
                    "versionName" to (packageInfo.versionName ?: "0.0.0"),
                    "versionCode" to versionCode,
                ),
            )
        } catch (e: Exception) {
            result.error("VERSION_ERROR", e.message, null)
        }
    }

    private fun handleGetUpdateCacheDir(result: MethodChannel.Result) {
        try {
            result.success(getUpdatesDir().absolutePath)
        } catch (e: Exception) {
            result.error("CACHE_DIR_ERROR", e.message, null)
        }
    }

    private fun handleComputeFileSha256(rawPath: String?, result: MethodChannel.Result) {
        val file = resolveSafeUpdateFile(rawPath)
        if (file == null || !file.isFile) {
            result.error("INVALID_FILE", "Update APK file not found in updates cache.", null)
            return
        }

        ioExecutor.execute {
            try {
                val digest = MessageDigest.getInstance("SHA-256")
                FileInputStream(file).use { input ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val read = input.read(buffer)
                        if (read <= 0) break
                        digest.update(buffer, 0, read)
                    }
                }
                val hex = digest.digest().joinToString("") { "%02x".format(it) }
                mainHandler.post { result.success(hex) }
            } catch (e: Exception) {
                mainHandler.post { result.error("HASH_ERROR", e.message, null) }
            }
        }
    }

    private fun handleInstallApk(rawPath: String?, result: MethodChannel.Result) {
        val file = resolveSafeUpdateFile(rawPath)
        if (file == null || !file.isFile) {
            result.error("INVALID_FILE", "Update APK file not found in updates cache.", null)
            return
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                val settingsIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(settingsIntent)
                result.success("permission_required")
                return
            }

            val apkUri = FileProvider.getUriForFile(
                this,
                "$packageName.update_fileprovider",
                file,
            )
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(installIntent)
            result.success("launched")
        } catch (e: Exception) {
            result.error("INSTALL_ERROR", e.message, null)
        }
    }
}
