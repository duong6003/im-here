package io.github.duong6003.imhere.friends

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.duong6003.imhere.ui.LocalSky
import io.github.duong6003.imhere.ui.Sky
import io.github.duong6003.imhere.ui.SkyText
import java.io.ByteArrayOutputStream

@Composable
internal fun ProfileAvatar(
    profile: SocialProfile?,
    friendsVm: FriendsViewModel,
    size: Dp = 36.dp,
    overrideBitmap: Bitmap? = null,
) {
    val sky = LocalSky.current
    val remoteBitmap by produceState<Bitmap?>(null, profile?.avatarUrl) {
        value = profile?.avatarUrl?.takeIf { it.isNotBlank() }?.let { friendsVm.loadBitmap(it, maxDimension = 160) }
    }
    val bmp = overrideBitmap ?: remoteBitmap
    val initial = profile?.displayName?.trim()?.firstOrNull()?.uppercaseChar()?.toString() ?: "U"

    Box(
        Modifier
            .size(size)
            .clip(CircleShape)
            .background(sky.accent.copy(alpha = 0.22f)),
        contentAlignment = Alignment.Center,
    ) {
        if (bmp != null) {
            Image(
                bitmap = bmp.asImageBitmap(),
                contentDescription = profile?.displayName ?: "Ảnh đại diện",
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            Text(
                initial,
                color = sky.accentText,
                fontWeight = FontWeight.Bold,
                fontSize = (size.value * 0.42f).sp,
            )
        }
    }
}

private fun decodeAvatarBytes(context: android.content.Context, uri: Uri): Pair<Bitmap, ByteArray>? {
    return runCatching {
        val raw = context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it) } ?: return null
        val maxSide = 512f
        val scale = minOf(maxSide / raw.width, maxSide / raw.height, 1f)
        val scaled = if (scale < 1f) {
            Bitmap.createScaledBitmap(raw, (raw.width * scale).toInt().coerceAtLeast(1), (raw.height * scale).toInt().coerceAtLeast(1), true)
        } else raw
        val out = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, 85, out)
        scaled to out.toByteArray()
    }.getOrNull()
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ProfileSettingsSheet(
    profile: SocialProfile?,
    friendsVm: FriendsViewModel,
    onDismiss: () -> Unit,
) {
    val sky = LocalSky.current
    val context = LocalContext.current
    var displayName by remember(profile?.displayName) { mutableStateOf(profile?.displayName.orEmpty()) }
    var pickedBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var pickedBytes by remember { mutableStateOf<ByteArray?>(null) }
    var newPassword by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    var localError by remember { mutableStateOf<String?>(null) }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) {
            decodeAvatarBytes(context, uri)?.let { (bmp, bytes) ->
                pickedBitmap = bmp
                pickedBytes = bytes
            }
        }
    }

    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 8.dp)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("Hồ sơ cá nhân", style = SkyText.title2, color = sky.ink)

            Row(
                Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Box(Modifier.clickable {
                    picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                }) {
                    ProfileAvatar(profile = profile, friendsVm = friendsVm, size = 64.dp, overrideBitmap = pickedBitmap)
                }
                OutlinedButton(onClick = {
                    picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                }) {
                    Text("Chọn ảnh đại diện")
                }
            }

            OutlinedTextField(
                value = displayName,
                onValueChange = { displayName = it },
                label = { Text("Tên hiển thị") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )

            Button(
                onClick = {
                    localError = null
                    friendsVm.updateProfile(displayName, pickedBytes) {
                        pickedBytes = null
                        onDismiss()
                    }
                },
                enabled = displayName.trim().isNotEmpty(),
                colors = ButtonDefaults.buttonColors(containerColor = sky.accent, contentColor = Sky.onPhoto),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text("Lưu tên & ảnh đại diện")
            }

            Spacer(Modifier.height(4.dp))
            Text("Đổi mật khẩu", style = SkyText.headline, color = sky.ink)
            OutlinedTextField(
                value = newPassword,
                onValueChange = { newPassword = it },
                label = { Text("Mật khẩu mới (>= 6 ký tự)") },
                visualTransformation = PasswordVisualTransformation(),
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = confirmPassword,
                onValueChange = { confirmPassword = it },
                label = { Text("Nhập lại mật khẩu mới") },
                visualTransformation = PasswordVisualTransformation(),
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            localError?.let { Text(it, style = SkyText.caption, color = sky.accentText) }

            OutlinedButton(
                onClick = {
                    when {
                        newPassword.length < 6 -> localError = "Mật khẩu mới cần ít nhất 6 ký tự."
                        newPassword != confirmPassword -> localError = "Mật khẩu nhập lại không khớp."
                        else -> {
                            localError = null
                            friendsVm.changePassword(newPassword) {
                                newPassword = ""
                                confirmPassword = ""
                            }
                        }
                    }
                },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text("Đổi mật khẩu")
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}
