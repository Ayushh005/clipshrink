package com.clipshrink.clipshrink

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val channelName = "com.clipshrink.clipshrink/media"
    private val requestPickVideo = 4101
    private val requestDeleteOriginal = 4102

    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingDeleteResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickVideoWithMetadata" -> {
                        if (pendingPickResult != null) {
                            result.error("BUSY", "Picker already open", null)
                            return@setMethodCallHandler
                        }
                        pendingPickResult = result
                        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                                type = "video/*"
                            }
                        } else {
                            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "video/*"
                            }
                        }
                        startActivityForResult(intent, requestPickVideo)
                    }

                    "saveVideoWithDate" -> {
                        val filePath = call.argument<String>("path")
                        val dateTakenMs = call.argument<Number>("dateTakenMs")?.toLong()
                        val dateModifiedSec = call.argument<Number>("dateModifiedSec")?.toLong()
                        val dateAddedSec = call.argument<Number>("dateAddedSec")?.toLong()
                        val relativePath = call.argument<String>("relativePath")
                        val displayName = call.argument<String>("displayName")

                        if (filePath == null || dateTakenMs == null || displayName == null) {
                            result.error("INVALID_ARGS", "Missing path, dateTakenMs, or displayName", null)
                            return@setMethodCallHandler
                        }

                        try {
                            val savedUri = saveVideoToMediaStore(
                                filePath = filePath,
                                displayName = displayName,
                                dateTakenMs = dateTakenMs,
                                dateModifiedSec = dateModifiedSec ?: (dateTakenMs / 1000L),
                                dateAddedSec = dateAddedSec ?: (dateTakenMs / 1000L),
                                relativePath = relativePath
                            )
                            result.success(savedUri)
                        } catch (e: Exception) {
                            result.error("SAVE_FAILED", e.message, null)
                        }
                    }

                    "deleteOriginalVideo" -> {
                        val uriString = call.argument<String>("contentUri")
                        if (uriString.isNullOrEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = Uri.parse(uriString)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                                pendingDeleteResult = result
                                val pendingIntent = MediaStore.createDeleteRequest(
                                    applicationContext.contentResolver,
                                    listOf(uri)
                                )
                                startIntentSenderForResult(
                                    pendingIntent.intentSender,
                                    requestDeleteOriginal,
                                    null,
                                    0,
                                    0,
                                    0
                                )
                            } else {
                                val deleted = applicationContext.contentResolver.delete(uri, null, null)
                                result.success(deleted > 0)
                            }
                        } catch (e: Exception) {
                            pendingDeleteResult = null
                            result.error("DELETE_FAILED", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)

        if (requestCode == requestPickVideo) {
            val callback = pendingPickResult ?: return
            pendingPickResult = null

            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback.success(null)
                return
            }

            try {
                val uri = data.data!!
                val info = readVideoMetadataAndCopy(uri)
                callback.success(info)
            } catch (e: Exception) {
                callback.error("PICK_FAILED", e.message, null)
            }
            return
        }

        if (requestCode == requestDeleteOriginal) {
            val callback = pendingDeleteResult ?: return
            pendingDeleteResult = null
            callback.success(resultCode == Activity.RESULT_OK)
        }
    }

    private fun readVideoMetadataAndCopy(uri: Uri): Map<String, Any?> {
        val resolver = applicationContext.contentResolver
        val projection = mutableListOf(
            MediaStore.Video.Media.DISPLAY_NAME,
            MediaStore.Video.Media.DATE_TAKEN,
            MediaStore.Video.Media.DATE_MODIFIED,
            MediaStore.Video.Media.DATE_ADDED,
            MediaStore.Video.Media.SIZE
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            projection.add(MediaStore.Video.Media.RELATIVE_PATH)
        }

        var displayName = "video_${System.currentTimeMillis()}.mp4"
        var dateTakenMs: Long = 0L
        var dateModifiedSec: Long = 0L
        var dateAddedSec: Long = 0L
        var sizeBytes: Long = 0L
        var relativePath: String? = null

        resolver.query(uri, projection.toTypedArray(), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val nameIdx = cursor.getColumnIndex(MediaStore.Video.Media.DISPLAY_NAME)
                val takenIdx = cursor.getColumnIndex(MediaStore.Video.Media.DATE_TAKEN)
                val modIdx = cursor.getColumnIndex(MediaStore.Video.Media.DATE_MODIFIED)
                val addIdx = cursor.getColumnIndex(MediaStore.Video.Media.DATE_ADDED)
                val sizeIdx = cursor.getColumnIndex(MediaStore.Video.Media.SIZE)

                if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                    displayName = cursor.getString(nameIdx)
                }
                if (takenIdx >= 0 && !cursor.isNull(takenIdx)) {
                    dateTakenMs = cursor.getLong(takenIdx)
                }
                if (modIdx >= 0 && !cursor.isNull(modIdx)) {
                    dateModifiedSec = cursor.getLong(modIdx)
                }
                if (addIdx >= 0 && !cursor.isNull(addIdx)) {
                    dateAddedSec = cursor.getLong(addIdx)
                }
                if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                    sizeBytes = cursor.getLong(sizeIdx)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val relIdx = cursor.getColumnIndex(MediaStore.Video.Media.RELATIVE_PATH)
                    if (relIdx >= 0 && !cursor.isNull(relIdx)) {
                        relativePath = cursor.getString(relIdx)
                    }
                }
            }
        }

        // Fallback if DATE_TAKEN is missing
        val nowMs = System.currentTimeMillis()
        if (dateTakenMs <= 0L) {
            dateTakenMs = when {
                dateModifiedSec > 0L -> dateModifiedSec * 1000L
                dateAddedSec > 0L -> dateAddedSec * 1000L
                else -> nowMs
            }
        }
        if (dateModifiedSec <= 0L) dateModifiedSec = dateTakenMs / 1000L
        if (dateAddedSec <= 0L) dateAddedSec = dateTakenMs / 1000L

        val safeName = "clipshrink_src_${System.currentTimeMillis()}.mp4"
        val tempFile = File(cacheDir, safeName)
        resolver.openInputStream(uri)?.use { input ->
            FileOutputStream(tempFile).use { output ->
                input.copyTo(output)
            }
        } ?: throw IllegalStateException("Could not read selected video")

        if (sizeBytes <= 0L) {
            sizeBytes = tempFile.length()
        }

        return mapOf(
            "tempPath" to tempFile.absolutePath,
            "contentUri" to uri.toString(),
            "displayName" to displayName,
            "dateTakenMs" to dateTakenMs,
            "dateModifiedSec" to dateModifiedSec,
            "dateAddedSec" to dateAddedSec,
            "relativePath" to relativePath,
            "sizeBytes" to sizeBytes
        )
    }

    private fun saveVideoToMediaStore(
        filePath: String,
        displayName: String,
        dateTakenMs: Long,
        dateModifiedSec: Long,
        dateAddedSec: Long,
        relativePath: String?
    ): String {
        val sourceFile = File(filePath)
        val targetFolder = if (!relativePath.isNullOrBlank()) relativePath else "Movies/ClipShrink"

        val values = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, displayName)
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            put(MediaStore.Video.Media.DATE_TAKEN, dateTakenMs)
            put(MediaStore.Video.Media.DATE_MODIFIED, dateModifiedSec)
            put(MediaStore.Video.Media.DATE_ADDED, dateAddedSec)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(MediaStore.Video.Media.RELATIVE_PATH, targetFolder)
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
                put(MediaStore.Video.Media.DATE_MODIFIED, dateModifiedSec)
                put(MediaStore.Video.Media.DATE_ADDED, dateAddedSec)
            }
            resolver.update(itemUri, doneValues, null, null)
        }

        return itemUri.toString()
    }
}
