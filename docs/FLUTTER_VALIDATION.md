# Validation nền tảng Flutter

Baseline chuyển đổi: `c4422a9`, nhánh `feat/flutter-foundation`. Kiểm tra ngày 14/11/2026 bằng Flutter 3.50.0 stable / Dart 3.14.0; không kế thừa trạng thái đạt từ Expo.

Bảng đầu ghi kết quả tại mốc chuyển đổi. Kết quả UX/UI và kết nối staging mới hơn nằm ở phần tiếp theo.

| Kiểm tra | Trạng thái | Bằng chứng/ghi chú |
| --- | --- | --- |
| SDK | Đã xác minh | SDK cục bộ `E:\tools\flutter`: Flutter 3.50.0 stable / Dart 3.14.0 |
| Dependency | Đạt | `flutter pub get`; dependency được khóa trong `pubspec.lock` |
| Dart format | Đạt | `dart format --output=none --set-exit-if-changed lib test` |
| Static analysis | Đạt | `flutter analyze`: No issues found |
| Unit/widget tests | Đạt | 16 tests: 10 auth/API/storage, 4 dashboard model, 2 widget flows; HTTP mock, không truy cập DB |
| Web release build | Đạt | `flutter build web --release --dart-define=API_BASE_URL=http://localhost:5080`; Wasm dry run cũng đạt |
| Android debug APK | Kiểm tra bắt buộc tại CI của PR | Local chưa có Android SDK/JDK; xem job Validate and build và artifact android-debug-apk; không suy từ web build |
| iOS build | Chưa xác minh | Cần macOS/Xcode và cấu hình phù hợp |
| Browser UI smoke test | Đạt với fixture API | Chrome 375×812 và 812×375: login 401/success, dashboard 503/retry, profile/logout; không tràn ngang, browser storage không chứa token |
| Native runtime và secure storage | Chưa xác minh | Cần emulator/thiết bị mục tiêu |
| Backend/database thật | Chưa xác minh | Không suy kết quả từ mock, widget test hoặc build |

## UX/UI và backend staging — 14/11/2026

Nhánh `feat/mobile-workspace-ux`, baseline `def7e53`. Giữ nguyên hai tab Tổng quan/Tài khoản và các endpoint hiện có; không thêm thao tác project/task. Dùng skill `chrome-devtools` và `ui-ux-pro-max` để audit, kiểm tra trên Chrome bằng DevTools MCP.

- Đăng nhập: bỏ nhãn lặp, rút gọn phần giới thiệu, giữ autofill/validation/hiện mật khẩu và thông báo đang đăng nhập.
- Tổng quan: thu gọn header, gom số liệu cùng chiều cao, giữ cảnh báo quá hạn bằng chữ và màu; phần đồ án/tiến độ/hạn xuất hiện sớm hơn. Thêm nút làm mới 48dp có nhãn, khóa khi đang tải, giữ pull-to-refresh.
- Tài khoản: thông tin gọn hơn; giữ logout, trạng thái đang xử lý và lỗi. Hai tab có màu icon/nhãn nhất quán.
- Bố cục nội dung tối đa 680dp, chữ dài được xuống dòng; số liệu chuyển thành hàng dọc khi chữ lớn hoặc màn hẹp. Không thêm dependency; `pubspec.lock` được tạo lại đầy đủ bằng SDK đã chốt thay cho lockfile JSON thiếu dependency cũ.

| Kiểm tra lượt UX | Kết quả |
| --- | --- |
| Format / analyze | Đạt; không có issue |
| Unit/widget tests | 16 tests đạt. Mở rộng flow test để kiểm tra làm mới lỗi vẫn giữ dữ liệu, khóa nút khi đang tải, retry, màn 320×667 với text scale 200%, tài khoản và logout landscape |
| Web release | Đạt với `--dart-define-from-file=config/local.json` trỏ tới staging; Wasm dry run đạt |
| Chrome DevTools | Xem trực tiếp login, dashboard, tài khoản ở 390×844, 375×667 và 812×375; login/dashboard desktop 1366×768. Không thấy tràn nội dung trong các màn đã xem |
| API staging thật | `POST /auth/login` 200, `GET /auth/me` 200, `GET /dashboards/student` 200; dữ liệu qua API, không truy cập DB trực tiếp |
| Mất mạng / retry | DevTools Offline: thông báo lỗi kết nối và dữ liệu cũ vẫn còn; online + Thử lại gọi dashboard 200 |
| Console | Luồng online đã kiểm tra không có error/warning; giả lập Offline tạo lỗi network dự kiến |

