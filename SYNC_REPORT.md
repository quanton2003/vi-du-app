# Ví Dư 1.6.0 · Kiểm tra đồng bộ và sao lưu

## Đường ghi trước và sau

Trước đây Store.change đọc lại entries, loans, categories và settings, dựng Book và kiểm tra toàn bộ sau mỗi thao tác. Khi vượt 500 giao dịch, mỗi lần đọc còn chờ compute. Sau commit, Home đợi cả ghi SAF và widget rồi mới công bố dữ liệu. LocalBackup tạo tệp mới theo ngày giờ và UUID. CloudWallet nghe tài liệu current chứa ví nén. Mỗi đợt đồng bộ đọc lại current, nén ví, so sánh mã, đọc current trong transaction và ghi current cùng previous. Đã có gom thay đổi 3 giây. Không có bằng chứng mỗi lần gõ đều ghi Firestore. Callback khôi phục từng gọi changed giống ghi tại máy. Đã có chặn listener trùng, nhưng thao tác nghỉ và tiếp tục chưa chờ hủy xong.

Bản mới cập nhật danh sách trong bộ nhớ cho giao dịch thông thường và xác thực trước khi commit. SQLite v3 thêm sync_state, sync_queue và trigger cùng giao dịch. Khi bật đồng bộ, hàng đợi gom theo tài khoản, bảng và ID. Việc xác nhận chỉ bỏ các số thứ tự đã gửi. Bản ghi thay đổi trong lúc chờ mạng giữ số thứ tự mới. Bản xóa là tombstone. Đợt áp dụng từ xa tắt trigger trong cùng giao dịch và không kích hoạt đợt gửi ngược. Quy tắc không cho sửa lịch sử lô. Khi xung đột phiên bản, thiết bị đọc lại các lô còn thiếu trước khi gửi. Khôi phục, sửa nợ, danh mục và nhận lô từ xa vẫn có thể đọc lại các bảng để kiểm tra toàn vẹn.

Mỗi phiên có một listener head, một tiến trình gửi, gom 3 giây, thử lại sau 3, 6, 12, 24, 48, 96, 192 rồi tối đa 300 giây khi ứng dụng mở. Một lô đã biết phiên bản cần 1 lượt đọc trực tiếp và 2 lượt ghi trong giao dịch. Trên emulator đã kiểm tra cả 20 bản ghi trong một lần commit. Listener, lượt đọc khi kiểm tra quyền, khởi động, kết nối lại, tranh chấp và máy nhận tính riêng. Không đo hóa đơn thực tế. Nhận N lô cần đọc N tài liệu lô sau khi biết phiên bản.

## Đo trên Windows

Dùng flutter test, SQLite FFI, 1.000 giao dịch đầu, thêm 20 giao dịch chi theo thứ tự. Bản cũ đo đến khi hoàn thành ghi và đọc kiểm tra bằng File cục bộ, không dùng SAF. Bản mới có hàng đợi SQLite và chỉ lên lịch sao lưu trong đường ghi. Sau đó đo riêng một lượt mã hóa JSON, ghi và đọc kiểm tra tệp cục bộ. Không tính GPU, widget, mạng, mã hóa AES hoặc thời gian của trình cung cấp tài liệu trên Android.

| Phép đo | Cũ | Mới |
|---|---:|---:|
| Thời gian 20 giao dịch | 1.081 ms | 161 ms |
| Phần tử thứ 11 khi sắp tăng | 53,548 ms | 7,614 ms |
| P95 | 59,199 ms | 10,656 ms |
| Lần lưu theo đợt | 20 | 1 |
| Kích thước nén | 7.109 byte | 367 byte |

Trong lần chạy cuối, bản toàn ví mới là 7.216 byte, ghi tệp riêng 48 ms. ID ngẫu nhiên và tải máy làm số đo biến động. Đây là phép đo một đợt, không đại diện tốc độ khung hình trên điện thoại.

## Kiểm tra và giới hạn

- test/incremental_test.dart kiểm tra 20 lần cập nhật giao diện, hai SQLite độc lập, mở lại sau ngoại tuyến, xác nhận trễ, thay đổi cùng bản ghi, xóa, tách tài khoản, nâng cấp từ v2, gom sao lưu khi xuống nền.
- tool/RotationTest.java dùng cùng SafeCopies với Android. Thử 20 lần trên từng thư mục của ba hồ sơ, bỏ ghi trùng, hỏng bản mới, lỗi khi ghi cả hai vị trí. SAF không bảo đảm thay thế nguyên tử. Ứng dụng xác minh tệp tạm trong cache riêng và bản dự phòng trước khi ghi vào URI chính.
- tool/check-rules.mjs dùng Firestore Emulator, dữ liệu giả và project demo riêng. Không đăng nhập tài khoản thật. Chưa thử trên hai điện thoại, chưa đo SAF hoặc Android Keystore thật, chưa triển khai quy tắc lên máy chủ.
- Khi đổi tài khoản, ví SQLite dùng chung trên máy. Cần bật lại sao lưu cho hồ sơ vừa chuyển. Hàng đợi tự động dừng khi người dùng tắt đồng bộ hoặc đăng xuất. Kiểm tra trạng thái trước khi đăng xuất vì dữ liệu chưa gửi sẽ còn ở SQLite.
- Xem FIREBASE.md và README.md trước khi nâng cấp. Không cài hạ phiên bản sau khi đã nâng SQLite.

