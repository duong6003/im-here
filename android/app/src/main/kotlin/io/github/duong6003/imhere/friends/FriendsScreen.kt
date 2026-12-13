package io.github.duong6003.imhere.friends

import android.app.DatePickerDialog
import android.graphics.Bitmap
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import io.github.duong6003.imhere.core.DayText
import io.github.duong6003.imhere.core.FriendMomentInput
import io.github.duong6003.imhere.core.FriendStatsPerson
import io.github.duong6003.imhere.core.FriendsStats
import io.github.duong6003.imhere.ui.LocalFloatingTabSpace
import io.github.duong6003.imhere.ui.LocalSky
import io.github.duong6003.imhere.ui.Sky
import io.github.duong6003.imhere.ui.SkyText
import io.github.duong6003.imhere.ui.skyCard
import io.github.duong6003.imhere.ui.skyPill
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

private val REACTIONS = listOf("❤️", "🔥", "😂", "🥹", "👍")

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
internal fun FriendsScreen(
    friendsVm: FriendsViewModel,
    now: Instant,
    zone: ZoneId,
    defaultWorkStartHour: Int = 9,
    defaultWorkStartMinute: Int = 0,
) {
    val sky = LocalSky.current
    val tabSpace = LocalFloatingTabSpace.current
    val screenHeight = LocalConfiguration.current.screenHeightDp.dp

    val session = friendsVm.session
    val profile = friendsVm.profile
    val friends = friendsVm.friends
    val groups = friendsVm.groups
    val incoming = friendsVm.incomingRequests
    val outgoing = friendsVm.outgoingRequests
    val moments = friendsVm.moments
    val context = LocalContext.current

    var groupMode by remember { mutableStateOf(false) }
    var filterUserId by remember { mutableStateOf<String?>(null) }
    var selectedGroupId by remember { mutableStateOf<String?>(null) }
    var dropdownOpen by remember { mutableStateOf(false) }
    var friendsSheetOpen by remember { mutableStateOf(false) }
    var statsSheetOpen by remember { mutableStateOf(false) }
    var profileSheetOpen by remember { mutableStateOf(false) }
    var createGroupOpen by remember { mutableStateOf(false) }
    var joinGroupOpen by remember { mutableStateOf(false) }
    var groupDetailsId by remember { mutableStateOf<String?>(null) }
    var viewerStartIndex by remember { mutableStateOf<Int?>(null) }

    val selectedGroup = remember(groups, selectedGroupId) {
        groups.firstOrNull { it.id == selectedGroupId }
    }
    val activeGroupMembers = remember(groups, selectedGroup) {
        if (selectedGroup != null) {
            if (selectedGroup.myStatus == "approved") selectedGroup.approvedMembers.map { it.profile } else emptyList()
        } else {
            groups.filter { it.myStatus == "approved" }
                .flatMap { it.approvedMembers }
                .map { it.profile }
                .distinctBy { it.id }
        }
    }

    val filteredMoments = remember(moments, groupMode, filterUserId, selectedGroup, groups, activeGroupMembers) {
        if (!groupMode) {
            val personal = moments.filter { it.groupId == null }
            if (filterUserId == null) personal else personal.filter { it.senderId == filterUserId }
        } else if (selectedGroup != null) {
            val allowedIds = activeGroupMembers.map { it.id }.toSet()
            moments.filter { it.groupId == selectedGroup.id && it.senderId in allowedIds }
        } else {
            val approvedGroupIds = groups.filter { it.myStatus == "approved" }.map { it.id }.toSet()
            moments.filter { it.groupId != null && it.groupId in approvedGroupIds }
        }
    }
    val dayGroups = remember(filteredMoments, zone) {
        FriendsStats.groupMomentsByDay(filteredMoments, zone) { it.createdAt }
    }
    val indexById = remember(filteredMoments) {
        filteredMoments.mapIndexed { idx, item -> item.id to idx }.toMap()
    }

    val selectedLabel = remember(groupMode, filterUserId, friends, selectedGroup, groups) {
        if (!groupMode) {
            val match = friends.firstOrNull { it.otherProfile.id == filterUserId }
            match?.otherProfile?.displayName ?: "Tất cả bạn bè (${friends.size})"
        } else {
            selectedGroup?.let { g ->
                val statusTag = if (g.myStatus == "pending") " · Chờ duyệt" else " (${g.approvedMembers.size} TV)"
                "${g.name}$statusTag"
            } ?: "Tất cả nhóm (${groups.size})"
        }
    }

    friendsVm.errorMessage?.let { msg ->
        AlertDialog(
            onDismissRequest = friendsVm::clearMessages,
            title = { Text("Bạn bè") },
            text = { Text(msg) },
            confirmButton = { TextButton(onClick = friendsVm::clearMessages) { Text("Đóng") } },
        )
    }

    friendsVm.infoMessage?.let { msg ->
        AlertDialog(
            onDismissRequest = friendsVm::clearMessages,
            title = { Text("Thành công") },
            text = { Text(msg) },
            confirmButton = { TextButton(onClick = friendsVm::clearMessages) { Text("OK") } },
        )
    }

    if (!friendsVm.isConfigured) {
        Box(Modifier.fillMaxSize().padding(horizontal = 24.dp, vertical = 20.dp), contentAlignment = Alignment.Center) {
            Column(Modifier.fillMaxWidth().skyCard(26.dp).padding(20.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Chưa kết nối Supabase", style = SkyText.title2, color = sky.ink)
                Text(
                    "Thêm SUPABASE_URL và SUPABASE_ANON_KEY vào android/local.properties hoặc mobile/.env rồi build lại app.",
                    style = SkyText.subheadline,
                    color = sky.inkSecondary,
                )
            }
        }
        return
    }

    if (session == null) {
        AuthCard(friendsVm = friendsVm, modifier = Modifier.fillMaxSize().padding(bottom = tabSpace))
        return
    }

    Column(
        Modifier
            .fillMaxSize()
            .padding(top = 12.dp, bottom = tabSpace),
    ) {
        // Header
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(14.dp))
                    .clickable { profileSheetOpen = true }
                    .padding(vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                ProfileAvatar(profile = profile, friendsVm = friendsVm, size = 38.dp)
                Column(Modifier.weight(1f)) {
                    Text(
                        profile?.displayName ?: "Bạn bè",
                        style = SkyText.headline,
                        color = sky.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        "Hồ sơ · ${friends.size} bạn",
                        style = SkyText.caption,
                        color = sky.inkSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            Text(
                "Thống kê",
                style = SkyText.roundedFootnote,
                color = sky.ink,
                modifier = Modifier
                    .skyPill()
                    .clickable { statsSheetOpen = true }
                    .padding(horizontal = 12.dp, vertical = 8.dp),
            )
            Text(
                if (incoming.isNotEmpty()) "Kết bạn (${incoming.size})" else "Kết bạn",
                style = SkyText.roundedFootnote,
                color = sky.ink,
                modifier = Modifier
                    .skyPill()
                    .clickable { friendsSheetOpen = true }
                    .padding(horizontal = 12.dp, vertical = 8.dp),
            )
            Text(
                "Thoát",
                style = SkyText.roundedFootnote,
                color = sky.accentText,
                modifier = Modifier
                    .skyPill()
                    .clickable { friendsVm.signOut() }
                    .padding(horizontal = 10.dp, vertical = 8.dp),
            )
        }

        Spacer(Modifier.height(10.dp))

        // Mode switcher: Bạn bè vs Nhóm (công ty / team)
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            val friendsTabBg = if (!groupMode) sky.accent else Color.Transparent
            val friendsTabInk = if (!groupMode) Sky.onPhoto else sky.ink
            val groupTabBg = if (groupMode) sky.accent else Color.Transparent
            val groupTabInk = if (groupMode) Sky.onPhoto else sky.ink
            Box(
                Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(14.dp))
                    .skyPill()
                    .background(friendsTabBg)
                    .clickable {
                        groupMode = false
                        dropdownOpen = false
                    }
                    .padding(vertical = 8.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text("Bạn bè (${friends.size})", style = SkyText.roundedFootnote, color = friendsTabInk)
            }
            Box(
                Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(14.dp))
                    .skyPill()
                    .background(groupTabBg)
                    .clickable {
                        groupMode = true
                        dropdownOpen = false
                    }
                    .padding(vertical = 8.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text("Nhóm (${groups.size})", style = SkyText.roundedFootnote, color = groupTabInk)
            }
        }

        if (groupMode) {
            Spacer(Modifier.height(8.dp))
            FlowRow(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    "+ Tạo nhóm",
                    style = SkyText.roundedFootnote,
                    color = sky.ink,
                    modifier = Modifier
                        .skyPill()
                        .clickable { createGroupOpen = true }
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                )
                Text(
                    "Tham gia",
                    style = SkyText.roundedFootnote,
                    color = sky.ink,
                    modifier = Modifier
                        .skyPill()
                        .clickable { joinGroupOpen = true }
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                )
                if (selectedGroup != null) {
                    Text(
                        "Chia sẻ link",
                        style = SkyText.roundedFootnote,
                        color = Sky.onPhoto,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(sky.accent)
                            .clickable { shareGroupLink(context, selectedGroup) }
                            .padding(horizontal = 12.dp, vertical = 7.dp),
                    )
                    val pendingCount = if (selectedGroup.canManage) selectedGroup.pendingMembers.size else 0
                    Text(
                        if (pendingCount > 0) "Chi tiết ($pendingCount chờ)" else "Chi tiết",
                        style = SkyText.roundedFootnote,
                        color = if (pendingCount > 0) sky.accentText else sky.ink,
                        modifier = Modifier
                            .skyPill()
                            .clickable { groupDetailsId = selectedGroup.id }
                            .padding(horizontal = 12.dp, vertical = 7.dp),
                    )
                }
            }
        }

        Spacer(Modifier.height(10.dp))

        // Collapsible Filter Dropdown (Friends or Groups, capped at ~34% screen height with scroll)
        Column(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 20.dp)
                .animateContentSize(),
        ) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .skyCard(16.dp)
                    .clickable { dropdownOpen = !dropdownOpen }
                    .padding(horizontal = 14.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    selectedLabel,
                    style = SkyText.roundedSubheadline,
                    color = sky.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Text(if (dropdownOpen) "▲" else "▼", color = sky.inkSecondary, fontSize = 12.sp)
            }

            if (dropdownOpen) {
                Column(
                    Modifier
                        .fillMaxWidth()
                        .padding(top = 6.dp)
                        .heightIn(max = screenHeight * 0.34f)
                        .skyCard(16.dp)
                        .verticalScroll(rememberScrollState())
                        .padding(vertical = 4.dp),
                ) {
                    if (!groupMode) {
                        DropdownRow(
                            label = "Tất cả bạn bè (${friends.size})",
                            selected = filterUserId == null,
                            onClick = {
                                filterUserId = null
                                dropdownOpen = false
                            },
                        )
                        friends.forEach { f ->
                            DropdownRow(
                                label = "${f.otherProfile.displayName} (@${f.otherProfile.username})",
                                selected = filterUserId == f.otherProfile.id,
                                onClick = {
                                    filterUserId = f.otherProfile.id
                                    dropdownOpen = false
                                },
                            )
                        }
                    } else {
                        DropdownRow(
                            label = "Tất cả nhóm (${groups.size})",
                            selected = selectedGroupId == null,
                            onClick = {
                                selectedGroupId = null
                                dropdownOpen = false
                            },
                        )
                        groups.forEach { g ->
                            val pendingTag = if (g.canManage && g.pendingMembers.isNotEmpty()) " · ${g.pendingMembers.size} chờ" else ""
                            val stateTag = if (g.myStatus == "pending") "Chờ duyệt" else "${g.approvedMembers.size} TV$pendingTag"
                            DropdownRow(
                                label = "${g.name} ($stateTag · ${g.inviteCode})",
                                selected = selectedGroupId == g.id,
                                onClick = {
                                    selectedGroupId = g.id
                                    dropdownOpen = false
                                },
                            )
                        }
                    }
                }
            }
        }

        Spacer(Modifier.height(10.dp))

        // Day-grouped 3-column photo grid
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 4.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (friendsVm.loading && dayGroups.isEmpty()) {
                item {
                    Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(color = sky.accent)
                    }
                }
            } else if (dayGroups.isEmpty()) {
                item {
                    Column(
                        Modifier.fillMaxWidth().skyCard(22.dp).padding(24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Text(
                            "Chưa có ảnh nào. Chụp ở tab Hôm nay để tự động chia sẻ với bạn bè!",
                            style = SkyText.subheadline,
                            color = sky.inkSecondary,
                        )
                    }
                }
            } else {
                items(dayGroups, key = { it.dayKey }, contentType = { "dayGroup" }) { group ->
                    Column(
                        Modifier
                            .fillMaxWidth()
                            .skyCard(22.dp)
                            .padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Row(
                            Modifier.fillMaxWidth().padding(horizontal = 4.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(group.title, style = SkyText.roundedSubheadline, color = sky.ink)
                            Text("${group.items.size} ảnh", style = SkyText.caption, color = sky.inkSecondary)
                        }

                        val rows = group.items.chunked(3)
                        rows.forEach { rowItems ->
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                rowItems.forEach { item ->
                                    val isMe = item.senderId == session.userId
                                    val senderName = if (isMe) "Bạn" else item.sender?.displayName ?: "Bạn bè"
                                    val flatIndex = indexById[item.id] ?: 0
                                    MomentGridTile(
                                        item = item,
                                        senderName = senderName,
                                        zone = zone,
                                        friendsVm = friendsVm,
                                        modifier = Modifier.weight(1f),
                                        onClick = { viewerStartIndex = flatIndex },
                                    )
                                }
                                repeat(3 - rowItems.size) {
                                    Spacer(Modifier.weight(1f))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Zoomed Horizontal Swipe Viewer
    viewerStartIndex?.let { startIndex ->
        if (filteredMoments.isNotEmpty()) {
            ZoomedMomentDialog(
                moments = filteredMoments,
                startIndex = startIndex.coerceIn(0, filteredMoments.lastIndex),
                currentUserId = session.userId,
                zone = zone,
                friendsVm = friendsVm,
                onReact = friendsVm::toggleReaction,
                onDismiss = { viewerStartIndex = null },
            )
        }
    }

    if (profileSheetOpen) {
        ProfileSettingsSheet(
            profile = profile,
            friendsVm = friendsVm,
            onDismiss = { profileSheetOpen = false },
        )
    }

    // Friends Management Sheet
    if (friendsSheetOpen) {
        FriendsManagementSheet(
            friendsVm = friendsVm,
            onDismiss = { friendsSheetOpen = false },
        )
    }

    // Attendance Statistics & Late Leaderboard Sheet
    if (statsSheetOpen) {
        val statsMembers = remember(groupMode, friends, activeGroupMembers) {
            if (!groupMode) friends.map { it.otherProfile } else activeGroupMembers
        }
        val effectiveStartH = if (groupMode) (selectedGroup?.workStartHour ?: friendsVm.activeCompanyGroup?.workStartHour ?: defaultWorkStartHour) else defaultWorkStartHour
        val effectiveStartM = if (groupMode) (selectedGroup?.workStartMinute ?: friendsVm.activeCompanyGroup?.workStartMinute ?: defaultWorkStartMinute) else defaultWorkStartMinute
        FriendsStatsSheet(
            profile = profile,
            members = statsMembers,
            moments = filteredMoments,
            filterUserId = if (groupMode) null else filterUserId,
            workStartHour = effectiveStartH,
            workStartMinute = effectiveStartM,
            now = now,
            zone = zone,
            onDismiss = { statsSheetOpen = false },
        )
    }

    if (createGroupOpen) {
        CreateGroupDialog(
            onDismiss = { createGroupOpen = false },
            onCreate = { name, sh, sm, eh, em ->
                createGroupOpen = false
                friendsVm.createGroup(name, sh, sm, eh, em) { created ->
                    groupMode = true
                    selectedGroupId = created.id
                    groupDetailsId = created.id
                }
            },
        )
    }

    if (joinGroupOpen) {
        JoinGroupDialog(
            onDismiss = { joinGroupOpen = false },
            onJoin = { raw ->
                joinGroupOpen = false
                friendsVm.joinGroup(raw) { joined ->
                    groupMode = true
                    selectedGroupId = joined.id
                }
            },
        )
    }

    groupDetailsId?.let { gid ->
        groups.firstOrNull { it.id == gid }?.let { group ->
            GroupDetailsSheet(
                group = group,
                currentUserId = session.userId,
                onDismiss = { groupDetailsId = null },
                onCopyLink = { copyGroupLink(context, group) },
                onShareLink = { shareGroupLink(context, group) },
                onUpdateSchedule = { sh, sm, eh, em -> friendsVm.updateGroupSchedule(group.id, sh, sm, eh, em) },
                onApproveMember = { uid -> friendsVm.approveGroupMember(group.id, uid) },
                onRejectOrRemoveMember = { uid -> friendsVm.removeGroupMember(group.id, uid) },
                onSetRole = { uid, role -> friendsVm.setGroupMemberRole(group.id, uid, role) },
                onLeaveGroup = {
                    friendsVm.leaveGroup(group.id)
                    if (selectedGroupId == group.id) selectedGroupId = null
                },
            )
        }
    }
}

@Composable
private fun DropdownRow(label: String, selected: Boolean, onClick: () -> Unit) {
    val sky = LocalSky.current
    Row(
        Modifier
            .fillMaxWidth()
            .background(if (selected) sky.accentRingFill else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, style = SkyText.footnote, color = sky.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
        if (selected) Text("✓", color = sky.accent, fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun MomentGridTile(
    item: MomentItem,
    senderName: String,
    zone: ZoneId,
    friendsVm: FriendsViewModel,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val bitmap by produceState<Bitmap?>(null, item.mediaUrl, item.mediaType) {
        value = if (item.mediaType == "photo") friendsVm.loadBitmap(item.mediaUrl, maxDimension = 420) else null
    }
    val timeText = remember(item.createdAt, zone) {
        DayText.clock(item.createdAt, zone)
    }

    Box(
        modifier
            .aspectRatio(0.78f)
            .clip(RoundedCornerShape(12.dp))
            .background(Color(0xFF252038))
            .clickable(onClick = onClick),
    ) {
        if (bitmap != null) {
            Image(
                bitmap = bitmap!!.asImageBitmap(),
                contentDescription = senderName,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else if (item.mediaType == "video") {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text("▶", color = Color.White, fontSize = 22.sp)
            }
        }

        Box(
            Modifier
                .fillMaxWidth()
                .align(Alignment.BottomCenter)
                .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.72f))))
                .padding(horizontal = 6.dp, vertical = 5.dp),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    ProfileAvatar(profile = item.sender, friendsVm = friendsVm, size = 18.dp)
                    Text(senderName, color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Text(timeText, color = Color.White.copy(alpha = 0.8f), fontSize = 10.sp)
                val note = item.caption.trim()
                if (note.isNotEmpty() && note != "Có mặt" && note != "Ra về rồi") {
                    Text(note, color = Color.White.copy(alpha = 0.92f), fontSize = 10.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

@Composable
private fun ZoomedMomentDialog(
    moments: List<MomentItem>,
    startIndex: Int,
    currentUserId: String,
    zone: ZoneId,
    friendsVm: FriendsViewModel,
    onReact: (String, String) -> Unit,
    onDismiss: () -> Unit,
) {
    val pagerState = rememberPagerState(initialPage = startIndex, pageCount = { moments.size })
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Column(
            Modifier
                .fillMaxSize()
                .background(Color.Black)
                .padding(top = 16.dp, bottom = 20.dp),
        ) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("${pagerState.currentPage + 1} / ${moments.size}", color = Color.White.copy(alpha = 0.8f), style = SkyText.roundedFootnote)
                Text(
                    "✕",
                    color = Color.White,
                    fontSize = 18.sp,
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(Color.White.copy(alpha = 0.16f))
                        .clickable(onClick = onDismiss)
                        .padding(horizontal = 12.dp, vertical = 6.dp),
                )
            }

            HorizontalPager(
                state = pagerState,
                modifier = Modifier.weight(1f).fillMaxWidth(),
            ) { page ->
                val item = moments[page]
                val isCurrent = pagerState.currentPage == page
                val senderName = if (item.senderId == currentUserId) "Bạn" else item.sender?.displayName ?: "Bạn bè"
                val timeText = DayText.clock(item.createdAt, zone)
                val myReaction = item.reactions.firstOrNull { it.userId == currentUserId }?.emoji
                val bitmap by produceState<Bitmap?>(null, item.mediaUrl, item.mediaType) {
                    value = if (item.mediaType == "photo") friendsVm.loadBitmap(item.mediaUrl, maxDimension = 1400) else null
                }

                Column(
                    Modifier
                        .fillMaxSize()
                        .padding(horizontal = 18.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    Box(
                        Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(30.dp))
                            .background(Color(0xFF1C1A2E)),
                    ) {
                        if (item.mediaType == "video") {
                            if (isCurrent) {
                                MomentVideoPlayer(url = item.mediaUrl, active = true)
                            } else {
                                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                    Text("▶", color = Color.White, fontSize = 28.sp)
                                }
                            }
                        } else if (bitmap != null) {
                            Image(
                                bitmap = bitmap!!.asImageBitmap(),
                                contentDescription = senderName,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier.fillMaxSize(),
                            )
                        } else {
                            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                CircularProgressIndicator(color = Sky.Day.accent)
                            }
                        }

                        Row(
                            Modifier
                                .fillMaxWidth()
                                .padding(16.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                modifier = Modifier
                                    .clip(RoundedCornerShape(14.dp))
                                    .background(Color.Black.copy(alpha = 0.5f))
                                    .padding(horizontal = 10.dp, vertical = 5.dp),
                            ) {
                                ProfileAvatar(profile = item.sender, friendsVm = friendsVm, size = 22.dp)
                                Text(senderName, color = Color.White, style = SkyText.roundedFootnote)
                            }
                            Text(timeText, color = Color.White, style = SkyText.roundedFootnote)
                        }

                        if (item.caption.isNotBlank()) {
                            Text(
                                item.caption,
                                color = Color.White,
                                style = SkyText.subheadline,
                                modifier = Modifier
                                    .align(Alignment.BottomCenter)
                                    .padding(16.dp)
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(Color.Black.copy(alpha = 0.6f))
                                    .padding(horizontal = 14.dp, vertical = 8.dp),
                            )
                        }
                    }

                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        REACTIONS.forEach { emoji ->
                            val count = item.reactions.count { it.emoji == emoji }
                            val mine = myReaction == emoji
                            Row(
                                Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(18.dp))
                                    .background(if (mine) Color(0x55F26B33) else Color.White.copy(alpha = 0.14f))
                                    .border(
                                        width = if (mine) 1.dp else 0.dp,
                                        color = if (mine) Color(0xFFF26B33) else Color.Transparent,
                                        shape = RoundedCornerShape(18.dp),
                                    )
                                    .clickable { onReact(item.id, emoji) }
                                    .padding(vertical = 10.dp),
                                horizontalArrangement = Arrangement.Center,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(emoji, fontSize = 18.sp)
                                if (count > 0) {
                                    Spacer(Modifier.width(4.dp))
                                    Text("$count", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun MomentVideoPlayer(url: String, active: Boolean) {
    val context = LocalContext.current
    val player = remember(url) {
        ExoPlayer.Builder(context).build().apply {
            setMediaItem(MediaItem.fromUri(url))
            repeatMode = Player.REPEAT_MODE_ONE
            volume = 0f
            prepare()
        }
    }
    LaunchedEffect(active) {
        player.playWhenReady = active
    }
    DisposableEffect(player) {
        onDispose { player.release() }
    }
    AndroidView(
        factory = { ctx ->
            PlayerView(ctx).apply {
                this.player = player
                useController = false
            }
        },
        modifier = Modifier.fillMaxSize(),
    )
}

@Composable
private fun AuthCard(friendsVm: FriendsViewModel, modifier: Modifier = Modifier) {
    val sky = LocalSky.current
    var isRegister by remember { mutableStateOf(false) }
    var displayName by remember { mutableStateOf("") }
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }

    Box(modifier.padding(horizontal = 20.dp), contentAlignment = Alignment.Center) {
        Column(
            Modifier
                .fillMaxWidth()
                .skyCard(26.dp)
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(
                if (isRegister) "Tạo tài khoản" else "Đăng nhập",
                style = SkyText.title2,
                color = sky.ink,
            )
            Text(
                "Khi chụp có mặt ở tab Hôm nay, ảnh sẽ tự động gửi tới bạn bè hoặc nhóm của bạn.",
                style = SkyText.footnote,
                color = sky.inkSecondary,
            )

            if (isRegister) {
                OutlinedTextField(
                    value = displayName,
                    onValueChange = { displayName = it },
                    label = { Text("Tên hiển thị (vd: Nguyễn Quang Hậu)") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            }

            OutlinedTextField(
                value = email,
                onValueChange = { email = it },
                label = { Text("Email") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = password,
                onValueChange = { password = it },
                label = { Text("Mật khẩu") },
                singleLine = true,
                visualTransformation = PasswordVisualTransformation(),
                modifier = Modifier.fillMaxWidth(),
            )

            Button(
                onClick = {
                    if (isRegister) friendsVm.signUp(email, password, displayName)
                    else friendsVm.signIn(email, password)
                },
                enabled = !friendsVm.authBusy,
                colors = ButtonDefaults.buttonColors(containerColor = sky.accent),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(if (friendsVm.authBusy) "Đang xử lý..." else if (isRegister) "Đăng ký" else "Đăng nhập", color = Color.White)
            }

            TextButton(
                onClick = { isRegister = !isRegister },
                modifier = Modifier.align(Alignment.CenterHorizontally),
            ) {
                Text(
                    if (isRegister) "Đã có tài khoản? Đăng nhập" else "Chưa có tài khoản? Đăng ký ngay",
                    color = sky.ink,
                )
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FriendsManagementSheet(friendsVm: FriendsViewModel, onDismiss: () -> Unit) {
    val sky = LocalSky.current
    var searchQuery by remember { mutableStateOf("") }
    val incoming = friendsVm.incomingRequests
    val outgoing = friendsVm.outgoingRequests
    val friends = friendsVm.friends

    LaunchedEffect(Unit) {
        friendsVm.loadDirectoryProfiles()
    }

    val excludedIds = remember(friends, incoming, outgoing, friendsVm.session) {
        buildSet {
            friendsVm.session?.userId?.let(::add)
            friends.forEach { add(it.otherProfile.id) }
            incoming.forEach { add(it.otherProfile.id) }
            outgoing.forEach { add(it.otherProfile.id) }
        }
    }

    val suggestions = remember(searchQuery, friendsVm.directoryProfiles, excludedIds) {
        val candidates = friendsVm.directoryProfiles.filter { it.id !in excludedIds }
        FriendsStats.searchByDisplayName(searchQuery, candidates) { it.displayName }.take(8)
    }

    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("Tìm & Quản lý bạn bè", style = SkyText.title2, color = sky.ink)
            OutlinedTextField(
                value = searchQuery,
                onValueChange = { searchQuery = it },
                label = { Text("Tìm theo tên (có dấu hoặc không dấu)") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )

            if (suggestions.isNotEmpty()) {
                Text(
                    if (searchQuery.isBlank()) "Gợi ý kết bạn" else "Kết quả gần nhất (${suggestions.size})",
                    style = SkyText.roundedFootnote,
                    color = sky.inkSecondary,
                )
                suggestions.forEach { person ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(sky.surface).padding(12.dp),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        ProfileAvatar(profile = person, friendsVm = friendsVm, size = 38.dp)
                        Column(Modifier.weight(1f)) {
                            Text(person.displayName, style = SkyText.headline, color = sky.ink)
                        }
                        TextButton(onClick = { friendsVm.sendFriendRequestToUser(person.id) }) {
                            Text("Kết bạn", color = sky.accent)
                        }
                    }
                }
            } else if (searchQuery.isNotBlank()) {
                Text("Không tìm thấy người dùng nào gần với \"$searchQuery\".", style = SkyText.footnote, color = sky.inkSecondary)
            }

            if (incoming.isNotEmpty()) {
                Text("Lời mời đến", style = SkyText.roundedFootnote, color = sky.inkSecondary)
                incoming.forEach { req ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(sky.surface).padding(12.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(req.otherProfile.displayName, style = SkyText.headline, color = sky.ink)
                            Text("@${req.otherProfile.username}", style = SkyText.caption, color = sky.inkSecondary)
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            TextButton(onClick = { friendsVm.acceptRequest(req.id) }) { Text("Chấp nhận", color = sky.accent) }
                            TextButton(onClick = { friendsVm.removeFriendship(req.id) }) { Text("Từ chối", color = sky.inkSecondary) }
                        }
                    }
                }
            }

            if (outgoing.isNotEmpty()) {
                Text("Đã gửi lời mời", style = SkyText.roundedFootnote, color = sky.inkSecondary)
                outgoing.forEach { req ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(sky.surface).padding(12.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(req.otherProfile.displayName, style = SkyText.headline, color = sky.ink)
                            Text("@${req.otherProfile.username}", style = SkyText.caption, color = sky.inkSecondary)
                        }
                        TextButton(onClick = { friendsVm.removeFriendship(req.id) }) { Text("Huỷ", color = sky.inkSecondary) }
                    }
                }
            }

            Text("Bạn bè (${friends.size})", style = SkyText.roundedFootnote, color = sky.inkSecondary)
            if (friends.isEmpty()) {
                Text("Chưa có bạn bè nào.", style = SkyText.footnote, color = sky.inkSecondary)
            } else {
                friends.forEach { f ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(sky.surface).padding(12.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(f.otherProfile.displayName, style = SkyText.headline, color = sky.ink)
                            Text("@${f.otherProfile.username}", style = SkyText.caption, color = sky.inkSecondary)
                        }
                        TextButton(onClick = { friendsVm.removeFriendship(f.id) }) { Text("Xoá", color = sky.inkSecondary) }
                    }
                }
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FriendsStatsSheet(
    profile: SocialProfile?,
    members: List<SocialProfile>,
    moments: List<MomentItem>,
    filterUserId: String?,
    workStartHour: Int,
    workStartMinute: Int,
    now: Instant,
    zone: ZoneId,
    onDismiss: () -> Unit,
) {
    val sky = LocalSky.current
    val context = LocalContext.current
    val todayDate = remember(now, zone) { now.atZone(zone).toLocalDate() }
    var startDate by remember { mutableStateOf(todayDate.minusDays(6)) }
    var endDate by remember { mutableStateOf(todayDate) }
    var workdaysOnly by remember { mutableStateOf(true) }
    var lateTab by remember { mutableStateOf(false) }

    val people = remember(profile, members, filterUserId) {
        buildList {
            if (profile != null) add(FriendStatsPerson(profile.id, "${profile.displayName} (Bạn)", profile.username))
            members.filter { it.id != profile?.id }.forEach {
                add(FriendStatsPerson(it.id, it.displayName, it.username))
            }
        }.let { list -> if (filterUserId != null) list.filter { it.id == filterUserId } else list }
    }

    val inputs = remember(moments) {
        moments.map { FriendMomentInput(it.id, it.senderId, it.caption, it.createdAt) }
    }

    val summaries = remember(people, inputs, startDate, endDate, workdaysOnly, zone) {
        FriendsStats.computeAttendanceStats(people, inputs, startDate, endDate, workdaysOnly, zone)
    }
    val lateRanking = remember(people, inputs, startDate, endDate, workdaysOnly, workStartHour, workStartMinute, zone) {
        FriendsStats.computeLateLeaderboard(people, inputs, startDate, endDate, workdaysOnly, workStartHour, workStartMinute, zone)
    }

    fun pickDate(initial: LocalDate, onPicked: (LocalDate) -> Unit) {
        DatePickerDialog(
            context,
            { _, y, m, d -> onPicked(LocalDate.of(y, m + 1, d)) },
            initial.year,
            initial.monthValue - 1,
            initial.dayOfMonth,
        ).show()
    }

    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("Thống kê chấm công", style = SkyText.title2, color = sky.ink)

            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(
                    Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(12.dp))
                        .background(if (!lateTab) sky.accent else sky.surface)
                        .clickable { lateTab = false }
                        .padding(vertical = 8.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("Điểm danh", style = SkyText.roundedFootnote, color = if (!lateTab) Sky.onPhoto else sky.ink)
                }
                Box(
                    Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(12.dp))
                        .background(if (lateTab) sky.accent else sky.surface)
                        .clickable { lateTab = true }
                        .padding(vertical = 8.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("BXH Đi trễ", style = SkyText.roundedFootnote, color = if (lateTab) Sky.onPhoto else sky.ink)
                }
            }

            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Column(
                    Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(14.dp))
                        .background(sky.surface)
                        .clickable {
                            pickDate(startDate) { picked ->
                                startDate = picked
                                if (picked.isAfter(endDate)) endDate = picked
                            }
                        }
                        .padding(12.dp),
                ) {
                    Text("Từ ngày", style = SkyText.caption, color = sky.inkSecondary)
                    Text(FriendsStats.formatDayBanner(startDate).removePrefix("Ngày "), style = SkyText.headline, color = sky.ink)
                }

                Column(
                    Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(14.dp))
                        .background(sky.surface)
                        .clickable {
                            pickDate(endDate) { picked ->
                                endDate = picked
                                if (picked.isBefore(startDate)) startDate = picked
                            }
                        }
                        .padding(12.dp),
                ) {
                    Text("Đến ngày", style = SkyText.caption, color = sky.inkSecondary)
                    Text(FriendsStats.formatDayBanner(endDate).removePrefix("Ngày "), style = SkyText.headline, color = sky.ink)
                }
            }

            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("Chỉ tính ngày làm việc (T2–T6)", style = SkyText.subheadline, color = sky.ink)
                Switch(checked = workdaysOnly, onCheckedChange = { workdaysOnly = it })
            }

            if (!lateTab) {
                summaries.forEach { st ->
                    val allGood = st.missingAllDays.isEmpty() && st.missingCheckInDays.isEmpty() && st.missingCheckOutDays.isEmpty()
                    Column(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(sky.surface).padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(st.person.displayName, style = SkyText.headline, color = sky.ink)
                                Text("@${st.person.username}", style = SkyText.caption, color = sky.inkSecondary)
                            }
                            Text(
                                "Đủ ${st.completeDays}/${st.totalDays} ngày",
                                style = SkyText.roundedFootnote,
                                color = if (allGood) Color(0xFF2D8A57) else sky.accentText,
                            )
                        }

                        if (allGood) {
                            Text("Đầy đủ chấm công vào và ra trong khoảng ngày này.", style = SkyText.footnote, color = Color(0xFF2D8A57))
                        } else {
                            if (st.missingAllDays.isNotEmpty()) {
                                Text("• Chưa chấm công (${st.missingAllDays.size} ngày): ${st.missingAllDays.joinToString(", ")}",
                                    style = SkyText.footnote, color = Color(0xFFD94343))
                            }
                            if (st.missingCheckInDays.isNotEmpty()) {
                                Text("• Thiếu chấm công vào (${st.missingCheckInDays.size} ngày): ${st.missingCheckInDays.joinToString(", ")}",
                                    style = SkyText.footnote, color = Color(0xFFB27A00))
                            }
                            if (st.missingCheckOutDays.isNotEmpty()) {
                                Text("• Quên chấm công ra (${st.missingCheckOutDays.size} ngày): ${st.missingCheckOutDays.joinToString(", ")}",
                                    style = SkyText.footnote, color = Color(0xFFD95D24))
                            }
                        }
                    }
                }
            } else {
                Text(
                    "Mốc giờ vào làm: %02d:%02d".format(workStartHour, workStartMinute),
                    style = SkyText.caption,
                    color = sky.inkSecondary,
                )
                lateRanking.forEachIndexed { idx, entry ->
                    Column(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(sky.surface).padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text("#${idx + 1} · ${entry.person.displayName}", style = SkyText.headline, color = sky.ink)
                                Text("@${entry.person.username}", style = SkyText.caption, color = sky.inkSecondary)
                            }
                            Text(
                                if (entry.lateDaysCount == 0) "Đúng giờ ✓" else "Trễ ${entry.lateDaysCount} lần · ${entry.totalLateMinutes}p",
                                style = SkyText.roundedFootnote,
                                color = if (entry.lateDaysCount == 0) Color(0xFF2D8A57) else Color(0xFFD94343),
                            )
                        }
                        if (entry.details.isNotEmpty()) {
                            Text(
                                entry.details.joinToString(", ") { "${it.label} (+${it.lateMinutes}p)" },
                                style = SkyText.footnote,
                                color = sky.inkSecondary,
                            )
                        }
                    }
                }
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}
