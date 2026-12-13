import Foundation
import Observation

public struct SocialProfile: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let username: String
    public let displayName: String
    public let avatarUrl: String?

    private enum CodingKeys: String, CodingKey {
        case id, username
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
    }
}

public struct FriendshipRow: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let requesterId: String
    public let addresseeId: String
    public let status: String
    public let createdAt: String

    private enum CodingKeys: String, CodingKey {
        case id, status
        case requesterId = "requester_id"
        case addresseeId = "addressee_id"
        case createdAt = "created_at"
    }
}

public struct FriendshipItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let requesterId: String
    public let addresseeId: String
    public let status: String
    public let createdAt: Date
    public let otherProfile: SocialProfile
}

public struct MomentReactionRow: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let momentId: String
    public let userId: String
    public let emoji: String

    private enum CodingKeys: String, CodingKey {
        case id, emoji
        case momentId = "moment_id"
        case userId = "user_id"
    }
}

public struct MomentRow: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let senderId: String
    public let groupId: String?
    public let mediaPath: String
    public let mediaType: String
    public let caption: String
    public let createdAt: String

    private enum CodingKeys: String, CodingKey {
        case id, caption
        case senderId = "sender_id"
        case groupId = "group_id"
        case mediaPath = "media_path"
        case mediaType = "media_type"
        case createdAt = "created_at"
    }
}

public struct MomentItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let senderId: String
    public let groupId: String?
    public let mediaPath: String
    public let mediaURL: URL?
    public let mediaType: String
    public let caption: String
    public let createdAt: Date
    public let sender: SocialProfile?
    public let reactions: [MomentReactionRow]
}

public struct GroupRow: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let inviteCode: String
    public let workStartHour: Int
    public let workStartMinute: Int
    public let workEndHour: Int
    public let workEndMinute: Int
    public let createdBy: String
    public let createdAt: String

    private enum CodingKeys: String, CodingKey {
        case id, name
        case inviteCode = "invite_code"
        case workStartHour = "work_start_hour"
        case workStartMinute = "work_start_minute"
        case workEndHour = "work_end_hour"
        case workEndMinute = "work_end_minute"
        case createdBy = "created_by"
        case createdAt = "created_at"
    }
}

public struct GroupMemberRow: Codable, Equatable, Sendable {
    public let groupId: String
    public let userId: String
    public let role: String
    public let status: String

    private enum CodingKeys: String, CodingKey {
        case role, status
        case groupId = "group_id"
        case userId = "user_id"
    }
}

public struct GroupMemberItem: Identifiable, Equatable, Sendable {
    public var id: String { profile.id }
    public let profile: SocialProfile
    public let role: String
    public let status: String
}

public struct GroupItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let inviteCode: String
    public let workStartHour: Int
    public let workStartMinute: Int
    public let workEndHour: Int
    public let workEndMinute: Int
    public let createdBy: String
    public let createdAt: Date
    public let members: [GroupMemberItem]
    public let myRole: String
    public let myStatus: String

    public var approvedMembers: [GroupMemberItem] { members.filter { $0.status == "approved" } }
    public var pendingMembers: [GroupMemberItem] { members.filter { $0.status == "pending" } }
    public var canManage: Bool { myStatus == "approved" && (myRole == "owner" || myRole == "deputy") }
    public var isOwner: Bool { myStatus == "approved" && myRole == "owner" }
}

public struct SupabaseSession: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String
    public let userId: String
    public let email: String
}

@MainActor @Observable
public final class SupabaseFriendsService {
    public private(set) var session: SupabaseSession?
    public private(set) var profile: SocialProfile?
    public private(set) var friendships: [FriendshipItem] = []
    public private(set) var groups: [GroupItem] = []
    public private(set) var directoryProfiles: [SocialProfile] = []
    public private(set) var moments: [MomentItem] = []
    public private(set) var pendingInviteCode: String?
    public private(set) var openFriendsTabEvent = 0
    public private(set) var activeWorkspaceGroupId: String?
    public private(set) var loading = false
    public private(set) var authBusy = false
    public var errorMessage: String?

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let sessionStorageKey = "imhere.supabase.session"
    @ObservationIgnored private let workspaceKey = "imhere.active.group"
    @ObservationIgnored private let baseURL: String
    @ObservationIgnored private let anonKey: String

