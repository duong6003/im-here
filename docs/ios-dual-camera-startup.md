# Khởi động quay hai camera trên iOS

## Vì sao có thể khựng ở nhịp đầu

- **Khung ngắm.** Trước bản sửa, `recordDual` luôn tháo hai `AVCapturePhotoOutput`, gắn hai `AVCaptureVideoDataOutput` rồi commit thay đổi trong lúc phiên MultiCam đang chạy. Lần đổi cấu hình này có thể làm gián đoạn khung ngắm đúng lúc nhấn giữ nút quay. [Cách AVFoundation áp dụng thay đổi phiên](https://developer.apple.com/documentation/avfoundation/avcapturesession/beginconfiguration%28%29)
- **Đầu tệp video.** Bộ ghi từng có thể mở tệp bằng một khung ảnh ô nhỏ đến lẻ trước khi camera phụ phát đều. Bài kiểm tra `dualMovieStartsAfterAnIsolatedInsetFrame()` tái hiện lỗi bằng hai luồng tổng hợp và đọc lại khung đầu của tệp đã mã hoá. Bộ ghi hiện chuẩn bị bộ ghép hình và chờ hai cặp khung liên tiếp có dấu thời gian phù hợp trước khi ghi.

## Khi thay đổi luồng quay

- Chuẩn bị hai đầu ra video cùng hai đầu ra ảnh khi mở khung ngắm **Cả hai**. Ở cấu hình đã chuẩn bị, thao tác bắt đầu và dừng quay tắt mic chỉ quản lý bộ ghi và giữ các đầu ra trong phiên đang chạy.
- Giữ đường dự phòng đổi đầu ra khi quay cho phần cứng vượt giới hạn `hardwareCost` hoặc từ chối cấu hình chung. Log `Use on-demand dual video outputs` xác định đường này. Chỉ gắn đầu vào mic khi người dùng ghi âm, nên luồng bật mic có thêm một lần cấu hình audio. [Giới hạn phần cứng MultiCam](https://developer.apple.com/documentation/avfoundation/avcapturemulticamsession/hardwarecost)
- Đặt mốc thời gian clip theo khung đầu đã ghi thành công sau khi hai luồng ổn định. Dùng bộ kiểm tra `DualMovieFrameTests.swift` để kiểm tra khung đầu, bố cục ô nhỏ và mã hoá clip.

## Kiểm tra trên thiết bị

1. Trên iPhone hỗ trợ MultiCam, mở **Cả hai** từ trạng thái camera đã đóng. Giữ nút quay khi cả khung chính và ô nhỏ đều có vật chuyển động. Xem khung ngắm lúc bắt đầu và giây đầu của clip sau khi lưu. Lặp lại với camera chính trước và sau, có mic và tắt mic, rồi quay lại sau một lần chụp ảnh.
2. Nếu khựng, ghi lại model, phiên bản iOS, trạng thái mic và thời điểm khựng. Đối chiếu log đường dự phòng. Khi cần đo, dùng dấu thời gian của thao tác bắt đầu, lần commit cấu hình và các khung tiếp theo của từng camera để xác định đoạn gián đoạn.

Bản build đích iPhone và các bài kiểm tra mã hoá, quay, lưu và chụp lại trên Simulator đã qua. Ngày 11/12/2026, người dùng xác nhận hết khựng lúc bắt đầu quay **Cả hai** sau khi cài bản Debug trên iPhone 15 chạy iOS 27.0.1. Phiên thử mở với mic tắt mặc định.
