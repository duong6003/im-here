# I'm here — Design spec (v2.1)

App chấm công cá nhân. Mỗi ngày làm: **giữ thẻ 1 giây → selfie → có mặt**. Streak, lịch sử, ngày làm việc, ngày nghỉ, tăng ca, nhắc nhở.
Nền tảng: **SwiftUI, iOS 18+**, mã ở `ios/ImHerePackage/Sources/ImHereFeature`.

**Hướng đã chốt: "Bầu trời sống + Nhật ký mặt".** Tham chiếu là prototype SwiftUI đang chạy (`Prototype/`), ảnh chụp ở `docs/screens/proto-h{8,13,17,23}-t{0,1,2}.png` (giờ × tab) và `proto-sky-picker-*.png`. Bản v1 (3 theme, mock HTML trong `docs/mocks/`, `docs/directions/`) **đã bỏ**.

## 1. Nguyên tắc
1. **Selfie là nội dung chính.** Hình đẹp nhất của app vẫn là ảnh của chính người dùng. Một linh vật tối giản **"Đốm"** (giọt nắng/mây vector thuần `Shape`, ≤ 44–56pt) chỉ được phép xuất hiện ở đúng **3 chỗ** quy hoạch sẵn — trong vòng 68pt khi chưa vào, đậu trên mép trên thẻ selfie khi đã vào, và đội vương miện trên tem "Trọn tháng" ở Lịch sử — không bao giờ che ảnh selfie và không xuất hiện ở Cài đặt hay nơi khác. Người dùng chọn linh vật trong Cài đặt → Linh vật: **Không có** / **Đốm** (mặc định) / **Mây** (cụm mây tròn, cùng biểu cảm và cùng 3 chỗ); Không có thì 3 chỗ đó trở về bản thuần bầu trời (vầng sáng, tem không vương miện). Cài đặt chỉ hiện linh vật trong ô xem trước của bộ chọn.
2. **Bầu trời là không khí.** Nền đổi màu theo giờ thật cùng lớp khí quyển sống tinh tế; đó là gradient duy nhất được phép (ngoài lớp tối dưới chữ trên ảnh).
3. **Một tiêu điểm mỗi màn.** Hôm nay = thẻ hôm nay ở giữa. Lịch sử = lưới ảnh. Cài đặt = form hệ thống.
4. **Không gây tội lỗi.** Lỡ ngày không bôi đỏ, không đếm ngược. Đi muộn vẫn được khen vì có mặt.
5. **Native trước.** `TabView` (tab bar Liquid Glass của iOS 26 tự có), `Form`, `DatePicker`, `Toggle`, `.sheet`, SF Symbols, SF Pro Rounded, `.sensoryFeedback`. Không WebView, không font ngoài.

## 2. Bầu trời (`Sky`) & Bầu trời sống
> Hướng A + Đốm, duyệt 2026-12-10, mock `docs/explore-v4/a.html`, `b.html`.

`MeshGradient` 3×3, điểm giữa `[0.62, 0.38]` thở rất nhẹ (±0.035) cho cảm giác tự nhiên. Phía trên mesh và dưới nội dung là một lớp `SkyAtmosphereLayer` duy nhất (`Canvas` trong `TimelineView(.animation(minimumInterval: 1/24, paused:))`):
- **Ban ngày / Sáng sớm / Hoàng hôn:** mặt trời theo cung giờ thật, mây lụa trôi chậm, hạt nắng, vầng chân trời ấm.
- **Ban đêm:** trăng lưỡi liềm theo cung giờ thật (đặt ở khoảng trời thoáng trên khung ngắm, tránh pill streak), sao lấp lánh, chòm sao nối theo streak (`min(streak, 7)`), sao băng hiếm (≤ 1 lần / 45 giây).
- **Cổng tiết kiệm pin & trợ năng:** dừng hoạt ảnh hoàn toàn (`paused = true`) khi bật **Reduce Motion**, **Low Power Mode** (`NSProcessInfoPowerStateDidChange`), hoặc **`scenePhase != .active`**. Khi dừng vẫn vẽ một khung tĩnh đầy đủ, không trống trơn. Toàn bộ state hoạt ảnh nằm cục bộ trong `SkyBackground`, không đưa vào `@Environment` (giữ P2-23: `TabView` không vẽ lại theo nhịp).
- **Bảo toàn tương phản:** không đổi 9 màu `Sky.hexes`; độ sáng mây/sao/hạt phía sau vùng chữ ≤ 14% opacity; mọi màu lấy từ token của `Sky`.

Bảng màu theo giờ:

