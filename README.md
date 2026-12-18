# Ví Dư

Ví Dư là ứng dụng Flutter cho Android. Dữ liệu nằm trong SQLite trên thiết bị. Không cần tài khoản hay mạng.

## Sử dụng

- **Tổng quan** hiển thị số dư, thu chi tháng hiện tại, số tiền sau khi trả các kỳ đến hạn và năm giao dịch gần nhất. Thiết lập số dư ban đầu trong Cài đặt.
- **Thu chi** cho phép chọn tháng, tìm nội dung, lọc loại và danh mục. Nút dấu cộng cạnh ô danh mục cho phép tạo danh mục khi nhập giao dịch. Các ô tiền tự chèn dấu phân cách hàng nghìn.
- **Dư nợ** chia gốc, lãi và phí thành các kỳ tháng, phân bổ số đồng lẻ vào các kỳ cuối. Nếu tháng ngắn hơn, hạn trả rơi vào ngày cuối tháng. Chạm ngày đỏ để xem và xác nhận trả nợ. Khoản vay không tự làm tăng số dư.
- **Thống kê** có các bộ lọc thời gian cuộn ngang. Chạm vào vòng tròn hoặc dòng danh mục để xem giao dịch. Chạm cột để xem từng ngày hoặc tháng. Thu và chi được tổng hợp riêng. Chi bình quân chia cho số ngày đã qua trong khoảng chọn, tính cả hôm nay.
- **Cài đặt** chứa danh mục, số dư ban đầu, nhập/xuất dữ liệu, giao diện và thông tin phiên bản. Kéo tay nắm bên trái của danh mục để sắp xếp. Danh mục đã dùng có thể ẩn, vẫn xuất hiện trong lịch sử và báo cáo.

## Thanh toán

Mỗi kỳ có tối đa một giao dịch chi. Để sửa xác nhận nhầm, chọn **Hủy thanh toán** trong Thu chi. Xóa khoản nợ sẽ giữ lịch sử các khoản đã trả. Kỳ quá hạn chưa thanh toán vẫn tính vào số tiền cần trả. Khi có khoản nợ tương lai, cho phép thông báo để được nhắc trước một ngày, khoảng 8 giờ sáng. Android có thể trì hoãn khi tiết kiệm pin.

## Dữ liệu và cập nhật

SQLite v2 bổ sung bảng categories, chỉ mục entry_category, cột entries.category và settings.theme. Khi nâng cấp từ v1, giao dịch cũ được gán vào Thu khác, Chi khác hoặc Trả nợ. Hai trường cũ income và cost vẫn được lưu để bảo toàn dữ liệu. Migration và khôi phục chạy trong giao dịch SQLite. Không hạ phiên bản ứng dụng trực tiếp sau khi nâng cấp.

Bản sao lưu JSON v2 chứa danh mục và chế độ giao diện. Ứng dụng đọc được cả bản sao lưu v1. Dữ liệu trong tệp là văn bản, hãy lưu ở nơi riêng tư. Khôi phục thay toàn bộ nội dung hiện tại sau khi xác nhận.

## Bảo vệ dữ liệu trước khi cập nhật

Trong Cài đặt → Dữ liệu → Sao lưu tự động, chọn mật khẩu và cấp quyền một thư mục riêng trong Tài liệu. Bản mới nhất là `vidu_backup.json`, bản liền trước là `vidu_backup_previous.json`. Mỗi hồ sơ có thư mục con riêng. Ứng dụng gom thay đổi trong 40 giây và cố ghi trước khi xuống nền. Lần mở tiếp theo sẽ kiểm tra lại dữ liệu. Nếu đổi hồ sơ, bật lại sao lưu để xác nhận thư mục. Không quên mật khẩu vì cài lại sẽ mất khóa lưu trong Android Keystore. Muốn mã hóa bản mới khi đã bật sao lưu dạng rõ, hãy tắt và bật lại với mật khẩu. Các bản rõ đã có không được tự động mã hóa lại.

Khôi phục dữ liệu trong mục Sao lưu tự động sẽ kiểm tra bản mới rồi tìm bản dự phòng nếu cần. Muốn chọn tệp sau khi cài lại, vào Khôi phục từ tệp và nhập mật khẩu. Xuất tệp thủ công không giới hạn số lượng và không mã hóa. Không có tệp cũ nào được dọn khi chưa chọn và xác nhận.

SQLite v3 thêm trạng thái phiên đồng bộ, hàng đợi và trigger trong giao dịch nâng cấp. Phiên bản JSON trao đổi vẫn là v2. Hướng dẫn xuất bản quy tắc và chuyển đổi phiên đồng bộ nằm trong [FIREBASE.md](FIREBASE.md).

Tăng số sau dấu + trong pubspec.yaml cho mỗi bản phát hành. Gradle dùng cùng mã cho mọi ABI và kiểm tra thiết bị đang kết nối. Tránh dùng `flutter run` trên máy có dữ liệu thật vì Flutter có thể gỡ bản cũ khi cài lỗi. Kiểm tra APK trong PowerShell bằng lệnh sau.

```powershell
.\tool\Update-ViDu.ps1 -Apk .\build\app\outputs\flutter-apk\app-release.apk
```

Lệnh mặc định chỉ kiểm tra mã gói, phiên bản và chữ ký. Chỉ thêm `-Install` sau khi đã xác minh bản sao lưu và đồng ý cập nhật. Nếu gặp lỗi, dừng lại và giữ nguyên ứng dụng.

## Tiện ích

Trong Cài đặt → Tiện ích màn hình chính, chọn một trong ba mẫu để ghim. Nếu máy không hỗ trợ, nhấn giữ màn hình chính, chọn Tiện ích rồi tìm Ví Dư. Màu nền, chữ và biểu tượng tự chuyển theo chế độ sáng hoặc tối của Android, độc lập với giao diện trong Ví Dư. Chạm mắt để ẩn hoặc hiện riêng trên từng tiện ích. Đổi công tắc ẩn mặc định trong ứng dụng để đặt lại lựa chọn cho tất cả. Số tiền được lưu trong bộ nhớ riêng của ứng dụng để nút mắt hoạt động khi đóng Ví Dư. Khi ẩn, launcher chỉ nhận dấu chấm.

Bố cục phụ thuộc kích thước do launcher cung cấp. Thanh ngang và mẫu nhỏ ưu tiên tổng tài sản. Mẫu vừa có thu chi tháng và hai nút nhập nhanh. Khi tăng thêm chiều cao, tiện ích có thể hiển thị dư nợ và tài sản ròng. Một số launcher chỉ cho chọn kích thước khi ghim. Android có thể trì hoãn làm mới khi chuyển tháng cho đến khi mở lại ứng dụng.

## Kiểm tra và đóng gói

```sh
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter build apk --debug
flutter build apk --release
```

APK nằm trong `build/app/outputs/flutter-apk/`. Cấu hình Android hiện tại dùng khóa debug cho cài đặt nội bộ. Khi cập nhật phải dùng cùng chữ ký với bản trên điện thoại.