    public var isConfigured: Bool {
        !baseURL.isEmpty && anonKey.count > 20 && !anonKey.contains("YOUR_SUPABASE")
    }

    public var friends: [FriendshipItem] {
        friendships.filter { $0.status == "accepted" }
    }

    public var incomingRequests: [FriendshipItem] {
        friendships.filter { $0.status == "pending" && $0.addresseeId == session?.userId }
    }

    public var outgoingRequests: [FriendshipItem] {
        friendships.filter { $0.status == "pending" && $0.requesterId == session?.userId }
    }

    public var approvedGroups: [GroupItem] {
        groups.filter { $0.myStatus == "approved" }
    }

    public var activeCompanyGroup: GroupItem? {
        guard let activeWorkspaceGroupId else { return nil }
        return approvedGroups.first(where: { $0.id == activeWorkspaceGroupId })
    }

    public func selectWorkspaceGroup(_ groupId: String?) {
        activeWorkspaceGroupId = groupId
        if let groupId {
            defaults.set(groupId, forKey: workspaceKey)
        } else {
            defaults.removeObject(forKey: workspaceKey)
        }
    }

    public init() {
        let info = Bundle.main.infoDictionary
        let rawURL = (info?["SUPABASE_URL"] as? String)
            ?? ProcessInfo.processInfo.environment["SUPABASE_URL"]
            ?? ""
        let rawKey = (info?["SUPABASE_ANON_KEY"] as? String)
            ?? ProcessInfo.processInfo.environment["SUPABASE_ANON_KEY"]
            ?? ""

        if let url = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
           let scheme = url.scheme,
           let host = url.host,
           scheme == "https",
           !host.contains("YOUR_PROJECT_REF") {
            self.baseURL = "\(scheme)://\(host)"
        } else {
            self.baseURL = ""
        }
        self.anonKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.activeWorkspaceGroupId = defaults.string(forKey: workspaceKey)

        if let data = defaults.data(forKey: sessionStorageKey),
           let saved = try? JSONDecoder().decode(SupabaseSession.self, from: data) {
            self.session = saved
        }
    }

