import AVFoundation
import SwiftUI
import UIKit

/// Phát video phủ kín khung (`resizeAspectFill`) đè lên ảnh đại diện, mặc định tắt tiếng.
/// - Bình thường (`loops == true`): tự phát lặp bằng `AVPlayerLooper` khi `isActive == true`.
/// - Reduce Motion (`loops == false`): không tự phát; chỉ phát một lần khi `playOnceToken` tăng.
struct LoopingVideoView: UIViewRepresentable {
    let url: URL
    let revision: Int
    let isActive: Bool
    let loops: Bool
    let playOnceToken: Int
    var isMuted = true
    var onPlayOnceFinished: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPlayOnceFinished: onPlayOnceFinished)
    }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = context.coordinator.player
        context.coordinator.configure(
            url: url,
            revision: revision,
            isActive: isActive,
            loops: loops,
            playOnceToken: playOnceToken,
            isMuted: isMuted
        )
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        context.coordinator.onPlayOnceFinished = onPlayOnceFinished
        if uiView.playerLayer.player !== context.coordinator.player {
            uiView.playerLayer.player = context.coordinator.player
        }
        context.coordinator.configure(
            url: url,
            revision: revision,
            isActive: isActive,
            loops: loops,
            playOnceToken: playOnceToken,
            isMuted: isMuted
        )
    }

    static func dismantleUIView(_ uiView: PlayerContainerView, coordinator: Coordinator) {
        coordinator.teardown()
        uiView.playerLayer.player = nil
    }

    final class PlayerContainerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }

        var playerLayer: AVPlayerLayer {
            // `layerClass` luôn trả về `AVPlayerLayer.self`, nhưng tránh force-cast.
            if let existing = layer as? AVPlayerLayer {
                return existing
            }
            return AVPlayerLayer()
        }
    }

    @MainActor
    final class Coordinator {
        private struct SourceKey: Equatable {
            let url: URL
            let revision: Int
            let loops: Bool
        }

        let player: AVQueuePlayer
        var onPlayOnceFinished: () -> Void

        private var looper: AVPlayerLooper?
        private var loadedKey: SourceKey?
        private var lastPlayOnceToken = 0
        private var endObserver: NSObjectProtocol?

        init(onPlayOnceFinished: @escaping () -> Void) {
            self.onPlayOnceFinished = onPlayOnceFinished
            let player = AVQueuePlayer()
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            self.player = player
        }

        func configure(url: URL, revision: Int, isActive: Bool, loops: Bool, playOnceToken: Int, isMuted: Bool) {
            player.isMuted = isMuted
            let key = SourceKey(url: url, revision: revision, loops: loops)
            if loadedKey != key {
                resetItems()
                loadedKey = key
                lastPlayOnceToken = playOnceToken
                if loops {
                    let item = AVPlayerItem(url: url)
                    player.actionAtItemEnd = .advance
                    looper = AVPlayerLooper(player: player, templateItem: item)
                }
            }

            guard isActive else {
                player.pause()
                if !loops {
                    removeEndObserver()
                    player.removeAllItems()
                    lastPlayOnceToken = playOnceToken
                }
                return
            }

            if loops {
                if player.timeControlStatus != .playing {
                    player.play()
                }
            } else if playOnceToken != lastPlayOnceToken {
                lastPlayOnceToken = playOnceToken
                playOnce(url: url)
            }
        }

        func teardown() {
            resetItems()
            loadedKey = nil
        }

        private func playOnce(url: URL) {
            removeEndObserver()
            player.pause()
            player.removeAllItems()

            let item = AVPlayerItem(url: url)
            player.actionAtItemEnd = .pause
            player.insert(item, after: nil)
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.player.pause()
                    self.player.removeAllItems()
                    self.removeEndObserver()
                    self.onPlayOnceFinished()
                }
            }
            player.play()
        }

        private func resetItems() {
            looper?.disableLooping()
            looper = nil
            removeEndObserver()
            player.pause()
            player.removeAllItems()
        }

        private func removeEndObserver() {
            if let endObserver {
                NotificationCenter.default.removeObserver(endObserver)
                self.endObserver = nil
            }
        }
    }
}

struct VideoPlaybackSoundButton: View {
    @Binding var isMuted: Bool

    var body: some View {
        Button {
            isMuted.toggle()
        } label: {
            Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Sky.onPhoto)
                .frame(width: 44, height: 44)
                .background(Sky.photoScrim.opacity(0.65), in: .circle)
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel(isMuted ? "Bật tiếng video" : "Tắt tiếng video")
        .accessibilityIdentifier("video.sound")
    }
}
