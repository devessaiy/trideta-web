package com.skynex.trideta

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Shares only the downloaded update file with Android's package installer. */
class TridetaUpdateFileProvider : FileProvider()

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "trideta/app_update")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        // In-app install needs Android 7+ (content:// links to the installer).
                        "supported" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.N)

                        // Android 8+ asks once: "Allow Trideta to install apps".
                        "canInstall" -> result.success(
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                                packageManager.canRequestPackageInstalls()
                            else true
                        )

                        "openInstallSettings" -> {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startActivity(
                                    Intent(
                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                        Uri.parse("package:$packageName")
                                    )
                                )
                            }
                            result.success(true)
                        }

                        // Package name and version inside a downloaded APK, so the app
                        // only installs a real, newer Trideta build.
                        "apkInfo" -> {
                            val file = updateFile(call.argument<String>("path"))
                            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
                                packageManager.getPackageArchiveInfo(
                                    file.path, PackageManager.PackageInfoFlags.of(0)
                                )
                            else
                                @Suppress("DEPRECATION") packageManager.getPackageArchiveInfo(file.path, 0)
                            if (info == null) {
                                result.success(null)
                            } else {
                                val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
                                    info.longVersionCode
                                else
                                    @Suppress("DEPRECATION") info.versionCode.toLong()
                                result.success(mapOf("package" to info.packageName, "versionCode" to code))
                            }
                        }

                        "install" -> {
                            val file = updateFile(call.argument<String>("path"))
                            val uri = FileProvider.getUriForFile(this, "$packageName.trideta_update", file)
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        }

                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("update_failed", e.message, null)
                }
            }
    }

    /** Only files inside the app's own cache/updates folder may be installed. */
    private fun updateFile(path: String?): File {
        val dir = File(cacheDir, "updates").canonicalFile
        val file = File(path ?: throw IllegalArgumentException("No file")).canonicalFile
        require(file.parentFile == dir && file.name.endsWith(".apk") && file.exists()) { "Not an update file" }
        return file
    }
}