| Khung | Giờ | 9 màu (trên trái → dưới phải) | Chữ |
|---|---|---|---|
| `dawn` | 5–10 | 9EB3ED BDB8F0 DBBDE6 · FAC2B3 FFCCA3 FCBDB3 · FFE6C7 FFDBB3 FFEBD6 | tối |
| `day` | 10–16 | 7DB8F2 93C6F5 A9D2F7 · C4E0F7 D6E9F7 CFE4F5 · F7EFE3 F5F0E8 FAF3EA | tối |
| `dusk` | 16–19 | A796DB BE92CF D898C2 · F19AA6 F8A68E F29AA0 · FFC48A FFCF96 FFBF8C | tối |
| `night` | 19–5 | 0E1230 161A40 1E1C48 · 1B2150 272A63 231F55 · 2E2A5E 3A2F66 2A2558 | sáng |

- **Người dùng chọn chế độ** trong Cài đặt → Bầu trời (`@AppStorage("skyMode")`): **Tự động** (mặc định, theo giờ như bảng trên) · **Sáng sớm** · **Ban ngày** · **Hoàng hôn** · **Đêm** (cố định cả ngày). Đổi là áp dụng ngay toàn app, chuyển màu `.easeInOut(0.8)`.
- `Sky` hiện hành tính ở gốc app (`TimelineView(.everyMinute)` + chế độ) rồi truyền xuống bằng `@Environment(\.sky)`; view không tự đọc giờ.
- `night` ép `preferredColorScheme(.dark)` để control hệ thống (Form, DatePicker, tab bar) theo đúng tông.
- Không theo Dark Mode của máy: ai muốn app luôn tối thì chọn **Đêm**.

## 3. Token
Mọi màu/chữ lấy từ `Sky.now` và text style; **không hardcode** trong view.

| Token | Sáng (dawn/day/dusk) | Đêm |
|---|---|---|
| `ink` | #1C1A2E | #F7F2FF |
| `inkSecondary` | ink 80% (≥ 4.5:1 trên cả 9 màu trời, `SkyTests`) | ink 80% |
| `accent` | #F26B33 | #F26B33 |
| `surface` (hàng Form, ô nghỉ) | white 55% | white 9% |
| `viewfinder` (thẻ hôm nay) | radial #3D3352 → #1C1A2E | white 10% + viền white 18% |

### Chữ — SF Pro Rounded cho số và tiêu đề, SF Pro cho nội dung
| Vai trò | Kiểu | Ghi chú |
|---|---|---|
| Giờ lớn (Hôm nay) | rounded semibold 88pt, `@ScaledMetric(relativeTo: .largeTitle)`, tracking −2.5, `monospacedDigit` | |
| Tiêu đề màn | `.largeTitle` rounded bold | |
| Số thống kê, giờ trên ảnh | `.title` rounded semibold, `monospacedDigit` | |
| Tên tháng | `.title2` rounded semibold | |
| Dòng phụ dưới giờ | `.title3` medium | |
| Streak | `.headline` + `flame.fill` màu accent | `contentTransition(.numericText())` |
| Ngày tháng nhỏ | `.footnote` semibold, tracking 1.2, viết hoa | |
| Số ngày trong lưới | `.caption2` bold | |

### Hình khối & khoảng cách
- Lưới 4pt; lề màn 24 (Hôm nay), 20 (Lịch sử).
- Bo góc: thẻ ảnh 32 · ô lưới 10 · nút tròn ngày làm việc 40×40.
- Thẻ carousel 224×320 (tỉ lệ ảnh selfie 7:10), cách nhau 14, thẻ giữa canh tâm màn.
- Bóng: ảnh `black 18%, r18, y10`; thẻ hôm nay `black 25%, r24, y14`. Không bóng màu, không glow.

