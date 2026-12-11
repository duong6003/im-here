import SwiftUI

/// Bầu trời theo giờ — nguồn duy nhất của mọi màu trong app (DESIGN.md mục 2–3).
enum Sky: Hashable, Sendable {
    case dawn, day, dusk, night

    /// Chế độ người dùng chọn trong Cài đặt, lưu ở `@AppStorage("skyMode")`.
    enum Mode: String, CaseIterable, Identifiable, Sendable {
        case auto, dawn, day, dusk, night

        var id: String { rawValue }

        var title: String {
            switch self {
            case .auto: "Tự động"
            case .dawn: "Sáng sớm"
            case .day: "Ban ngày"
            case .dusk: "Hoàng hôn"
            case .night: "Đêm"
            }
        }

        var fixed: Sky? {
            switch self {
            case .auto: nil
            case .dawn: .dawn
            case .day: .day
            case .dusk: .dusk
            case .night: .night
            }
        }
    }

    /// Khung trời cho một giờ trong ngày (0–23).
    static func forHour(_ hour: Int) -> Sky {
        switch hour {
        case 5..<10: .dawn
        case 10..<16: .day
        case 16..<19: .dusk
        default: .night
        }
    }

    static func current(mode: Mode, at date: Date, calendar: Calendar = .current) -> Sky {
        mode.fixed ?? forHour(calendar.component(.hour, from: date))
    }

    var isDark: Bool { self == .night }

    /// Tên hiển thị của khung trời.
    var title: String {
        switch self {
        case .dawn: "Sáng sớm"
        case .day: "Ban ngày"
        case .dusk: "Hoàng hôn"
        case .night: "Đêm"
        }
    }

    /// SF Symbol đại diện cho khung trời.
    var symbolName: String {
        switch self {
        case .dawn: "sunrise.fill"
        case .day: "sun.max.fill"
        case .dusk: "sunset.fill"
        case .night: "moon.stars.fill"
        }
    }

    /// Lời chào dịu theo khung trời cho dải chân màn Hôm nay.
    var greeting: String {
        switch self {
        case .dawn: "Sáng sớm dịu nhẹ"
        case .day: "Nắng chiều dịu"
        case .dusk: "Hoàng hôn êm ả"
        case .night: "Đêm yên tĩnh"
        }
    }

    /// Giờ đại diện dùng cho cung mặt trời/trăng khi người dùng ép cố định khung trời.
    var representativeHour: Double {
        switch self {
        case .dawn: 7.5
        case .day: 13.5
        case .dusk: 17.5
        case .night: 22.0
        }
    }

    /// Chuỗi trạng thái bầu trời cho pill góc phải màn Cài đặt (vd "Ban ngày · Tự động" / "Đêm · Cố định").
    static func settingsStatusText(sky: Sky, mode: Mode) -> String {
        let suffix = mode == .auto ? "Tự động" : "Cố định"
        return "\(sky.title) · \(suffix)"
    }

    // MARK: - Trộn màu theo phút (M7)

    /// Các mốc chuyển khung trời trong ngày (phút từ 00:00) cùng khung trước → sau.
    private static let transitions: [(boundaryMinute: Double, from: Sky, to: Sky)] = [
        (5 * 60, .night, .dawn),
        (10 * 60, .dawn, .day),
        (16 * 60, .day, .dusk),
        (19 * 60, .dusk, .night),
    ]

    /// Cửa sổ trộn 45 phút quanh mỗi mốc (±22.5 phút).
    static let blendWindowMinutes: Double = 45

    static var settledTransitionTimes: [(hour: Int, minute: Int)] {
        transitions.map {
            let settled = Int(Double($0.boundaryMinute) + (blendWindowMinutes / 2).rounded(.up))
            return (settled / 60, settled % 60)
        }
    }

