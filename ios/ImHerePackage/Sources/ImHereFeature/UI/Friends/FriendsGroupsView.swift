import SwiftUI

struct CreateGroupSheet: View {
    @Environment(SupabaseFriendsService.self) private var social
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var startTime = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
    @State private var endTime = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now) ?? .now
    let onCreated: (GroupRow) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tên nhóm (VD: Team Dev, Công ty ABC)", text: $name)
                    DatePicker("Giờ vào làm", selection: $startTime, displayedComponents: .hourAndMinute)
                    DatePicker("Giờ tan làm", selection: $endTime, displayedComponents: .hourAndMinute)
                } footer: {
                    Text("Giờ vào & tan làm của nhóm sẽ ghi đè cài đặt cá nhân cho mọi thành viên khi tham gia.")
                }
            }
            .navigationTitle("Tạo nhóm mới")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Huỷ") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tạo") {
                        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        let sc = Calendar.current.dateComponents([.hour, .minute], from: startTime)
                        let ec = Calendar.current.dateComponents([.hour, .minute], from: endTime)
                        Task {
                            if let created = await social.createGroup(
                                name: clean,
                                workStartHour: sc.hour ?? 9,
                                workStartMinute: sc.minute ?? 0,
                                workEndHour: ec.hour ?? 18,
                                workEndMinute: ec.minute ?? 0
                            ) {
                                onCreated(created)
                                dismiss()
                            }
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct JoinGroupSheet: View {
    @Environment(SupabaseFriendsService.self) private var social
    @Environment(\.dismiss) private var dismiss

    @State private var rawInput = ""
    let onJoined: (GroupRow) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Mã nhóm hoặc link imhere://join?code=...", text: $rawInput)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Dán link chia sẻ hoặc nhập mã nhóm do đồng nghiệp gửi.")
                }
            }
            .navigationTitle("Tham gia nhóm")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Huỷ") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tham gia") {
                        Task {
                            if let joined = await social.joinGroup(rawInput: rawInput) {
                                onJoined(joined)
                                dismiss()
                            }
                        }
                    }
                    .disabled(FriendsStats.extractInviteCode(from: rawInput) == nil)
                }
            }
        }
    }
}

struct GroupDetailsSheet: View {
    @Environment(SupabaseFriendsService.self) private var social
    @Environment(\.dismiss) private var dismiss

    let group: GroupItem
    let onLeft: () -> Void

    @State private var copied = false
    @State private var startTime: Date
    @State private var endTime: Date

    init(group: GroupItem, onLeft: @escaping () -> Void) {
        self.group = group
        self.onLeft = onLeft
        let cal = Calendar.current
        _startTime = State(initialValue: cal.date(bySettingHour: group.workStartHour, minute: group.workStartMinute, second: 0, of: .now) ?? .now)
        _endTime = State(initialValue: cal.date(bySettingHour: group.workEndHour, minute: group.workEndMinute, second: 0, of: .now) ?? .now)
    }

    private var shareLink: String {
        FriendsStats.buildGroupShareLink(inviteCode: group.inviteCode)
    }

    private var shareText: String {
        "Tham gia nhóm \"\(group.name)\" trên imin để xem ảnh chấm công cùng nhau:\n\(shareLink)\nHoặc nhập mã nhóm: \(group.inviteCode)"
    }

    var body: some View {
        NavigationStack {
            List {
                if group.myStatus == "pending" {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Đang chờ phê duyệt")
                                .font(.headline)
                            Text("Trưởng nhóm hoặc Phó nhóm cần duyệt trước khi bạn xem được ảnh của nhóm.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Giờ làm việc công ty") {
                    if group.canManage {
                        DatePicker("Giờ vào làm", selection: $startTime, displayedComponents: .hourAndMinute)
                        DatePicker("Giờ tan làm", selection: $endTime, displayedComponents: .hourAndMinute)
                        Button("Lưu giờ làm việc nhóm") {
                            let sc = Calendar.current.dateComponents([.hour, .minute], from: startTime)
                            let ec = Calendar.current.dateComponents([.hour, .minute], from: endTime)
                            Task {
                                await social.updateGroupSchedule(
                                    groupId: group.id,
                                    workStartHour: sc.hour ?? 9,
                                    workStartMinute: sc.minute ?? 0,
                                    workEndHour: ec.hour ?? 18,
                                    workEndMinute: ec.minute ?? 0
                                )
                            }
                        }
                    } else {
                        LabeledContent(
                            "Giờ quy định",
                            value: String(format: "%02d:%02d – %02d:%02d", group.workStartHour, group.workStartMinute, group.workEndHour, group.workEndMinute)
                        )
                    }
                    Text("Tự động ghi đè giờ vào/tan làm cá nhân cho toàn bộ thành viên.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Link mời vào nhóm") {
                    LabeledContent("Mã mời", value: group.inviteCode)
                    Text(shareLink)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    Button(copied ? "Đã sao chép link ✓" : "Sao chép link") {
                        #if canImport(UIKit)
                        UIPasteboard.general.string = shareLink
                        #endif
                        copied = true
                    }

                    ShareLink(item: shareText) {
                        Label("Chia sẻ link nhóm", systemImage: "square.and.arrow.up")
                    }
                }

                if group.canManage && !group.pendingMembers.isEmpty {
                    Section("Chờ phê duyệt (\(group.pendingMembers.count))") {
                        ForEach(group.pendingMembers) { member in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(member.profile.displayName).font(.headline)
                                    Text("@\(member.profile.username)").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Duyệt") {
                                    Task { await social.approveGroupMember(groupId: group.id, memberUserId: member.profile.id) }
                                }
                                .buttonStyle(.borderedProminent)
                                Button("Từ chối", role: .destructive) {
                                    Task { await social.removeGroupMember(groupId: group.id, memberUserId: member.profile.id) }
                                }
                            }
                        }
                    }
                }

                Section("Thành viên (\(group.approvedMembers.count))") {
                    ForEach(group.approvedMembers) { member in
                        let isSelf = member.profile.id == social.session?.userId
                        let roleLabel: String? = switch member.role {
                        case "owner": "Trưởng nhóm"
                        case "deputy": "Phó nhóm"
                        default: nil
                        }
                        HStack {
                            VStack(alignment: .leading) {
                                Text(isSelf ? "\(member.profile.displayName) (Bạn)" : member.profile.displayName)
                                    .font(.headline)
                                Text(roleLabel != nil ? "@\(member.profile.username) · \(roleLabel!)" : "@\(member.profile.username)")
                                    .font(.caption)
                                    .foregroundStyle(roleLabel != nil ? .orange : .secondary)
                            }
                            Spacer()
                            if group.isOwner && !isSelf && member.role != "owner" {
                                let nextRole = member.role == "deputy" ? "member" : "deputy"
                                Button(member.role == "deputy" ? "Bỏ phó" : "Lập phó") {
                                    Task { await social.setGroupMemberRole(groupId: group.id, memberUserId: member.profile.id, role: nextRole) }
                                }
                            }
                            if group.canManage && !isSelf && member.role != "owner" && (group.isOwner || member.role == "member") {
                                Button("Xoá", role: .destructive) {
                                    Task { await social.removeGroupMember(groupId: group.id, memberUserId: member.profile.id) }
                                }
                            }
                        }
                    }
                }

                Section {
                    Button(group.myStatus == "pending" ? "Huỷ yêu cầu tham gia" : "Rời nhóm", role: .destructive) {
                        Task {
                            await social.leaveGroup(groupId: group.id)
                            onLeft()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(group.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}
