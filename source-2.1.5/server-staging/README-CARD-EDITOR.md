# Bot Zalo 2.2.1 (build 53): sửa mô tả và chữ trên thẻ

Bản ứng viên, chưa cài lên VPS. Chưa ký, chưa build hoặc thử trên iPhone thật ở
môi trường Linux. Phần máy chủ mẫu vượt 5 kiểm thử Node.

## iPhone

- Mở **Lệnh → chọn lệnh**. Nếu máy chủ hỗ trợ mô tả menu, chỉnh ngay trong
  cửa sổ lệnh hoặc vuốt sang phải như trước. Những lệnh có trường chữ trong
  thẻ đã đăng ký hiện mục **Chữ trong thẻ HTML**. Chọn **Xong → Lưu lên máy chủ**.
- Máy chủ không hỗ trợ trường nào thì app không cho sửa giả. Với .onall và
  .blockspam, trường chữ không thực thi hoặc bật/tắt chức năng nhóm.
- Mặc định lệnh mới trong danh mục server không cần bản app mới nếu nó dùng
  trường văn bản tương thích. Một kiểu công cụ chỉnh mới, bố cục, hoặc thẻ
  chưa nối trình render vẫn cần triển khai thật; app không tạo lại các thẻ
  chỉ bằng đổi metadata.
- .bakhi: tên và dòng điểm trong thẻ editable qua trường server; {ten} và
  {diem} là biến do bot cấp. Sáu nhận xét theo mức, sừng, ảnh, điểm thật và
  tin nhắn đi kèm vẫn dùng cách lưu cũ.

## GitHub

Dựa trên bản 2.2.0. Đặt ios/{CommandStudio.swift,BotAdmin.swift,project.yml}
vào source-2.1.5/ios; đặt workflow đúng thư mục .github/workflows. Đẩy vào
tiwen/bot-zalo-2.2.1-card-editor, không đổi nhánh chính. Workflow tạo unsigned IPA
chỉ sau khi xcodebuild và kiểm tra version/build thành công.

## Máy chủ: nối trên phiên bản thực tế

- server/ là mã tham khảo có kiểm thử, không chép đè router hoặc store VPS
  nguyên thư mục. Dùng store /api/commands hiện có và giữ revision, dữ liệu cũ,
  đường xử lý menuDescriptions, auth, điều kiện chỉ lệnh đang nạp mới sửa được,
  và hồi đáp bản cấu hình có xác nhận. Bản store tham khảo không tái tạo route
  menuDescriptions vì source live 2.1.7+ chưa có ở đây.
- commandTextCatalog cũ vẫn hợp lệ. Mỗi trường có id, label, standard, variables;
  với chữ in thẻ khai báo thêm surface:"card", limit (1..400 UTF-16), và
  multiline:true khi có hỗ trợ. Lưu giá trị trong builtins[commandKey].texts[id].
  Không gửi metadata trong POST, chỉ gửi giá trị. Giá trị rỗng trở về mặc định.
- Mỗi trình render phải tự đăng ký các trường đã được triển khai. Chỉ công bố
  commandTextCatalog cho render thực sự dùng được. Ví dụ .bakhi đã đấu nối đọc
  dữ liệu đã xác thực từ store, thay {ten} và {diem} trong text rồi escape SVG.
  Không đưa HTML/CSS/JavaScript nhập từ app vào bước dựng thẻ.
- Windows/iOS bản cũ sẽ bỏ qua metadata mới. Lệnh tương thích mới trong danh mục
  legacy/group vẫn tới qua legacyCommands/groupCommands; nếu đăng ký kiểu
  server-* mới, xuất serverCommands với {key,name,detail} và chỉ chấp nhận ghi
  key đã đăng ký ở server. Bắt buộc ghép chung registry cho validator, danh mục
  và trình render. Không dùng chuỗi name/detail từ app để mở thêm lệnh.
- Các lệnh chưa có thiết kế HTML/metadata như thẻ phụ trợ hay video không có chữ
  in thẻ mới; vẫn giữ chức năng sửa mô tả và nội dung trả lời tương ứng.

Chạy thử: node --test server/card-editor.test.mjs
Kiểm tra thiết bị: chạy workflow macOS để xác nhận build; sau đó dùng bản ký
hợp lệ và kết nối máy chủ thử, chỉnh .bakhi, đổi điểm mẫu, lưu, tải lại; xác
nhận chữ đã lưu lên đúng thẻ Zalo. Thử một lệnh mới đã có renderer và schema
bằng cùng bản IPA, không cần rebuild.
