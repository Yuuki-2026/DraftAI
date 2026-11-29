package pe.edu.uandina.draft_ai

import android.content.ClipboardManager
import android.content.ContentResolver
import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream

internal object ClipboardImage {
    private const val MAX_BYTES = 15 * 1024 * 1024
    private const val IMAGE_MIME_PATTERN = "image/*"

    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(
            messenger,
            "draftai/clipboard",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            if (call.method != "readImage") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                result.success(readImage(context))
            } catch (_: ImageTooLargeException) {
                result.error("clipboard_image_too_large", null, null)
            } catch (_: Exception) {
                result.error("clipboard_image_unavailable", null, null)
            }
        }
    }

    private fun readImage(context: Context): ByteArray? {
        val clipboard = context.getSystemService(ClipboardManager::class.java)
        val clip = clipboard?.primaryClip ?: return null
        val resolver = context.contentResolver
        val singleImage = clip.itemCount == 1 &&
            clip.description.hasMimeType(IMAGE_MIME_PATTERN)
        for (index in 0 until clip.itemCount) {
            val uri = clip.getItemAt(index).uri ?: continue
            if (uri.scheme != ContentResolver.SCHEME_CONTENT) continue
            if (!singleImage && resolver.getType(uri)?.startsWith("image/") != true) continue
            val stream = resolver.openInputStream(uri) ?: throw IOException()
            return stream.use(::readBounded)
        }
        return null
    }

    private fun readBounded(input: InputStream): ByteArray {
        val output = ByteArrayOutputStream()
        val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
        var count = input.read(buffer)
        while (count != -1) {
            if (count > MAX_BYTES - output.size()) throw ImageTooLargeException()
            output.write(buffer, 0, count)
            count = input.read(buffer)
        }
        return output.toByteArray()
    }

    private class ImageTooLargeException : IOException()
}