    /// 9 bộ màu RGB (0…1) trộn mượt giữa hai khung quanh mốc chuyển giờ; ngoài cửa sổ trả đúng khung hiện hành.
    static func blendedRGB(at date: Date, calendar: Calendar = .current) -> [(red: Double, green: Double, blue: Double)] {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minuteOfDay = Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
        let halfWindow = blendWindowMinutes / 2

        for transition in transitions {
            let delta = minuteOfDay - transition.boundaryMinute
            if abs(delta) < halfWindow {
                let rawT = (delta + halfWindow) / blendWindowMinutes
                // Smoothstep cho cảm giác chuyển dịu ở hai đầu cửa sổ.
                let t = rawT * rawT * (3 - 2 * rawT)
                return zip(transition.from.hexes, transition.to.hexes).map { fromHex, toHex in
                    let a = rgbComponents(fromHex)
                    let b = rgbComponents(toHex)
                    return (
                        red: a.red + (b.red - a.red) * t,
                        green: a.green + (b.green - a.green) * t,
                        blue: a.blue + (b.blue - a.blue) * t
                    )
                }
            }
        }

        return forHour(parts.hour ?? 0).hexes.map(rgbComponents)
    }

    /// 9 màu mesh cho thời điểm `date` (M7): chế độ cố định trả thẳng bảng khung, Tự động trộn quanh mốc.
    static func colors(mode: Mode, at date: Date, calendar: Calendar = .current) -> [Color] {
        if let fixed = mode.fixed {
            return fixed.colors
        }
        return colors(at: date, calendar: calendar)
    }

    /// 9 màu mesh theo giờ thật, trộn mượt trong cửa sổ 45 phút quanh mốc chuyển khung.
    static func colors(at date: Date, calendar: Calendar = .current) -> [Color] {
        blendedRGB(at: date, calendar: calendar).map {
            Color(red: $0.red, green: $0.green, blue: $0.blue)
        }
    }

    // MARK: - Token

    var inkHex: UInt32 { isDark ? 0xF7F2FF : 0x1C1A2E }
    var ink: Color { Self.rgb(inkHex) }
    /// Chữ phụ. 0.8 để đạt tương phản 4.5:1 trên vùng sáng nhất của trời sáng sớm/ban ngày (Xcode audit).
    var inkSecondary: Color { ink.opacity(Self.secondaryOpacity) }
    static let secondaryOpacity = 0.8
    /// Chữ trên nền `ink` đặc (nút ngày làm việc đang bật).
    var inkInverse: Color { isDark ? Self.rgb(0x1C1A2E) : Self.rgb(0xF7F2FF) }
    var accent: Color { Self.rgb(0xF26B33) }
    /// Đầu dải màu cam ấm trên thanh tiến độ ngày làm.
    var accentLight: Color { Self.rgb(0xF5894E) }
    /// Chữ/icon cam trên bề mặt kính — đạt WCAG AA ≥ 4.5:1 trên mọi khung trời (`SkyTests`).
    var accentTextHex: UInt32 { isDark ? 0xFFAD85 : 0x8E2C06 }
    var accentText: Color { Self.rgb(accentTextHex) }
    /// Nền cam dịu bên trong vòng tiến độ đã hoàn thành.
    var accentRingFill: Color { accent.opacity(isDark ? 0.22 : 0.14) }
    /// Rãnh vòng tiến độ và thanh hành trình ngày làm.
    var track: Color { ink.opacity(isDark ? 0.18 : 0.12) }
    /// Vạch mốc giờ vào trên trục ngày làm.
    var tick: Color { ink.opacity(isDark ? 0.42 : 0.34) }
    /// Viền trắng/tối quanh chấm vị trí hiện tại trên trục ngày làm.
    var dotBorder: Color { isDark ? Self.rgb(0x1C1A2E) : .white }
    var surface: Color { isDark ? .white.opacity(0.09) : .white.opacity(0.55) }
    /// Lớp tăng độ đục nhẹ cho thẻ tóm tắt Lịch sử (tách lớp với thẻ tháng bên dưới).
    var summaryCardTint: Color { isDark ? .white.opacity(0.05) : .white.opacity(0.24) }
    /// Bề mặt kính nhẹ cho từng thẻ tháng trong Lịch sử.
    var softCardSurface: Color { isDark ? .white.opacity(0.07) : .white.opacity(0.28) }
    /// Viền mảnh cho thẻ tháng nhẹ.
    var softCardBorder: Color { isDark ? .white.opacity(0.14) : .white.opacity(0.46) }
    /// Hệ số kính tham chiếu dùng để kiểm tra tương phản `accentText` trong `SkyTests`.
    static let glassLightAlpha = 0.44
    static let glassDarkAlpha = 0.12