### Chuyển động
| Token | Giá trị | Dùng cho |
|---|---|---|
| `hold` | `linear(1.0s)` | viền cam chạy quanh thẻ hôm nay |
| `press` | `.snappy(duration: 0.25)`, scale 0.96 | thẻ lún khi đang giữ (M1) |
| `holdPop` | `spring(duration: 0.35, bounce: 0.3)`, nét 5→7pt | đủ 1s thẻ bật về 1.0 trước khi mở camera (M1) |
| `release` | `spring(duration: 0.35, bounce: 0.2)` | nhả giữa chừng hoặc huỷ, viền lùi về 0 |
| `borderFade` | `easeOut(0.2s)` | viền cam mờ đi sau khi chụp thành công (P1-1) |
| `reveal` | `spring(duration: 0.6, bounce: 0.15)`, blur 12→0 + scale 1.08→1 + opacity | ảnh selfie lấp thẻ sau khi camera đóng (M3) |
| `streakIncrement` | `spring(duration: 0.5, bounce: 0.2)`, trễ 0.35s sau ảnh + lửa `bounce.up` | streak tăng sau khi ảnh hiện (M4) |
| `flameFill` | `spring(duration: 0.55, bounce: 0.22)`, trễ 0.35s sau ảnh + lửa `bounce.up` | lửa tô từ đáy, 48% → 100%, khi chụp ảnh ra về |
| `numericSmooth` | `.smooth(duration: 0.4)` | giờ lớn đổi trạng thái & 4 số thống kê Lịch sử (M8) |
| `buttonPress` | `.snappy(duration: 0.2)`, scale 0.96 | nhấn ô Lịch sử / thẻ ảnh (M10) |
| `stateChange` | `.smooth(duration: 0.35)`, `.blurReplace` | chuyển thẻ nghỉ / tăng ca (M13) |
| `pickerSelect` | `.snappy(duration: 0.2)`, `matchedGeometryEffect` | chọn bầu trời & ngày làm việc (M14) |
| `skyModeChange` | `easeInOut(0.8s)` | chỉ khi đổi chế độ trời trong Cài đặt; tự động trộn màu theo phút (M7) |
| `checkOutDeal` | giữ 0.8s → `keyframeAnimator` x: 0→150 (0.25s cubic) → 10 (0.45s bounce 0.2), xoay 7°, scale 0.94 | ảnh ra về chia bài lùi xuống sau ảnh vào |
| `flip` | bay ra `spring(0.35, bounce: 0)`, đổi chỗ, về sau `spring(0.5, bounce: 0.15)` | lật xấp thẻ trong xem lớn |
| `carousel` | `scrollTransition(.interactive)`: thẻ lệch tâm scale 0.84, xoay Y 14°, mờ 35% | cuộn phim |
| `sunburst` | vòng sáng accent bung `0.72s` + 8 hạt nắng bay về pill streak + Đốm nhảy `Companion Hop` `0.72s` (tổng ≤ `1.05s`), `allowsHitTesting(false)` | phản hồi khi có mặt và khi chụp ảnh ra về lần đầu |

**Reduce Motion** thay xoay 3D, scale và lật bay bằng fade. Ảnh hiện trong 0.25s, chia bài dùng crossfade 0.3s và lật xấp dùng crossfade 0.25s. Nút nhấn dùng opacity 0.8. Viền vẫn chạy để báo tiến độ giữ. Bầu trời và Đốm đứng yên. Khi có mặt hoặc chụp ảnh ra về, hiệu ứng dùng một nhịp sáng mờ 0.35s và đổi biểu cảm Đốm. Lửa dùng crossfade 0.25s tại mốc haptic `.success` 0.35s.

### Haptic (`.sensoryFeedback`)
Giữ ổn định 120ms `.impact(.light)` · đủ 1 giây `.impact(.medium)` rồi mở camera · streak tăng / ra về xong `.success` · lật tấm ảnh xem lớn `.impact(.soft)` · chọn bầu trời / ngày làm việc / nghỉ `.selection`.

## 4. Màn hình

> Hướng B Nhịp ngày, duyệt 2026-12-10, mock `docs/explore-v3/b.html`.

### Hôm nay
Trên → dưới:
1. **Hàng đầu:** ngày hiện tại bên trái (`"Thứ Năm, 10 tháng 12"`, rounded semibold, `sky.ink`) + pill kính streak bên phải (`"6 ngày"`, streak 0 → `"Chưa có streak"`). Lửa phản ánh ngày có mặt gần nhất trong chuỗi hiện tại (mục 10).
2. **Thẻ kính nhịp ngày (`WorkdayRhythmCard`, bo 26, `glassCard`):** gom nhãn trạng thái giọng mềm + giờ lớn bên trái (rounded semibold `@ScaledMetric` quanh 50pt, đổi theo mục 9: chưa vào = giờ hiện tại, đã vào = giờ có mặt, đã ra = tổng giờ làm `"9:33"`, `numericText` chỉ khi đổi chế độ), vòng tiến độ bên phải (~68pt: chưa vào = Đốm ngồi chờ trên vầng sáng thở nhẹ, ban đêm ngủ; đã vào = cung accent + `"5:53"` / `"đã làm"`; đã ra = vòng kín + dấu tích; nghỉ / không phải ngày làm = `moon.zzz.fill`), và trục ngày làm (thanh mảnh từ giờ vào lịch tới giờ tan lịch, chấm vị trí hiện tại kẹp `0…1` không đếm ngược; 3 nhãn dưới trục `"Vào 9:00"` / `"Vào 8:12"`, `"Tuần 41g 33p"`, `"Tan 18:00"` / `"Ra 17:45"`; ẩn trục khi nghỉ / không phải ngày làm). Cỡ chữ AX xếp vòng xuống dưới giờ lớn và xếp dọc nhãn trục. VoiceOver đọc gộp thẻ thành một phần tử.
3. **Cuộn phim:** nằm giữa phần không gian còn lại; các ngày làm gần nhất (tối đa 14) ← **thẻ hôm nay** (216×308, tỉ lệ 7:10; khi đã vào có Đốm đậu trên mép trên ngoài vùng ảnh selfie) → thẻ "Mai" viền nét đứt. Vuốt sang trái xem lại các ngày trước; chạm ảnh mở xem lớn.
4. **Chân màn:** nút kính capsule cao ≥ 44 cho hành động phụ (`"Hôm nay nghỉ"` / `"Huỷ ngày nghỉ"` / `"Hôm nay tăng ca"` / `"Huỷ tăng ca"`). Khi không có hành động: pill kính nhỏ hiển thị lời chào theo khung trời + kỷ lục (chưa vào) hoặc câu khen ấm của Đốm + kỷ lục (đã vào/đã ra).

