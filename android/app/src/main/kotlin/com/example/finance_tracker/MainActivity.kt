package com.example.finance_tracker

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null

    /// The text to write once the user picks where to save it.
    private var pendingText: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Lets the import screen pick a file with the system picker and read
        // it as text, and the export screen save text to a file the user
        // chooses. Both complete with null or false when nothing was picked.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "between/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openText" -> open(result, OPEN_TEXT)
                    "openBytes" -> open(result, OPEN_BYTES)
                    // Copies a chosen file into the app, for ones too big to
                    // pass through here. Completes with where it is.
                    "keepFile" -> {
                        pendingName = call.argument<String>("name")
                            ?: return@setMethodCallHandler result.error("args", "name is required", null)
                        open(result, KEEP_FILE)
                    }
                    // Where the app looks for files kept or put there by a
                    // computer, and whether this phone can run a model.
                    "device" -> result.success(
                        mapOf(
                            "folders" to listOfNotNull(filesDir.path, getExternalFilesDir(null)?.path),
                            "sdk" to Build.VERSION.SDK_INT,
                            "arm64" to Build.SUPPORTED_ABIS.contains("arm64-v8a"),
                        ),
                    )
                    "saveText" -> {
                        val name = call.argument<String>("name")
                        val mime = call.argument<String>("mime")
                        val text = call.argument<String>("text")
                        if (name == null || mime == null || text == null) {
                            return@setMethodCallHandler result.error("args", "name, mime and text are required", null)
                        }
                        cancelPending()
                        pending = result
                        pendingText = text
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType(mime)
                            .putExtra(Intent.EXTRA_TITLE, name)
                        startActivityForResult(intent, SAVE_TEXT)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// What to call the file being kept.
    private var pendingName: String? = null

    private fun open(result: MethodChannel.Result, request: Int) {
        cancelPending()
        pending = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
        startActivityForResult(intent, request)
    }

    /// Copies [uri] to a new file in the app's own folder, away from the
    /// screen's thread, and moves it into place only once it is whole.
    private fun keep(uri: Uri, name: String, result: MethodChannel.Result) {
        val main = Handler(Looper.getMainLooper())
        thread {
            val part = File(filesDir, "$name.part")
            try {
                val input = contentResolver.openInputStream(uri) ?: throw IOException("Couldn't open the file")
                input.use { from -> part.outputStream().use { to -> from.copyTo(to, 1 shl 20) } }
                val file = File(filesDir, name)
                if (!part.renameTo(file)) throw IOException("Couldn't keep the file")
                main.post { result.success(file.path) }
            } catch (error: Exception) {
                part.delete()
                main.post { result.error("read", error.message, null) }
            }
        }
    }

    /// Completes a request still waiting on the picker as if nothing was picked.
    private fun cancelPending() {
        val result = pending ?: return
        val wasSave = pendingText != null
        pending = null
        pendingText = null
        result.success(if (wasSave) false else null)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode !in OPEN_TEXT..KEEP_FILE) return
        val result = pending ?: return
        val text = pendingText
        pending = null
        pendingText = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            return result.success(if (requestCode == SAVE_TEXT) false else null)
        }
        try {
            if (requestCode == KEEP_FILE) {
                keep(uri, File(pendingName ?: return result.success(null)).name, result)
            } else if (requestCode == OPEN_BYTES) {
                val read = contentResolver.openInputStream(uri)?.use { it.readNBytesUpTo(MAX_BYTES + 1) }
                if (read != null && read.size > MAX_BYTES) {
                    result.error("size", "The file is too big", null)
                } else {
                    result.success(read)
                }
            } else if (requestCode == OPEN_TEXT) {
                val read = contentResolver.openInputStream(uri)?.use { it.readBytes().toString(Charsets.UTF_8) }
                result.success(read)
            } else {
                // "wt" truncates, so overwriting a longer file leaves no tail.
                val stream = contentResolver.openOutputStream(uri, "wt")
                    ?: return result.error("write", "Couldn't open the file", null)
                stream.use { it.write((text ?: "").toByteArray(Charsets.UTF_8)) }
                result.success(true)
            }
        } catch (error: Exception) {
            result.error(if (requestCode == SAVE_TEXT) "write" else "read", error.message, null)
        }
    }

    private companion object {
        const val OPEN_TEXT = 4101
        const val SAVE_TEXT = 4102
        const val OPEN_BYTES = 4103
        const val KEEP_FILE = 4104

        /// Far more than any statement, and little enough to hold at once.
        const val MAX_BYTES = 20 * 1024 * 1024

        fun java.io.InputStream.readNBytesUpTo(limit: Int): ByteArray {
            val out = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            while (out.size() < limit) {
                val count = read(buffer, 0, minOf(buffer.size, limit - out.size()))
                if (count < 0) break
                out.write(buffer, 0, count)
            }
            return out.toByteArray()
        }
    }
}