    /// Thẻ hôm nay: ban ngày là radial tối, ban đêm là kính sáng có viền.
    var viewfinderTop: Color { Self.rgb(0x3D3352) }
    var viewfinderBottom: Color { Self.rgb(0x1C1A2E) }
    var viewfinderGlass: Color { .white.opacity(0.10) }
    var viewfinderBorder: Color { .white.opacity(0.18) }

    // Màu cố định cho nội dung đặt trên ảnh — không đổi theo khung trời.
    static let onPhoto: Color = .white
    static let onPhotoSecondary: Color = .white.opacity(0.75)
    static let onPhotoDotInactive: Color = .white.opacity(0.35)
    static let viewfinderInk: Color = .white
    static let photoScrim: Color = .black
    static let shadow: Color = .black
    static let detailBackground: Color = .black
    /// Viền trong 1pt cho các ô xem trước bầu trời (P2-20, giúp ô Đêm tách khỏi nền đêm).
    static let previewInnerBorder: Color = .white.opacity(0.12)

    // MARK: - Token khí quyển (Bầu trời sống)

    /// Lõi mặt trời và hào quang ban ngày/sáng sớm/hoàng hôn.
    var sunCore: Color {
        switch self {
        case .dawn: Self.rgb(0xFFFDF2)
        case .day: Self.rgb(0xFFFDF4)
        case .dusk: Self.rgb(0xFFE7BA)
        case .night: Self.rgb(0xF4F1FF)
        }
    }

    var sunGlow: Color {
        switch self {
        case .dawn: Self.rgb(0xFFD8A8)
        case .day: Self.rgb(0xFFE8B9)
        case .dusk: Self.rgb(0xF8A68E)
        case .night: Self.rgb(0xA2A8F5)
        }
    }

    /// Mây lụa và hạt nắng. Opacity phía sau vùng chữ luôn bị kẹp ≤ 14% tại `SkyAtmosphereLayer`.
    var cloudTint: Color {
        isDark ? Self.rgb(0xC6C2FF) : .white
    }

    var horizonGlow: Color {
        switch self {
        case .dawn: Self.rgb(0xFFCEA6)
        case .day: Self.rgb(0xFFD6AE)
        case .dusk: Self.rgb(0xFFB385)
        case .night: Self.rgb(0x7260C4)
        }
    }

    var moonColor: Color { Self.rgb(0xF4F1FF) }
    var moonGlow: Color { Self.rgb(0xC8CCFF) }
    var starColor: Color { Self.rgb(0xF5F2FF) }
    var starWarmColor: Color { Self.rgb(0xFFE6C8) }
    var shootingStarColor: Color { Self.rgb(0xFFF6E6) }

    /// Hạt và vòng sáng cho phản hồi check-in Sunburst Ripple.
    var sunburstCore: Color { Self.rgb(0xFFF8E6) }
    var sunburstGlow: Color { accentLight }

    /// Vầng sáng dịu bên trong vòng 68pt khi chưa vào.
    var waitingHalo: Color { isDark ? Self.rgb(0xE2E0FF) : accent }

    // MARK: - Token linh vật "Đốm" (bảng màu đổi theo khung trời)

    var companionTop: Color {
        switch self {
        case .dawn: Self.rgb(0xFFF8EC)
        case .day: Self.rgb(0xFFF8E8)
        case .dusk: Self.rgb(0xFFF0E4)
        case .night: Self.rgb(0xEAE6FF)
        }
    }

    var companionBottom: Color {
        switch self {
        case .dawn: Self.rgb(0xFFD0A8)
        case .day: Self.rgb(0xFFC896)
        case .dusk: Self.rgb(0xF9B096)
        case .night: Self.rgb(0xB0ABFA)
        }
    }

    var companionStroke: Color {
        isDark ? .white.opacity(0.45) : accent.opacity(0.28)
    }

    var companionFeature: Color { Self.rgb(0x1C1A2E) }
    static let companionEyeHighlight: Color = .white

    var companionBlush: Color {
        isDark ? Self.rgb(0xFF9EB5).opacity(0.42) : accent.opacity(0.34)
    }

    var companionTopAccent: Color {
        isDark ? Self.rgb(0xFFE09E) : accent.opacity(0.88)
    }

