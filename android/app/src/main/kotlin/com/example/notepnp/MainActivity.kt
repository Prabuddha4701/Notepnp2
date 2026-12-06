package com.example.notepnp

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.example.notepnp/media"
        private const val REQUEST_PICK_IMAGE = 1001
        private const val REQUEST_WRITE_STORAGE = 1002
    }

    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingPickTargetDir: String? = null

    private var pendingExportResult: MethodChannel.Result? = null
    private var pendingExportArgs: PendingExportArgs? = null

    private data class PendingExportArgs(
        val pngBytes: ByteArray,
        val format: String,
        val fileName: String,
        val quality: Int,
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickImage" -> {
                        val targetDir = call.argument<String>("targetDir")
                        if (targetDir.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "targetDir is required", null)
                            return@setMethodCallHandler
                        }
                        if (pendingPickResult != null) {
                            result.error("BUSY", "Image picker already open", null)
                            return@setMethodCallHandler
                        }
                        pendingPickResult = result
                        pendingPickTargetDir = targetDir
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "image/*"
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQUEST_PICK_IMAGE)
                    }

                    "exportImage" -> {
                        val pngBytes = call.argument<ByteArray>("pngBytes")
                        val format = call.argument<String>("format") ?: "png"
                        val fileName = call.argument<String>("fileName")
                        val quality = call.argument<Int>("quality") ?: 92

                        if (pngBytes == null || fileName.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "pngBytes and fileName are required", null)
                            return@setMethodCallHandler
                        }

                        val args = PendingExportArgs(pngBytes, format, fileName, quality)
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            val hasPerm = ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.WRITE_EXTERNAL_STORAGE,
                            ) == PackageManager.PERMISSION_GRANTED
                            if (!hasPerm) {
                                if (pendingExportResult != null) {
                                    result.error("BUSY", "Export already in progress", null)
                                    return@setMethodCallHandler
                                }
                                pendingExportResult = result
                                pendingExportArgs = args
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                                    REQUEST_WRITE_STORAGE,
                                )
                                return@setMethodCallHandler
                            }
                        }

                        performExportAsync(args, result)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_PICK_IMAGE) return

        val result = pendingPickResult ?: return
        val targetDir = pendingPickTargetDir
        pendingPickResult = null
        pendingPickTargetDir = null

        if (resultCode != Activity.RESULT_OK || data?.data == null || targetDir == null) {
            result.success(null)
            return
        }

        val uri: Uri = data.data!!
        Thread {
            try {
                val ext = resolveExtension(uri)
                val outDir = File(targetDir)
                if (!outDir.exists()) outDir.mkdirs()
                val outFile = File(outDir, "img_${System.currentTimeMillis()}.$ext")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(outFile).use { output ->
                        input.copyTo(output)
                    }
                } ?: throw IllegalStateException("Unable to open selected image")

                runOnUiThread {
                    result.success(outFile.absolutePath)
                }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error("PICK_FAILED", e.message ?: "Failed to import image", null)
                }
            }
        }.start()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_WRITE_STORAGE) return

        val result = pendingExportResult ?: return
        val args = pendingExportArgs
        pendingExportResult = null
        pendingExportArgs = null

        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (!granted || args == null) {
            result.error("PERMISSION_DENIED", "Storage permission is required to save to DCIM/Notepnp", null)
            return
        }

        performExportAsync(args, result)
    }

    private fun resolveExtension(uri: Uri): String {
        val mime = contentResolver.getType(uri)?.lowercase() ?: ""
        return when {
            mime.contains("png") -> "png"
            mime.contains("webp") -> "webp"
            mime.contains("gif") -> "gif"
            else -> "jpg"
        }
    }

    private fun performExportAsync(args: PendingExportArgs, result: MethodChannel.Result) {
        Thread {
            try {
                val isJpeg = args.format.equals("jpeg", ignoreCase = true) ||
                    args.format.equals("jpg", ignoreCase = true)
                val mimeType = if (isJpeg) "image/jpeg" else "image/png"
                val outputBytes = if (isJpeg) {
                    encodeAsJpeg(args.pngBytes, args.quality)
                } else {
                    args.pngBytes
                }

                val savedPath = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    saveViaMediaStore(outputBytes, args.fileName, mimeType)
                } else {
                    saveLegacyDcim(outputBytes, args.fileName, mimeType)
                }

                runOnUiThread {
                    result.success(savedPath)
                }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error("EXPORT_FAILED", e.message ?: "Failed to export image", null)
                }
            }
        }.start()
    }

    private fun encodeAsJpeg(pngBytes: ByteArray, quality: Int): ByteArray {
        val decoded = BitmapFactory.decodeByteArray(pngBytes, 0, pngBytes.size)
            ?: throw IllegalStateException("Could not decode rendered canvas image")
        val rgbBitmap = if (decoded.hasAlpha()) {
            val flattened = Bitmap.createBitmap(
                decoded.width,
                decoded.height,
                Bitmap.Config.ARGB_8888,
            )
            val canvas = Canvas(flattened)
            canvas.drawColor(Color.WHITE)
            canvas.drawBitmap(decoded, 0f, 0f, null)
            decoded.recycle()
            flattened
        } else {
            decoded
        }
        val baos = ByteArrayOutputStream()
        rgbBitmap.compress(Bitmap.CompressFormat.JPEG, quality.coerceIn(10, 100), baos)
        rgbBitmap.recycle()
        return baos.toByteArray()
    }

    private fun saveViaMediaStore(bytes: ByteArray, fileName: String, mimeType: String): String {
        val relativePath = "${Environment.DIRECTORY_DCIM}/Notepnp"
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
            put(MediaStore.Images.Media.MIME_TYPE, mimeType)
            put(MediaStore.Images.Media.RELATIVE_PATH, relativePath)
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val resolver = contentResolver
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("Could not create MediaStore entry")

        try {
            resolver.openOutputStream(uri)?.use { out ->
                out.write(bytes)
            } ?: throw IllegalStateException("Could not open MediaStore output stream")

            val doneValues = ContentValues().apply {
                put(MediaStore.Images.Media.IS_PENDING, 0)
            }
            resolver.update(uri, doneValues, null, null)
            return "$relativePath/$fileName"
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    }

    private fun saveLegacyDcim(bytes: ByteArray, fileName: String, mimeType: String): String {
        @Suppress("DEPRECATION")
        val dcimDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DCIM)
        val outDir = File(dcimDir, "Notepnp")
        if (!outDir.exists() && !outDir.mkdirs()) {
            throw IllegalStateException("Could not create DCIM/Notepnp directory")
        }
        val outFile = File(outDir, fileName)
        FileOutputStream(outFile).use { it.write(bytes) }
        MediaScannerConnection.scanFile(
            this,
            arrayOf(outFile.absolutePath),
            arrayOf(mimeType),
            null,
        )
        return outFile.absolutePath
    }
}
