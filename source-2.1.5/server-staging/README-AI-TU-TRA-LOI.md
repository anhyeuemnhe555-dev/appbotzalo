# Bot Zalo 2.2.0: nút AI tự trả lời
Đây là mã nguồn và bộ kiểm thử mô phỏng, chưa triển khai trên VPS, chưa có IPA.
Nút nằm ở Tổng quan. App chỉ hiển thị trạng thái xác nhận từ máy chủ. Không
Nút “AI trực thay bạn” cũ ở Vận hành giám sát bot, không trả lời khách.
đổi lịch 24/24, bộ lọc tin nhắn, lời chào, danh sách từ khóa, cách gửi giá/QR
hoặc xử lý thanh toán. Không tự gửi tin thử khi lưu nút.

## Ghép với máy chủ chính (cần quyền quản trị VPS)
1. Sao lưu mã và cấu hình đang chạy, kiểm tra chế độ hiện tại của đúng bot chính.
2. Manager và tiến trình xử lý tin dùng chung `createSalesControl({file, initialEnabled})`.
   File tuyệt đối nằm trong thư mục trạng thái riêng của dịch vụ (cha không cho
   tài khoản không tin cậy ghi); chỉ manager ghi, worker đọc. Hai bên phải có
   cùng cấu hình ban đầu đang chạy. Không cho VPS tự bật tính năng khi chưa cấu hình.
3. Gắn `createSalesRoute({control, isOwner})` trong manager trước router mặc định.
   Dùng quyền **chủ bot** có sẵn, không dùng quyền admin phụ. Gateway HTTPS
   chỉ cho GET/PUT đúng đường dẫn `/api/sales-auto-reply`, giữ xác thực chủ bot,
   giới hạn body 256 byte, yêu cầu X-Console-Action: 1 với PUT và thời gian chờ hữu hạn.
   Không tạo cổng công khai mới hoặc gửi khóa quản trị vào nhật ký.
4. Tại luồng bán hàng đang chạy: lấy `const revision = control.permit()`
   trước khi xếp lịch; nếu null thì bỏ qua. Giữ mọi điều kiện bán hàng và lời
   chào hiện có. Gọi `control.isCurrent(revision)` ngay trước từng lần gửi,
   sau mọi lần await, kể cả tin bảng giá/QR thuộc luồng tự trả lời. Tắt chỉ dừng
   các lần gửi chưa khởi tạo, không thể thu hồi tin đã chuyển cho Zalo.
   Không đặt kiểm tra này lên lệnh thủ công hay phản hồi ngoài tính năng này.
   Điều kiện bật cũ phải chuyển sang đọc control (thay vì vẫn khóa cố định theo
   biến môi trường); các điều kiện an toàn khác vẫn giữ nguyên.
5. Thử bản sao hoặc nick thử: đọc trạng thái, tắt trong lúc đợi gửi, bật lại,
   rồi nhắn riêng một tin mới nhắc “file”. Kiểm tra người nhận thật sự thấy
   phản hồi; kiểm tra nhóm không nhận và vẫn nhường khi chủ bot đã trả lời.
   Khôi phục trạng thái ban đầu sau bài thử nếu người dùng không yêu cầu đổi.
6. Áp patch trên nền `4bb0cc7346af22d57b2bfa180d98e6fe7dfe9f1c`. Workflow đẩy
   nhánh `tiwen/bot-zalo-2.2.0-ai-replies` tạo IPA chưa ký, không tự phát hành.

Chạy thử: `node --test source-2.1.5/server-staging/sales-auto-reply-control.test.mjs`.
