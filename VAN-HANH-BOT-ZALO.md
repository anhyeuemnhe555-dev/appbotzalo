# Vận hành Bot CriperLegend 🧩
## Bàn giao cho người tiếp tục
Đọc file này cùng ZIP source `AppBotZalo-v2.0-LiquidGlass.zip`. Repo: `anhyeuemnhe555-dev/appbotzalo`, nhánh `main`. Dự án gồm app quản trị iPhone, bảng web Node.js và các mô-đun bot dùng với bộ kết nối Zalo có sẵn. ZIP không chứa phiên, cookie, token, dữ liệu khách, khóa quản trị, hay mật khẩu VPS. Nó không tự đăng nhập Zalo khi giải nén. Không gửi các bí mật đó vào chat, GitHub hay bản bàn giao. Người vận hành phải kiểm tra bản đang chạy thật, đừng suy ra từ số phiên bản IPA.

## Cách dùng hằng ngày
- Trong app iPhone: **Tổng quan** kết nối URL HTTPS quản trị và khóa dành riêng cho iPhone. **Vận hành** để khởi động/tạm dừng. **Lệnh** tạo lệnh, chỉnh nội dung có dấu, chọn ảnh, xem thử, bật rồi lưu.
- Trên web quản trị riêng: `/commands` xem và sửa cùng danh sách lệnh. `/donhayff` có bảng độ nhạy riêng, nhập tên máy, chọn thang và kéo thanh. Không công khai dashboard hoặc cho phép endpoint quản trị nặc danh.
- Thử lệnh trong **chat riêng**. `!menu` gửi một ảnh ngang 16:9, tên bot lớn, tên lệnh trong ô màu, chỉ kê các lệnh thực sự bật. `!ping` kiểm tra tiến trình nếu có trong menu. Chủ bot trả lời trực tiếp một ảnh rồi gõ `!icon` nếu lệnh này đã bật. Bot phân biệt lệnh của chủ theo ID đã xác minh, không theo tên hiển thị.
- `.nhac Nàng thơ` gửi **link tìm** Spotify và SoundCloud; không phát bên trong Zalo hoặc tải lại nhạc.
- `.donhayff iPhone 13 Pro Max` gửi sáu mục: nhìn xung quanh, hồng tâm, 2x, 4x, súng ngắm, camera tự do; có nút bắn 30–45%. Nếu game dùng thang 200, ví dụ `.donhayff iPhone 13 Pro Max | 200 | ổn định`. Bot in tên máy người dùng nhập, không dò phần cứng. Đây là mốc thử để chỉnh tay, không tự đổi game.
- Nếu trang web đã lưu lệnh mà app chưa hiện, mở lại tab **Lệnh** hoặc bấm **Tải lại**. Nếu bot im lặng, kiểm tra nó có đang chạy, dùng đúng phiên, lệnh thực sự bật và bạn đang nhắn đúng phạm vi. Đừng quét QR lại nếu phiên còn hợp lệ.
- AI chọn mẫu độ nhạy khác AI vận hành và AI trả lời khách. AI độ nhạy tùy chọn, chỉ gửi nhóm thiết bị chung, có mẫu dự phòng. AI khách chỉ qua thử mô phỏng, không tự bật. Không đưa tin nhắn khách/QR chuyển khoản vào mô hình nếu chưa xác định phạm vi và dữ liệu được phép.

## Mã nằm ở đâu
| Tệp | Vai trò |
|---|---|
| `ios/BotAdmin.swift`, `ios/CommandStudio.swift` | App iPhone và tab quản lý lệnh |
| `console/manager.mjs`, `console/command-store.mjs` | API có xác thực và lưu danh sách lệnh riêng |
| `console/public/commands.html` | Trang chỉnh lệnh web |
| `console/public/sensitivity.html` + CSS/JS | Trang chỉnh độ nhạy riêng |
| `console/command-menu.mjs` | Tạo SVG menu ngang và link nhạc |
| `console/zalo-bridge.mjs`, `console/command-runtime.mjs` | Nhận lệnh từ bộ kết nối Zalo, kiểm tra phạm vi và gửi câu trả lời |
| `console/sensitivity.mjs`, `console/ff-ai-advisor.mjs` | Mẫu độ nhạy, giới hạn đầu vào, AI tùy chọn |
| `console/customer-ai.mjs` | Chính sách trả lời khách thử nghiệm; chưa kết nối gửi thật |

## Build và kiểm thử
1. Giải nén bản mới vào thư mục riêng. Chạy Node.js 22+ từ thư mục gốc:
   ```sh
   cd console
   node smoke.mjs
   node send-guard.test.mjs
   node reply-rules.test.mjs
   node reply-handler.test.mjs
   node command-studio.test.mjs
   node customer-ai.test.mjs
   node sensitivity.test.mjs
   DEMO=1 node manager.mjs
   ```
   Sau đó mở `http://127.0.0.1:8040/commands` và `/donhayff` trên cùng máy. **Demo chỉ chạy nội bộ**, không mở cổng ra Internet.
