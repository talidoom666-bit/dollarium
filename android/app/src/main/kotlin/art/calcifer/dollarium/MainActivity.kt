package art.calcifer.dollarium

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

class MainActivity : FlutterFragmentActivity() {
    private var exportReply: MethodChannel.Result? = null
    private var exportFile: File? = null
    private val request = 6014

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dollarium/document").setMethodCallHandler { call, result ->
            if (call.method == "certificatePage") {
                renderCertificate(call.argument<String>("path"), call.argument<Int>("page"), result)
                return@setMethodCallHandler
            }
            if (call.method != "saveBackup") { result.notImplemented(); return@setMethodCallHandler }
            if (exportReply != null) { result.error("busy", null, null); return@setMethodCallHandler }
            try {
                val path = call.argument<String>("path") ?: error("No file")
                val file = File(path).canonicalFile
                require(file.parentFile == cacheDir.canonicalFile && file.name.matches(Regex("Dollarium-\\d{4}-\\d{2}-\\d{2}-[0-9a-f]{6}\\.zip")) && file.isFile)
                val chooser = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    type = "application/zip"
                    addCategory(Intent.CATEGORY_OPENABLE)
                    putExtra(Intent.EXTRA_TITLE, file.name)
                }
                exportFile = file
                exportReply = result
                startActivityForResult(chooser, request)
            } catch (_: Exception) {
                exportFile = null
                exportReply = null
                result.error("document", "Could not open document picker", null)
            }
        }
    }

    private fun renderCertificate(path: String?, index: Int?, reply: MethodChannel.Result) {
        Thread {
            try {
                require(path != null && index != null)
                val file = File(path).canonicalFile
                val privateStore = File(filesDir, "dollarium").canonicalPath + File.separator
                val pickerCache = File(cacheDir, "file_picker").canonicalPath + File.separator
                require(file.path.startsWith(privateStore) || file.path.startsWith(pickerCache))
                require(file.extension.equals("pdf", ignoreCase = true) && file.isFile)
                require(file.length() in 8..(25L * 1024 * 1024))
                val fd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
                val renderer = try {
                    PdfRenderer(fd)
                } catch (e: Exception) {
                    fd.close()
                    throw e
                }
                val result = renderer.use {
                    require(index in 0 until it.pageCount)
                    it.openPage(index).use { page ->
                        val scale = 1800f / max(page.width, page.height)
                        val width = max(1, (page.width * scale).roundToInt())
                        val height = max(1, (page.height * scale).roundToInt())
                        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                        try {
                            bitmap.eraseColor(Color.WHITE)
                            val transform = Matrix().apply { setScale(scale, scale) }
                            page.render(bitmap, null, transform, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            val buffer = ByteArrayOutputStream()
                            check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, buffer))
                            mapOf("png" to buffer.toByteArray(), "count" to it.pageCount)
                        } finally {
                            bitmap.recycle()
                        }
                    }
                }
                runOnUiThread { reply.success(result) }
            } catch (_: Exception) {
                runOnUiThread { reply.error("certificate", "Could not read the PDF page", null) }
            }
        }.start()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != request) return
        val reply = exportReply ?: return
        val file = exportFile
        exportReply = null
        exportFile = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || file == null) { reply.success(false); return }
        Thread {
            try {
                contentResolver.openOutputStream(uri, "wt")!!.use { out ->
                    file.inputStream().use { input -> input.copyTo(out, 256 * 1024) }
                }
                runOnUiThread { reply.success(true) }
            } catch (_: Exception) {
                runOnUiThread { reply.error("document", "Could not write backup", null) }
            }
        }.start()
    }
}
