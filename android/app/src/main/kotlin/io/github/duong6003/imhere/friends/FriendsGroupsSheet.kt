package io.github.duong6003.imhere.friends

import android.app.TimePickerDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.compose.ui.platform.LocalContext
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import io.github.duong6003.imhere.core.FriendsStats
import io.github.duong6003.imhere.ui.LocalSky
import io.github.duong6003.imhere.ui.Sky
import io.github.duong6003.imhere.ui.SkyText

internal fun copyGroupLink(context: Context, group: GroupItem) {
    val link = FriendsStats.buildGroupShareLink(group.inviteCode)
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
    clipboard.setPrimaryClip(ClipData.newPlainText("Group invite link", link))
}

internal fun shareGroupLink(context: Context, group: GroupItem) {
    val link = FriendsStats.buildGroupShareLink(group.inviteCode)
    val text = "Tham gia nhóm \"${group.name}\" trên imin để xem ảnh chấm công cùng nhau:\n$link\nHoặc nhập mã nhóm: ${group.inviteCode}"
    val send = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_SUBJECT, "Mời vào nhóm ${group.name}")
        putExtra(Intent.EXTRA_TEXT, text)
    }
    context.startActivity(Intent.createChooser(send, "Chia sẻ link nhóm"))
}

@Composable
internal fun CreateGroupDialog(
    onDismiss: () -> Unit,
    onCreate: (name: String, startH: Int, startM: Int, endH: Int, endM: Int) -> Unit,
) {
    val context = LocalContext.current
    var name by remember { mutableStateOf("") }
    var startHour by remember { mutableStateOf(9) }
    var startMinute by remember { mutableStateOf(0) }
    var endHour by remember { mutableStateOf(18) }
    var endMinute by remember { mutableStateOf(0) }

    fun pickTime(h: Int, m: Int, onPicked: (Int, Int) -> Unit) {
        TimePickerDialog(context, { _, nh, nm -> onPicked(nh, nm) }, h, m, true).show()
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Tạo nhóm mới") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    "Giờ vào & tan làm của nhóm sẽ ghi đè cài đặt cá nhân cho mọi thành viên khi tham gia.",
                    style = SkyText.footnote,
                )
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text("Tên nhóm (VD: Team Dev, Công ty ABC)") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(
                        onClick = { pickTime(startHour, startMinute) { h, m -> startHour = h; startMinute = m } },
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Text("Giờ vào làm: %02d:%02d".format(startHour, startMinute))
                    }
                    OutlinedButton(
                        onClick = { pickTime(endHour, endMinute) { h, m -> endHour = h; endMinute = m } },
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Text("Giờ tan làm: %02d:%02d".format(endHour, endMinute))
                    }
                }
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    val clean = name.trim()
                    if (clean.isNotEmpty()) onCreate(clean, startHour, startMinute, endHour, endMinute)
                },
                enabled = name.trim().isNotEmpty(),
            ) {
                Text("Tạo nhóm")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Huỷ") }
        },
    )
}