    /// Linh vật "Mây": trắng mây ngả xanh trời, đêm ngả tím nhạt.
    var cloudBuddyTop: Color { isDark ? Self.rgb(0xF2F0FF) : Self.rgb(0xFFFFFF) }
    var cloudBuddyBottom: Color {
        switch self {
        case .dawn: Self.rgb(0xF4DCEB)
        case .day: Self.rgb(0xCFE6FF)
        case .dusk: Self.rgb(0xF6D5D0)
        case .night: Self.rgb(0xC4C0F2)
        }
    }

    /// Lớp tối dưới chữ trắng ở đáy ảnh: đậm đủ từ 30% dải để cả dòng chữ trên cùng vẫn đọc được trên áo sáng.
    static let bottomTextScrim = LinearGradient(
        stops: [.init(color: .clear, location: 0), .init(color: photoScrim.opacity(0.6), location: 0.3)],
        startPoint: .top,
        endPoint: .bottom
    )

    static let companionCrownFill: Color = rgb(0xFFB84D)
    static let companionCrownStroke: Color = rgb(0xD97A18)
    static let companionSpark: Color = rgb(0xFFB84D)

    /// Nền tròn đồng hồ trên ô Tự động của `SkyPicker`.
    static let autoBadgeFill: Color = .white.opacity(0.92)
    static let autoBadgeInk: Color = rgb(0x1C1A2E)

    var colors: [Color] { hexes.map(Self.rgb) }

    /// Lưới mesh 3×3, theo hàng. Chữ `inkSecondary` phải đạt 4.5:1 trên mọi ô (SkyTests).
    var hexes: [UInt32] {
        switch self {
        case .dawn: [0x9EB3ED, 0xBDB8F0, 0xDBBDE6, 0xFAC2B3, 0xFFCCA3, 0xFCBDB3, 0xFFE6C7, 0xFFDBB3, 0xFFEBD6]
        case .day: [0x7DB8F2, 0x93C6F5, 0xA9D2F7, 0xC4E0F7, 0xD6E9F7, 0xCFE4F5, 0xF7EFE3, 0xF5F0E8, 0xFAF3EA]
        // Nửa trên tím nhạt hơn bản đầu (5B4B9E…) để chữ tối đọc được: bản cũ chỉ đạt 2.7–3:1.
        case .dusk: [0xA796DB, 0xBE92CF, 0xD898C2, 0xF19AA6, 0xF8A68E, 0xF29AA0, 0xFFC48A, 0xFFCF96, 0xFFBF8C]
        case .night: [0x0E1230, 0x161A40, 0x1E1C48, 0x1B2150, 0x272A63, 0x231F55, 0x2E2A5E, 0x3A2F66, 0x2A2558]
        }
    }

    private static func rgbComponents(_ hex: UInt32) -> (red: Double, green: Double, blue: Double) {
        (
            red: Double(hex >> 16 & 0xFF) / 255,
            green: Double(hex >> 8 & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    static func rgb(_ hex: UInt32) -> Color {
        let c = rgbComponents(hex)
        return Color(red: c.red, green: c.green, blue: c.blue)
    }
}

/// Đồng hồ của app. Bản DEBUG có thể ép giờ (`-skyHour N`) để chụp màn hình; bản phát hành luôn là giờ thật.
struct AppClock: Sendable {
    var hourOverride: Int?

    func adjust(_ date: Date, calendar: Calendar) -> Date {
        guard let hourOverride else { return date }
        let parts = calendar.dateComponents([.minute, .second], from: date)
        return calendar.date(
            bySettingHour: hourOverride,
            minute: parts.minute ?? 0,
            second: parts.second ?? 0,
            of: date
        ) ?? date
    }

    func now(calendar: Calendar) -> Date { adjust(.now, calendar: calendar) }
}

extension EnvironmentValues {
    @Entry var sky: Sky = .dawn
    /// Đầu ngày hôm nay (00:00), chỉ đổi qua nửa đêm — tránh làm Lịch sử / Cài đặt vẽ lại mỗi phút (P2-23).
    @Entry var todayStart: Date = Calendar.current.startOfDay(for: .now)
    @Entry var clock = AppClock()
}
