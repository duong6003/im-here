@file:UseContextualSerialization(Instant::class)

package io.github.duong6003.imhere.core

import java.time.Instant
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.UseContextualSerialization
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder

typealias DayKey = String

enum class PhotoKind {
    checkIn,
    checkOut;

    val other: PhotoKind
        get() = if (this == checkIn) checkOut else checkIn
}

@Serializable
enum class CameraCaptureMode { front, back, dual }

@Serializable
enum class CameraFacing {
    front, back;

    val other get() = if (this == front) back else front
    val label get() = if (this == front) "Camera trước" else "Camera sau"
}

@Serializable
enum class PiPCorner {
    topLeading, topTrailing, bottomLeading, bottomTrailing;

    val isBottom get() = this == bottomLeading || this == bottomTrailing
    val isTrailing get() = this == topTrailing || this == bottomTrailing
    val spoken get() = "${if (isBottom) "dưới" else "trên"} ${if (isTrailing) "phải" else "trái"}"
}

@Serializable
data class CheckOut(
    val time: Instant,
    val photoFile: String? = null,
    val videoFile: String? = null,
    val secondaryPhotoFile: String? = null,
    val cameraMode: CameraCaptureMode? = null,
    val primaryCamera: CameraFacing? = null,
    val pipCorner: PiPCorner? = null,
)

enum class HalfDayStatus { missingOut, missingIn }

@Serializable(with = CheckInSerializer::class)
data class CheckIn(
    val time: Instant?,
    val photoFile: String,
    val videoFile: String? = null,
    val checkOut: CheckOut? = null,
    val secondaryPhotoFile: String? = null,
    val cameraMode: CameraCaptureMode? = null,
    val primaryCamera: CameraFacing? = null,
    val pipCorner: PiPCorner? = null,
) {
    val arrivalTime: Instant?
        get() = if (checkOut != null && photoFile.isEmpty() && videoFile == null) null else time

    val halfDayStatus: HalfDayStatus?
        get() = when {
            arrivalTime == null && checkOut != null -> HalfDayStatus.missingIn
            checkOut?.photoFile == null -> HalfDayStatus.missingOut
            else -> null
        }

    val coverKind get() = if (halfDayStatus == HalfDayStatus.missingIn) PhotoKind.checkOut else PhotoKind.checkIn

    val isBackCameraOnly: Boolean
        get() {
            val modes = buildList {
                if (photoFile.isNotEmpty() || videoFile != null) add(mode(PhotoKind.checkIn))
                if (!checkOut?.photoFile.isNullOrEmpty() || checkOut?.videoFile != null) add(mode(PhotoKind.checkOut))
            }
            return modes.isNotEmpty() && modes.all { it == CameraCaptureMode.back }
        }

    fun mode(kind: PhotoKind) =
        (if (kind == PhotoKind.checkIn) cameraMode else checkOut?.cameraMode) ?: CameraCaptureMode.front

    fun facing(kind: PhotoKind) =
        (if (kind == PhotoKind.checkIn) primaryCamera else checkOut?.primaryCamera) ?: CameraFacing.front

    fun corner(kind: PhotoKind) =
        (if (kind == PhotoKind.checkIn) pipCorner else checkOut?.pipCorner) ?: PiPCorner.topLeading

    fun secondaryFile(kind: PhotoKind) =
        if (kind == PhotoKind.checkIn) secondaryPhotoFile else checkOut?.secondaryPhotoFile

    fun isCompositeVideo(kind: PhotoKind): Boolean {
        val video = if (kind == PhotoKind.checkIn) videoFile else checkOut?.videoFile
        return video != null && mode(kind) == CameraCaptureMode.dual && secondaryFile(kind) == null
    }

    fun cameraAccessibilitySuffix(kind: PhotoKind): String = when {
        mode(kind) == CameraCaptureMode.dual -> if (isCompositeVideo(kind)) {
            ", video cả hai camera" + if (facing(kind) == CameraFacing.back) ", góc chính camera sau" else ""
        } else {
            ", ảnh cả hai camera" + if (facing(kind) == CameraFacing.back) ", ảnh chính camera sau" else ""
        }
        isBackCameraOnly -> ", chỉ camera sau"
        else -> ""
    }

    fun mediaNames() = listOfNotNull(
        photoFile, videoFile, secondaryPhotoFile, checkOut?.photoFile, checkOut?.videoFile, checkOut?.secondaryPhotoFile,
    )

}

internal object CheckInSerializer : KSerializer<CheckIn> {
    @Serializable
    private data class Fields(
        val time: Instant? = null,
        val photoFile: String? = null,
        val videoFile: String? = null,
        val checkOut: CheckOut? = null,
        val secondaryPhotoFile: String? = null,
        val cameraMode: CameraCaptureMode? = null,
        val primaryCamera: CameraFacing? = null,
        val pipCorner: PiPCorner? = null,
    )

    private val fields = Fields.serializer()
    override val descriptor = fields.descriptor

    override fun deserialize(decoder: Decoder): CheckIn {
        val entry = decoder.decodeSerializableValue(fields)
        if (entry.checkOut == null && (entry.time == null || entry.photoFile == null)) {
            throw SerializationException("Check-in without checkout requires time and photoFile")
        }
        return CheckIn(
            entry.time, entry.photoFile.orEmpty(), entry.videoFile, entry.checkOut,
            entry.secondaryPhotoFile, entry.cameraMode, entry.primaryCamera, entry.pipCorner,
        )
    }

    override fun serialize(encoder: Encoder, value: CheckIn) {
        encoder.encodeSerializableValue(fields, Fields(
            value.time, value.photoFile, value.videoFile, value.checkOut,
            value.secondaryPhotoFile, value.cameraMode, value.primaryCamera, value.pipCorner,
        ))
    }
}

@Serializable
data class AttendanceData(
    val checkins: Map<DayKey, CheckIn> = emptyMap(),
    val workDays: Set<Int> = setOf(2, 3, 4, 5, 6),
    val offDays: Set<DayKey> = emptySet(),
    val overtimeDays: Set<DayKey> = emptySet(),
    val workStartHour: Int = 9,
    val workStartMinute: Int = 0,
    val remindersOn: Boolean = true,
    val workEndHour: Int = 18,
    val workEndMinute: Int = 0,
    val checkoutRemindersOn: Boolean = false,
    val photoRetentionDays: Int? = null,
    val compactPhotos: Boolean = false,
    val reminderRepeats: Int = 1,
    val reminderRepeatMinutes: Int = 10,
    val alarmRemindersOn: Boolean = false,
)
