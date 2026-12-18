# Ví Dư 1.1.0

## Thay đổi trong dự án

| Tệp | Nội dung |
|---|---|
| `lib/main.dart` | Điều hướng năm mục, tổng quan, thu chi theo ngày, tìm kiếm, lọc, tiến độ nợ và liên kết cài đặt |
| `lib/editor.dart` | Danh mục theo loại, tạo danh mục khi nhập, định dạng tiền |
| `lib/calendar.dart` | Độ tương phản trên giao diện tối |
| `lib/model.dart` | Liên kết giao dịch và danh mục, phiên bản sao lưu, lựa chọn giao diện |
| `lib/finance.dart` | Kiểm tra danh mục, năm giao dịch gần nhất và loại bỏ tính toán dự báo |
| `lib/database.dart` | Nâng SQLite từ v1 lên v2, duy trì liên kết khi thanh toán, đọc và khôi phục dữ liệu |
| `lib/catalog.dart` | Mô hình danh mục, 11 danh mục thu và 20 danh mục chi mặc định |
| `lib/repository.dart` | Thao tác lưu, sắp xếp, ẩn và xóa danh mục |
| `lib/categories.dart` | Màn quản lý danh mục và trình sửa có xem trước |
| `lib/symbols.dart` | Ánh xạ khóa cố định sang 109 Material Icons, bảng 31 màu |
| `lib/pickers.dart` | Tìm biểu tượng theo từ khóa, lọc nhóm, màu HEX và RGB |
| `lib/report.dart` | Tổng hợp tiền nguyên theo thời gian, danh mục và kỳ so sánh |
| `lib/statistics.dart` | Màn thống kê, biểu đồ vòng và cột tương tác |
| `lib/settings.dart` | Màn cài đặt, logo, màn khởi tạo, thông tin phiên bản từ package_info_plus |
| `test/widget_test.dart` | Kiểm tra chức năng cũ và năm màn hình |
| `test/migration_test.dart` | Chuyển đổi, khôi phục, bảo toàn dữ liệu và quản lý danh mục |
| `test/report_test.dart` | Tháng nhuận, ranh giới ngày, kỳ trước và các mức tổng hợp |
| `test/screens_test.dart` | Giao diện 340 px, hai chế độ màu, biểu đồ, chọn icon và màu, khởi động |
| `pubspec.yaml`, `pubspec.lock` | Tên ứng dụng, phiên bản, package_info_plus và phụ thuộc liên quan |
| `android/gradle.properties` | Biên dịch lại Kotlin để tránh dùng lớp plugin cũ |
| `README.md` | Cách dùng và lưu ý sao lưu |

## Tài nguyên Android trong android/app/src/main

- `AndroidManifest.xml` và `kotlin/com/example/vi_du/MainActivity.kt` cập nhật tên ứng dụng và tên tệp xuất mặc định.
- `res/drawable/vi_du.xml` là logo vector ví và cột tài chính.
- `res/drawable/launch_background.xml` và `res/drawable-v21/launch_background.xml` dùng nền sáng và logo căn giữa.
- `res/values/styles.xml`, `res/values-night/styles.xml`, `res/values-v31/styles.xml` và `res/values-night-v31/styles.xml` cấu hình khởi động ở cả hai chế độ, bao gồm Android 12 trở lên.

## SQLite và lưu trữ

Bảng `categories` lưu ID, nhóm, tên, khóa biểu tượng, màu ARGB, thứ tự và cờ ẩn. Cột `entries.category` có chỉ mục `entry_category`. Cột `settings.theme` lưu sáng, tối hoặc theo hệ thống. Giao dịch v1 được gán vào Thu khác, Chi khác hoặc Trả nợ. Dữ liệu thu nhập và chi phí dự kiến cũ vẫn nằm trong settings. Không đổi tên file cơ sở dữ liệu hoặc applicationId.

Tệp sao lưu JSON v1 và v2 đều được kiểm tra trước khi khôi phục. Tệp chứa dữ liệu tài chính riêng tư, không đưa vào mã nguồn hoặc chia sẻ công khai.