| Trạng thái | Dòng trạng thái | Thẻ hôm nay | Hành động phụ |
|---|---|---|---|
| Chưa có mặt, trước giờ vào | "Còn 22 phút tới giờ làm" | khung ngắm + "Giữ để có mặt" | "Hôm nay nghỉ" |
| Chưa có mặt, sau giờ vào | "Muộn 12 phút, vẫn kịp mà" | như trên | "Hôm nay nghỉ" |
| Đã vào, chưa ra | "Có mặt sớm 48 phút" / đi muộn "Có mặt là được rồi" | selfie + "Hôm nay" + "Giữ để ra về khi tan làm" (gần giờ tan: pill "Giữ để ra về") | ẩn ("Kỷ lục N ngày") |
| Đã ra | "Trọn vẹn một ngày" | xấp 2 ảnh + "8:12 → 17:45" + "Hôm nay · 2 ảnh" | ẩn ("Kỷ lục N ngày") |
| Đã đánh dấu nghỉ | "Nghỉ ngơi đi, streak vẫn giữ" | thẻ kính + `moon.zzz.fill` "Nghỉ" | "Huỷ ngày nghỉ" |
| Không phải ngày làm | "Hôm nay được nghỉ" | thẻ kính khung ngắm, vẫn giữ được (tự tính tăng ca) | "Hôm nay tăng ca" |
| Lần đầu dùng | "Ngày đầu tiên. Giữ thẻ để bắt đầu" | khung ngắm, không có thẻ cũ bên trái | ẩn |

### Lịch sử
1. **Hàng tiêu đề:** `"Lịch sử"` bên trái + pill kính streak bên phải (`"5 ngày · Kỷ lục 21"`), dùng cùng ngọn lửa với Hôm nay.
2. **Thẻ tóm tắt nhịp tháng (`MonthSummaryCard`, bo 26, kính đục hơn):** vòng tỉ lệ đi làm tháng hiện tại (`"5/6 ngày"`, có mặt / ngày phải làm tính tới hôm nay, không tính hôm nay nếu chưa có mặt), tiêu đề `"Nhịp tháng 12"`, huy hiệu `"Sớm TB 16p"` góc phải chỉ hiện khi trung bình đến sớm hơn giờ vào (muộn thì ẩn, không cảnh báo), và hai cột đều `"Giờ đến TB"` / `"Giờ làm TB"` (chưa có → `"—"`).
3. **Mỗi tháng một thẻ kính nhẹ hơn (`MonthGrid`, bo đồng tâm 22 = ô 10 + padding 12):** hàng đầu gồm tên tháng bên trái và thanh tiến độ mini + `"5/6 ngày"` của riêng tháng đó bên phải, phía dưới là lưới 7 cột (T2…CN), tháng mới nhất trên cùng, tháng hiện tại chỉ hiện tới hết tuần này. Tháng đã qua có `leadingBlanks ≥ 4` và trọn 100% (`present == required > 0`) hiện tem kính phủ các ô trống hàng đầu với Đốm đội vương miện + `"Trọn tháng N · Đủ X/X ngày làm"` (ẩn ở cỡ chữ AX).

| Ô | Hình |
|---|---|
| Có mặt | ảnh selfie phủ kín ô (3:4, bo 10), số ngày trắng góc trên trái trên lớp tối mờ |
| Nghỉ | nền `surface` + `moon.zzz.fill` |
| Hôm nay chưa có mặt | viền accent nét đứt |
| Vắng (ngày phải làm) | viền ink 20% mảnh, không màu cảnh báo |
| Không phải ngày làm / tương lai | chỉ số ngày, `inkSecondary` chữ mảnh (regular) thay vì nhạt màu |

Chạm ô ảnh → `.sheet` nền đen, ảnh lớn + giờ + ngày, nút đóng kính. Chưa có ngày nào → "Lần có mặt đầu tiên sẽ hiện ở đây."

