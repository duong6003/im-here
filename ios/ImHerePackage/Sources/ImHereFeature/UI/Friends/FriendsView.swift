import SwiftUI

struct FriendsView: View {
    @Environment(SupabaseFriendsService.self) private var social
    @Environment(AttendanceStore.self) private var store
    @Environment(\.sky) private var sky
    @Environment(\.todayStart) private var todayStart

    @State private var groupMode = false
    @State private var filterUserId: String?
    @State private var selectedGroupId: String?
    @State private var dropdownOpen = false
    @State private var friendsSheetOpen = false
    @State private var statsSheetOpen = false
    @State private var profileSheetOpen = false
    @State private var createGroupOpen = false
    @State private var joinGroupOpen = false
    @State private var groupDetailsId: String?
    @State private var viewerSelection: String?

    private var selectedGroup: GroupItem? {
        guard let selectedGroupId else { return nil }
        return social.groups.first(where: { $0.id == selectedGroupId })
    }

    private var activeGroupMembers: [SocialProfile] {
        if let selectedGroup {
            return selectedGroup.myStatus == "approved" ? selectedGroup.approvedMembers.map(\.profile) : []
        }
        var seen = Set<String>()
        return social.groups
            .filter { $0.myStatus == "approved" }
            .flatMap(\.approvedMembers)
            .map(\.profile)
            .filter { seen.insert($0.id).inserted }
    }

    private var filteredMoments: [MomentItem] {
        if !groupMode {
            let personal = social.moments.filter { $0.groupId == nil }
            guard let filterUserId else { return personal }
            return personal.filter { $0.senderId == filterUserId }
        }
        if let selectedGroup {
            let allowed = Set(activeGroupMembers.map(\.id))
            return social.moments.filter { $0.groupId == selectedGroup.id && allowed.contains($0.senderId) }
        }
        let approvedIds = Set(social.approvedGroups.map(\.id))
        return social.moments.filter { $0.groupId.map { approvedIds.contains($0) } ?? false }
    }

    private var dayGroups: [FriendDayGroup<MomentItem>] {
        FriendsStats.groupMomentsByDay(filteredMoments, calendar: store.calendar) { $0.createdAt }
    }

    private var selectedLabel: String {
        if !groupMode {
            if let filterUserId,
               let match = social.friends.first(where: { $0.otherProfile.id == filterUserId }) {
                return match.otherProfile.displayName
            }
            return "Tất cả bạn bè (\(social.friends.count))"
        }
        if let selectedGroup {
            let tag = selectedGroup.myStatus == "pending" ? " · Chờ duyệt" : " (\(selectedGroup.approvedMembers.count) TV)"
            return "\(selectedGroup.name)\(tag)"
        }
        return "Tất cả nhóm (\(social.groups.count))"
    }

