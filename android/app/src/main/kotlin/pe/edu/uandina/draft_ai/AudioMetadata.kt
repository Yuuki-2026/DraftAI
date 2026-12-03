package pe.edu.uandina.draft_ai

import android.media.MediaMetadataRetriever
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.FileInputStream

internal object AudioMetadata {
    fun register(messenger: BinaryMessenger) {
        MethodChannel(
            messenger, "draftai/audio", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, result ->
            if (call.method != "duration") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.arguments as? String
            if (path.isNullOrBlank()) {
                result.error("invalid_audio", "Missing audio file", null)
                return@setMethodCallHandler
            }
            try {
                result.success(duration(path))
            } catch (_: Exception) {
                result.error("invalid_audio", "Cannot read this recording", null)
            }
        }
    }

    private fun duration(path: String): Long = FileInputStream(path).use { input ->
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(input.fd)
            require(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes")
            require(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO) != "yes")
            val milliseconds = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()
            require(milliseconds != null && milliseconds > 0)
            milliseconds
        } finally {
            retriever.release()
        }
    }
}
