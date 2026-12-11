@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package io.github.duong6003.imhere

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.camera.video.VideoRecordEvent
import androidx.core.graphics.scale
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.Clock
import androidx.media3.effect.Presentation
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultDecoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ExoPlayerAssetLoader
import androidx.media3.transformer.Transformer
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

internal const val VIDEO_HOLD_MS = 220L
internal const val VIDEO_MIN_MS = 400L
internal const val VIDEO_MAX_MS = 5_000L

internal enum class RecordingOutcome { Video, Photo, Retry }

internal fun recordingOutcome(durationMs: Long, error: Int, stopped: Boolean): RecordingOutcome {
    val usable = error == VideoRecordEvent.Finalize.ERROR_NONE ||
        error == VideoRecordEvent.Finalize.ERROR_DURATION_LIMIT_REACHED
    return when {
        usable && durationMs >= VIDEO_MIN_MS -> RecordingOutcome.Video
        usable || (stopped && durationMs < VIDEO_MIN_MS) ||
            error == VideoRecordEvent.Finalize.ERROR_NO_VALID_DATA -> RecordingOutcome.Photo
        else -> RecordingOutcome.Retry
    }
}

// Android 37's ranchu AVC decoder can initialize and then reject input buffers.
internal val selfieDecoder: MediaCodecSelector
    get() = if (Build.VERSION.SDK_INT >= 37 && Build.HARDWARE == "ranchu") {
        MediaCodecSelector.PREFER_SOFTWARE
    } else MediaCodecSelector.DEFAULT

internal fun posterTimeUs(durationMs: Long): Long = if (durationMs <= 600) durationMs * 500 else 500_000

internal fun videoCropUnits(width: Int, height: Int, compact: Boolean): Int =
    minOf(width / 7, height / 10, if (compact) 64 else 102) / 2 * 2

internal data class SelfieVideo(val file: File, val durationMs: Long, val hasAudio: Boolean) {
    companion object {
        fun read(file: File): SelfieVideo = file.withVideoMetadata {
            val duration = value(MediaMetadataRetriever.METADATA_KEY_DURATION)
            SelfieVideo(file, duration, hasAudioTrack())
        }

        fun hasAudio(file: File): Boolean = file.withVideoMetadata { hasAudioTrack() }
    }

    fun poster(compact: Boolean): Bitmap = file.withVideoMetadata {
        val source = checkNotNull(getFrameAtTime(posterTimeUs(durationMs), MediaMetadataRetriever.OPTION_CLOSEST))
        var crop = source
        var poster: Bitmap? = null
        try {
            val cropUnits = minOf(source.width / 7, source.height / 10)
            check(cropUnits > 0)
            val width = cropUnits * 7
            val height = cropUnits * 10
            crop = Bitmap.createBitmap(source, (source.width - width) / 2, (source.height - height) / 2, width, height)
            val units = videoCropUnits(source.width, source.height, compact)
            crop.scale(units * 7, units * 10).also { poster = it }
        } finally {
            if (crop !== source && crop !== poster) crop.recycle()
            if (source !== poster) source.recycle()
        }
    }
}

internal suspend fun SelfieVideo.export(context: Context, output: File, compact: Boolean) {
    val units = withContext(Dispatchers.IO) {
        file.withVideoMetadata {
            val width = value(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH).toInt()
            val height = value(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT).toInt()
            val sideways = value(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION) % 180 != 0L
            videoCropUnits(if (sideways) height else width, if (sideways) width else height, compact)
        }
    }
    check(units > 0)
    withContext(Dispatchers.Main.immediate) {
        suspendCancellableCoroutine { result ->
            val item = MediaItem.Builder().setUri(Uri.fromFile(file)).apply {
                if (durationMs > VIDEO_MAX_MS) {
                    setClippingConfiguration(MediaItem.ClippingConfiguration.Builder().setEndPositionMs(VIDEO_MAX_MS).build())
                }
            }.build()
            val crop = Presentation.createForWidthAndHeight(units * 7, units * 10, Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP)
            val edit = EditedMediaItem.Builder(item)
                .setEffects(Effects(emptyList(), listOf(crop))).build()
            val decoders = DefaultDecoderFactory.Builder(context).setMediaCodecSelector(selfieDecoder)
                .setEnableDecoderFallback(true).build()
            val transformer = Transformer.Builder(context).setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAssetLoaderFactory(ExoPlayerAssetLoader.Factory(context, decoders, Clock.DEFAULT))
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) = result.resume(Unit)

                    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                        Log.w("SelfieVideo", "Video export failed", exportException)
                        result.resumeWithException(exportException)
                    }
                }).build()
            val handler = Handler(Looper.getMainLooper())
            result.invokeOnCancellation {
                handler.post {
                    transformer.cancel()
                    output.delete()
                }
            }
            transformer.start(edit, output.path)
        }
    }
}

private inline fun <T> File.withVideoMetadata(read: MediaMetadataRetriever.() -> T): T {
    val metadata = MediaMetadataRetriever()
    return try {
        metadata.setDataSource(path)
        metadata.read()
    } finally {
        metadata.release()
    }
}

private fun MediaMetadataRetriever.value(key: Int): Long = checkNotNull(extractMetadata(key)?.toLongOrNull())

private fun MediaMetadataRetriever.hasAudioTrack(): Boolean =
    extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes"