### Cài đặt
Tiêu đề `"Cài đặt"` bên trái + pill kính trạng thái bầu trời bên phải (`"Ban ngày · Tự động"` / `"Đêm · Cố định"`, AX xếp dọc xuống dưới tiêu đề). Không đặt Đốm ở Cài đặt. `Form` hệ thống, `scrollContentBackground(.hidden)` trên bầu trời, hàng nền `surface`.
1. **Bầu trời** — hàng 5 ô xem trước tỉ lệ 3:4 bo 12 có mini-cảnh quang học tĩnh (ô Tự động ghép 4 dải trời + huy hiệu đồng hồ; 4 ô cố định có mặt trời/mây/hoàng hôn/trăng & sao), ô đang chọn có viền accent 2.5 cách 4pt, nhãn `.caption2` đậm. Haptic `.selection`. Footer: Tự động → "Trời đổi màu và ánh sáng theo giờ thật; tự dừng chuyển động khi bật Giảm chuyển động hoặc Nguồn điện thấp."; cố định → "Giữ cố định màu … cả ngày."
2. **Ngày làm việc** — 7 nút tròn T2…CN (bật = ink đặc), mặc định T2–T6. Footer: nghỉ/tăng ca bất chợt đánh dấu ở màn Hôm nay.
3. **Giờ vào làm** — `DatePicker` giờ:phút (mặc định 9:00) + `Toggle` "Nhắc nếu chưa có mặt". Một giá trị dùng cho "sớm/muộn N phút" và giờ nhắc.

## 5. Hành vi & dữ liệu (giữ logic bản Expo `src/streak.ts`)
- Model: `skyMode` (AppStorage), `checkins: [DayKey: CheckIn(time, photoFile)]`, `workDays: Set<Weekday>` (mặc định T2–T6), `offDays`, `overtimeDays: Set<DayKey>`, `workStart (giờ, phút)`, `remindersOn`.
- Streak: đi lùi từ hôm nay; có mặt +1; ngày nghỉ / không phải ngày làm bỏ qua; hôm nay chưa có mặt chưa đứt; ngày phải làm mà vắng → dừng; tăng ca đã đánh dấu mà vắng → đứt; có mặt ngày không phải ngày làm tự tính.
- Lưu: JSON `Codable` trong Application Support; ảnh JPEG (chất lượng 0.8, cạnh dài 1600) ở `Documents/checkins/yyyy-MM-dd.jpg`. Lưới lịch sử dùng ảnh thu nhỏ cache trong bộ nhớ.
- Nhắc: `UNUserNotificationCenter`, đặt lại 14 ngày tới mỗi lần dữ liệu đổi; chỉ ngày phải làm, chưa có mặt, sau thời điểm hiện tại. Nội dung: "Streak 12 ngày đang chờ bạn đó."
- Màn chụp dùng `AVFoundation` với các chế độ Trước, Sau và Cả hai theo khả năng thiết bị. Simulator mô phỏng ảnh từ hai camera và bản Debug mô phỏng video.
- Test (Swift Testing): toàn bộ ca của `src/streak.test.ts` + sớm/muộn + chọn khung trời theo giờ.

## 6. Accessibility
- Dynamic Type tới AX5: giờ lớn co theo `@ScaledMetric` có giới hạn; màn Hôm nay cuộn được khi chữ lớn; carousel giữ kích thước thẻ, chữ trên ảnh xuống dòng.
- VoiceOver: thẻ hôm nay có `accessibilityAction(named: "Có mặt")` (không bắt giữ); mỗi ô lịch sử đọc cả thứ: "Thứ Hai, 2 tháng 12, có mặt lúc 8:33" / "nghỉ" / "vắng" (tiêu đề cột T2…CN ẩn); thẻ "Mai" ẩn.
- Tương phản chữ trên mọi khung trời ≥ 4.5:1: `SkyTests.secondaryInkContrast` tính trên cả 9 màu mỗi khung. Không tin cảnh báo tương phản của Xcode Accessibility Audit trên nền mesh (báo nhầm, đo điểm ảnh thật đạt).
- Cỡ chữ trợ năng (AX1+): thống kê Lịch sử và dòng streak xếp dọc, SkyPicker thành lưới 3 cột. Ô lưới, nút T2…CN, giờ lớn chặn cỡ chữ có chủ đích; nút T2…CN có Large Content Viewer.
- UI test `ImHereUITests` chạy Accessibility Audit 3 tab × sáng/đêm.
- Trạng thái không chỉ bằng màu: nghỉ có icon, hôm nay có viền nét đứt, vắng có viền.