2. Trên GitHub, giữ ZIP đúng tên tại gốc; workflow ở `.github/workflows/build-ios-v2-0.yml`. Khi thay ZIP sẽ tạo lượt chạy mới. Nếu cần chạy tay, mở **Actions → Build Bot Zalo IPA 2.0 → Run workflow → main**. Mở đúng lượt theo commit, đợi job xanh rồi kiểm phần **Artifacts**; tải `BotZaloAdmin-2.0-unsigned`. Ký IPA bằng quy trình của bạn rồi mới cài.
3. Bản 2.0 build #1 là bản trước menu ngang. Gói có menu ngang dùng **CFBundleVersion 7**; đối chiếu commit và số build để tránh cài nhầm.
4. APK/IPA build thành công không chứng minh VPS đã đổi phiên bản. Các bài thử tự động không gửi tin Zalo thật.

## Triển khai VPS và quay lui
1. Ghi lại bản/commit đang chạy. Sao lưu mã và cấu hình riêng trên VPS, quyền chỉ dành cho quản trị. **Không** thay trạng thái, khóa quản trị, phiên Zalo, QR, ổ lưu dữ liệu hoặc gateway chỉ để cập nhật UI.
2. Thử console mới trên loopback với cổng khác. Xác minh trang `/commands`, `/donhayff`, **từ chối truy cập nặc danh**, và API `GET/POST /api/commands` với khóa thử. POST cần `X-Console-Action: 1`, giới hạn JSON 768 KiB, không tự động vượt giới hạn tải ảnh.
3. Dùng chung tệp `BOT_COMMANDS_FILE` giữa manager và tiến trình Zalo. Manager được ghi thư mục, bot chỉ đọc. Lệnh mới mặc định tắt. Nếu app kết nối qua gateway riêng, chỉ thêm đúng hai phương thức của `/api/commands` vào danh sách cho phép; không mở proxy chung. Không đưa trang HTML quản trị ra cổng công cộng.
4. Ghép `createZalo20Bridge({sharp,builtinsFor})` vào **một** listener Zalo đã xác thực: chạy `if (await bridge(api, message)) return;` trước handler cũ. `builtinsFor` chỉ kê lệnh có handler mà tài khoản đó được dùng. Không chạy song song hai listener cùng phản hồi một tin. Duy trì giới hạn nhịp và xem các lệnh nhóm là phạm vi riêng.
5. Nếu chủ muốn AI độ nhạy, đặt `FF_AI_ACCOUNT` và `FF_AI_TOKEN` trên VPS ở môi trường riêng cho runtime. Nếu chưa cấu hình, lệnh vẫn trả bằng mẫu mặc định. Không sao chép khóa thật vào repo.
6. Chuyển bản khi được phép, từng dịch vụ một. Kiểm manager còn hoạt động, app kết nối lại, bot chỉ có một tiến trình, chat thử riêng nhận đúng một ảnh menu và trả một bảng độ nhạy. Nếu có lỗi, quay lại mã/cấu hình dự phòng và kiểm tra lại; không xóa phiên hiện có.
7. Khi bàn giao bản sau, đính kèm **ZIP source đầy đủ của bản vừa đổi và file MD này**, sửa mục trạng thái, ghi kết quả build/kiểm thử và ghi riêng việc có hay chưa triển khai VPS.

**Trạng thái lúc bàn giao:** Menu ngang, trang HTML và lệnh độ nhạy đã thêm vào source và thử bằng dữ liệu mô phỏng. Việc tải GitHub, trạng thái IPA mới và bản chạy VPS cần đối chiếu với commit/Actions; tài liệu không chứng nhận đã cài lên VPS.

## Bổ sung ở build 8
Trong tab Lệnh, bấm !menu, .nhac hoặc !icon để mở trang chỉnh riêng, rồi Lưu. Menu đổi được chữ kèm theo hoặc gửi danh sách dạng văn bản. Nhạc đổi lời nhắn và bật/tắt từng nguồn. Icon đổi lời nhắn hướng dẫn và chú thích cho ảnh được tạo. Phần Tin nhắn tự động dẫn tới màn cấu hình trả lời khách. App đời cũ chỉ hiện ba dòng hướng dẫn, không thể mở editor của lệnh có sẵn.

## Bổ sung ở build 9
- Chủ bot gõ .addbot ngay trong nhóm đã có tài khoản bot. Chỉ sau đó mới gọi được .menu/.ping nhóm. .removebot hủy đăng ký. Không tự tham gia nhóm, không bật trả lời khách trong nhóm, không xóa tin/kick. Chỉ tài khoản chủ đã xác thực được đăng ký và gọi lệnh nhóm.
- Mô-đun cho VPS: console/group-registration.mjs. Gắn nó vào listener đã có, trước bridge chat riêng, cùng owner ID đã xác minh. Tệp đăng ký nhóm phải lưu bền vững và chỉ tài khoản chạy bot được đọc/ghi.
- Lưu không đổi không làm đổi phiên bản; khi có cập nhật đồng thời, app ghép thay đổi thuộc các lệnh khác nhau. Nếu cùng một lệnh bị sửa cả hai phía, app giữ bản nháp và báo, không tự ghi đè.

