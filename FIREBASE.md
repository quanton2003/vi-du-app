# Ví Dư và Firestore

## Cấu hình một lần

1. Mở [Firestore của vi-du-ebdc1](https://console.firebase.google.com/project/vi-du-ebdc1/firestore). Nếu chưa có cơ sở dữ liệu, chọn Create database, Standard edition, ID (default), chọn vị trí và Production mode. Nếu đã có (default), dùng lại cơ sở dữ liệu đó.
2. Mở Rules. Với dự án chỉ dành cho Ví Dư, dùng toàn bộ nội dung firestore.rules trong thư mục dự án rồi chọn Publish. Nếu đã có ứng dụng khác, tích hợp riêng khối match /users/{uid}/wallet/{slot} và kiểm tra các quy tắc rộng hơn. Một quy tắc cho phép truy cập chung có thể vô hiệu hóa giới hạn riêng này.
3. Không tạo dữ liệu mẫu. Ứng dụng tạo tài liệu khi người dùng xác nhận. Kiểm tra mức sử dụng trong Usage của Firestore.

## Nâng cấp lên bản 1.6

Xuất bản `firestore.rules` trước khi bật đồng bộ theo lô. Hãy cập nhật các thiết bị cùng dùng một ví trước khi bắt đầu. Sau lần khởi tạo dữ liệu mới, máy cũ không đọc được các lô thay đổi và không được ghi đè mốc đồng bộ. Với ví dùng bản 1.5, hãy xuất tệp dự phòng trên từng máy và xác nhận bản gốc ở một máy. Những máy còn lại chọn nhận bản trên đám mây. Nếu không chắc bản nào mới hơn, giữ nguyên cả hai và so sánh trước khi thay thế.

## Sử dụng

- Vào Cài đặt → Tài khoản và đồng bộ → Đăng nhập bằng Google. Kiểm tra đúng email trước khi gửi dữ liệu. Đăng nhập không tự bật đồng bộ lần đầu.
- Trên máy có dữ liệu gốc, chọn Sao lưu ngay để lưu một bản riêng. Chọn Dùng bản trên máy để đưa ví lên và bật đồng bộ.
- Trên máy mới, đăng nhập cùng tài khoản và chọn Dùng bản trên đám mây. Nếu chỉ có bản sao thủ công, chọn Khôi phục bản sao lưu. Xem số giao dịch và khoản nợ trước khi xác nhận.
- Các bản ghi độc lập tự ghép. Với hai sửa đổi khác nhau trên cùng bản ghi, hãy xuất tệp trên từng máy trước khi chọn bản cần giữ. Xóa được ưu tiên hơn chỉnh sửa cũ. Bản đồng bộ trước đó có thể khôi phục. Trên máy có mục Quay lại trước khi khôi phục.
- Có thể tắt đồng bộ hoặc đăng xuất. Đăng xuất giữ nguyên SQLite, tiện ích và dữ liệu trên đám mây. Ví cục bộ không tách theo người dùng. Tránh dùng tài khoản khác để tải lên ví của người trước.
- Thay đổi khi ngoại tuyến được lưu trong SQLite. Mở ứng dụng khi có mạng để đồng bộ lại. Không có dịch vụ đồng bộ chạy liên tục. Dùng Đồng bộ ngay nếu cần kiểm tra trạng thái. Sau khi khôi phục bản thủ công, cần bật lại đồng bộ nếu muốn.

## Phạm vi và kiểm thử

Firestore lưu bản gốc tại `users/{uid}/wallet/current`, điểm đồng bộ tại `wallet/head`, lô thay đổi bất biến tại `wallet/head/log/{epoch}_{revision}` và bản thủ công tại `wallet/backup`. Bản `previous` lưu trạng thái trước khi đặt lại mốc. Khi đã có các lô thay đổi, chức năng khôi phục phiên bản trước chỉ phát lại đến phiên bản liền trước. Ghi giao dịch thông thường không gửi bản đầy đủ. Khởi tạo, sao lưu riêng, mở ví trên máy mới và đặt lại mốc cần đọc hoặc ghi toàn ví. Giới hạn mỗi bản hoặc lô là 900.000 byte sau nén và 16.000.000 byte trước nén. Nhật ký tăng theo số lô và hiện không tự dọn. Theo dõi dung lượng trên Firebase Console. Gzip và SHA-256 không mã hóa đầu cuối.

Máy chỉ nghe tài liệu head khi đồng bộ đang bật và ứng dụng ở tiền cảnh. Mỗi lô mới đọc phiên bản trong giao dịch, ghi tài liệu lô và head cùng lúc. Thiết bị nhận chỉ tải các lô còn thiếu. Lượt đọc do listener, kiểm tra quyền, kết nối lại và tranh chấp được tính riêng.

Kiểm thử quy tắc bằng Firestore Emulator với project demo-vi-du, host 127.0.0.1, port 18773 và tệp firestore.rules. Chạy node tool/check-rules.mjs. Script chỉ trỏ đến máy cục bộ. Trước khi phát hành, kiểm tra đăng nhập thật, tải lên, nhận trên máy thứ hai và phục hồi bằng ví thử riêng có sự đồng ý của người sở hữu.