## 7. Cấu trúc code
`Sky` (+ `Sky.Mode`), `SkyBackground`, `SkyMesh`, `SkyPicker`, `FilmStrip`, `TodayCard` (+ `Viewfinder`), `PhotoCard`, `MonthGrid`, `DayCell`, `DayDetail`, `WeekdayPicker`; dữ liệu qua một `@Observable AttendanceStore` đặt trong `@Environment`. Không ViewModel. Prototype hiện tại được viết lại theo spec này rồi xoá thư mục `Prototype/` và ảnh mẫu.

## 8. Ngoài phạm vi (v1)
Bộ màu ngoài 4 khung trời, cấp độ/phần thưởng, chia sẻ, iCloud, Live Activity, ngày lễ tự động, geofence, xuất dữ liệu.

Widget "Hôm nay" (nhỏ trên màn hình chính, tròn và chữ nhật trên màn hình khoá) đã có: hiện đã có mặt chưa và chuỗi ngày, nền theo khung trời, chạm để mở camera. Widget đọc `attendance.json` trong App Group `group.io.github.duong6003.imhere`; ảnh/video vẫn ở trong app.

## 9. Đã chốt
- Có chọn bầu trời trong Cài đặt (Tự động + 4 khung cố định); không theo Dark Mode của máy.
- Sau audit `docs/audit/ui-ux-audit.md` (2026-12-10):
  - Nút "Hôm nay tăng ca" **giữ như cũ**: đánh dấu mà không đi thì streak dừng.
  - Đi muộn vẫn được khen: sau khi có mặt muộn, dòng trạng thái là "Có mặt lúc 9:20 · có mặt là được rồi"; số phút muộn chỉ hiện ở Lịch sử / xem lớn.
  - Giữ nguyên: thẻ "Vắng" trong cuộn phim, "Kỷ lục N" luôn hiện, ô vắng không sửa được thành nghỉ.
  - Giờ lớn ở Hôm nay đổi theo trạng thái: chưa vào → giờ hiện tại; đã vào → giờ có mặt; đã ra → tổng giờ làm.

## 10. Đã duyệt, chưa làm — Ra về (check-out) + thẻ xếp chồng
Duyệt ngày 2026-12-10. Làm sau đợt audit UI/UX.

**Luồng**
- Sau khi có mặt, thẻ hôm nay đổi thành "Giữ để ra về": giữ 1 giây → **selfie ra về** → lưu. Cùng `hold` / haptic / `reveal` như lúc vào.
- Chụp lại thì **thay** ảnh của mốc đó, không cộng dồn. Mỗi ngày tối đa 2 ảnh: vào, ra.
- Trên dấu ngày, nửa trái biểu thị mốc vào, nửa phải biểu thị mốc ra. Ngày có mặt mà chưa chụp ảnh ra về (`missingOut`) tô nửa trái và hiển thị giờ ra là "—". Bản ghi cũ chỉ có mốc ra (`missingIn`) tô nửa phải và hiển thị giờ vào là "—". Chụp lại chỉ dành cho hôm nay.
- Streak tính theo ngày có mặt. Lửa lấy ngày có mặt gần nhất trong chuỗi hiện tại, với cùng quy tắc ngày nghỉ, ngày làm và tăng ca. Lửa có ba trạng thái rỗng, nửa và đầy. Khi chuỗi bằng 0, chỉ hiện viền `flame` màu `sky.inkSecondary`. Thiếu ra và thiếu vào dùng chung lửa nửa, với `flame.fill` cắt ngang ở 48% chiều cao tính từ đáy và viền `flame` đầy đủ. Ngày đủ mốc dùng lửa đầy `flame.fill`. Viền và phần tô của lửa nửa đều dùng `sky.accent`, cùng màu với lửa đầy. Cỡ lửa 15pt semibold, scale đến tối đa 22pt.
- Khi có mặt, lửa đổi cùng số streak ở mốc 0.35s. Khi chụp ảnh ra về lần đầu, Sunburst và Đốm phản hồi cùng lúc ảnh hiện. Ở mốc 0.35s, mực lửa dâng từ 48% lên 100% chiều cao kèm haptic. Reduce Motion dùng crossfade 0.25s sang lửa đầy. Ảnh bắt đầu lùi lúc 0.80s.