## Build 10: .mute và danh sách lệnh nhóm tự cập nhật
- Trong nhóm đã đăng ký bằng `.addbot`, chủ bot gõ `.mute`, rồi trong 60 giây gửi **duy nhất một tag @ thật**. Không gõ tên thường, không @all, không đưa thêm nội dung. Lệnh không áp dụng ngoài nhóm, không cho thành viên thường thực hiện, không dùng lệnh kick/chặn khỏi nhóm hoặc đổi quyền toàn nhóm.
- **Phiên bản kết nối hiện tại chưa có thao tác cấm chat riêng từng người đã xác minh.** Bot tiếp nhận lệnh nhưng báo chưa cấm chat. Không dùng `addGroupBlockedMember` (chặn khỏi nhóm), `lockSendMsg` (đổi quyền cả nhóm) hay `setMute` (tắt thông báo) thay cho cấm chat riêng.
- Điểm nối `muteMember({api,group,uid})` chỉ dành cho bộ kết nối thực sự hỗ trợ cấm chat riêng, kiểm tra quyền quản trị và tư cách thành viên, rồi xác minh trạng thái trên Zalo trước khi trả về đúng `true`. Khi được xác minh, bot chỉ tag đúng người trong câu báo trung tính. Không bật API chưa xác minh.
- Danh mục nhóm lấy từ `group-command-catalog.mjs`; menu nhóm và `GET /api/commands` dùng cùng danh mục. App build 10 đồng bộ khi mở tab Lệnh và mỗi 30 giây lúc đang xem tab, không thay bản nháp. Máy chủ phải trả trường `groupCommands` của build 10; gateway cũ cần cho trường này đi qua, không đổi cơ chế xác thực.
- Bản mã nguồn đầy đủ bật bridge nhóm khi đặt `BOT_GROUPS_FILE` trỏ đến tệp JSON riêng, có thư mục tồn tại và bot được quyền ghi. **Đặt cả `OWNER_ZALO_ID` theo tài khoản chủ đã xác minh**, đừng đưa ID và thông tin phiên thật vào gói. Gắn duy nhất một listener. Mặc định không có adapter cấm chat riêng.
- Thử tại máy phát triển: trong `command-studio` hoặc `console`, chạy `node command-studio.test.mjs`. Bài thử kiểm quyền chủ/nhóm, tag thật, hết hạn, tin trùng, kết quả có/không được xác nhận và trường hợp kết nối chưa hỗ trợ. Bài thử không gửi tin hay đổi quyền trên Zalo thật.

## Build 11: !icon với ảnh trích dẫn và .nhac dạng thoại
- Trả lời ngay trên ảnh trong chat riêng và gõ `!icon` bằng tài khoản chủ. Bot đọc dữ liệu đính kèm từ nhiều trường của trích dẫn, hoặc khớp chính xác ID ảnh đã thấy và cùng cuộc trò chuyện/cùng người gửi trong 10 phút. Không lấy đại ảnh trước đó. Khi Zalo gửi trích dẫn mà không kèm dữ liệu, bot báo rõ; gửi lại ảnh mới rồi trả lời ảnh đó.
- Bot chỉ tải ảnh HTTPS từ CDN Zalo `zadn.vn`, không theo chuyển hướng. Kiểm tra định dạng ảnh JPEG/PNG/WebP và giới hạn dung lượng trước khi tạo PNG 512 × 512. Không lưu nội dung hội thoại vào đĩa.
- `.nhac <tên bài>` gửi **tin nhắn thoại thật**, gọi `api.sendVoice`, không gửi link tìm kiếm hay tự lấy âm thanh từ Spotify/SoundCloud. Thiếu bài thì báo chưa có. Cần tệp AAC/M4A có quyền chia sẻ từ kho HTTPS của bạn mà máy chủ và người nhận Zalo truy cập được. Host kho không phải cổng quản trị.
- Trên máy chạy bot, đặt `BOT_VOICE_MUSIC_ORIGIN=https://ten-mien-kho-am-thanh` và `BOT_VOICE_MUSIC_FILE=/duong-dan-rieng/music.json`. Tệp JSON ánh xạ tên bài sang URL đúng origin, ví dụ `{"Nhạc của tôi":"https://ten-mien-kho-am-thanh/audio/ban-thu.m4a"}`. Tệp không được chuyển hướng. Lệnh so tên có/không dấu; tên trùng sau khi bỏ dấu không tự chọn.
- Nếu dùng bản triển khai VPS cũ, giữ listener nhóm và quyền ghi cũ. Đưa thư mục console mới vào cùng vị trí, gọi `createZalo20Bridge` **trước** handler cũ và chỉ một lần cho mỗi tin; bridge mới tự xử lý `!icon` trong chat riêng. Bật nhật ký lỗi không kèm URL riêng tư. Không bỏ bảo vệ API của app.
- Bài thử tự động dùng ảnh/cổng giả và adapter Zalo mô phỏng, không gửi nhạc thật. Việc phát âm thanh trên iPhone và trích dẫn ảnh trong Zalo thật cần thử sau triển khai. Tab Lệnh vẫn đọc danh mục từ VPS.
