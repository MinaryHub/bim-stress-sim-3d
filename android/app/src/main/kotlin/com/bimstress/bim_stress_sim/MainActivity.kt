package com.bimstress.bim_stress_sim

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private val updaterChannel = "com.bimstress.bim_stress_sim/updater"
    private val installAction = "com.bimstress.bim_stress_sim.APK_INSTALL_STATUS"
    private val pickDocumentRequestCode = 4091
    private var pendingPickResult: MethodChannel.Result? = null
    private var installReceiver: BroadcastReceiver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerInstallStatusReceiver()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppDataDir" -> {
                        result.success(filesDir.absolutePath)
                    }

                    "getUpdatesDir" -> {
                        val baseDir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: cacheDir
                        val updatesDir = File(baseDir, "BIM_StressSim_Updates")
                        if (!updatesDir.exists()) {
                            updatesDir.mkdirs()
                        }
                        result.success(updatesDir.absolutePath)
                    }

                    "pickDocumentFile" -> {
                        if (pendingPickResult != null) {
                            result.error("PICK_IN_PROGRESS", "파일 선택 창이 이미 열려 있습니다.", null)
                            return@setMethodCallHandler
                        }
                        pendingPickResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf(
                                    "application/pdf",
                                    "image/png",
                                    "image/jpeg",
                                    "application/json",
                                    "text/plain",
                                    "application/octet-stream"
                                )
                            )
                        }
                        startActivityForResult(intent, pickDocumentRequestCode)
                    }

                    "shareFile" -> {
                        val path = call.argument<String>("path")
                        val mime = call.argument<String>("mimeType") ?: "application/pdf"
                        if (path.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val file = File(path)
                        if (!file.exists()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val contentUri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file
                            )
                            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                type = mime
                                putExtra(Intent.EXTRA_STREAM, contentUri)
                                clipData = ClipData.newRawUri("", contentUri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            val chooser = Intent.createChooser(shareIntent, "구조검토 보고서 공유 / 열기").apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(chooser)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_PATH", "APK 파일 경로가 비어 있습니다.", null)
                            return@setMethodCallHandler
                        }
                        val apkFile = File(path)
                        if (!apkFile.exists() || apkFile.length() < 1024) {
                            result.error("FILE_NOT_FOUND", "다운로드된 APK 파일이 없거나 손상되었습니다.", null)
                            return@setMethodCallHandler
                        }

                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            val settingsIntent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(settingsIntent)
                            result.success("permission_required")
                            return@setMethodCallHandler
                        }

                        // Pre-flight check: verify downloaded APK signing cert matches installed package
                        if (!isApkSignatureCompatible(apkFile)) {
                            result.success("signature_mismatch")
                            return@setMethodCallHandler
                        }

                        // Prefer modern Android PackageInstaller Session API for reliable in-place upgrades
                        val sessionStarted = installApkViaPackageInstaller(apkFile)
                        if (sessionStarted) {
                            result.success("started")
                            return@setMethodCallHandler
                        }

                        // Fallback to FileProvider ACTION_VIEW with ClipData for maximum OEM compatibility
                        try {
                            val contentUri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                apkFile
                            )
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(contentUri, "application/vnd.android.package-archive")
                                clipData = ClipData.newRawUri("", contentUri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(installIntent)
                            result.success("started")
                        } catch (e: Exception) {
                            result.error("INSTALL_FAILED", e.message, null)
                        }
                    }

                    "uninstallSelf" -> {
                        try {
                            val uninstallIntent = Intent(
                                Intent.ACTION_DELETE,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(uninstallIntent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val browserIntent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(browserIntent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        installReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Exception) {
            }
        }
        installReceiver = null
        super.onDestroy()
    }

    private fun registerInstallStatusReceiver() {
        if (installReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                if (intent == null) return
                val status = intent.getIntExtra(
                    PackageInstaller.EXTRA_STATUS,
                    PackageInstaller.STATUS_FAILURE
                )
                if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                    val confirmIntent: Intent? =
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                        } else {
                            @Suppress("DEPRECATION")
                            intent.getParcelableExtra(Intent.EXTRA_INTENT)
                        }
                    if (confirmIntent != null) {
                        confirmIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        try {
                            startActivity(confirmIntent)
                        } catch (_: Exception) {
                        }
                    }
                }
            }
        }
        installReceiver = receiver
        val filter = IntentFilter(installAction)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(receiver, filter)
        }
    }

    private fun installApkViaPackageInstaller(apkFile: File): Boolean {
        return try {
            val installer = packageManager.packageInstaller
            val params = PackageInstaller.SessionParams(
                PackageInstaller.SessionParams.MODE_FULL_INSTALL
            ).apply {
                setAppPackageName(packageName)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    setInstallReason(PackageManager.INSTALL_REASON_USER)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
                }
            }
            val sessionId = installer.createSession(params)
            val session = installer.openSession(sessionId)
            try {
                FileInputStream(apkFile).use { input ->
                    session.openWrite("bim_stress_update.apk", 0, apkFile.length()).use { output ->
                        val buffer = ByteArray(65536)
                        while (true) {
                            val read = input.read(buffer)
                            if (read <= 0) break
                            output.write(buffer, 0, read)
                        }
                        session.fsync(output)
                    }
                }
                val callbackIntent = Intent(installAction).apply {
                    setPackage(packageName)
                }
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val pendingIntent = PendingIntent.getBroadcast(
                    this,
                    sessionId,
                    callbackIntent,
                    flags
                )
                session.commit(pendingIntent.intentSender)
            } finally {
                session.close()
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun isApkSignatureCompatible(apkFile: File): Boolean {
        return try {
            val installedDigests = getInstalledCertSha256()
            val archiveDigests = getArchiveCertSha256(apkFile.absolutePath)
            if (installedDigests.isEmpty() || archiveDigests.isEmpty()) {
                // Unable to inspect archive certs cleanly; let Android PackageInstaller decide
                true
            } else {
                installedDigests.any { it in archiveDigests }
            }
        } catch (_: Exception) {
            true
        }
    }

    private fun getInstalledCertSha256(): Set<String> {
        val result = mutableSetOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = packageManager.getPackageInfo(
                packageName,
                PackageManager.GET_SIGNING_CERTIFICATES
            )
            val signingInfo = info.signingInfo ?: return result
            val sigs = if (signingInfo.hasMultipleSigners()) {
                signingInfo.apkContentsSigners
            } else {
                signingInfo.signingCertificateHistory
            }
            sigs?.forEach { result.add(sha256Hex(it.toByteArray())) }
        } else {
            @Suppress("DEPRECATION")
            val info = packageManager.getPackageInfo(
                packageName,
                PackageManager.GET_SIGNATURES
            )
            @Suppress("DEPRECATION")
            info.signatures?.forEach { result.add(sha256Hex(it.toByteArray())) }
        }
        return result
    }

    private fun getArchiveCertSha256(apkPath: String): Set<String> {
        val result = mutableSetOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = packageManager.getPackageArchiveInfo(
                apkPath,
                PackageManager.GET_SIGNING_CERTIFICATES
            ) ?: return result
            val signingInfo = info.signingInfo ?: return result
            val sigs = if (signingInfo.hasMultipleSigners()) {
                signingInfo.apkContentsSigners
            } else {
                signingInfo.signingCertificateHistory
            }
            sigs?.forEach { result.add(sha256Hex(it.toByteArray())) }
        } else {
            @Suppress("DEPRECATION")
            val info = packageManager.getPackageArchiveInfo(
                apkPath,
                PackageManager.GET_SIGNATURES
            ) ?: return result
            @Suppress("DEPRECATION")
            info.signatures?.forEach { result.add(sha256Hex(it.toByteArray())) }
        }
        return result
    }

    private fun sha256Hex(bytes: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
        return digest.joinToString("") { "%02x".format(it) }
    }

    @Deprecated("Deprecated in Android Activity API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickDocumentRequestCode) return
        val callback = pendingPickResult ?: return
        pendingPickResult = null

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            callback.success(null)
            return
        }

        val uri: Uri = data.data!!
        try {
            val fileName = queryDisplayName(uri) ?: "blueprint_file"
            val rawBytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
            if (rawBytes == null) {
                callback.success(null)
                return
            }
            var previewPng: ByteArray? = null
            if (fileName.lowercase().endsWith(".pdf")) {
                previewPng = renderFirstPdfPageToPng(rawBytes)
            }
            callback.success(
                mapOf(
                    "name" to fileName,
                    "bytes" to rawBytes,
                    "previewPng" to previewPng
                )
            )
        } catch (e: Exception) {
            callback.error("READ_ERROR", e.message, null)
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) return cursor.getString(idx)
            }
        }
        return uri.lastPathSegment
    }

    private fun renderFirstPdfPageToPng(pdfBytes: ByteArray): ByteArray? {
        val tempPdf = File(cacheDir, "blueprint_preview.pdf")
        return try {
            tempPdf.writeBytes(pdfBytes)
            ParcelFileDescriptor.open(tempPdf, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                PdfRenderer(pfd).use { renderer ->
                    if (renderer.pageCount <= 0) return null
                    renderer.openPage(0).use { page ->
                        val scale = (1400f / page.width.coerceAtLeast(1)).coerceIn(1f, 2.5f)
                        val w = (page.width * scale).toInt().coerceIn(300, 2200)
                        val h = (page.height * scale).toInt().coerceIn(300, 2200)
                        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                        bmp.eraseColor(Color.WHITE)
                        page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        val out = ByteArrayOutputStream()
                        bmp.compress(Bitmap.CompressFormat.PNG, 90, out)
                        bmp.recycle()
                        out.toByteArray()
                    }
                }
            }
        } catch (_: Exception) {
            null
        } finally {
            tempPdf.delete()
        }
    }
}