API origin dùng khi kiểm tra: `https://api-staging.khaidz.com`, web origin `http://localhost:5173`; cấu hình công khai có tại `config/staging.json`. Không lưu tài khoản, token hoặc screenshot có thông tin cá nhân vào repo.

Kết quả backend ở trên xác nhận các endpoint phục vụ dữ liệu thật cho tài khoản thử nghiệm được phép dùng; chưa xác minh tính đúng đắn toàn bộ dữ liệu DB, native runtime, iOS hoặc bản phát hành store. Android debug APK được build bởi CI của PR; APK mặc định CI vẫn dùng API emulator, không dùng làm bằng chứng kết nối staging.

## Mốc tích hợp

- Login đúng/sai và `/auth/me` bằng tài khoản thử nghiệm của môi trường được phép dùng.
- Dashboard đúng sinh viên/team/project; trạng thái chưa có team/project và bị từ chối quyền.
- Access token hết hạn, refresh đồng thời, mở lại native app và refresh token không hợp lệ.
- Logout online/offline; response đến muộn không khôi phục tài khoản đã đăng xuất.
- Safe area, bàn phím, text scale, màn hình nhỏ, mạng chậm/lỗi và thử lại trên thiết bị.

Không ghi mật khẩu/token hoặc dữ liệu cá nhân vào bằng chứng. Debug APK dành cho kiểm thử; signing/store release chưa được xác minh.

Widget test kiểm tra màn hình 375×667 với text scale 180%; đã sửa tràn nút đăng nhập được phát hiện bởi test. Luồng widget còn kiểm tra đăng nhập → lỗi dashboard/thử lại → tài khoản → landscape → đăng xuất.

Review độc lập đã kiểm tra auth races/storage, lifecycle dashboard, quyền, Android permissions/backup/debug HTTP, iOS keychain entitlement linkage và cấu hình CI. iOS/runtime native vẫn cần kiểm thử riêng.

## MVP sinh viên 0.2.0 — 16/11/2026

Baseline `f6f3c54`, nhánh `feat/mobile-student-mvp`. Contract đối chiếu BE develop `9eedf9a` và staging; phạm vi chi tiết tại [MOBILE_MVP.md](MOBILE_MVP.md). Dùng Flutter 3.50.0/Dart 3.14.0; thêm plugin chính thức `url_launcher` 6.3.3, giữ lockfile do SDK tạo.

| Kiểm tra | Kết quả |
| --- | --- |
| Format / analyze | Đạt; không có issue |
| Unit/widget | 25 tests đạt: auth/API/storage, model, các flow cũ và workspace mới |
| Task mutation | HTTP mock: capability/version khớp, 409 tải authority mới, bắt buộc lý do BLOCKED, khóa gửi lặp, 503 giữ dữ liệu cũ, 403 xóa nội dung, logout hủy route chi tiết |
| Inbox/invitation | HTTP mock: phân trang, PATCH read, POST read-all, đúng người nhận/PENDING, xác nhận nhận lời mời, không gửi lặp |
| Lịch/báo cáo | HTTP mock: RSVP dùng token người tham gia thay token meeting; đọc báo cáo dài và feedback trên 320×667, text scale 200% |
| Lifecycle/accessibility | Response và callback đến sau logout/dispose không phục hồi màn cũ hoặc gọi setState trên page đã hủy; kiểm tra semantic action của hàng mở lịch và nhãn feedback có thể đọc |
| Backend thật | Các API đọc project, team, milestone/progress, task/list/detail/history/capability, notification, invitation, meeting/collaboration và danh sách report trả 200. Không truy cập DB trực tiếp |
| Ghi dữ liệu staging | Chưa nghiệm thu mutation trên bộ dữ liệu học vụ thử riêng; không lấy mock làm bằng chứng ghi DB thật |
| Android/iOS runtime | Chưa xác minh: máy hiện không có Android SDK/emulator; iOS cần macOS/Xcode |