    var body: some View {
        ZStack {
            SkyBackground()

            if !social.isConfigured {
                VStack(spacing: 10) {
                    Text("Chưa kết nối Supabase")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(sky.ink)
                    Text("Thêm SUPABASE_URL và SUPABASE_ANON_KEY vào Info.plist hoặc scheme environment để dùng tab Bạn bè.")
                        .font(.subheadline)
                        .foregroundStyle(sky.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .glassCard(cornerRadius: 24)
                .padding(24)
            } else if social.session == nil {
                FriendsAuthCard()
            } else {
                VStack(spacing: 10) {
                    headerRow
                    modePicker
                    if groupMode { groupActionsRow }
                    dropdownSection
                    feedScroll
                }
                .padding(.top, 12)
            }
        }
        .task {
            await social.refreshAll()
        }
        .sheet(isPresented: $profileSheetOpen) {
            ProfileSettingsSheet()
        }
        .sheet(isPresented: $friendsSheetOpen) {
            FriendsManagementSheet()
        }
        .sheet(isPresented: $statsSheetOpen) {
            let members = groupMode ? activeGroupMembers : social.friends.map(\.otherProfile)
            let startH = groupMode
                ? (selectedGroup?.workStartHour ?? social.activeCompanyGroup?.workStartHour ?? store.data.workStartHour)
                : store.data.workStartHour
            let startM = groupMode
                ? (selectedGroup?.workStartMinute ?? social.activeCompanyGroup?.workStartMinute ?? store.data.workStartMinute)
                : store.data.workStartMinute
            FriendsStatsSheet(
                members: members,
                moments: filteredMoments,
                filterUserId: groupMode ? nil : filterUserId,
                workStartHour: startH,
                workStartMinute: startM,
                now: todayStart
            )
        }
        .sheet(isPresented: $createGroupOpen) {
            CreateGroupSheet { created in
                groupMode = true
                selectedGroupId = created.id
                groupDetailsId = created.id
            }
        }
        .sheet(isPresented: $joinGroupOpen) {
            JoinGroupSheet { joined in
                groupMode = true
                selectedGroupId = joined.id
            }
        }
        .sheet(item: Binding(
            get: {
                guard let gid = groupDetailsId,
                      let group = social.groups.first(where: { $0.id == gid }) else { return nil }
                return group
            },
            set: { groupDetailsId = $0?.id }
        )) { group in
            GroupDetailsSheet(group: group) {
                if selectedGroupId == group.id { selectedGroupId = nil }
            }
        }
        .fullScreenCover(item: Binding(
            get: { viewerSelection.map { ViewerTarget(id: $0) } },
            set: { viewerSelection = $0?.id }
        )) { target in
            ZoomedMomentsViewer(moments: filteredMoments, initialId: target.id)
        }
        .alert("Bạn bè", isPresented: Binding(
            get: { social.errorMessage != nil },
            set: { if !$0 { social.errorMessage = nil } }
        )) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(social.errorMessage ?? "")
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Button {
                profileSheetOpen = true
            } label: {
                HStack(spacing: 10) {
                    ProfileAvatarView(profile: social.profile, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(social.profile?.displayName ?? "Bạn bè")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(sky.ink)
                            .lineLimit(1)
                        Text("Hồ sơ · \(social.friends.count) bạn")
                            .font(.caption)
                            .foregroundStyle(sky.inkSecondary)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button("Thống kê") { statsSheetOpen = true }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(sky.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassPill()

            Button(social.incomingRequests.isEmpty ? "Kết bạn" : "Kết bạn (\(social.incomingRequests.count))") {
                friendsSheetOpen = true
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(sky.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassPill()

            Button("Thoát") { social.signOut() }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(sky.accentText)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .glassPill()
        }
        .padding(.horizontal, 20)
    }

    private var modePicker: some View {
        HStack(spacing: 8) {
            Button {
                groupMode = false
                dropdownOpen = false
            } label: {
                Text("Bạn bè (\(social.friends.count))")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(!groupMode ? Sky.onPhoto : sky.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(!groupMode ? AnyShapeStyle(sky.accent) : AnyShapeStyle(.clear))
                    .clipShape(Capsule())
                    .glassPill()
            }
            .buttonStyle(.plain)

            Button {
                groupMode = true
                dropdownOpen = false
            } label: {
                Text("Nhóm (\(social.groups.count))")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(groupMode ? Sky.onPhoto : sky.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(groupMode ? AnyShapeStyle(sky.accent) : AnyShapeStyle(.clear))
                    .clipShape(Capsule())
                    .glassPill()
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
    }

    private var groupActionsRow: some View {
        HStack(spacing: 8) {
            Button("+ Tạo nhóm") { createGroupOpen = true }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(sky.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassPill()

            Button("Tham gia") { joinGroupOpen = true }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(sky.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassPill()

            if let selectedGroup {
                let shareText = "Tham gia nhóm \"\(selectedGroup.name)\" trên imin:\n\(FriendsStats.buildGroupShareLink(inviteCode: selectedGroup.inviteCode))\nMã nhóm: \(selectedGroup.inviteCode)"
                ShareLink(item: shareText) {
                    Text("Chia sẻ link")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Sky.onPhoto)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(sky.accent, in: Capsule())
                }
                let pendingCount = selectedGroup.canManage ? selectedGroup.pendingMembers.count : 0
                Button(pendingCount > 0 ? "Chi tiết (\(pendingCount) chờ)" : "Chi tiết") { groupDetailsId = selectedGroup.id }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(pendingCount > 0 ? sky.accentText : sky.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .glassPill()
            }
            Spacer()
        }
        .padding(.horizontal, 20)
    }

    private var dropdownSection: some View {
        VStack(spacing: 6) {
            Button {
                withAnimation(.snappy(duration: 0.2)) { dropdownOpen.toggle() }
            } label: {
                HStack {
                    Image(systemName: "person.2")
                        .foregroundStyle(sky.accent)
                    Text(selectedLabel)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(sky.ink)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: dropdownOpen ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(sky.inkSecondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .glassCard(cornerRadius: 16)
            }
            .buttonStyle(.plain)

            if dropdownOpen {
                ScrollView {
                    VStack(spacing: 0) {
                        if !groupMode {
                            dropdownRow(title: "Tất cả bạn bè (\(social.friends.count))", isSelected: filterUserId == nil) {
                                filterUserId = nil
                                dropdownOpen = false
                            }
                            ForEach(social.friends) { f in
                                dropdownRow(
                                    title: "\(f.otherProfile.displayName) (@\(f.otherProfile.username))",
                                    isSelected: filterUserId == f.otherProfile.id
                                ) {
                                    filterUserId = f.otherProfile.id
                                    dropdownOpen = false
                                }
                            }
                        } else {
                            dropdownRow(title: "Tất cả nhóm (\(social.groups.count))", isSelected: selectedGroupId == nil) {
                                selectedGroupId = nil
                                dropdownOpen = false
                            }
                            ForEach(social.groups) { g in
                                let pendingTag = (g.canManage && !g.pendingMembers.isEmpty) ? " · \(g.pendingMembers.count) chờ" : ""
                                let stateTag = g.myStatus == "pending" ? "Chờ duyệt" : "\(g.approvedMembers.count) TV\(pendingTag)"
                                dropdownRow(
                                    title: "\(g.name) (\(stateTag) · \(g.inviteCode))",
                                    isSelected: selectedGroupId == g.id
                                ) {
                                    selectedGroupId = g.id
                                    dropdownOpen = false
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 240)
                .glassCard(cornerRadius: 16)
            }
        }
        .padding(.horizontal, 20)
    }

    private func dropdownRow(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(sky.ink)
                    .lineLimit(1)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(sky.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isSelected ? sky.accentRingFill : .clear)
        }
        .buttonStyle(.plain)
    }

    private var feedScroll: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if dayGroups.isEmpty {
                    Text("Chưa có ảnh nào. Chụp ở tab Hôm nay để tự động chia sẻ với bạn bè!")
                        .font(.subheadline)
                        .foregroundStyle(sky.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .glassCard(cornerRadius: 22)
                } else {
                    ForEach(dayGroups) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(group.title)
                                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                                    .foregroundStyle(sky.ink)
                                Spacer()
                                Text("\(group.items.count) ảnh")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(sky.inkSecondary)
                            }
                            .padding(.horizontal, 4)

                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                                ForEach(group.items) { item in
                                    Button {
                                        viewerSelection = item.id
                                    } label: {
                                        MomentGridCell(item: item, currentUserId: social.session?.userId ?? "")
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(12)
                        .glassCard(cornerRadius: 22)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .refreshable {
            await social.refreshAll()
        }
    }
}

private struct ViewerTarget: Identifiable {
    let id: String
}

private struct MomentGridCell: View {
    @Environment(AttendanceStore.self) private var store
    let item: MomentItem
    let currentUserId: String

    private var senderName: String {
        item.senderId == currentUserId ? "Bạn" : (item.sender?.displayName ?? "Bạn bè")
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if item.mediaType == "photo", let url = item.mediaURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color(red: 0.15, green: 0.13, blue: 0.22)
                }
            } else {
                ZStack {
                    Color(red: 0.15, green: 0.13, blue: 0.22)
                    Image(systemName: "play.fill")
                        .foregroundStyle(.white)
                }
            }

            Sky.bottomTextScrim
                .frame(height: 44)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    ProfileAvatarView(profile: item.sender, size: 18)
                    Text(senderName)
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Text(DayText.clock(item.createdAt, calendar: store.calendar))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                let note = item.caption.trimmingCharacters(in: .whitespacesAndNewlines)
                if !note.isEmpty && note != "Có mặt" && note != "Ra về rồi" {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }
            }
            .padding(6)
        }
        .aspectRatio(0.78, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct ZoomedMomentsViewer: View {
    @Environment(SupabaseFriendsService.self) private var social
    @Environment(AttendanceStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let moments: [MomentItem]
    @State private var activeId: String

    private let reactions = ["❤️", "🔥", "😂", "🥹", "👍"]

    init(moments: [MomentItem], initialId: String) {
        self.moments = moments
        _activeId = State(initialValue: initialId)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .padding(10)
                            .background(.white.opacity(0.16), in: .circle)
                    }
                }
                .padding(.horizontal, 20)

                TabView(selection: $activeId) {
                    ForEach(moments) { item in
                        zoomPage(item)
                            .tag(item.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
    }

    private func zoomPage(_ item: MomentItem) -> some View {
        let senderName = item.senderId == social.session?.userId ? "Bạn" : (item.sender?.displayName ?? "Bạn bè")
        let myReaction = item.reactions.first(where: { $0.userId == social.session?.userId })?.emoji

        return VStack(spacing: 14) {
            ZStack {
                if item.mediaType == "video", let url = item.mediaURL {
                    LoopingVideoView(url: url, revision: 0, isActive: activeId == item.id, loops: true, playOnceToken: 0)
                } else if let url = item.mediaURL {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        ProgressView().tint(.white)
                    }
                }

                VStack {
                    HStack {
                        HStack(spacing: 6) {
                            ProfileAvatarView(profile: item.sender, size: 22)
                            Text(senderName)
                                .font(.footnote.bold())
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.5), in: .capsule)
                        Spacer()
                        Text(DayText.clock(item.createdAt, calendar: store.calendar))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(16)
                    Spacer()
                    if !item.caption.isEmpty {
                        Text(item.caption)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.6), in: .capsule)
                            .padding(16)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 30))
            .padding(.horizontal, 18)

            HStack(spacing: 8) {
                ForEach(reactions, id: \.self) { emoji in
                    let count = item.reactions.filter { $0.emoji == emoji }.count
                    let mine = myReaction == emoji
                    Button {
                        Task { await social.toggleReaction(momentId: item.id, emoji: emoji) }
                    } label: {
                        HStack(spacing: 4) {
                            Text(emoji)
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(mine ? Color.orange.opacity(0.35) : .white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
    }
}

private struct FriendsAuthCard: View {
    @Environment(SupabaseFriendsService.self) private var social
    @Environment(\.sky) private var sky

    @State private var isRegister = false
    @State private var displayName = ""
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text(isRegister ? "Tạo tài khoản" : "Đăng nhập")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(sky.ink)
                Text("Khi chụp có mặt ở tab Hôm nay, ảnh sẽ tự động gửi tới bạn bè hoặc nhóm của bạn.")
                    .font(.footnote)
                    .foregroundStyle(sky.inkSecondary)
                    .multilineTextAlignment(.center)

                if isRegister {
                    TextField("Tên hiển thị (vd: Nguyễn Quang Hậu)", text: $displayName)
                        .textFieldStyle(.roundedBorder)
                }
                TextField("Email", text: $email)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .textFieldStyle(.roundedBorder)
                SecureField("Mật khẩu", text: $password)
                    .textFieldStyle(.roundedBorder)

                Button {
                    Task {
                        if isRegister {
                            await social.signUp(email: email, password: password, displayName: displayName)
                        } else {
                            await social.signIn(email: email, password: password)
                        }
                    }
                } label: {
                    Text(social.authBusy ? "Đang xử lý..." : (isRegister ? "Đăng ký" : "Đăng nhập"))
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(sky.accent, in: RoundedRectangle(cornerRadius: 14))
                }
                .disabled(social.authBusy)

                Button(isRegister ? "Đã có tài khoản? Đăng nhập" : "Chưa có tài khoản? Đăng ký ngay") {
                    isRegister.toggle()
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(sky.ink)
            }
            .padding(20)
            .glassCard(cornerRadius: 26)
            .padding(20)
        }
    }
}

private struct FriendsManagementSheet: View {
    @Environment(SupabaseFriendsService.self) private var social
    @Environment(\.dismiss) private var dismiss
    @State private var searchQuery = ""

    private var excludedIds: Set<String> {
        var ids = Set<String>()
        if let uid = social.session?.userId { ids.insert(uid) }
        social.friends.forEach { ids.insert($0.otherProfile.id) }
        social.incomingRequests.forEach { ids.insert($0.otherProfile.id) }
        social.outgoingRequests.forEach { ids.insert($0.otherProfile.id) }
        return ids
    }

    private var suggestions: [SocialProfile] {
        let candidates = social.directoryProfiles.filter { !excludedIds.contains($0.id) }
        return Array(FriendsStats.searchByDisplayName(query: searchQuery, items: candidates) { $0.displayName }.prefix(8))
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Tìm bạn theo tên") {
                    TextField("Nhập tên (có dấu hoặc không dấu)...", text: $searchQuery)
                }

                if !suggestions.isEmpty {
                    Section(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Gợi ý kết bạn" : "Kết quả gần nhất (\(suggestions.count))") {
                        ForEach(suggestions) { person in
                            HStack(spacing: 10) {
                                ProfileAvatarView(profile: person, size: 36)
                                Text(person.displayName).font(.headline)
                                Spacer()
                                Button("Kết bạn") {
                                    Task { await social.sendFriendRequest(toUserId: person.id) }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                } else if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section {
                        Text("Không tìm thấy người dùng nào gần với \"\(searchQuery)\".")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if !social.incomingRequests.isEmpty {
                    Section("Lời mời đến") {
                        ForEach(social.incomingRequests) { req in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(req.otherProfile.displayName).font(.headline)
                                    Text("@\(req.otherProfile.username)").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Chấp nhận") { Task { await social.acceptRequest(id: req.id) } }
                                    .buttonStyle(.borderedProminent)
                                Button("Từ chối") { Task { await social.removeFriendship(id: req.id) } }
                                    .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                if !social.outgoingRequests.isEmpty {
                    Section("Đã gửi lời mời") {
                        ForEach(social.outgoingRequests) { req in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(req.otherProfile.displayName).font(.headline)
                                    Text("@\(req.otherProfile.username)").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Huỷ") { Task { await social.removeFriendship(id: req.id) } }
                            }
                        }
                    }
                }

                Section("Bạn bè (\(social.friends.count))") {
                    ForEach(social.friends) { f in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(f.otherProfile.displayName).font(.headline)
                                Text("@\(f.otherProfile.username)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Xoá", role: .destructive) { Task { await social.removeFriendship(id: f.id) } }
                        }
                    }
                }
            }
            .navigationTitle("Quản lý bạn bè")
            .task { await social.loadDirectoryProfiles() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}

private struct FriendsStatsSheet: View {
    @Environment(SupabaseFriendsService.self) private var social
    @Environment(AttendanceStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let members: [SocialProfile]
    let moments: [MomentItem]
    let filterUserId: String?
    let workStartHour: Int
    let workStartMinute: Int
    let now: Date

    @State private var startDate: Date
    @State private var endDate: Date
    @State private var workdaysOnly = true
    @State private var lateTab = false

    init(members: [SocialProfile], moments: [MomentItem], filterUserId: String?, workStartHour: Int, workStartMinute: Int, now: Date) {
        self.members = members
        self.moments = moments
        self.filterUserId = filterUserId
        self.workStartHour = workStartHour
        self.workStartMinute = workStartMinute
        self.now = now
        _startDate = State(initialValue: Calendar.current.date(byAdding: .day, value: -6, to: now) ?? now)
        _endDate = State(initialValue: now)
    }

    private var statsPeople: [FriendStatsPerson] {
        var people: [FriendStatsPerson] = []
        if let me = social.profile {
            people.append(FriendStatsPerson(id: me.id, displayName: "\(me.displayName) (Bạn)", username: me.username))
        }
        for m in members where m.id != social.profile?.id {
            people.append(FriendStatsPerson(id: m.id, displayName: m.displayName, username: m.username))
        }
        if let filterUserId {
            people = people.filter { $0.id == filterUserId }
        }
        return people
    }

    private var summaries: [FriendAttendanceSummary] {
        let inputs = moments.map {
            FriendMomentInput(id: $0.id, senderId: $0.senderId, caption: $0.caption, createdAt: $0.createdAt)
        }
        return FriendsStats.computeAttendanceStats(
            people: statsPeople,
            moments: inputs,
            startDate: startDate,
            endDate: endDate,
            workdaysOnly: workdaysOnly,
            calendar: store.calendar
        )
    }

    private var lateRanking: [LateRankingEntry] {
        let inputs = moments.map {
            FriendMomentInput(id: $0.id, senderId: $0.senderId, caption: $0.caption, createdAt: $0.createdAt)
        }
        return FriendsStats.computeLateLeaderboard(
            people: statsPeople,
            moments: inputs,
            startDate: startDate,
            endDate: endDate,
            workdaysOnly: workdaysOnly,
            workStartHour: workStartHour,
            workStartMinute: workStartMinute,
            calendar: store.calendar
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Chế độ", selection: $lateTab) {
                        Text("Điểm danh").tag(false)
                        Text("BXH Đi trễ").tag(true)
                    }
                    .pickerStyle(.segmented)
                }

                Section("Khoảng ngày") {
                    DatePicker("Từ ngày", selection: $startDate, in: ...now, displayedComponents: .date)
                    DatePicker("Đến ngày", selection: $endDate, in: startDate...now, displayedComponents: .date)
                    Toggle("Chỉ tính ngày làm việc (T2–T6)", isOn: $workdaysOnly)
                }

                if !lateTab {
                    Section("Kết quả") {
                        ForEach(summaries) { st in
                            let allGood = st.missingAllDays.isEmpty && st.missingCheckInDays.isEmpty && st.missingCheckOutDays.isEmpty
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(st.person.displayName).font(.headline)
                                    Spacer()
                                    Text("Đủ \(st.completeDays)/\(st.totalDays) ngày")
                                        .font(.footnote.bold())
                                        .foregroundStyle(allGood ? .green : .orange)
                                }
                                if allGood {
                                    Text("Đầy đủ chấm công vào và ra.").font(.footnote).foregroundStyle(.green)
                                } else {
                                    if !st.missingAllDays.isEmpty {
                                        Text("• Chưa chấm công (\(st.missingAllDays.count) ngày): \(st.missingAllDays.joined(separator: ", "))")
                                            .font(.footnote).foregroundStyle(.red)
                                    }
                                    if !st.missingCheckInDays.isEmpty {
                                        Text("• Thiếu chấm công vào (\(st.missingCheckInDays.count) ngày): \(st.missingCheckInDays.joined(separator: ", "))")
                                            .font(.footnote).foregroundStyle(.yellow)
                                    }
                                    if !st.missingCheckOutDays.isEmpty {
                                        Text("• Quên chấm công ra (\(st.missingCheckOutDays.count) ngày): \(st.missingCheckOutDays.joined(separator: ", "))")
                                            .font(.footnote).foregroundStyle(.orange)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } else {
                    Section(String(format: "BXH Đi trễ (Mốc %02d:%02d)", workStartHour, workStartMinute)) {
                        ForEach(Array(lateRanking.enumerated()), id: \.element.id) { idx, entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("#\(idx + 1) · \(entry.person.displayName)").font(.headline)
                                    Spacer()
                                    Text(entry.lateDaysCount == 0 ? "Đúng giờ ✓" : "Trễ \(entry.lateDaysCount) lần · \(entry.totalLateMinutes)p")
                                        .font(.footnote.bold())
                                        .foregroundStyle(entry.lateDaysCount == 0 ? .green : .red)
                                }
                                if !entry.details.isEmpty {
                                    Text(entry.details.map { "\($0.label) (+\($0.lateMinutes)p)" }.joined(separator: ", "))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("Thống kê chấm công")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}
