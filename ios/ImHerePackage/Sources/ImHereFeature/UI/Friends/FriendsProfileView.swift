import PhotosUI
import SwiftUI

struct ProfileAvatarView: View {
    let profile: SocialProfile?
    var size: CGFloat = 36
    var previewImage: UIImage?

    @Environment(\.sky) private var sky

    private var initial: String {
        profile?.displayName.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "U"
    }

    var body: some View {
        ZStack {
            Circle().fill(sky.accent.opacity(0.22))
            if let previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .scaledToFill()
            } else if let urlString = profile?.avatarUrl, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Text(initial)
                            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                            .foregroundStyle(sky.accentText)
                    }
                }
            } else {
                Text(initial)
                    .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                    .foregroundStyle(sky.accentText)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

struct ProfileSettingsSheet: View {
    @Environment(SupabaseFriendsService.self) private var social
    @Environment(\.dismiss) private var dismiss

    @State private var displayName = ""
    @State private var selectedItem: PhotosPickerItem?
    @State private var previewImage: UIImage?
    @State private var avatarJpegData: Data?
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var localMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Ảnh đại diện & Tên hiển thị") {
                    HStack(spacing: 14) {
                        ProfileAvatarView(profile: social.profile, size: 60, previewImage: previewImage)
                        PhotosPicker(selection: $selectedItem, matching: .images) {
                            Text("Chọn ảnh đại diện")
                        }
                    }
                    TextField("Tên hiển thị", text: $displayName)
                    Button("Lưu tên & ảnh đại diện") {
                        Task {
                            if await social.updateProfile(displayName: displayName, avatarJpegData: avatarJpegData) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("Đổi mật khẩu") {
                    SecureField("Mật khẩu mới (>= 6 ký tự)", text: $newPassword)
                    SecureField("Nhập lại mật khẩu mới", text: $confirmPassword)
                    if let localMessage {
                        Text(localMessage).font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Đổi mật khẩu") {
                        guard newPassword.count >= 6 else {
                            localMessage = "Mật khẩu mới cần ít nhất 6 ký tự."
                            return
                        }
                        guard newPassword == confirmPassword else {
                            localMessage = "Mật khẩu nhập lại không khớp."
                            return
                        }
                        Task {
                            if await social.changePassword(newPassword: newPassword) {
                                newPassword = ""
                                confirmPassword = ""
                                localMessage = "Đã đổi mật khẩu thành công."
                            }
                        }
                    }
                }
            }
            .navigationTitle("Hồ sơ cá nhân")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .onAppear {
                displayName = social.profile?.displayName ?? ""
            }
            .onChange(of: selectedItem) {
                guard let selectedItem else { return }
                Task {
                    if let data = try? await selectedItem.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        previewImage = img
                        avatarJpegData = img.jpegData(compressionQuality: 0.8)
                    }
                }
            }
        }
    }
}
