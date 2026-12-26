package com.example.worknotes

import android.app.Activity
import android.Manifest
import android.content.pm.PackageManager
import android.content.Intent
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "worknotes/notes_files"
    private val pickRequest = 101
    private val saveRequest = 102
    private val notificationRequest = 103
    private var notificationResult: MethodChannel.Result? = null
    private var pending: MethodChannel.Result? = null
    private var pickingTask = false
    private var saveBytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (pending != null) {
                    result.error("BUSY", "File dialog is already open", null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "pick" -> {
                        pending = result
                        pickingTask = call.argument<Boolean>("task") == true
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            // Some Android providers return application/octet-stream for Markdown.
                            if (!pickingTask) {
                                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "audio/*"))
                            }
                        }
                        startActivityForResult(intent, pickRequest)
                    }
                    "save" -> {
                        val name = call.argument<String>("name") ?: "attachment"
                        saveBytes = call.argument<ByteArray>("bytes")
                        if (saveBytes == null) {
                            result.error("FILE", "Missing attachment bytes", null)
                            return@setMethodCallHandler
                        }
                        pending = result
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/octet-stream"
                            putExtra(Intent.EXTRA_TITLE, name)
                        }
                        startActivityForResult(intent, saveRequest)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "worknotes/deadlines")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isEnabled" -> result.success(DeadlineReminders.enabled(this))
                    "disable" -> {
                        DeadlineReminders.setEnabled(this, false)
                        DeadlineReminders.sync(this, "[]")
                        result.success(true)
                    }
                    "enable" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED) {
                            notificationResult = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                notificationRequest)
                        } else {
                            DeadlineReminders.setEnabled(this, true)
                            result.success(true)
                        }
                    }
                    "sync" -> {
                        try {
                            DeadlineReminders.sync(this,
                                call.argument<String>("tasks") ?: "[]")
                            result.success(DeadlineReminders.enabled(this))
                        } catch (error: Exception) {
                            result.error("REMINDER", error.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notificationRequest) {
            val allowed = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            DeadlineReminders.setEnabled(this, allowed)
            notificationResult?.success(allowed)
            notificationResult = null
        }
    }

    @Deprecated("Required for Android's document picker")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickRequest && requestCode != saveRequest) return
        val callback = pending ?: return
        pending = null
        try {
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {
                callback.success(null)
            } else if (requestCode == pickRequest) {
                var name = "attachment"
                contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (column >= 0 && cursor.moveToFirst()) name = cursor.getString(column)
                }
                val limited = pickingTask
                Thread {
                    try {
                        val bytes = contentResolver.openInputStream(uri)?.use { input ->
                            val out = java.io.ByteArrayOutputStream()
                            val buffer = ByteArray(65536)
                            while (true) {
                                val count = input.read(buffer)
                                if (count < 0) break
                                if (limited && out.size() + count > 20 * 1024 * 1024) {
                                    throw IllegalArgumentException("Файл больше 20 МБ")
                                }
                                out.write(buffer, 0, count)
                            }
                            out.toByteArray()
                        } ?: throw IllegalStateException("Не удалось прочитать файл")
                        runOnUiThread { callback.success(mapOf("name" to name, "bytes" to bytes)) }
                    } catch (error: Exception) {
                        runOnUiThread { callback.error("FILE", error.message, null) }
                    }
                }.start()
            } else {
                contentResolver.openOutputStream(uri)?.use { it.write(saveBytes ?: ByteArray(0)) }
                    ?: throw IllegalStateException("Cannot save attachment")
                callback.success(null)
            }
        } catch (error: Exception) {
            callback.error("FILE", error.message, null)
        } finally {
            saveBytes = null
        }
    }
}