    public func refreshAll() async {
        guard let session, isConfigured else { return }
        loading = true
        defer { loading = false }

        do {
            let userId = session.userId
            let profData = try await request(
                "GET",
                "/rest/v1/profiles?id=eq.\(userId)&select=id,username,display_name,avatar_url",
                token: session.accessToken
            )
            let myProfile = try JSONDecoder().decode([SocialProfile].self, from: profData).first
            self.profile = myProfile

            let fData = try await request(
                "GET",
                "/rest/v1/friendships?or=(requester_id.eq.\(userId),addressee_id.eq.\(userId))&select=id,requester_id,addressee_id,status,created_at&order=created_at.desc",
                token: session.accessToken
            )
            let fRows = try JSONDecoder().decode([FriendshipRow].self, from: fData)
            let friendOtherIds = fRows.map { $0.requesterId == userId ? $0.addresseeId : $0.requesterId }

            let myMemberships: [GroupMemberRow] = (try? await {
                let data = try await request(
                    "GET",
                    "/rest/v1/group_members?user_id=eq.\(userId)&select=group_id,user_id,role,status",
                    token: session.accessToken
                )
                return try JSONDecoder().decode([GroupMemberRow].self, from: data)
            }()) ?? []

            let groupIds = Array(Set(myMemberships.map(\.groupId)))
            let groupRows: [GroupRow] = groupIds.isEmpty ? [] : ((try? await {
                let data = try await request(
                    "GET",
                    "/rest/v1/groups?id=in.(\(groupIds.joined(separator: ",")))&select=id,name,invite_code,work_start_hour,work_start_minute,work_end_hour,work_end_minute,created_by,created_at&order=created_at.desc",
                    token: session.accessToken
                )
                return try JSONDecoder().decode([GroupRow].self, from: data)
            }()) ?? [])

            let allGroupMembers: [GroupMemberRow] = groupIds.isEmpty ? [] : ((try? await {
                let data = try await request(
                    "GET",
                    "/rest/v1/group_members?group_id=in.(\(groupIds.joined(separator: ",")))&select=group_id,user_id,role,status",
                    token: session.accessToken
                )
                return try JSONDecoder().decode([GroupMemberRow].self, from: data)
            }()) ?? [])

            let mData = try await request(
                "GET",
                "/rest/v1/moments?select=id,sender_id,group_id,media_path,media_type,caption,created_at&order=created_at.desc&limit=80",
                token: session.accessToken
            )
            let mRows = try JSONDecoder().decode([MomentRow].self, from: mData)

            let otherIds = Array(Set((friendOtherIds + allGroupMembers.map(\.userId) + mRows.map(\.senderId)).filter { $0 != userId }))

            var profileMap: [String: SocialProfile] = [:]
            if let myProfile { profileMap[userId] = myProfile }
            if !otherIds.isEmpty {
                let inClause = otherIds.joined(separator: ",")
                let othersData = try await request(
                    "GET",
                    "/rest/v1/profiles?id=in.(\(inClause))&select=id,username,display_name,avatar_url",
                    token: session.accessToken
                )
                for p in try JSONDecoder().decode([SocialProfile].self, from: othersData) {
                    profileMap[p.id] = p
                }
            }

            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let fallbackIso = ISO8601DateFormatter()

            func parseDate(_ raw: String) -> Date {
                iso.date(from: raw) ?? fallbackIso.date(from: raw) ?? .now
            }

            self.friendships = fRows.compactMap { row in
                let otherId = row.requesterId == userId ? row.addresseeId : row.requesterId
                guard let other = profileMap[otherId] else { return nil }
                return FriendshipItem(
                    id: row.id,
                    requesterId: row.requesterId,
                    addresseeId: row.addresseeId,
                    status: row.status,
                    createdAt: parseDate(row.createdAt),
                    otherProfile: other
                )
            }

            let membersByGroup = Dictionary(grouping: allGroupMembers, by: \.groupId)
            let myMembershipByGroup = Dictionary(uniqueKeysWithValues: myMemberships.map { ($0.groupId, $0) })
            self.groups = groupRows.map { g in
                var seen = Set<String>()
                let members: [GroupMemberItem] = (membersByGroup[g.id] ?? []).compactMap { row in
                    guard let prof = profileMap[row.userId], seen.insert(prof.id).inserted else { return nil }
                    return GroupMemberItem(profile: prof, role: row.role, status: row.status)
                }
                let mine = myMembershipByGroup[g.id]
                return GroupItem(
                    id: g.id,
                    name: g.name,
                    inviteCode: g.inviteCode,
                    workStartHour: g.workStartHour,
                    workStartMinute: g.workStartMinute,
                    workEndHour: g.workEndHour,
                    workEndMinute: g.workEndMinute,
                    createdBy: g.createdBy,
                    createdAt: parseDate(g.createdAt),
                    members: members,
                    myRole: mine?.role ?? (g.createdBy == userId ? "owner" : "member"),
                    myStatus: mine?.status ?? "approved"
                )
            }

            if let activeWorkspaceGroupId,
               !self.groups.contains(where: { $0.id == activeWorkspaceGroupId && $0.myStatus == "approved" }) {
                selectWorkspaceGroup(nil)
            }

            let mIds = mRows.map(\.id)
            var reactionsByMoment: [String: [MomentReactionRow]] = [:]
            if !mIds.isEmpty {
                let rData = try await request(
                    "GET",
                    "/rest/v1/moment_reactions?moment_id=in.(\(mIds.joined(separator: ",")))&select=id,moment_id,user_id,emoji",
                    token: session.accessToken
                )
                for r in try JSONDecoder().decode([MomentReactionRow].self, from: rData) {
                    reactionsByMoment[r.momentId, default: []].append(r)
                }
            }

            self.moments = mRows.map { row in
                MomentItem(
                    id: row.id,
                    senderId: row.senderId,
                    groupId: row.groupId,
                    mediaPath: row.mediaPath,
                    mediaURL: URL(string: "\(baseURL)/storage/v1/object/public/moments/\(row.mediaPath)"),
                    mediaType: row.mediaType,
                    caption: row.caption,
                    createdAt: parseDate(row.createdAt),
                    sender: profileMap[row.senderId],
                    reactions: reactionsByMoment[row.id] ?? []
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func signIn(email: String, password: String) async {
        guard isConfigured, !authBusy else { return }
        authBusy = true
        defer { authBusy = false }
        do {
            let payload = try JSONSerialization.data(withJSONObject: [
                "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
                "password": password,
            ])
            let data = try await request("POST", "/auth/v1/token?grant_type=password", body: payload, token: nil)
            let session = try parseAuthResponse(data, email: email)
            saveSession(session)
            if let pending = pendingInviteCode {
                pendingInviteCode = nil
                _ = await joinGroup(rawInput: pending)
            } else {
                await refreshAll()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func signUp(email: String, password: String, displayName: String) async {
        guard isConfigured, !authBusy else { return }
        let cleanDisplay = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanDisplay.isEmpty else {
            errorMessage = "Nhập tên hiển thị."
            return
        }
        authBusy = true
        defer { authBusy = false }
        do {
            let payload = try JSONSerialization.data(withJSONObject: [
                "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
                "password": password,
            ])
            let data = try await request("POST", "/auth/v1/signup", body: payload, token: nil)
            let session = try parseAuthResponse(data, email: email)
            saveSession(session)

            let autoUsername = FriendsStats.generateUsername(fromDisplayName: cleanDisplay, suffix: String(session.userId.suffix(4)))
            let profilePayload = try JSONSerialization.data(withJSONObject: [
                "id": session.userId,
                "username": autoUsername,
                "display_name": cleanDisplay,
            ])
            _ = try await request(
                "POST",
                "/rest/v1/profiles",
                body: profilePayload,
                token: session.accessToken,
                prefer: "return=minimal"
            )
            if let pending = pendingInviteCode {
                pendingInviteCode = nil
                _ = await joinGroup(rawInput: pending)
            } else {
                await refreshAll()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func loadDirectoryProfiles() async {
        guard let session else { return }
        do {
            let data = try await request(
                "GET",
                "/rest/v1/profiles?select=id,username,display_name,avatar_url&limit=200",
                token: session.accessToken
            )
            let all = try JSONDecoder().decode([SocialProfile].self, from: data)
            self.directoryProfiles = all.filter { $0.id != session.userId }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func sendFriendRequest(toUserId targetUserId: String) async {
        guard let session, targetUserId != session.userId else { return }
        do {
            let body = try JSONSerialization.data(withJSONObject: [
                "requester_id": session.userId,
                "addressee_id": targetUserId,
                "status": "pending",
            ])
            _ = try await request("POST", "/rest/v1/friendships", body: body, token: session.accessToken, prefer: "return=minimal")
            await refreshAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func updateProfile(displayName: String, avatarJpegData: Data?) async -> Bool {
        guard let session else { return false }
        let clean = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            errorMessage = "Tên hiển thị không được để trống."
            return false
        }
        do {
            var uploadedUrl: String?
            if let avatarJpegData {
                let path = "avatars/\(session.userId)-\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
                try await uploadBytes(path: "/storage/v1/object/moments/\(path)", data: avatarJpegData, contentType: "image/jpeg", token: session.accessToken)
                uploadedUrl = "\(baseURL)/storage/v1/object/public/moments/\(path)"
            }
            var dict: [String: Any] = ["display_name": String(clean.prefix(60))]
            if let uploadedUrl { dict["avatar_url"] = uploadedUrl }
            let body = try JSONSerialization.data(withJSONObject: dict)
            _ = try await request("PATCH", "/rest/v1/profiles?id=eq.\(session.userId)", body: body, token: session.accessToken, prefer: "return=minimal")
            await refreshAll()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func changePassword(newPassword: String) async -> Bool {
        guard let session else { return false }
        guard newPassword.count >= 6 else {
            errorMessage = "Mật khẩu mới cần ít nhất 6 ký tự."
            return false
        }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["password": newPassword])
            _ = try await request("PUT", "/auth/v1/user", body: body, token: session.accessToken)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func signOut() {
        saveSession(nil)
        profile = nil
        friendships = []
        groups = []
        moments = []
    }

    public func sendFriendRequest(username: String) async {
        guard let session else { return }
        let target = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return }
        do {
            let data = try await request(
                "GET",
                "/rest/v1/profiles?username=eq.\(target)&select=id,username,display_name",
                token: session.accessToken
            )
            guard let found = try JSONDecoder().decode([SocialProfile].self, from: data).first else {
                errorMessage = "Không tìm thấy @\(target)."
                return
            }
            guard found.id != session.userId else {
                errorMessage = "Không thể kết bạn với chính mình."
                return
            }
            let body = try JSONSerialization.data(withJSONObject: [
                "requester_id": session.userId,
                "addressee_id": found.id,
                "status": "pending",
            ])
            _ = try await request("POST", "/rest/v1/friendships", body: body, token: session.accessToken, prefer: "return=minimal")
            await refreshAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func acceptRequest(id: String) async {
        guard let session else { return }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["status": "accepted"])
            _ = try await request("PATCH", "/rest/v1/friendships?id=eq.\(id)", body: body, token: session.accessToken, prefer: "return=minimal")
            await refreshAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func removeFriendship(id: String) async {
        guard let session else { return }
        do {
            _ = try await request("DELETE", "/rest/v1/friendships?id=eq.\(id)", token: session.accessToken)
            await refreshAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func createGroup(
        name: String,
        workStartHour: Int = 9,
        workStartMinute: Int = 0,
        workEndHour: Int = 18,
        workEndMinute: Int = 0
    ) async -> GroupRow? {
        guard let session else { return nil }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code = String((0..<8).compactMap { _ in chars.randomElement() })
        do {
            let body = try JSONSerialization.data(withJSONObject: [
                "name": String(clean.prefix(60)),
                "invite_code": code,
                "work_start_hour": min(max(workStartHour, 0), 23),
                "work_start_minute": min(max(workStartMinute, 0), 59),
                "work_end_hour": min(max(workEndHour, 0), 23),
                "work_end_minute": min(max(workEndMinute, 0), 59),
                "created_by": session.userId,
            ])
            let data = try await request(
                "POST",
                "/rest/v1/groups",
                body: body,
                token: session.accessToken,
                prefer: "return=representation"
            )
            guard let created = try JSONDecoder().decode([GroupRow].self, from: data).first else {
                errorMessage = "Không tạo được nhóm."
                return nil
            }
            let memberBody = try JSONSerialization.data(withJSONObject: [
                "group_id": created.id,
                "user_id": session.userId,
                "role": "owner",
                "status": "approved",
            ])
            _ = try await request(
                "POST",
                "/rest/v1/group_members",
                body: memberBody,
                token: session.accessToken,
                prefer: "return=minimal"
            )
            await refreshAll()
            return created
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func updateGroupSchedule(
        groupId: String,
        workStartHour: Int,
        workStartMinute: Int,
        workEndHour: Int,
        workEndMinute: Int
    ) async {
        guard let session else { return }
        do {
            let body = try JSONSerialization.data(withJSONObject: [
                "work_start_hour": min(max(workStartHour, 0), 23),
                "work_start_minute": min(max(workStartMinute, 0), 59),
                "work_end_hour": min(max(workEndHour, 0), 23),
                "work_end_minute": min(max(workEndMinute, 0), 59),
            ])
            _ = try await request(
                "PATCH",
                "/rest/v1/groups?id=eq.\(groupId)",
                body: body,
                token: session.accessToken,
                prefer: "return=minimal"
            )
            await refreshAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func approveGroupMember(groupId: String, memberUserId: String) async {
        guard let session else { return }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["status": "approved"])
            _ = try await request(
                "PATCH",
                "/rest/v1/group_members?group_id=eq.\(groupId)&user_id=eq.\(memberUserId)",
                body: body,
                token: session.accessToken,
                prefer: "return=minimal"
            )
            await refreshAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func setGroupMemberRole(groupId: String, memberUserId: String, role: String) async {
        guard let session else { return }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["role": role])
            _ = try await request(
                "PATCH",
                "/rest/v1/group_members?group_id=eq.\(groupId)&user_id=eq.\(memberUserId)",
                body: body,
                token: session.accessToken,
                prefer: "return=minimal"
            )
            await refreshAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func removeGroupMember(groupId: String, memberUserId: String) async {
        guard let session else { return }
        do {
            _ = try await request(
                "DELETE",
                "/rest/v1/group_members?group_id=eq.\(groupId)&user_id=eq.\(memberUserId)",
                token: session.accessToken
            )
            await refreshAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func joinGroup(rawInput: String) async -> GroupRow? {
        guard let code = FriendsStats.extractInviteCode(from: rawInput) else {
            errorMessage = "Mã hoặc link nhóm không hợp lệ."
            return nil
        }
        guard let session else {
            pendingInviteCode = code
            return nil
        }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["p_invite_code": code])
            let data = try await request(
                "POST",
                "/rest/v1/rpc/join_group_by_code",
                body: body,
                token: session.accessToken
            )
            let joined = try JSONDecoder().decode(GroupRow.self, from: data)
            await refreshAll()
            return joined
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func leaveGroup(groupId: String) async {
        guard let session else { return }
        do {
            _ = try await request(
                "DELETE",
                "/rest/v1/group_members?group_id=eq.\(groupId)&user_id=eq.\(session.userId)",
                token: session.accessToken
            )
            await refreshAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func handleInviteDeepLink(_ url: URL) async {
        guard url.scheme?.lowercased() == "imhere",
              url.host?.lowercased() == "join",
              let code = FriendsStats.extractInviteCode(from: url.absoluteString) else {
            return
        }
        openFriendsTabEvent += 1
        _ = await joinGroup(rawInput: code)
    }

    public func toggleReaction(momentId: String, emoji: String) async {
        guard let session else { return }
        do {
            let body = try JSONSerialization.data(withJSONObject: [
                "moment_id": momentId,
                "user_id": session.userId,
                "emoji": emoji,
            ])
            _ = try await request(
                "POST",
                "/rest/v1/moment_reactions?on_conflict=moment_id,user_id",
                body: body,
                token: session.accessToken,
                prefer: "resolution=merge-duplicates,return=minimal"
            )
            await refreshAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Tự động chia sẻ ảnh hoặc video vừa chấm công ở Hôm nay tới tất cả bạn bè.
    public func autoShareCapture(fileURL: URL, isVideo: Bool, kind: PhotoKind, caption note: String = "") async {
        guard let session, isConfigured, FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let bytes = try Data(contentsOf: fileURL)
            let ext = isVideo ? "mp4" : "jpg"
            let mime = isVideo ? "video/mp4" : "image/jpeg"
            let mediaPath = "\(session.userId)/\(Int(Date().timeIntervalSince1970 * 1000)).\(ext)"

            guard let uploadURL = URL(string: "\(baseURL)/storage/v1/object/moments/\(mediaPath)") else { return }
            var req = URLRequest(url: uploadURL)
            req.httpMethod = "POST"
            req.httpBody = bytes
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
            req.setValue(mime, forHTTPHeaderField: "Content-Type")
            req.setValue("false", forHTTPHeaderField: "x-upsert")
            let (_, uploadResp) = try await URLSession.shared.data(for: req)
            guard let http = uploadResp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return }

            let cleanNote = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
            let caption = cleanNote.isEmpty ? (kind == .checkOut ? "Ra về rồi" : "Có mặt") : cleanNote
            var payload: [String: Any] = [
                "sender_id": session.userId,
                "media_path": mediaPath,
                "media_type": isVideo ? "video" : "photo",
                "caption": caption,
            ]
            if let targetGroupId = activeCompanyGroup?.id {
                payload["group_id"] = targetGroupId
            }
            let body = try JSONSerialization.data(withJSONObject: payload)
            _ = try await request("POST", "/rest/v1/moments", body: body, token: session.accessToken, prefer: "return=minimal")
            await refreshAll()
        } catch {
            // Chạy nền im lặng để không làm gián đoạn luồng chấm công.
        }
    }

    private func saveSession(_ next: SupabaseSession?) {
        self.session = next
        if let next, let encoded = try? JSONEncoder().encode(next) {
            defaults.set(encoded, forKey: sessionStorageKey)
        } else {
            defaults.removeObject(forKey: sessionStorageKey)
        }
    }

    private func parseAuthResponse(_ data: Data, email: String) throws -> SupabaseSession {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String,
              let user = json["user"] as? [String: Any],
              let uid = user["id"] as? String
        else {
            throw NSError(domain: "Supabase", code: 401, userInfo: [NSLocalizedDescriptionKey: "Xác thực thất bại."])
        }
        let refresh = json["refresh_token"] as? String ?? ""
        return SupabaseSession(accessToken: access, refreshToken: refresh, userId: uid, email: email)
    }

    private func request(
        _ method: String,
        _ path: String,
        body: Data? = nil,
        token: String?,
        prefer: String? = nil
    ) async throws -> Data {
        guard let url = URL(string: "\(baseURL)\(path)") else {
            throw NSError(domain: "Supabase", code: 400, userInfo: [NSLocalizedDescriptionKey: "URL không hợp lệ."])
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token ?? anonKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
                ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "Supabase", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return data
    }
}
