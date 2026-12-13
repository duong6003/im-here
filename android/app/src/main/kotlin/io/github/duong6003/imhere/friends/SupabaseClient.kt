package io.github.duong6003.imhere.friends

import android.content.Context
import io.github.duong6003.imhere.BuildConfig
import io.github.duong6003.imhere.core.FriendsStats
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.io.File
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.net.URLEncoder
import java.time.Instant

@Serializable
data class SocialProfile(
    val id: String,
    val username: String,
    @SerialName("display_name") val displayName: String,
    @SerialName("avatar_url") val avatarUrl: String? = null,
)

@Serializable
data class FriendshipRow(
    val id: String,
    @SerialName("requester_id") val requesterId: String,
    @SerialName("addressee_id") val addresseeId: String,
    val status: String,
    @SerialName("created_at") val createdAt: String,
)

data class FriendshipItem(
    val id: String,
    val requesterId: String,
    val addresseeId: String,
    val status: String,
    val createdAt: Instant,
    val otherProfile: SocialProfile,
)

@Serializable
data class MomentReactionRow(
    val id: String,
    @SerialName("moment_id") val momentId: String,
    @SerialName("user_id") val userId: String,
    val emoji: String,
)

@Serializable
data class MomentRow(
    val id: String,
    @SerialName("sender_id") val senderId: String,
    @SerialName("group_id") val groupId: String? = null,
    @SerialName("media_path") val mediaPath: String,
    @SerialName("media_type") val mediaType: String = "photo",
    val caption: String = "",
    @SerialName("created_at") val createdAt: String,
)

data class MomentItem(
    val id: String,
    val senderId: String,
    val groupId: String? = null,
    val mediaPath: String,
    val mediaUrl: String,
    val mediaType: String,
    val caption: String,
    val createdAt: Instant,
    val sender: SocialProfile?,
    val reactions: List<MomentReactionRow>,
)

@Serializable
data class GroupRow(
    val id: String,
    val name: String,
    @SerialName("invite_code") val inviteCode: String,
    @SerialName("work_start_hour") val workStartHour: Int = 9,
    @SerialName("work_start_minute") val workStartMinute: Int = 0,
    @SerialName("work_end_hour") val workEndHour: Int = 18,
    @SerialName("work_end_minute") val workEndMinute: Int = 0,
    @SerialName("created_by") val createdBy: String,
    @SerialName("created_at") val createdAt: String,
)

@Serializable
data class GroupMemberRow(
    @SerialName("group_id") val groupId: String,
    @SerialName("user_id") val userId: String,
    val role: String = "member",
    val status: String = "approved",
)

data class GroupMemberItem(
    val profile: SocialProfile,
    val role: String,
    val status: String,
)

data class GroupItem(
    val id: String,
    val name: String,
    val inviteCode: String,
    val workStartHour: Int,
    val workStartMinute: Int,
    val workEndHour: Int,
    val workEndMinute: Int,
    val createdBy: String,
    val createdAt: Instant,
    val members: List<GroupMemberItem>,
    val myRole: String,
    val myStatus: String,
) {
    val approvedMembers: List<GroupMemberItem> get() = members.filter { it.status == "approved" }
    val pendingMembers: List<GroupMemberItem> get() = members.filter { it.status == "pending" }
    val canManage: Boolean get() = myStatus == "approved" && (myRole == "owner" || myRole == "deputy")
    val isOwner: Boolean get() = myStatus == "approved" && myRole == "owner"
    val scheduleText: String
        get() = "%02d:%02d – %02d:%02d".format(workStartHour, workStartMinute, workEndHour, workEndMinute)
}

data class DashboardData(
    val profile: SocialProfile?,
    val friendships: List<FriendshipItem>,
    val groups: List<GroupItem>,
    val moments: List<MomentItem>,
)

@Serializable
data class SupabaseSession(
    @SerialName("access_token") val accessToken: String,
    @SerialName("refresh_token") val refreshToken: String,
    val userId: String,
    val email: String = "",
)