**Hiển thị — thẻ xếp chồng**
- **Ô lịch sử** xếp ảnh ra sau ảnh vào khi có đủ hai ảnh. Tấm sau lệch vài pt và nghiêng ~7° trong phạm vi ô. Bản ghi chỉ có mốc ra hiển thị trực tiếp ảnh ra nếu có.
- **Thẻ hôm nay:** ảnh ra ló sau ảnh vào (hợp với cuộn phim 3D). Chữ trên thẻ: "8:12 → 17:45 · 9 giờ 33 phút".
- **Xem lớn:** cả xấp thẻ; vuốt tấm trên sang bên để lộ tấm dưới, như lật xấp ảnh. Nhãn từng tấm "Vào 8:12" / "Ra 17:45", tổng giờ làm ở dưới.
- **Dấu nửa ngày** dùng `circle.lefthalf.filled` khi chưa chụp ra về và `circle.righthalf.filled` khi thiếu giờ vào. Với ngày cũ, dấu nằm ở góc dưới trái ô Lịch sử, góc trên trái thẻ cuộn phim và cạnh dòng trạng thái trong thẻ tóm tắt Xem ngày. Dòng phụ Nhịp tháng hiển thị số ngày của từng loại cạnh dấu tương ứng, tính các ngày phải làm đã qua trong tháng.
- Reduce Motion: đổi tấm bằng crossfade, không bay, không nghiêng.
- VoiceOver đọc "chưa chụp ra về" hoặc "thiếu giờ vào" theo trạng thái. Pill streak nói rõ trạng thái thuộc hôm nay hay ngày làm gần nhất. Ô lưới, thẻ cuộn phim và Xem ngày đọc giờ của mốc hiện có. Nhịp tháng đọc số ngày của từng loại. Từng tấm ảnh có nhãn giờ. Ngày có hai ảnh có hành động "Ảnh tiếp".

**Trạng thái Hôm nay thêm**
| Trạng thái | Dòng trạng thái | Thẻ hôm nay | Hành động phụ |
|---|---|---|---|
| Đã vào, chưa ra | "Có mặt lúc 8:12 · sớm 48 phút" | ảnh vào + "Giữ để ra về" | ẩn |
| Đã ra | "Hôm nay làm 9 giờ 33 phút" | xấp 2 ảnh | ẩn |

**Dữ liệu & cài đặt**
- `CheckIn` thêm `checkOut: CheckOut?` (`time`, `photoFile` tuỳ chọn); file `yyyy-MM-dd-out.jpg`. Trường mới tuỳ chọn → dữ liệu cũ đọc được như cũ.
- Cài đặt thêm "Giờ tan làm" (mặc định 18:00) + `Toggle` "Nhắc ra về" (mặc định tắt).
- Lịch sử thêm số "giờ làm trung bình" tháng này.

## 11. Video ngắn khi có mặt / ra về
- **Chụp và quay.** Video quay bằng camera đang chọn ở Trước/Sau và camera trước ở Cả hai. Chạm nút chụp để chụp ảnh, giữ để quay video tối đa **5 giây**, thả để dừng sớm. Trong lúc quay, bộ đếm hiển thị thời gian đã quay trên `0:05`. Video xuất `.mp4` H.264 **không tiếng** với khung dọc 7:10. Chiều cao tối đa là 1020 px, hoặc 640 px khi bật "Lưu ảnh nhẹ".
- **Xem lại.** Chọn "Chụp lại" để trở về màn chụp, hoặc "Dùng ảnh" / "Dùng video" để lưu cho lượt có mặt hoặc ra về.
- **Ảnh đại diện & lưu trữ:** luôn trích khung hình ~0,5 giây (`AVAssetImageGenerator` với `appliesPreferredTrackTransform`) và lưu qua đúng đường ảnh hiện có (`<key>.jpg` / `<key>-out.jpg`), cạnh file `<key>.mp4` / `<key>-out.mp4` (`videoFile: String?`). Nhờ vậy lưới Lịch sử, cuộn phim, cache ảnh, streak giữ nguyên. Chụp lại bằng ảnh xoá video cũ; "Tự xoá ảnh cũ" xoá cả video.
- **Hiển thị & phát:** ô Lịch sử và thẻ cuộn phim có icon `play.fill` nhỏ ở góc trên nền scrim (`accessibilityHidden`, nhãn VoiceOver thêm "video"). Ở Xem lớn (`DayDetail`), thẻ đang trên cùng tự phát **lặp, tắt tiếng** đè lên ảnh đại diện và dừng khi lật thẻ hoặc đóng màn. **Reduce Motion:** không tự phát, hiện nút phát ≥ 44pt để phát một lần.



## 12. Camera Trước · Sau · Cả hai

Nút 44pt góc trên phải đổi vòng Trước → Sau → Cả hai. Mỗi lần mở, kể cả từ widget, bắt đầu ở Trước nếu máy có camera trước. Máy iOS chỉ có một camera dùng camera đó. iOS chỉ hiện Cả hai nếu `AVCaptureMultiCamSession.isMultiCamSupported` và hỗ trợ cặp camera trước/sau. Ảnh và video camera trước lật gương, camera sau giữ hướng tự nhiên. Cả hai chụp từ hai camera trong cùng một lượt trên iOS. Android dùng hai lượt chụp liên tiếp khi không chụp đồng thời được.

