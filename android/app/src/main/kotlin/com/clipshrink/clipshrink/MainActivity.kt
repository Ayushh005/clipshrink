package com.clipshrink.clipshrink

import android.content.ContentValues
import android.os.Build
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

class MainActivity : FlutterActivity() {
    private val channelName = "com.clipshrink.clipshrink/media"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "saveVideoWithDate") {
                    val filePath = call.argument<String>("path")
                    val dateTakenMs = call.argument<Long>("dateTakenMs")
                    val displayName = call.argument<String>("displayName")

                    if (filePath == null || dateTakenMs == null || displayName == null) {
                        result.error("INVALID_ARGS", "Missing path, dateTakenMs, or displayName", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val savedUri = saveVideoToMediaStore(filePath, displayName, dateTakenMs)
                        result.success(savedUri)
                    } catch (e: Exception) {
                        result.error("SAVE_FAILED", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun saveVideoToMediaStore(
        filePath: String,
        displayName: String,
        dateTakenMs: Long
    ): String {
        val sourceFile = File(filePath)
        val dateSeconds = dateTakenMs / 1000L

        val values = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, displayName)
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            put(MediaStore.Video.Media.DATE_TAKEN, dateTakenMs)
            put(MediaStore.Video.Media.DATE_MODIFIED, dateSeconds)
            put(MediaStore.Video.Media.DATE_ADDED, dateSeconds)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(MediaStore.Video.Media.RELATIVE_PATH, "Movies/ClipShrink")
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
        }

        val resolver = applicationContext.contentResolver
        val collection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        } else {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        }

        val itemUri = resolver.insert(collection, values)
            ?: throw IllegalStateException("Failed to create MediaStore entry")

        resolver.openOutputStream(itemUri)?.use { out ->
            FileInputStream(sourceFile).use { input ->
                input.copyTo(out)
            }
        } ?: throw IllegalStateException("Failed to open output stream for $itemUri")

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val doneValues = ContentValues().apply {
                put(MediaStore.Video.Media.IS_PENDING, 0)
                put(MediaStore.Video.Media.DATE_TAKEN, dateTakenMs)
                put(MediaStore.Video.Media.DATE_MODIFIED, dateSeconds)
                put(MediaStore.Video.Media.DATE_ADDED, dateSeconds)
            }
            resolver.update(itemUri, doneValues, null, null)
        }

        return itemUri.toString()
    }
}