Đã sửa các lỗi được test/audit bắt: ListTile bị lớp nền che hiệu ứng bấm; ExpansionTile dùng chung storage key với vị trí cuộn; brand đăng nhập tràn ở 320px/text 200%; hàng danh sách và nội dung dài thiếu nhãn semantics rõ ràng. Không thêm dữ liệu giả vào bản app.

CI hiện build web release và `android-staging-debug-apk` với `config/staging.json`, không còn dùng API emulator cho artifact mới. Artifact giữ 7 ngày; build không thay thế nghiệm thu thiết bị/signing/store release. Không ghi credential, bearer token hoặc ảnh có thông tin cá nhân vào repo.

## Chat/call/AI 0.3.0 — 16/11/2026

Nhánh `feat/mobile-chat-call-ai`, baseline `797c022`; đối chiếu BE develop `9eedf9a`. Ưu tiên đồng bộ tính năng theo yêu cầu người dùng; không chờ toàn bộ ma trận nghiệm thu native để mở phạm vi.

- Flutter 3.50.0 / Dart 3.14.0; lockfile sinh bởi SDK; LiveKit 2.13.2, File Picker 13.3.3, UUID 4.6.0.
- Format/analyze đạt. 28 tests đạt, gồm hồi quy 25 tests và kiểm tra multipart replay qua refresh, binary download, ID/sequence chat 64-bit, join credential hết hạn/URL không an toàn/capability.
- Web release staging build đạt, Wasm dry run đạt. Android debug APK phải qua job CI trước merge; iOS và runtime camera/mic trên thiết bị chưa xác minh.
- API staging thật: login/dashboard 200; chat conversations 200 (rỗng), recipients 200, upload policy 200; lịch sử assistant và AI run 200 (rỗng); digest/rủi ro và workflow NEXT_STEPS 200. Kết quả chưa công bố trả 404.
- Tài khoản thử hiện chỉ có lịch họp COMPLETED. Chưa gọi join/start/end phòng thật, chưa gửi tin nhắn cho người khác và chưa dùng các kết quả đọc làm bằng chứng cho media hai máy hoặc ghi DB của tính năng mới.
- Chrome DevTools 375×667: login → danh sách chat/người nhận → AI digest → hỏi AI. POST tạo hội thoại/ask và GET đọc lại hội thoại đều 200; hội thoại đã lưu trên BE. Mô hình trả FALLBACK/tạm không khả dụng, app hiển thị đúng nội dung và giới hạn BE trả về; không khẳng định chất lượng sinh nội dung AI. Console không có warning/error trong các luồng đã xem.
- Sửa ánh xạ evidence dùng ID có tiền tố TASK-/MS-/PR-/MTG- đúng contract BE để mở màn có kiểm tra quyền; nguồn không được hỗ trợ giữ dạng tham chiếu đọc.

Không có Android SDK/emulator tại máy Windows này; iOS cần macOS/Xcode. External push, SignalR và screenshare/recording chưa được triển khai. Phạm vi và các endpoint ở [MOBILE_COLLABORATION.md](MOBILE_COLLABORATION.md).

## Soạn công việc và công cụ AI 0.4.0 — 16/11/2026

Baseline `0018acf`, nhánh `feat/mobile-task-authoring`; contract BE `9eedf9a`, không đổi dependency hoặc native permission.

