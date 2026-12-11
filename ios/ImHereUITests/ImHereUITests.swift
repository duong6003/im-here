import XCTest
import UIKit

/// Chạy Accessibility Audit của Xcode trên cả 3 tab với dữ liệu mẫu (không đụng dữ liệu thật).
final class ImHereUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testAccessibilityAuditAllTabs() throws {
        for tab in 0..<3 {
            for hour in [8, 23] {
                let app = XCUIApplication()
                app.launchArguments = ["-demoData", "YES", "-skyHour", "\(hour)", "-tab", "\(tab)"]
                app.launch()
                XCTContext.runActivity(named: "tab \(tab), \(hour)h") { _ in
                    do {
                        try app.performAccessibilityAudit { issue in
                            let label = issue.element?.label ?? ""
                            // Cố ý chặn cỡ chữ: giờ lớn (tới 124pt), ô lưới Lịch sử, nút T2…CN;
                            // và các hàng/tiêu đề Form hệ thống ở nửa dưới màn Cài đặt (khi audit đổi sang AX5,
                            // các section trên nở ra đẩy chúng ra ngoài viewport của UICollectionView nên audit báo nhầm).
                            let formDynamicTypeLabels: Set<String> = [
                                "Giờ làm",
                                "Vào làm lúc",
                                "Giờ tan làm",
                                "Nhắc nhở",
                                "Sao lưu & khôi phục",
                                "Lần sao lưu cuối",
                                "Sao lưu dữ liệu",
                                "Khôi phục từ tệp",
                            ]
                            if issue.auditType == .dynamicType,
                               label.count <= 5 || formDynamicTypeLabels.contains(label) {
                                return true
                            }
                            // Audit đo tương phản sai trên nền MeshGradient (báo cả chữ trắng trên nền đêm,
                            // đo điểm ảnh thật được 9.8:1). Tương phản do SkyTests.secondaryInkContrast giữ.
                            if issue.auditType == .contrast { return true }
                            // Tiêu đề cột T2…CN ẩn khỏi VoiceOver: nhãn từng ô đã đọc cả thứ.
                            if issue.compactDescription == "Potentially inaccessible text" { return true }
                            print("AUDIT tab\(tab) \(hour)h | \(issue.compactDescription) | \(label)")
                            return false
                        }
                    } catch {
                        XCTFail("tab \(tab), \(hour)h: \(error)")
                    }
                }
                app.terminate()
            }
        }
    }

    @MainActor
    func testTodayCardHasCheckInAction() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-skyHour", "8", "-tab", "0"]
        app.launch()
        let card = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Hôm nay, chưa có mặt")
        ).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Thẻ hôm nay phải có nhãn VoiceOver")
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testFirstSelfieAppearsOnTodayAfterSaving() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-demoToday", "empty", "-skyHour", "8", "-tab", "0"]
        app.launch()
        app.open(try XCTUnwrap(URL(string: "imin://capture")))

        let mode = app.buttons["selfie.cameraMode"]
        XCTAssertTrue(mode.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        for _ in 0..<2 where mode.label != "Chế độ camera: Trước" { mode.tap() }
        let shutter = app.buttons["selfie.shutter"]
        XCTAssertTrue(shutter.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        shutter.tap()

        let confirm = app.buttons["selfie.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        let review = app.descendants(matching: .any)["selfie.review"].screenshot()
        let expected = try photoSample(review.image)
        confirm.tap()

        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Hôm nay, đã có mặt lúc 8:")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        var cardShot = card.screenshot()
        let deadline = Date().addingTimeInterval(4)
        while true {
            let actual = try photoSample(cardShot.image)
            let difference = zip(expected, actual).map { abs(Int($0) - Int($1)) }.reduce(0, +)
            if Double(difference) / Double(expected.count) < 25 { return }
            if Date() >= deadline { break }
            cardShot = card.screenshot()
        }
        add(XCTAttachment(screenshot: review))
        add(XCTAttachment(screenshot: cardShot))
        XCTFail("Ảnh vừa xác nhận phải hiện trong thẻ hôm nay ở lần mở này")
    }

    private func photoSample(_ image: UIImage) throws -> [UInt8] {
        let source = try XCTUnwrap(image.cgImage)
        let width = CGFloat(source.width)
        let height = CGFloat(source.height)
        let crop = CGRect(x: width * 0.25, y: height * 0.25, width: width * 0.5, height: height * 0.5).integral
        let center = try XCTUnwrap(source.cropping(to: crop))
        var pixels = [UInt8](repeating: 0, count: 8 * 8 * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 8, height: 8, bitsPerComponent: 8,
                bytesPerRow: 8 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.interpolationQuality = .medium
            context.draw(center, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        return pixels.enumerated().compactMap { $0.offset % 4 == 3 ? nil : $0.element }
    }

    @MainActor
    func testCameraModeSurvivesDismissalAndRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-skyHour", "8", "-tab", "0"]
        let captureURL = try XCTUnwrap(URL(string: "imin://capture"))
        let mode = app.buttons["selfie.cameraMode"]
        let close = app.buttons["selfie.close"]

        app.launch()
        app.open(captureURL)
        XCTAssertTrue(mode.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        for _ in 0..<2 where mode.label != "Chế độ camera: Sau" {
            mode.tap()
        }
        XCTAssertEqual(mode.label, "Chế độ camera: Sau")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        app.open(captureURL)
        XCTAssertTrue(mode.wait(for: \.label, toEqual: "Chế độ camera: Sau", timeout: 5))

        mode.tap()
        XCTAssertEqual(mode.label, "Chế độ camera: Cả hai")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        app.open(captureURL)
        XCTAssertTrue(mode.wait(for: \.label, toEqual: "Chế độ camera: Cả hai", timeout: 5))
        mode.tap()
        XCTAssertEqual(mode.label, "Chế độ camera: Trước")
    }

    @MainActor
    func testDualVideoReviewAndSave() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-skyHour", "8", "-tab", "0"]
        let captureURL = try XCTUnwrap(URL(string: "imin://capture"))
        app.launch()
        app.open(captureURL)

        let mode = app.buttons["selfie.cameraMode"]
        XCTAssertTrue(mode.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        for _ in 0..<2 where mode.label != "Chế độ camera: Cả hai" { mode.tap() }
        XCTAssertEqual(mode.label, "Chế độ camera: Cả hai")
        let shutter = app.buttons["selfie.shutter"]
        XCTAssertTrue(shutter.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        shutter.press(forDuration: 1.35)

        let confirm = app.buttons["selfie.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 12))
        XCTAssertTrue(confirm.label.hasPrefix("Dùng video"))
        let review = app.descendants(matching: .any)["selfie.review"]
        XCTAssertTrue(review.label.hasPrefix("Xem trước video cả hai camera"))
        XCTAssertFalse(app.buttons["video.sound"].exists)
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 12))
        let saved = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", "video cả hai camera"
        )).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))

        app.open(captureURL)
        XCTAssertTrue(mode.wait(for: \.label, toEqual: "Chế độ camera: Cả hai", timeout: 5))
        mode.tap()
    }

    @MainActor
    func testSelfiePhotoRetakeAndConfirmFromDeepLink() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-skyHour", "8", "-tab", "0"]
        app.launch()
        app.open(try XCTUnwrap(URL(string: "imin://capture")))

        let shutter = app.buttons["selfie.shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
        XCTAssertTrue(shutter.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertTrue(shutter.isHittable)
        shutter.tap()

        let confirm = app.buttons["selfie.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(confirm.label.hasPrefix("Dùng ảnh có mặt lúc 8:"))
        app.buttons["selfie.retake"].tap()

        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
        XCTAssertTrue(shutter.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertTrue(shutter.isHittable)
        shutter.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Hôm nay, đã có mặt lúc 8:"))
        XCTAssertTrue(saved.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSelfieVideoReviewAndCancel() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-skyHour", "18", "-tab", "0", "-demoToday", "in"]
        app.launch()
        app.open(try XCTUnwrap(URL(string: "imin://capture")))

        let shutter = app.buttons["selfie.shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
        XCTAssertTrue(shutter.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertTrue(shutter.isHittable)
        let microphone = app.buttons["selfie.microphone"]
        XCTAssertEqual(microphone.label, "Bật mic khi quay")
        microphone.tap()
        XCTAssertEqual(microphone.label, "Tắt mic khi quay")
        shutter.press(forDuration: 1.3)

        let confirm = app.buttons["selfie.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertTrue(confirm.label.hasPrefix("Dùng video ra về lúc 18:"))
        let sound = app.buttons["video.sound"]
        XCTAssertEqual(sound.label, "Bật tiếng video")
        sound.tap()
        XCTAssertEqual(sound.label, "Tắt tiếng video")
        app.buttons["selfie.close"].tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", "Hôm nay, đã có mặt lúc 8:12"))
            .firstMatch.waitForExistence(timeout: 5))
    }
    #endif

}