class SupabaseClient(context: Context) {
    private val prefs = context.getSharedPreferences("supabase_auth", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    val baseUrl: String = normalizeOrigin(BuildConfig.SUPABASE_URL)
    val anonKey: String = BuildConfig.SUPABASE_ANON_KEY.trim()
    val isConfigured: Boolean
        get() = baseUrl.isNotEmpty() && anonKey.length > 20 && !anonKey.contains("YOUR_SUPABASE")

    private fun normalizeOrigin(raw: String): String {
        val trimmed = raw.trim()
        if (!trimmed.startsWith("https://") || trimmed.contains("YOUR_PROJECT_REF")) return ""
        return runCatching {
            val uri = URI(trimmed)
            "${uri.scheme}://${uri.authority}"
        }.getOrDefault("")
    }

    fun loadSession(): SupabaseSession? {
        val raw = prefs.getString("session", null) ?: return null
        return runCatching { json.decodeFromString<SupabaseSession>(raw) }.getOrNull()
    }

    private fun saveSession(session: SupabaseSession?) {
        if (session == null) {
            prefs.edit().remove("session").apply()
        } else {
            prefs.edit().putString("session", json.encodeToString(SupabaseSession.serializer(), session)).apply()
        }
    }

    suspend fun signIn(email: String, password: String): SupabaseSession = withContext(Dispatchers.IO) {
        val body = buildJsonObject {
            put("email", email.trim())
            put("password", password)
        }.toString()
        val resp = request("POST", "/auth/v1/token?grant_type=password", body, token = null)
        val obj = json.parseToJsonElement(resp).jsonObject
        val access = obj["access_token"]?.jsonPrimitive?.content ?: error("Thiếu access token")
        val refresh = obj["refresh_token"]?.jsonPrimitive?.content ?: ""
        val user = obj["user"]?.jsonObject ?: error("Thiếu thông tin người dùng")
        val uid = user["id"]?.jsonPrimitive?.content ?: error("Thiếu user id")
        val session = SupabaseSession(access, refresh, uid, email.trim())
        saveSession(session)
        session
    }

    suspend fun signUp(
        email: String,
        password: String,
        displayName: String,
    ): SupabaseSession = withContext(Dispatchers.IO) {
        val cleanDisplay = displayName.trim()
        require(cleanDisplay.isNotEmpty()) { "Nhập tên hiển thị." }
        val body = buildJsonObject {
            put("email", email.trim())
            put("password", password)
        }.toString()
        val resp = request("POST", "/auth/v1/signup", body, token = null)
        val obj = json.parseToJsonElement(resp).jsonObject
        val access = obj["access_token"]?.jsonPrimitive?.content
            ?: error("Hãy kiểm tra email xác nhận hoặc tắt Confirm email trên Supabase.")
        val refresh = obj["refresh_token"]?.jsonPrimitive?.content ?: ""
        val user = obj["user"]?.jsonObject ?: error("Không tạo được tài khoản.")
        val uid = user["id"]?.jsonPrimitive?.content ?: error("Thiếu user id.")
        val session = SupabaseSession(access, refresh, uid, email.trim())
        saveSession(session)

        val autoUsername = FriendsStats.generateUsernameFromDisplayName(cleanDisplay, uid.takeLast(4))
        val profileBody = buildJsonObject {
            put("id", uid)
            put("username", autoUsername)
            put("display_name", cleanDisplay)
        }.toString()
        request("POST", "/rest/v1/profiles", profileBody, token = access, prefer = "return=minimal")
        session
    }

    fun signOut() {
        saveSession(null)
    }

    suspend fun fetchDashboard(session: SupabaseSession): DashboardData =
        withContext(Dispatchers.IO) {
            val userId = session.userId
            val token = session.accessToken

            val profRaw = request(
                "GET",
                "/rest/v1/profiles?id=eq.${enc(userId)}&select=id,username,display_name,avatar_url",
                token = token,
            )
            val myProfile = json.decodeFromString<List<SocialProfile>>(profRaw).firstOrNull()

            val fRaw = request(
                "GET",
                "/rest/v1/friendships?or=(requester_id.eq.${enc(userId)},addressee_id.eq.${enc(userId)})&select=id,requester_id,addressee_id,status,created_at&order=created_at.desc",
                token = token,
            )
            val fRows = json.decodeFromString<List<FriendshipRow>>(fRaw)
            val friendOtherIds = fRows.map { if (it.requesterId == userId) it.addresseeId else it.requesterId }

            // Gracefully skip groups if migration SQL hasn't been applied yet.
            val myMemberships = runCatching {
                val raw = request(
                    "GET",
                    "/rest/v1/group_members?user_id=eq.${enc(userId)}&select=group_id,user_id,role,status",
                    token = token,
                )
                json.decodeFromString<List<GroupMemberRow>>(raw)
            }.getOrDefault(emptyList())

            val groupIds = myMemberships.map { it.groupId }.distinct()
            val groupRows = if (groupIds.isEmpty()) emptyList() else runCatching {
                val raw = request(
                    "GET",
                    "/rest/v1/groups?id=in.(${enc(groupIds.joinToString(","))})&select=id,name,invite_code,work_start_hour,work_start_minute,work_end_hour,work_end_minute,created_by,created_at&order=created_at.desc",
                    token = token,
                )
                json.decodeFromString<List<GroupRow>>(raw)
            }.getOrDefault(emptyList())

            val allGroupMembers = if (groupIds.isEmpty()) emptyList() else runCatching {
                val raw = request(
                    "GET",
                    "/rest/v1/group_members?group_id=in.(${enc(groupIds.joinToString(","))})&select=group_id,user_id,role,status",
                    token = token,
                )
                json.decodeFromString<List<GroupMemberRow>>(raw)
            }.getOrDefault(emptyList())

            val mRaw = request(
                "GET",
                "/rest/v1/moments?select=id,sender_id,group_id,media_path,media_type,caption,created_at&order=created_at.desc&limit=80",
                token = token,
            )
            val mRows = json.decodeFromString<List<MomentRow>>(mRaw)

            val otherIds = (friendOtherIds + allGroupMembers.map { it.userId } + mRows.map { it.senderId })
                .filter { it != userId }
                .distinct()

            val profileMap = mutableMapOf<String, SocialProfile>()
            if (myProfile != null) profileMap[userId] = myProfile
            if (otherIds.isNotEmpty()) {
                val inClause = otherIds.joinToString(",")
                val othersRaw = request(
                    "GET",
                    "/rest/v1/profiles?id=in.(${enc(inClause)})&select=id,username,display_name,avatar_url",
                    token = token,
                )
                json.decodeFromString<List<SocialProfile>>(othersRaw).forEach { profileMap[it.id] = it }
            }

            val friendships = fRows.mapNotNull { row ->
                val otherId = if (row.requesterId == userId) row.addresseeId else row.requesterId
                val other = profileMap[otherId] ?: return@mapNotNull null
                FriendshipItem(
                    id = row.id,
                    requesterId = row.requesterId,
                    addresseeId = row.addresseeId,
                    status = row.status,
                    createdAt = Instant.parse(row.createdAt),
                    otherProfile = other,
                )
            }

            val membersByGroup = allGroupMembers.groupBy { it.groupId }
            val myMembershipByGroup = myMemberships.associateBy { it.groupId }
            val groups = groupRows.map { g ->
                val members = membersByGroup[g.id].orEmpty()
                    .mapNotNull { row ->
                        profileMap[row.userId]?.let { prof ->
                            GroupMemberItem(profile = prof, role = row.role, status = row.status)
                        }
                    }
                    .distinctBy { it.profile.id }
                val mine = myMembershipByGroup[g.id]
                GroupItem(
                    id = g.id,
                    name = g.name,
                    inviteCode = g.inviteCode,
                    workStartHour = g.workStartHour,
                    workStartMinute = g.workStartMinute,
                    workEndHour = g.workEndHour,
                    workEndMinute = g.workEndMinute,
                    createdBy = g.createdBy,
                    createdAt = Instant.parse(g.createdAt),
                    members = members,
                    myRole = mine?.role ?: if (g.createdBy == userId) "owner" else "member",
                    myStatus = mine?.status ?: "approved",
                )
            }

            val mIds = mRows.map { it.id }
            val reactionsByMoment = mutableMapOf<String, MutableList<MomentReactionRow>>()
            if (mIds.isNotEmpty()) {
                val rRaw = request(
                    "GET",
                    "/rest/v1/moment_reactions?moment_id=in.(${enc(mIds.joinToString(","))})&select=id,moment_id,user_id,emoji",
                    token = token,
                )
                json.decodeFromString<List<MomentReactionRow>>(rRaw).forEach { r ->
                    reactionsByMoment.getOrPut(r.momentId) { mutableListOf() }.add(r)
                }
            }

            val moments = mRows.map { m ->
                MomentItem(
                    id = m.id,
                    senderId = m.senderId,
                    groupId = m.groupId,
                    mediaPath = m.mediaPath,
                    mediaUrl = "$baseUrl/storage/v1/object/public/moments/${m.mediaPath}",
                    mediaType = m.mediaType,
                    caption = m.caption,
                    createdAt = Instant.parse(m.createdAt),
                    sender = profileMap[m.senderId],
                    reactions = reactionsByMoment[m.id].orEmpty(),
                )
            }

            DashboardData(myProfile, friendships, groups, moments)
        }

    suspend fun fetchAllProfiles(session: SupabaseSession): List<SocialProfile> = withContext(Dispatchers.IO) {
        val raw = request(
            "GET",
            "/rest/v1/profiles?select=id,username,display_name,avatar_url&limit=200",
            token = session.accessToken,
        )
        json.decodeFromString<List<SocialProfile>>(raw).filter { it.id != session.userId }
    }

    suspend fun sendFriendRequestByUserId(session: SupabaseSession, targetUserId: String) =
        withContext(Dispatchers.IO) {
            require(targetUserId != session.userId) { "Không thể kết bạn với chính mình." }
            val body = buildJsonObject {
                put("requester_id", session.userId)
                put("addressee_id", targetUserId)
                put("status", "pending")
            }.toString()
            request("POST", "/rest/v1/friendships", body, token = session.accessToken, prefer = "return=minimal")
        }

    suspend fun updateProfile(
        session: SupabaseSession,
        displayName: String,
        avatarJpegBytes: ByteArray? = null,
    ) = withContext(Dispatchers.IO) {
        val cleanName = displayName.trim()
        require(cleanName.isNotEmpty()) { "Tên hiển thị không được để trống." }
        var uploadedUrl: String? = null
        if (avatarJpegBytes != null) {
            val path = "avatars/${session.userId}-${System.currentTimeMillis()}.jpg"
            uploadBytes("/storage/v1/object/moments/$path", avatarJpegBytes, "image/jpeg", session.accessToken)
            uploadedUrl = "$baseUrl/storage/v1/object/public/moments/$path"
        }
        val body = buildJsonObject {
            put("display_name", cleanName.take(60))
            if (uploadedUrl != null) put("avatar_url", uploadedUrl)
        }.toString()
        request(
            "PATCH",
            "/rest/v1/profiles?id=eq.${enc(session.userId)}",
            body,
            token = session.accessToken,
            prefer = "return=minimal",
        )
    }

    suspend fun changePassword(session: SupabaseSession, newPassword: String) = withContext(Dispatchers.IO) {
        require(newPassword.length >= 6) { "Mật khẩu mới cần ít nhất 6 ký tự." }
        val body = buildJsonObject { put("password", newPassword) }.toString()
        request("PUT", "/auth/v1/user", body, token = session.accessToken)
    }

    suspend fun sendFriendRequest(session: SupabaseSession, username: String) = withContext(Dispatchers.IO) {
        val target = username.trim().lowercase()
        require(target.isNotEmpty()) { "Nhập username bạn bè." }
        val pRaw = request(
            "GET",
            "/rest/v1/profiles?username=eq.${enc(target)}&select=id,username,display_name",
            token = session.accessToken,
        )
        val found = json.decodeFromString<List<SocialProfile>>(pRaw).firstOrNull()
            ?: error("Không tìm thấy @$target.")
        require(found.id != session.userId) { "Không thể kết bạn với chính mình." }

        val body = buildJsonObject {
            put("requester_id", session.userId)
            put("addressee_id", found.id)
            put("status", "pending")
        }.toString()
        request("POST", "/rest/v1/friendships", body, token = session.accessToken, prefer = "return=minimal")
    }

    suspend fun acceptFriendRequest(session: SupabaseSession, friendshipId: String) = withContext(Dispatchers.IO) {
        val body = buildJsonObject { put("status", "accepted") }.toString()
        request(
            "PATCH",
            "/rest/v1/friendships?id=eq.${enc(friendshipId)}",
            body,
            token = session.accessToken,
            prefer = "return=minimal",
        )
    }

    suspend fun removeFriendship(session: SupabaseSession, friendshipId: String) = withContext(Dispatchers.IO) {
        request(
            "DELETE",
            "/rest/v1/friendships?id=eq.${enc(friendshipId)}",
            token = session.accessToken,
        )
    }

    suspend fun createGroup(
        session: SupabaseSession,
        name: String,
        workStartHour: Int = 9,
        workStartMinute: Int = 0,
        workEndHour: Int = 18,
        workEndMinute: Int = 0,
    ): GroupRow = withContext(Dispatchers.IO) {
        val cleanName = name.trim()
        require(cleanName.isNotEmpty()) { "Nhập tên nhóm." }
        val chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        val code = buildString { repeat(8) { append(chars.random()) } }
        val body = buildJsonObject {
            put("name", cleanName.take(60))
            put("invite_code", code)
            put("work_start_hour", workStartHour.coerceIn(0, 23))
            put("work_start_minute", workStartMinute.coerceIn(0, 59))
            put("work_end_hour", workEndHour.coerceIn(0, 23))
            put("work_end_minute", workEndMinute.coerceIn(0, 59))
            put("created_by", session.userId)
        }.toString()
        val raw = request(
            "POST",
            "/rest/v1/groups",
            body,
            token = session.accessToken,
            prefer = "return=representation",
        )
        val created = json.decodeFromString<List<GroupRow>>(raw).firstOrNull()
            ?: error("Không tạo được nhóm.")
        val memberBody = buildJsonObject {
            put("group_id", created.id)
            put("user_id", session.userId)
            put("role", "owner")
            put("status", "approved")
        }.toString()
        request("POST", "/rest/v1/group_members", memberBody, token = session.accessToken, prefer = "return=minimal")
        created
    }

    suspend fun updateGroupSchedule(
        session: SupabaseSession,
        groupId: String,
        workStartHour: Int,
        workStartMinute: Int,
        workEndHour: Int,
        workEndMinute: Int,
    ) = withContext(Dispatchers.IO) {
        val body = buildJsonObject {
            put("work_start_hour", workStartHour.coerceIn(0, 23))
            put("work_start_minute", workStartMinute.coerceIn(0, 59))
            put("work_end_hour", workEndHour.coerceIn(0, 23))
            put("work_end_minute", workEndMinute.coerceIn(0, 59))
        }.toString()
        request(
            "PATCH",
            "/rest/v1/groups?id=eq.${enc(groupId)}",
            body,
            token = session.accessToken,
            prefer = "return=minimal",
        )
    }

    suspend fun joinGroupByCode(session: SupabaseSession, rawInput: String): GroupRow = withContext(Dispatchers.IO) {
        val code = FriendsStats.extractInviteCode(rawInput)
            ?: error("Mã hoặc link nhóm không hợp lệ.")
        val body = buildJsonObject { put("p_invite_code", code) }.toString()
        val raw = request("POST", "/rest/v1/rpc/join_group_by_code", body, token = session.accessToken)
        json.decodeFromString<GroupRow>(raw)
    }

    suspend fun approveGroupMember(session: SupabaseSession, groupId: String, memberUserId: String) =
        withContext(Dispatchers.IO) {
            val body = buildJsonObject { put("status", "approved") }.toString()
            request(
                "PATCH",
                "/rest/v1/group_members?group_id=eq.${enc(groupId)}&user_id=eq.${enc(memberUserId)}",
                body,
                token = session.accessToken,
                prefer = "return=minimal",
            )
        }

    suspend fun setGroupMemberRole(session: SupabaseSession, groupId: String, memberUserId: String, role: String) =
        withContext(Dispatchers.IO) {
            val body = buildJsonObject { put("role", role) }.toString()
            request(
                "PATCH",
                "/rest/v1/group_members?group_id=eq.${enc(groupId)}&user_id=eq.${enc(memberUserId)}",
                body,
                token = session.accessToken,
                prefer = "return=minimal",
            )
        }

    suspend fun removeGroupMember(session: SupabaseSession, groupId: String, memberUserId: String) =
        withContext(Dispatchers.IO) {
            request(
                "DELETE",
                "/rest/v1/group_members?group_id=eq.${enc(groupId)}&user_id=eq.${enc(memberUserId)}",
                token = session.accessToken,
            )
        }

    suspend fun leaveGroup(session: SupabaseSession, groupId: String) = withContext(Dispatchers.IO) {
        request(
            "DELETE",
            "/rest/v1/group_members?group_id=eq.${enc(groupId)}&user_id=eq.${enc(session.userId)}",
            token = session.accessToken,
        )
    }

    suspend fun publishMoment(
        session: SupabaseSession,
        file: File,
        isVideo: Boolean,
        caption: String,
        groupId: String? = null,
    ) = withContext(Dispatchers.IO) {
        val ext = if (isVideo) "mp4" else "jpg"
        val mime = if (isVideo) "video/mp4" else "image/jpeg"
        val mediaPath = "${session.userId}/${System.currentTimeMillis()}.$ext"
        val bytes = file.readBytes()
        uploadBytes("/storage/v1/object/moments/$mediaPath", bytes, mime, session.accessToken)

        val body = buildJsonObject {
            put("sender_id", session.userId)
            if (groupId != null) put("group_id", groupId)
            put("media_path", mediaPath)
            put("media_type", if (isVideo) "video" else "photo")
            put("caption", caption.trim().take(500))
        }.toString()
        request("POST", "/rest/v1/moments", body, token = session.accessToken, prefer = "return=minimal")
    }

    suspend fun upsertReaction(session: SupabaseSession, momentId: String, emoji: String) =
        withContext(Dispatchers.IO) {
            val body = buildJsonObject {
                put("moment_id", momentId)
                put("user_id", session.userId)
                put("emoji", emoji)
            }.toString()
            request(
                "POST",
                "/rest/v1/moment_reactions?on_conflict=moment_id,user_id",
                body,
                token = session.accessToken,
                prefer = "resolution=merge-duplicates,return=minimal",
            )
        }

    private fun enc(value: String): String = URLEncoder.encode(value, "UTF-8")

    private fun request(
        method: String,
        path: String,
        body: String? = null,
        token: String?,
        prefer: String? = null,
    ): String {
        val conn = (URL("$baseUrl$path").openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 15_000
            readTimeout = 20_000
            setRequestProperty("apikey", anonKey)
            setRequestProperty("Authorization", "Bearer ${token ?: anonKey}")
            setRequestProperty("Content-Type", "application/json")
            if (prefer != null) setRequestProperty("Prefer", prefer)
            if (body != null) {
                doOutput = true
                outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            }
        }
        val code = conn.responseCode
        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
        val text = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
        if (code !in 200..299) {
            val msg = runCatching {
                val obj = json.parseToJsonElement(text).jsonObject
                obj["message"]?.jsonPrimitive?.content
                    ?: obj["error_description"]?.jsonPrimitive?.content
                    ?: obj["msg"]?.jsonPrimitive?.content
            }.getOrNull() ?: "HTTP $code"
            error(msg)
        }
        return text
    }

    private fun uploadBytes(path: String, bytes: ByteArray, contentType: String, token: String) {
        val conn = (URL("$baseUrl$path").openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 20_000
            readTimeout = 45_000
            setRequestProperty("apikey", anonKey)
            setRequestProperty("Authorization", "Bearer $token")
            setRequestProperty("Content-Type", contentType)
            setRequestProperty("x-upsert", "false")
            doOutput = true
            outputStream.use { it.write(bytes) }
        }
        val code = conn.responseCode
        if (code !in 200..299) {
            val err = conn.errorStream?.bufferedReader()?.use { it.readText() }.orEmpty()
            error("Upload failed ($code): $err")
        }
    }
}
