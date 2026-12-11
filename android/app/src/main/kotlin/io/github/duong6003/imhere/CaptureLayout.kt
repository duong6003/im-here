package io.github.duong6003.imhere

import io.github.duong6003.imhere.core.CameraCaptureMode
import io.github.duong6003.imhere.core.CameraFacing
import io.github.duong6003.imhere.core.PiPCorner

internal data class CaptureLayout(
    val primary: CameraFacing = CameraFacing.front,
    val corner: PiPCorner? = null,
    val compositeVideo: Boolean = false,
) {
    val hasSeparatePhoto get() = corner != null && !compositeVideo
    val mode get() = when {
        corner != null -> CameraCaptureMode.dual
        primary == CameraFacing.back -> CameraCaptureMode.back
        else -> null
    }
}

internal fun nearestPiPCorner(x: Float, y: Float, width: Float, height: Float): PiPCorner =
    PiPCorner.entries.first { it.isTrailing == (x >= width / 2) && it.isBottom == (y >= height / 2) }