- Tạo task theo `create_task`; yêu cầu mốc trong đồ án, ngành thuộc frozen registration snapshot/major requirements; công việc liên ngành cần một ngành chính. Chọn người phụ trách từ thành viên BE, gửi deadline UTC.
- Sửa nội dung/deadline theo `update_task`, phân công riêng theo `assign_task`; đọc lại capability trước khi ghi. Giữ parentTaskId, không đưa assignee/discipline vào PUT nội dung. 409 khóa lưu đến khi tải authority mới, giữ bản đang soạn để đối chiếu; create không rõ kết quả không tự gửi lại.
- Danh sách chuyển được giữa việc của tôi/toàn đồ án; tạo thành công quay về danh sách toàn đồ án để không làm mất dấu task mới chưa phân công cho mình.
- AI có PROGRESS/TASK; PROGRESS dùng dữ liệu BE, bản nháp TASK mở trình soạn có kiểm tra quyền và kiểm tra thủ công trước khi tạo. Mode học vụ không gửi công cụ chỉ dùng cho đồ án.
- Format/analyze đạt; 32 tests đạt. Kiểm tra mới gồm phạm vi ngành đã xác minh, bản nháp cần ngành chính, payload UTC/phân công, conflict giữ draft và parentTaskId, không ghi đè phân công, công cụ PROGRESS đọc lại hội thoại đã lưu. Các flow auth/chat/call/workspace cũ vẫn đạt.
- API staging thật: login/dashboard/project capability/major requirements 200. Test account `create_task=false`; không thực hiện ghi task bằng tài khoản không có quyền. Project có frozen interdisciplinary scope, requirements rỗng được đối chiếu với frozen scope như web/BE.
- POST assistant với `toolMode=PROGRESS` trả 200, `generationStatus=COMPLETED`, `answerType=GROUNDED` và evidence thật. Đây là công cụ dữ liệu hệ thống, không phải bằng chứng mô hình hỏi tự do đã phục hồi; chưa đổi cấu hình provider BE.

Web release staging và APK được kiểm tra tại CI của PR trước merge. Kết quả native/runtime/iOS còn theo dõi riêng; không gửi tin nhắn cho người khác để kiểm tra task.

## Redesign UX 0.5.0 — 17/11/2026

Baseline `7fd7b11`, nhánh `feat/mobile-ux-redesign`. Các agent phân công riêng và review chéo; phạm vi/evidence tại [MOBILE_UX_REVIEW.md](MOBILE_UX_REVIEW.md), hướng thiết kế tại [MOBILE_UX_DESIGN.md](MOBILE_UX_DESIGN.md).

- Format/analyze đạt; full suite35 tests đạt. Giữ hồi quy auth/API/concurrency/permissions; bổ sung rail48dp ở320dp/200%, bàn phím, swipe/tap và giữ trạng thái tab, unfocus khi đổi tab, reduced motion, AI landscape với keyboard, dashboard403/retry và RSVP chỉ gửi sau lựa chọn.
- Chrome DevTools đọc trực tiếp giao diện375×812,320×667; dùng API fixture riêng để xem task quản lý, AI/chat, form và các trạng thái lỗi/rỗng/mất quyền. Không đưa fixture hoặc credential vào code/runtime staging. Chạy thử giao diện không thay bằng chứng DB/media/native.
- Build web release và Wasm dry run được chạy bằng SDK chốt; final web/APK được CI kiểm tra trước merge. Không thêm package/native permission. iOS và nghiệm thu vật lý vẫn chưa xác minh.

## Bản vá tương tác 0.5.1 — 17/11/2026

Baseline `1476232`, nhánh `fix/mobile-interaction-polish`; cùng ba agent triển khai/review theo phạm vi riêng. Chi tiết tái hiện và sửa lỗi ở phần follow-up của [báo cáo UX](MOBILE_UX_REVIEW.md).

- Full suite **46 tests đạt**: thêm11 hồi quy cho system Back AI/chat, bản soạn chỉ có context, gửi đang chờ, sheet/chat edit màn ngang, giữ draft task, xóa query task lỗi giữ milestone scope, inbox403 phục hồi category, phân trang sau khi mất dòng và video poll đến muộn. Các request ghi trong test đều đi qua MockClient; không phải mutation trên BE thật.
- Không đổi auth/API contract, dependency, native permission hoặc provider. Bản soạn chỉ giữ trong bộ nhớ khi còn màn hình; chưa có khôi phục draft sau khi OS đóng app.
- CI kiểm tra format/analyze/tests, release web và staging Android debug APK trước merge. Máy Windows hiện không có Android SDK/emulator/adb; chưa xác minh native runtime, secure storage restart, media/Bluetooth hoặc iOS.