- **Khung ngắm & Xem lại.** PiP rộng 28% thẻ, tỉ lệ 7:10. Chạm PiP đổi camera chính. Kéo từ 10pt thì hiện khung 4 góc, thả hít góc gần nhất theo vị trí dự đoán (quán tính tối đa 120pt). Reduce Motion dùng trượt 0,2 giây và bỏ nhún. Xem lại giữ ảnh chính và góc đã chọn, nâng PiP dưới-trái lên 56pt để né nhãn giờ. Nút Chụp lại trong Xem lại giữ bố cục. Lần mở mới dùng ảnh chính trước và nhớ góc PiP của lần xác nhận ảnh Cả hai gần nhất.
- **Hôm nay & Cuộn phim.** PiP rộng 30%, dùng góc đã lưu và nâng lề hai góc dưới lên 54pt. Lịch sử đặt PiP góc trên-phải, lề 4pt. Dấu chỉ camera sau dùng `mountain.2.fill` khi ngày có ít nhất một mốc ảnh/video và mọi mốc có media đều là `back`. Mốc chỉ ghi giờ không tham gia luật. Cả hai có ảnh mặt kể cả khi camera sau là ảnh chính.
- **Xem ngày & chia sẻ.** Mở theo bố cục lưu, có dấu ⇄ ở PiP. Chạm PiP đổi hai ảnh trong phiên xem và cập nhật nhãn `· Cam sau` theo ảnh chính. Chia sẻ xuất một JPEG có ảnh chính và PiP theo đúng thứ tự và góc đang xem. VoiceOver đọc chế độ, camera chính và góc PiP, có thao tác đổi ảnh chính và chọn góc lúc ngắm.
- **Widget.** Tiếp tục đọc `attendance.json` trong App Group để tính trạng thái và streak, dùng các trường cũ. Widget không cần sao chép ảnh vào App Group.

### Định dạng lưu và sao lưu dùng chung với Android

Mỗi mốc (`checkins[dayKey]` hoặc `checkins[dayKey].checkOut`) dùng cùng tên và giá trị JSON sau. Tên ảnh là tên tệp trong thư mục media, ngày theo khoá địa phương `yyyy-MM-dd`.

| Trường | Giá trị và mặc định |
|---|---|
| `photoFile` | JPEG chính `yyyy-MM-dd.jpg` (vào) hoặc `yyyy-MM-dd-out.jpg` (ra). Video dùng cùng tên cho ảnh đại diện. |
| `secondaryPhotoFile` | JPEG ảnh phụ `yyyy-MM-dd-pip.jpg` (vào) hoặc `yyyy-MM-dd-out-pip.jpg` (ra). Thiếu hoặc `null` nghĩa là một ảnh. |
| `cameraMode` | `front`, `back`, `dual`. Thiếu hoặc `null` nghĩa là `front`. Video ghi chế độ của camera thực sự quay. |
| `primaryCamera` | `front` hoặc `back`. Thiếu hoặc `null` mặc định là `front`. Mốc chụp bằng chế độ Sau ghi rõ `back`. Camera của ảnh phụ là camera còn lại. |
| `pipCorner` | `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing`. Thiếu hoặc `null` mặc định `topLeading`. |

Lưu hai JPEG tách biệt với cạnh dài tối đa 1600px và chất lượng 0,8, hoặc 800px và 0,6 khi bật Lưu ảnh nhẹ. Chụp lại bằng ảnh đơn/video bỏ tham chiếu và tệp PiP cũ của mốc đó. Tự xoá ảnh cũ xoá cả JPEG chính, JPEG phụ và video nhưng giữ giờ. Tên ảnh có thể còn trong JSON sau khi dọn, nên bên đọc kiểm tra tệp trước khi vẽ PiP.

`.iminbackup` giữ phiên bản **1**. Cấu trúc byte theo thứ tự là chữ ký UTF-8 `imin-backup\n`, byte phiên bản `0x01`, chiều dài manifest `UInt64` big-endian, manifest JSON UTF-8, JSON chấm công đủ `attendanceSize` byte, nội dung các tệp theo thứ tự `media`, rồi SHA-256 32 byte của toàn bộ phần trước. Manifest có `attendanceSize`, `preferences` (`skyMode`, `companion`) và `media` (danh sách `{name,size}`, `size` tính bằng byte). Ngày giờ trong JSON sao lưu là số giây từ 2001-01-01T00:00:00Z. PiP được đóng gói như các JPEG khác. Bên đọc kiểm tra `secondaryPhotoFile` ở cả hai mốc như các tên media khác và nhận v1 cũ thiếu toàn bộ trường camera. Các bản chưa hiểu trường camera vẫn đọc được ảnh chính, còn việc ghi lại metadata PiP cần bộ đọc/ghi đã cập nhật.
