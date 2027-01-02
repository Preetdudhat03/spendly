package com.family.spendly.spendly

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

class MainActivity : FlutterFragmentActivity() {
    private val installerChannel = "com.family.spendly/app_installer"
    private val shareMethodChannel = "com.family.spendly/share_intent"
    private val shareEventChannel = "com.family.spendly/share_intent_events"

    private val sharePrefsName = "spendly_share_queue"
    private val sharePrefsQueueKey = "pending_items"
    private val sharedReceiptsFolder = "shared_receipts"
    private val maxReceiptBytes = 20L * 1024L * 1024L // 20 MB
    private val orphanTtlMs = 24L * 60L * 60L * 1000L // 24 hours
    private val burstDedupWindowMs = 1500L

    private var shareEventSink: EventChannel.EventSink? = null
    private var lastIntentSignature: String? = null
    private var lastIntentHandledAtMs: Long = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        cleanupOrphanedTempFiles()
        handleIncomingShareIntent(intent, emitToStream = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingShareIntent(intent, emitToStream = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, installerChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "canRequestPackageInstalls" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        result.success(packageManager.canRequestPackageInstalls())
                    } else {
                        result.success(true)
                    }
                }
                "openInstallPermissionSettings" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } else {
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        result.error("SETTINGS_ERROR", "Failed to open install permission settings: ${e.message}", null)
                    }
                }
                "installApk" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath.isNullOrEmpty()) {
                        result.error("INVALID_PATH", "File path cannot be empty", null)
                        return@setMethodCallHandler
                    }

                    val apkFile = File(filePath)
                    if (!apkFile.exists()) {
                        result.error("FILE_NOT_FOUND", "APK file does not exist at $filePath", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val apkUri: Uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                apkFile
                            )
                        } else {
                            Uri.fromFile(apkFile)
                        }

                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(apkUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INSTALL_ERROR", "Failed to launch installer: ${e.message}", null)
                    }
                }
                "getSupportedAbis" -> {
                    val abis = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                        Build.SUPPORTED_ABIS.toList()
                    } else {
                        @Suppress("DEPRECATION")
                        listOfNotNull(Build.CPU_ABI, Build.CPU_ABI2)
                    }
                    result.success(abis)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareMethodChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingSharedImages" -> {
                    result.success(readValidQueueAsMaps())
                }
                "acknowledgeSharedImage" -> {
                    val id = call.argument<String>("id")
                    if (id.isNullOrBlank()) {
                        result.error("INVALID_ID", "Share item id cannot be empty", null)
                        return@setMethodCallHandler
                    }
                    val removed = removeQueueItemById(id)
                    result.success(removed)
                }
                "deleteTempReceiptFile" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath.isNullOrBlank()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    result.success(deleteScopedTempFile(filePath))
                }
                "clearSharedCache" -> {
                    clearAllSharedTempFiles()
                    result.success(true)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, shareEventChannel).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    shareEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    shareEventSink = null
                }
            }
        )
    }

    private fun handleIncomingShareIntent(incomingIntent: Intent?, emitToStream: Boolean) {
        if (incomingIntent == null) return
        val action = incomingIntent.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return

        val uris = extractImageUris(incomingIntent, action)
        if (uris.isEmpty()) return

        val now = System.currentTimeMillis()
        val signature = "$action:${uris.joinToString("|") { it.toString() }}"
        if (signature == lastIntentSignature && (now - lastIntentHandledAtMs) < burstDedupWindowMs) {
            return
        }
        lastIntentSignature = signature
        lastIntentHandledAtMs = now

        val copiedItems = mutableListOf<Map<String, Any>>()
        for (uri in uris) {
            val item = copyUriToPrivateCache(uri, incomingIntent.type) ?: continue
            enqueueNativeItem(item)
            copiedItems.add(item.toMap())
        }

        if (emitToStream && shareEventSink != null && copiedItems.isNotEmpty()) {
            for (itemMap in copiedItems) {
                shareEventSink?.success(itemMap)
            }
        }
    }

    private fun extractImageUris(intent: Intent, action: String): List<Uri> {
        return when (action) {
            Intent.ACTION_SEND -> {
                val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                }
                if (uri != null) listOf(uri) else emptyList()
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                }
                list?.filterNotNull() ?: emptyList()
            }
            else -> emptyList()
        }
    }

    private fun copyUriToPrivateCache(uri: Uri, fallbackMime: String?): NativeSharedReceipt? {
        val resolvedMime = (contentResolver.getType(uri) ?: fallbackMime)?.lowercase() ?: return null
        if (!resolvedMime.startsWith("image/")) {
            return null
        }

        val dir = getSharedReceiptsDir()
        if (!dir.exists() && !dir.mkdirs()) {
            return null
        }

        val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(resolvedMime)
            ?.takeIf { it.isNotBlank() && it.length <= 5 }
            ?: "img"
        val id = UUID.randomUUID().toString()
        val destFile = File(dir, "receipt_$id.$ext")

        return try {
            var totalBytes = 0L
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use { stream ->
                BufferedInputStream(stream, 64 * 1024).use { bufferedIn ->
                    BufferedOutputStream(FileOutputStream(destFile), 64 * 1024).use { output ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val read = bufferedIn.read(buffer)
                            if (read <= 0) break
                            totalBytes += read
                            if (totalBytes > maxReceiptBytes) {
                                throw IllegalArgumentException("Shared image exceeds size limit")
                            }
                            output.write(buffer, 0, read)
                        }
                        output.flush()
                    }
                }
            }
            if (totalBytes <= 0L) {
                destFile.delete()
                return null
            }

            NativeSharedReceipt(
                id = id,
                filePath = destFile.absolutePath,
                mimeType = resolvedMime,
                capturedAtMs = System.currentTimeMillis(),
                source = "share_sheet"
            )
        } catch (_: Exception) {
            if (destFile.exists()) {
                destFile.delete()
            }
            null
        }
    }

    private fun getSharedReceiptsDir(): File = File(cacheDir, sharedReceiptsFolder)

    private fun deleteScopedTempFile(filePath: String): Boolean {
        return try {
            val baseDir = getSharedReceiptsDir().canonicalFile
            val target = File(filePath).canonicalFile
            val basePrefix = baseDir.path + File.separator
            if (!target.path.startsWith(basePrefix)) {
                return false
            }
            if (target.exists()) target.delete() else false
        } catch (_: Exception) {
            false
        }
    }

    private fun cleanupOrphanedTempFiles() {
        try {
            val dir = getSharedReceiptsDir()
            if (dir.exists()) {
                val cutoff = System.currentTimeMillis() - orphanTtlMs
                dir.listFiles()?.forEach { file ->
                    if (file.isFile && file.lastModified() < cutoff) {
                        file.delete()
                    }
                }
            }
            // Prune queue items whose backing temp files no longer exist
            val prefs = getSharedPreferences(sharePrefsName, Context.MODE_PRIVATE)
            val raw = prefs.getString(sharePrefsQueueKey, null) ?: return
            val existing = JSONArray(raw)
            val retained = JSONArray()
            for (i in 0 until existing.length()) {
                val obj = existing.optJSONObject(i) ?: continue
                val path = obj.optString("filePath")
                if (path.isNotBlank() && File(path).exists()) {
                    retained.put(obj)
                }
            }
            prefs.edit().putString(sharePrefsQueueKey, retained.toString()).apply()
        } catch (_: Exception) {
            // Never crash app startup during cache cleanup
        }
    }

    private fun clearAllSharedTempFiles() {
        try {
            getSharedReceiptsDir().listFiles()?.forEach { it.delete() }
            getSharedPreferences(sharePrefsName, Context.MODE_PRIVATE)
                .edit()
                .remove(sharePrefsQueueKey)
                .apply()
        } catch (_: Exception) {
        }
    }

    @Synchronized
    private fun enqueueNativeItem(item: NativeSharedReceipt) {
        val prefs = getSharedPreferences(sharePrefsName, Context.MODE_PRIVATE)
        val raw = prefs.getString(sharePrefsQueueKey, null)
        val arr = if (raw != null) JSONArray(raw) else JSONArray()
        arr.put(item.toJson())
        prefs.edit().putString(sharePrefsQueueKey, arr.toString()).apply()
    }

    @Synchronized
    private fun readValidQueueAsMaps(): List<Map<String, Any>> {
        val prefs = getSharedPreferences(sharePrefsName, Context.MODE_PRIVATE)
        val raw = prefs.getString(sharePrefsQueueKey, null) ?: return emptyList()
        val arr = JSONArray(raw)
        val retained = JSONArray()
        val out = mutableListOf<Map<String, Any>>()

        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val item = NativeSharedReceipt.fromJson(obj) ?: continue
            val file = File(item.filePath)
            if (file.exists() && file.canRead() && file.length() > 0L) {
                retained.put(obj)
                out.add(item.toMap())
            }
        }

        if (retained.length() != arr.length()) {
            prefs.edit().putString(sharePrefsQueueKey, retained.toString()).apply()
        }
        return out
    }

    @Synchronized
    private fun removeQueueItemById(id: String): Boolean {
        val prefs = getSharedPreferences(sharePrefsName, Context.MODE_PRIVATE)
        val raw = prefs.getString(sharePrefsQueueKey, null) ?: return false
        val arr = JSONArray(raw)
        val retained = JSONArray()
        var removed = false
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            if (!removed && obj.optString("id") == id) {
                removed = true
            } else {
                retained.put(obj)
            }
        }
        if (removed) {
            prefs.edit().putString(sharePrefsQueueKey, retained.toString()).apply()
        }
        return removed
    }

    private data class NativeSharedReceipt(
        val id: String,
        val filePath: String,
        val mimeType: String,
        val capturedAtMs: Long,
        val source: String
    ) {
        fun toMap(): Map<String, Any> = mapOf(
            "id" to id,
            "filePath" to filePath,
            "mimeType" to mimeType,
            "capturedAtMs" to capturedAtMs,
            "source" to source
        )

        fun toJson(): JSONObject = JSONObject().apply {
            put("id", id)
            put("filePath", filePath)
            put("mimeType", mimeType)
            put("capturedAtMs", capturedAtMs)
            put("source", source)
        }

        companion object {
            fun fromJson(obj: JSONObject): NativeSharedReceipt? {
                val id = obj.optString("id")
                val filePath = obj.optString("filePath")
                val mimeType = obj.optString("mimeType")
                val capturedAtMs = obj.optLong("capturedAtMs", 0L)
                val source = obj.optString("source", "share_sheet")
                if (id.isBlank() || filePath.isBlank()) return null
                return NativeSharedReceipt(id, filePath, mimeType, capturedAtMs, source)
            }
        }
    }
}
