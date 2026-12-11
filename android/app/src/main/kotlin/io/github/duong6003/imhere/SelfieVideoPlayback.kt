@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package io.github.duong6003.imhere

import android.net.Uri
import android.util.Log
import android.view.LayoutInflater
import android.widget.FrameLayout
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import androidx.media3.common.AudioAttributes
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import io.github.duong6003.imhere.ui.LocalReduceMotion
import io.github.duong6003.imhere.ui.GlassAction
import io.github.duong6003.imhere.ui.LocalMediaRevision
import io.github.duong6003.imhere.ui.LocalSky
import io.github.duong6003.imhere.ui.Sky
import io.github.duong6003.imhere.ui.SkyText
import io.github.duong6003.imhere.ui.motionClick
import java.io.File
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable
internal fun SelfieVideoPlayback(file: File, active: Boolean, hasAudio: Boolean? = null) {
    val context = LocalContext.current
    val reduced = LocalReduceMotion.current
    val resumed = LocalLifecycleOwner.current.lifecycle.currentStateAsState().value == Lifecycle.State.RESUMED
    if (!active || !resumed) return
    val revision = LocalMediaRevision.current.second
    val detectedAudio by produceState(false, file, revision, hasAudio) {
        value = false
        value = hasAudio ?: withContext(Dispatchers.IO) {
            runCatching { SelfieVideo.hasAudio(file) }
                .onFailure { Log.w("SelfieVideoPlayback", "Could not read video audio track", it) }
                .getOrDefault(false)
        }
    }
    var muted by remember(file, revision) { mutableStateOf(true) }
    var playOnce by remember(file, reduced) { mutableStateOf(false) }
    var failed by remember(file) { mutableStateOf(false) }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        if ((!reduced || playOnce) && !failed) {
            var ready by remember(file) { mutableStateOf(false) }
            var player by remember(file) { mutableStateOf<ExoPlayer?>(null) }
            DisposableEffect(context, file, revision, reduced) {
                val renderers = DefaultRenderersFactory(context).setMediaCodecSelector(selfieDecoder).setEnableDecoderFallback(true)
                val instance = ExoPlayer.Builder(context, renderers).build().apply {
                    volume = 0f
                    repeatMode = if (reduced) Player.REPEAT_MODE_OFF else Player.REPEAT_MODE_ONE
                    addListener(object : Player.Listener {
                        override fun onRenderedFirstFrame() { ready = true }
                        override fun onPlaybackStateChanged(playbackState: Int) {
                            if (playbackState == Player.STATE_ENDED) playOnce = false
                        }
                        override fun onPlayerError(error: PlaybackException) {
                            failed = true
                            playOnce = false
                        }
                    })
                    setMediaItem(MediaItem.fromUri(Uri.fromFile(file)))
                    prepare()
                    playWhenReady = true
                }
                player = instance
                onDispose {
                    instance.release()
                    player = null
                    ready = false
                }
            }
            LaunchedEffect(player, muted) {
                player?.apply {
                    setAudioAttributes(AudioAttributes.DEFAULT, !muted)
                    volume = if (muted) 0f else 1f
                }
            }
            AndroidView(
                factory = { context ->
                    LayoutInflater.from(context).inflate(R.layout.selfie_video_player, FrameLayout(context), false) as PlayerView
                },
                modifier = Modifier.fillMaxSize().graphicsLayer { alpha = if (ready) 1f else 0f },
                update = { it.player = player },
                onRelease = { it.player = null },
            )
        }
        if (reduced && !playOnce) {
            Box(
                Modifier.size(56.dp).clip(CircleShape).background(Sky.photoScrim.copy(alpha = .6f))
                    .border(1.dp, LocalSky.current.softCardBorder, CircleShape)
                    .motionClick(label = "Phát video") {
                        failed = false
                        playOnce = true
                    }.semantics { contentDescription = "Phát video" },
                contentAlignment = Alignment.Center,
            ) {
                Icon(painterResource(R.drawable.ic_play), null,
                    Modifier.offset(x = 1.5.dp).size(20.dp), tint = Sky.onPhoto)
            }
        }
        if (detectedAudio && !failed) {
            GlassAction(
                if (muted) "Bật tiếng video" else "Tắt tiếng video",
                { muted = !muted },
                Modifier.align(Alignment.TopEnd).padding(14.dp),
                icon = if (muted) R.drawable.ic_sound_off else R.drawable.ic_sound_on,
                iconOnly = true,
            )
        }
    }
}

@Composable
internal fun VideoBadge(card: Boolean, modifier: Modifier = Modifier) {
    Box(
        modifier.size(if (card) 26.dp else 16.dp).background(Sky.photoScrim.copy(alpha = .6f), CircleShape)
            .semantics { hideFromAccessibility() },
        contentAlignment = Alignment.Center,
    ) {
        Icon(painterResource(R.drawable.ic_play), null, Modifier.offset(x = .5.dp).size(if (card) 11.dp else 8.dp),
            tint = Sky.onPhoto)
    }
}

@Composable
internal fun VideoDurationPill(video: SelfieVideo, modifier: Modifier = Modifier) {
    val seconds = String.format(Locale.forLanguageTag("vi-VN"), "%.1f", video.durationMs.coerceAtMost(VIDEO_MAX_MS) / 1000.0)
    Row(
        modifier.background(Sky.photoScrim.copy(alpha = .65f), CircleShape).padding(horizontal = 10.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_play), null, Modifier.size(9.dp), tint = Sky.onPhoto)
        Text(if (video.hasAudio) "${seconds}s" else "${seconds}s · Không tiếng", color = Sky.onPhoto, style = SkyText.roundedFootnote.copy(
            fontSize = SkyText.caption.fontSize, lineHeight = SkyText.caption.lineHeight,
        ))
    }
}