@Composable
internal fun JoinGroupDialog(
    onDismiss: () -> Unit,
    onJoin: (String) -> Unit,
) {
    var rawInput by remember { mutableStateOf("") }
    val valid = FriendsStats.extractInviteCode(rawInput) != null
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Tham gia nhóm") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    "Dán link chia sẻ (imhere://join?code=...) hoặc nhập mã nhóm do đồng nghiệp gửi.",
                    style = SkyText.footnote,
                )
                OutlinedTextField(
                    value = rawInput,
                    onValueChange = { rawInput = it },
                    label = { Text("Mã nhóm hoặc link tham gia") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        },
        confirmButton = {
            TextButton(
                onClick = { onJoin(rawInput) },
                enabled = valid,
            ) {
                Text("Tham gia")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Huỷ") }
        },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun GroupDetailsSheet(
    group: GroupItem,
    currentUserId: String,
    onDismiss: () -> Unit,
    onCopyLink: () -> Unit,
    onShareLink: () -> Unit,
    onUpdateSchedule: (Int, Int, Int, Int) -> Unit,
    onApproveMember: (String) -> Unit,
    onRejectOrRemoveMember: (String) -> Unit,
    onSetRole: (String, String) -> Unit,
    onLeaveGroup: () -> Unit,
) {
    val sky = LocalSky.current
    val context = LocalContext.current
    val shareLink = remember(group.inviteCode) { FriendsStats.buildGroupShareLink(group.inviteCode) }
    val pending = group.pendingMembers
    val approved = group.approvedMembers
    var startH by remember(group.id, group.workStartHour) { mutableStateOf(group.workStartHour) }
    var startM by remember(group.id, group.workStartMinute) { mutableStateOf(group.workStartMinute) }
    var endH by remember(group.id, group.workEndHour) { mutableStateOf(group.workEndHour) }
    var endM by remember(group.id, group.workEndMinute) { mutableStateOf(group.workEndMinute) }

    fun pickTime(h: Int, m: Int, onPicked: (Int, Int) -> Unit) {
        TimePickerDialog(context, { _, nh, nm -> onPicked(nh, nm) }, h, m, true).show()
    }

    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp, vertical = 8.dp)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(group.name, style = SkyText.title2, color = sky.ink)

            if (group.myStatus == "pending") {
                Column(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(16.dp))
                        .background(sky.surface)
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text("Đang chờ phê duyệt", style = SkyText.headline, color = sky.accentText)
                    Text(
                        "Trưởng nhóm hoặc Phó nhóm cần duyệt trước khi bạn xem được ảnh của nhóm.",
                        style = SkyText.caption,
                        color = sky.inkSecondary,
                    )
                }
            }

            Column(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(sky.surface)
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    "Giờ làm việc công ty: %02d:%02d – %02d:%02d".format(startH, startM, endH, endM),
                    style = SkyText.headline,
                    color = sky.ink,
                )
                Text(
                    "Tự động ghi đè giờ vào/tan làm cá nhân cho toàn bộ thành viên đã duyệt.",
                    style = SkyText.caption,
                    color = sky.inkSecondary,
                )
                if (group.canManage) {
                    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(
                            onClick = {
                                pickTime(startH, startM) { h, m ->
                                    startH = h; startM = m
                                    onUpdateSchedule(h, m, endH, endM)
                                }
                            },
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Text("Giờ vào làm: %02d:%02d".format(startH, startM))
                        }
                        OutlinedButton(
                            onClick = {
                                pickTime(endH, endM) { h, m ->
                                    endH = h; endM = m
                                    onUpdateSchedule(startH, startM, h, m)
                                }
                            },
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Text("Giờ tan làm: %02d:%02d".format(endH, endM))
                        }
                    }
                }
            }

            Column(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(sky.surface)
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text("Mã mời: ${group.inviteCode}", style = SkyText.headline, fontWeight = FontWeight.Bold, color = sky.ink)
                Text(shareLink, style = SkyText.caption, color = sky.inkSecondary)
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(
                        onClick = onCopyLink,
                        modifier = Modifier.fillMaxWidth(),
                        colors = ButtonDefaults.buttonColors(containerColor = sky.accent, contentColor = Sky.onPhoto),
                    ) {
                        Text("Sao chép link")
                    }
                    OutlinedButton(onClick = onShareLink, modifier = Modifier.fillMaxWidth()) {
                        Text("Chia sẻ link")
                    }
                }
            }

            if (group.canManage && pending.isNotEmpty()) {
                Text("Chờ phê duyệt (${pending.size})", style = SkyText.roundedFootnote, color = sky.accentText)
                pending.forEach { member ->
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(sky.surface)
                            .padding(12.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(member.profile.displayName, style = SkyText.headline, color = sky.ink)
                            Text("@${member.profile.username}", style = SkyText.caption, color = sky.inkSecondary)
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            TextButton(onClick = { onApproveMember(member.profile.id) }) {
                                Text("Duyệt", color = sky.accent)
                            }
                            TextButton(onClick = { onRejectOrRemoveMember(member.profile.id) }) {
                                Text("Từ chối", color = sky.inkSecondary)
                            }
                        }
                    }
                }
            }

            Text("Thành viên (${approved.size})", style = SkyText.roundedFootnote, color = sky.inkSecondary)
            approved.forEach { member ->
                val isSelf = member.profile.id == currentUserId
                val roleLabel = when (member.role) {
                    "owner" -> "Trưởng nhóm"
                    "deputy" -> "Phó nhóm"
                    else -> null
                }
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(sky.surface)
                        .padding(12.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(
                            if (isSelf) "${member.profile.displayName} (Bạn)" else member.profile.displayName,
                            style = SkyText.headline,
                            color = sky.ink,
                        )
                        val sub = if (roleLabel != null) "@${member.profile.username} · $roleLabel" else "@${member.profile.username}"
                        Text(sub, style = SkyText.caption, color = if (roleLabel != null) sky.accentText else sky.inkSecondary)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
                        if (group.isOwner && !isSelf && member.role != "owner") {
                            val nextRole = if (member.role == "deputy") "member" else "deputy"
                            val actionLabel = if (member.role == "deputy") "Bỏ phó" else "Lập phó"
                            TextButton(onClick = { onSetRole(member.profile.id, nextRole) }) {
                                Text(actionLabel, color = sky.accent)
                            }
                        }
                        if (group.canManage && !isSelf && member.role != "owner" && (group.isOwner || member.role == "member")) {
                            TextButton(onClick = { onRejectOrRemoveMember(member.profile.id) }) {
                                Text("Xoá", color = sky.inkSecondary)
                            }
                        }
                    }
                }
            }

            OutlinedButton(
                onClick = {
                    onLeaveGroup()
                    onDismiss()
                },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(if (group.myStatus == "pending") "Huỷ yêu cầu tham gia" else "Rời nhóm", color = sky.accentText)
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}