## Mở rộng nền tảng & Đồng bộ V4 0.9.0 — 24/11/2026

Baseline `f76cd62`, nhánh `feat/mobile-v09-platform-expansion`; đối chiếu contract `ai-pms-backend` `origin/develop` (`5109a59`, sau đợt merge V4.0 Core Business Upgrade #153).

- Flutter 3.50.0 stable / Dart 3.14.0; thêm `web_socket_channel` 3.0.3 (SignalR JSON Hub Protocol v1 thuần Dart) và `google_sign_in` 7.2.0, giữ lockfile `pubspec.lock`.
- Format check (`dart format --output=none --set-exit-if-changed lib test`) và `flutter analyze`: **0 issues**.
- Full test suite: **55 tests đạt** (46 tests hồi quy trước đó + 9 test mới cho ánh xạ mã lỗi V4 `422`/`409`, quy tắc `BLOCKED` ≥ 15 ký tự, Google challenge/cookie/login, SignalR handshake/invocation/event/logout, báo cáo tiến độ prefill + submit, quy ước làm việc 1 chạm, đánh giá chéo < 50% ≥ 30 ký tự, AI NDJSON streaming + feedback và chế độ Giảng viên ở màn 320dp).
- Build Web release với `config/staging.json` (`flutter build web --release --dart-define-from-file=config/staging.json`) đạt; Android staging debug APK được kiểm tra qua GitHub Actions CI.
- Ghi chú trung thực về giới hạn: tất cả các bài test ghi và SignalR/Google ở trên dùng mock HTTP / fake WebSocket / fake Google provider. Nghiệm thu thiết bị Android/iOS vật lý (secure storage restart, Google Sign-In native SDK + `AllowedOrigins`, SignalR mạng thật, LiveKit 2 máy, bản phát hành có ký) vẫn cần xác minh riêng trên thiết bị mục tiêu.

## Nâng cấp V4 Companion Roadmap 1.2.0+12 — 02/12/2026

Baseline `2f125f4`, nhánh `feat/mobile-v4-roadmap`; đối chiếu trực tiếp contract `ai-pms-backend` `develop` (cùng bản mở rộng `M-15-BE` device tokens & `TaskDto` 5-axis read fields).

- **Toolchain:** Flutter `3.50.0` stable / Dart `3.14.0` (chạy đồng nhất chuẩn CI; không dùng `package:flutter/material.dart`, toàn bộ màn hình sử dụng `package:material_ui/material_ui.dart`; không thêm dependency bên ngoài, `pubspec.lock` giữ ổn định).
- **Phạm vi đã triển khai (`M-01`..`M-16` + cấu hình `M-17`/`M-18`):**
  - **Phase 0 (`M-01`..`M-04`):** Bộ ánh xạ mã lỗi V4 hoàn chỉnh (`lib/core/network/v4_error_mapper.dart`, phân tích cả `403`/`409`/`422` & `blockingRequirements` không rò rỉ chi tiết nội bộ), `ImpactDiffSheet` + `ContextualBlockerBanner`, `DeepLinkRouter` thống nhất 19 loại entity/triage/notification, sửa lỗi Giảng viên mở `TasksScreen` không gọi `/dashboards/student` (D-02), khóa `ActionItems` ở trạng thái `DONE`/`CANCELLED` (D-05), ẩn `/hub/health-pulse` với Sinh viên (D-04), định tuyến đủ 8 loại Triage Queue Giảng viên + ẩn tab *Lời mời nhóm* cho Giảng viên (D-01), sửa re-init nonce Google Sign-In và phiên bản động `APP_VERSION`.
  - **Phase 1 (`M-05`..`M-10`):** Hồ sơ học vụ sinh viên (`classCode`, chuyên ngành hẹp, khóa khi `VERIFIED`), Đổi mật khẩu & Quên mật khẩu; Task V4 5 trục (`taskCategory`, `disciplineSubStatus`, `handoffFlag` + cảnh báo >48h), lọc Sprint, tự nhận việc 1 chạm, bắt buộc lý do khi mở lại việc `DONE`; Context Chat 3 kênh (`GENERAL`/`IT`/`MKT`, xóa bộ đệm ngay khi `403 SCOPE_ACCESS_DENIED`) & `Chat-to-Decision`; Tiến trình cổng Gate G1–G3 + Anchored Comments; Kết quả `POL-01` (ẩn điểm nháp khi `403 RESULT_NOT_PUBLISHED`, làm nổi bật điểm liệt `< 4.00` & `DEFENSE_ABSENT`, lịch sử phiên bản, rút đơn phúc khảo qua `ImpactDiffSheet`); Khóa bàn giao Final 2 bước cho Trưởng nhóm.
  - **Phase 2 (`M-11`..`M-14`):** Health Pulse 4 trạng thái (`INSUFFICIENT_DATA` màu trung tính) + Contribution Heatmap 4 tuần & cảnh báo `Silent Member > 10d`; Khóa biên bản cuộc họp (`POST /meetings/{id}/notes/lock`) & Nhật ký Quyết định append-only; Ghi chú tham khảo Mentor cho điểm 20% (không có ô nhập điểm/chốt điểm trên mobile); GVHD Chính ký khóa `LOCK` hoặc trả về `RETURN_TO_OPEN` qua `/supervisor-lock` (không gọi `/reopen` của Bộ môn); Bộ lọc đa vai trò Giảng viên & màn hình theo dõi phân công `GATE_REVIEWER`/`COUNCIL_EVALUATOR` (`REVOKED`, `POL-06`, mở Workbench Web an toàn).
  - **Phase 3 (`M-15`..`M-16` & cấu hình `M-17`/`M-18`):** Hạ tầng Push BE (`dbo.user_device_tokens`, `POST/DELETE /api/v1/users/me/device-tokens`, `NoOpPushNotificationSender` metadata-only) + `PushNotificationService` Mobile thu hồi token trước khi `signOut()` xóa Bearer; `OfflineCacheStore` chỉ đọc theo `userId` cho Dashboard/Tasks/Calendar/Inbox với `OfflineCacheBanner` và tự xóa sạch khi đăng xuất hoặc `401`; cấu hình `WEB_APP_URL` + `APP_VERSION` trong `config/*.json`, bổ sung `NSPhotoLibraryUsageDescription` & `remote-notification` vào `ios/Runner/Info.plist`.
- **Kết quả kiểm chứng tự động:**
  - `dart format --output=none --set-exit-if-changed lib test`: **Đạt** (0 file sai chuẩn).
  - `flutter analyze`: **No issues found**.
  - `flutter test`: **68/68 tests đạt** (toàn bộ 55 test hồi quy + 13 test mới cho `M-01`..`M-16`, bao gồm negative `403`/`409`/`422`, màn `320×667` textScale `2.0x`, thu hồi Push trước logout và xóa Offline Cache khi logout).
  - `flutter build web --release --dart-define-from-file=config/staging.json`: **Đạt**.
  - Backend (`ai-pms-backend`): `dotnet test` **1,640/1,640 tests đạt** (gồm `UserDeviceTokenServiceTests` & toàn bộ `DependencyRuleTests`), `dotnet build -c Release` **0 Warning(s), 0 Error(s)**.
- **Hạng mục cần xác minh ngoài môi trường local (`M-17` / `M-18`):**
  - Nghiệm thu trực tiếp trên thiết bị Android/iOS vật lý (secure storage restart, LiveKit 2 thiết bị, push FCM/APNs khi app tắt hẳn) chưa thực hiện do máy phát triển không có Android/iOS physical device & Xcode.
  - Để bật gửi push thật (thay `NoOpPushNotificationSender`), cần bổ sung credential Firebase Console (`google-services.json`, `GoogleService-Info.plist`, Firebase Admin JSON trên server — tuyệt đối không commit vào git) và chạy script DB additive `db/changes/20261218_user_device_tokens.sql`.
  - Ký release keystore Android/iOS và tải lên Google Play Internal Testing / Apple TestFlight cần tài khoản Developer Store của trường/nhóm.
