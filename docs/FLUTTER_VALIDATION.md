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

## Tổng nâng cấp toàn diện Mobile V4 & Đồng bộ hệ màu Web FE — 03/12/2026

Baseline `65d8f88`, nhánh `feat/mobile-v4-complete-overhaul`; đối chiếu trực tiếp contract `ai-pms-backend` `develop` (`4345630`, giữ read-only tuyệt đối) và hệ màu chuẩn `ai-pms-frontend/src/index.css` `develop` (`67b98c2f`, giữ read-only tuyệt đối).

- **Toolchain & Dependency Hygiene:** Flutter `3.50.0` stable / Dart `3.14.0` (`F:\tools\flutter-3.50.0\flutter\bin\flutter.bat`). Toàn bộ mã nguồn dùng `package:material_ui/material_ui.dart`; không thêm dependency ngoài (`pubspec.yaml` & `pubspec.lock` giữ nguyên 100%).
- **Phạm vi nâng cấp đã hoàn tất (Phase 1 → Phase 5):**
  - **Phase 1 (P0 Auth, Realtime, Push, Error Mapper & Contract Parity):** Tách `http_client_factory` (Web/IO), sửa lỗi `ChangePasswordSheet` 401 không gây logout oan & 204 đăng xuất sạch có thông báo; bổ sung `ForceChangePasswordScreen` (`mustChangePassword`) & `ResetPasswordScreen` (`/auth/reset-password`); mở rộng `V4ErrorMapper` phủ toàn bộ HTTP `400/401/403/404/409/413/415/422/429/503` + `blockingRequirements`; vá triệt để các sai lệch contract BE (`WorkingAgreement` `ACTIVE` + `actions[accept_working_agreement]`, `PeerEvaluation` thang 1–5 sao loại trừ tự chấm + ≥30 ký tự khi ≤2 sao, `ActionItems` đúng state machine `TODO -> IN_PROGRESS -> DONE/BLOCKED/CANCELLED` + reopen, `CalendarScreen` khóa cặp `(from, to)` theo phiên phân trang tránh lệch SHA-256 cursor, `PortfolioOverviewSection` đọc `progressSummary.progressPercentage`, `MeetingAiCopilotScreen` gửi `ownerId` + làm mới `concurrencyToken` sau mỗi lần chốt quyết định, `SubmissionPreflightScreen` chạy thủ công thay vì auto-POST, `TaskDetailScreen` ẩn tự nhận việc với GVHD & chặn `CANCELLED` trên `isCoreGateTask`, `AnchoredCommentsSheet` ẩn nút giải quyết `CRITICAL` với sinh viên).
  - **Phase 2 (Đồng bộ hệ màu Web FE 1:1 & Hệ thống Component chống tràn):** Tạo `lib/ui/aipms_colors.dart` (`ThemeExtension<AipmsColors>`) và đồng bộ 100% 14 mã HEX lệch với `ai-pms-frontend/src/index.css`; khóa tự động bằng `test/design_tokens_guard_test.dart` (đối chiếu trực tiếp file CSS FE, kiểm tra độ tương phản WCAG AA `>= 4.5:1` trên 18 cặp màu chữ/nền, cấm raw `Color(0x...)`/`Colors.*` ngoài file theme). Xây dựng `KeyboardSafeSheet`, `OfflineReadOnlyScope`, `CompactLiveDot`, `EntityIdentityStrip`, `GroupedBentoSection`, `AipmsMascotLoader`; loại bỏ toàn bộ `IntrinsicHeight` gây kẹt bố cục.
  - **Phase 3 (Nâng cấp 36 màn hình & Phân tách vai trò):** Bổ sung **Dual-Role Switcher** cho tài khoản `LECTURER + DEPARTMENT_STAFF`, tách rạch ròi Pure Admin (ẩn Chat & tóm tắt AI Bộ môn), tái cấu trúc tường 15–16 nút phẳng trên `ProjectScreen` & `SupervisorProjectDetailScreen` thành 3 `GroupedBentoSection` + AI Banner; nâng cấp `VideoMeetingScreen` (`WidgetsBindingObserver`, `RoomDisconnectedEvent`, đảo camera, loa ngoài/tai nghe), `MeetingEditorScreen` (`PopScope` chống mất nháp, chặn ngày quá khứ), `ChatController`/`ChatThreadScreen` (bảo toàn lịch sử >5 trang khi SignalR đồng bộ, chọn 6 emoji cảm xúc, theo dõi nhiều người đang nhập, tách trạng thái tải tệp khỏi gửi tin, ghim thanh lỗi ngoài danh sách cuộn), `ProjectChannelsScreen` (`ComposerExitGuard`, cảnh báo khi đổi kênh lúc còn nháp), `InboxScreen` (phân nhóm thời gian `Hôm nay`/`Tuần này`/`Trước đó` + đồng bộ số chưa đọc), `ProfileScreen`/`AcademicProfileCard` (pull-to-refresh `/auth/me` + giới hạn ảnh 2.5 MB khớp BE).
  - **Phase 4 (Safe Document Preview `CL-06`, Bộ môn `CL-05`, POL-06, SyncBus & Offline Cache):** Tạo `lib/ui/safe_document_preview_sheet.dart` hỗ trợ `OfficePreviewDto` (văn bản/bảng tính/cây ZIP), xem ảnh zoom (`InteractiveViewer`), `ScanStatusBadge`, chặn `QUARANTINED`/`409 FILE_QUARANTINED`; tích hợp vào `ChatThreadScreen`, `GateDetailScreen` và `ProjectTrackingScreen` (bổ sung **Tài liệu mẫu Bộ môn `CL-05`** và **Lịch hội đồng bảo vệ `POL-06`** non-blocking). Tạo `SyncBusMixin` gắn cho các màn hình điều hướng đẩy; nâng cấp `OfflineCacheStore` có TTL 24h, giới hạn LRU 30 mục/user, lưu trữ mã hóa qua `FlutterSecureStorage` (IO) và xóa sạch khi đăng xuất/`401`.
  - **Phase 5 (Audit WCAG 2.1 AA & Ma trận Zero-Overlap):** Thực hiện audit độc lập bằng `flutter_a11y_agent`, xử lý toàn bộ 7 phát hiện mức Cao & các phát hiện mức Trung bình (khôi phục tương phản `5.18:1` cho nút gửi `IconButton.filled`, biên `InputDecoration`, độ tương phản `MajorTag`/`ProgressBarRow`/`AipmsMascotLoader`, thêm `liveRegion: true` cho banner cách ly & trạng thái cuộc gọi, `semanticLabel` cho ảnh xem trước & video, `ExcludeFocus` cho tab ẩn trong `PageView`, sửa nhãn & validation cho `ChatEditDialog`, sàn tối thiểu 76dp cho composer chat khi xoay ngang mở bàn phím, `helperMaxLines: 3`, vá 3 lỗi tràn trên `ProjectChannelsScreen` và `KeyboardSafeSheet`).

| Hạng mục kiểm chứng | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format | **Đạt** | `dart format --output=none --set-exit-if-changed lib test` (96 files, 0 changed) |
| Static analysis | **Đạt** | `flutter analyze`: **No issues found** (0 errors, 0 warnings, 0 infos) |
| Automated Test Suite | **Đạt (113/113)** | 95 test hồi quy + 3 test `design_tokens_guard_test.dart` (1:1 CSS FE + WCAG AA) + 11 test `v4_overhaul_contracts_and_flows_test.dart` + 4 test `zero_overlap_uiux_matrix_test.dart` (17 màn hình ở cả `320×667 @ 2.0x` và `812×375 + IME 244dp` + WCAG `meetsGuideline`) |
| Web Release Build | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` thành công; Wasm dry run đạt |
| Scope Isolation | **Đạt** | `ai-pms-backend` (`4345630`) và `ai-pms-frontend` (`67b98c2f`) giữ nguyên 0 thay đổi tracked; `pubspec.yaml`/`pubspec.lock` không đổi |
| Live Device / Staging UAT | **Cần nghiệm thu thực tế** | Test tự động dùng MockClient/FakeSocket; cần chạy thêm checklist nghiệm thu trực tiếp trên thiết bị Android/iOS vật lý (LiveKit 2 máy, FCM/APNs push khi app đóng, Google Sign-In native, tải/xem trước tệp staging thật) trước khi merge `develop` |

## Kiểm thử Toàn diện 9 Tầng, LCOV Coverage & Xác minh Android Studio (`Pixel_10_Pro` API 36) — 03/12/2026

Nhánh `feat/mobile-v4-complete-overhaul`, bổ sung đầy đủ ma trận kịch bản kiểm thử toàn hệ thống, bộ kiểm thử nâng cao/chịu tải (`test/exhaustive_mobile_scenarios_test.dart`), bộ Android Instrumented E2E (`integration_test/app_e2e_test.dart`, dùng gói SDK chính thức `integration_test`) và chạy nghiệm thu trực tiếp trên máy ảo Android Studio **`Pixel_10_Pro` (Android 16 / API 36, WHPX + RTX 3050 GPU)**.

- **Bản vá thực tế phát hiện trong quá trình build Android trên Windows:**
  - Bổ sung `kotlin.incremental=false` vào `android/gradle.properties` để khắc phục lỗi `BuildToolsApiCompilationWork` khóa cache incremental `.tab` khi `pub-cache` ở ổ `C:` và mã nguồn ở ổ `F:` (`:android_file_picker`, `:device_info_plus`).
  - Xác nhận cấu hình Android Studio tại thư mục `.idea/` (đã nằm trong `.gitignore`): 3 Run Configurations (`AI-PMS Mobile (Staging)`, `All Mobile Unit & Widget Tests`, `Android E2E Integration Tests`) và `.idea/gradle.xml` trỏ `Gradle user home` sang `F:/tools/gradle-user-home` (tránh đầy ổ `C:`).

| Tầng & Hạng mục kiểm thử | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| L1 Static / Format / Security Hygiene | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (98 files, 0 diff); `flutter analyze`: **0 issues**; `AndroidManifest.xml` khóa `allowBackup="false"`, `cleartextTrafficPermitted="false"`, 0 file `lib/` dùng `package:flutter/material.dart` |
| L2–L7 Unit, Contract, Widget, UI/UX Zero-Overlap, WCAG AA & Stress | **Đạt (129/129)** | 113 test hiện có + 16 test mới trong `test/exhaustive_mobile_scenarios_test.dart` (Forgot/Reset 400 token hết hạn, `AcademicProfileCard` 500 retry, `OfflineReadOnlyScope`, giới hạn 10 nhãn Task + SyncBus, `MeetingEditorScreen` ONSITE/EXTERNAL/https, `MeetingAiCopilotScreen` `ownerId` + xoay vòng `concurrencyToken`, `ChatController` >5 trang + `int` sequence, `ChatEditDialog` rỗng, cảnh báo mất nháp `ProjectChannelsScreen`, ẩn câu hỏi xác minh GVHD với sinh viên trên `ContributionFairnessScreen`, giải quyết `CRITICAL` comment trên `AnchoredCommentsSheet`, stress 120 thông báo Inbox, stress 50 burst `WorkspaceSyncBus`, WCAG 2.1 AA `meetsGuideline` trên `ProfileScreen` & `SafeDocumentPreviewSheet`) |
| LCOV Code Coverage (`flutter test --coverage`) | **Đạt (65.89%)** | **11,055 / 16,777 dòng** trên 68 file nguồn (`ui/app_theme.dart` 100%, `ui/remote_page.dart` 98.7%, `ui/impact_diff_sheet.dart` 97.7%, `core/sync` 96.4%, `ui/keyboard_safe_sheet.dart` 87.9%, `ui/mobile_components.dart` 87.2%, `core/network` 85.6%, `core/api_client.dart` 84.7%, `features/dashboard` 80.6%, `features/collaboration` 79.6%, `features/results` 79.5%, `features/auth` 79.4%) |
| L8 Android Debug APK Build (Staging) | **Đạt** | `flutter build apk --debug --dart-define-from-file=config/staging.json` → `build/app/outputs/flutter-apk/app-debug.apk` (**202.53 MB**), Gradle 9.5.0 / JDK 21 / Android SDK Build-Tools 36 |
| L8 Android Instrumented Integration E2E (`Pixel_10_Pro`) | **Đạt (3/3)** | `flutter test integration_test/app_e2e_test.dart -d emulator-5554` chạy trực tiếp trên Android 16 (API 36): `E2E-01` (Student Auth Validation → Forgot/Reset → Dashboard → Project → Tasks → Inbox → Profile → Logout), `E2E-02` (First-login `mustChangePassword` gate), `E2E-03` (Dual-Role `LECTURER + DEPARTMENT_STAFF` switcher) |
| L9 Live Staging Runtime & Visual Audit (`Pixel_10_Pro`) | **Đạt (0 crash)** | Cài và chạy `vn.edu.aipms.ai_pms_mobile/.MainActivity` (cold start 3.87s), kiểm tra trực quan 7 màn hình thật (Portrait Sign-In, Validation lỗi rỗng, Timeout/Network error banner, Forgot Password, Reset Password, xoay ngang Landscape, bàn phím Gboard IME); `adb logcat -d -s AndroidRuntime:E flutter:E ActivityManager:E` ghi nhận **0 lỗi / 0 crash / 0 ANR** |
| Giới hạn cần thiết bị vật lý / tài khoản thật | **Ghi nhận trung thực** | Kiểm thử audio/video LiveKit 2 thiết bị thật, đẩy thông báo nền FCM/APNs (cần cấu hình Firebase Console), Google Sign-In OAuth thật, và build/test iOS trên macOS/Xcode chưa thực hiện trên máy Windows hiện tại |

## Cổng Tiền Phát hành (Pre-Merge & Release Hardening) — 04/12/2026

Đối chiếu trực tiếp toàn bộ 175 route của Mobile với **OpenAPI live của Staging (`https://api-staging.khaidz.com/swagger/v1/swagger.json`, 614 paths)** sau mốc merge `2df6d0e` (`develop`), xử lý triệt để toàn bộ 3 điểm chặn phát hành và xác minh bản build **Android Release APK có R8 Minify/Shrink**:

- **Sửa lỗi Route Giảng viên (`P1`):** Chuyển `AiHomeScreen` (`lib/features/ai/ai_screen.dart`) từ route không tồn tại `/api/v1/supervisors/me/projects` sang `/api/v1/dashboards/supervisor?page=1&pageSize=20` (đọc `projects.items`), khôi phục bộ chọn đồ án AI cho Giảng viên (bảo vệ bằng `TC-AI-02`).
- **Cô lập an toàn `campus_map` bằng Feature Flag (`P0`):** Bổ sung `enableCampusMap` (`ENABLE_CAMPUS_MAP`, mặc định `false` trong `config/staging.json`, `config/production.json`, `config/example.json`) tại toàn bộ 3 điểm vào (`lib/app.dart`, `lib/core/routing/deep_link_router.dart`, `lib/features/workspace/project_quick_actions_screen.dart`) và bắt lỗi `404`/`501` thân thiện trong `CampusMapScreen` — tránh hoàn toàn lỗi 404 trên Staging/Prod khi BE chưa deploy `20261220_add_campus_3d_map.sql` (bảo vệ bằng `TC-MAP-01`). Khi BE deploy xong, chỉ cần đổi `"ENABLE_CAMPUS_MAP": true` là kích hoạt toàn bộ luồng.
- **Sửa lỗi CI Format (`P0`):** Chuẩn hóa `dart format` cho 3 file `campus_map` (`campus_map_models.dart`, `campus_map_screen.dart`, `campus_map_screen_test.dart`).

| Cổng kiểm chứng phát hành | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**101 files, 0 changed**) |
| Static analysis (`flutter analyze`) | **Đạt** | **No issues found** (4.3s) |
| Full Automated Tests & LCOV Coverage | **Đạt (134 / 134 · 67.13%)** | **134/134 PASSED** (thêm `TC-AI-02` & `TC-MAP-01`); LCOV coverage **11,902 / 17,729 dòng (67.13%)** trên 70 file nguồn (`features/campus_map` 84.1%, `core/network` 85.6%, `core/api_client` 84.7%, `features/dashboard` 80.6%) |
| Staging Live OpenAPI Write Parity | **Đạt (26 / 26 core writes)** | Toàn bộ 26 endpoint ghi DB lõi (Auth, Task, Taxonomy, Comments, Meetings, Decisions, Action Items, Progress Reports, Working Agreement, Peer Evaluations, Final Lock, Anchored Comments, Appeals Withdraw, Chat, Device Tokens) khớp 100% URL + HTTP method với `https://api-staging.khaidz.com/swagger/v1/swagger.json` |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + Wasm dry run đạt (56.4s) |
| Android Release APK (R8 Minify + Shrink) | **Đạt** | `flutter build apk --release --dart-define-from-file=config/staging.json` (OpenJDK 21 `F:\tools\jdk-21` + Gradle 9.5.0) → `build/app/outputs/flutter-apk/app-release.apk` (**99.2 MB**), 0 lỗi R8/ProGuard |

## Hoàn thiện vận hành phân phối APK trực tiếp (`v1.2.1+13`) — 04/12/2026

- **Kiểm tra cập nhật APK trong ứng dụng (`lib/core/update/apk_update_service.dart`):** Tự động kiểm tra nhẹ bản phát hành mới nhất từ GitHub Releases (chỉ cho phép host HTTPS tin cậy của GitHub, ưu tiên tệp `arm64-v8a-release.apk`, timeout 6s, không chặn khởi động) kèm thanh thông báo gọn có thể đóng ở workspace và nút **Kiểm tra cập nhật APK** ngay trong màn Tài khoản (`ProfileScreen`).
- **Global Error Boundary cho bản Release (`lib/ui/app_error_boundary.dart`, `lib/main.dart`):** Gắn `FlutterError.onError`, `PlatformDispatcher.onError` và `ErrorWidget.builder` hiển thị thẻ khôi phục tiếng Việt đạt WCAG AA thay cho khung xám rỗng trong bản Release.
- **Chẩn đoán rõ lỗi Google Sign-In trên APK Release (`lib/features/auth/google_auth.dart`):** Phân tách rõ lỗi cấu hình chứng chỉ `clientConfigurationError`/`providerConfigurationError` và thiếu dịch vụ Google Play `uiUnavailable`.
- **Kiểm chứng:** `dart format --output=none --set-exit-if-changed lib test integration_test` (**104 files, 0 diff**), `flutter analyze` (**0 issues**), `flutter test` (**140/140 PASSED**), `flutter build web --release` (**Đạt + Wasm dry run**), và phát hành **Signed APK `v1.2.1` (Build 13)** qua GitHub Actions (`release-android.yml`).

## Cập nhật nhận diện logo tối giản theo bộ màu FPT (`v1.2.2+14`) — 04/12/2026

- **Thay mới đồng bộ bộ biểu tượng ứng dụng (Mẫu 1 — FPT Tri-Ribbon "A"):** Cập nhật toàn bộ 15 file Android Adaptive Icon / Legacy Launcher / Splash (`mipmap-*`, `drawable-*/ic_launcher_foreground.png`, `drawable-*/launch_logo.png`), 15 kích thước iOS `AppIcon.appiconset` (RGB không kênh alpha), 5 biểu tượng Web/PWA + `web/manifest.json` (`#FFFFFF`), và nền trắng chuẩn cho Android 12+ Dark Mode Splash (`values-night-v31/styles.xml`, `values/colors.xml`).
- **Đồng bộ logo màn hình Đăng nhập:** Bổ sung `assets/branding/app_logo.png` (512×512 RGBA trong suốt) vào `pubspec.yaml` và thay biểu tượng cũ trên thẻ Hero của `SignInScreen` (`lib/features/auth/sign_in_screen.dart`).
- **Kiểm chứng:** `dart format --output=none --set-exit-if-changed lib test integration_test` (**104 files, 0 diff**), `flutter analyze` (**0 issues**), `flutter test` (**140/140 PASSED**), `flutter build apk --release --dart-define-from-file=config/staging.json` (**99.4 MB, 0 lỗi AAPT2/R8**), `flutter build web --release --dart-define-from-file=config/staging.json` (**Đạt + Wasm dry run**).

## Nâng cấp Toàn diện UI/UX, Bộ 3 Mascot FPT, Bản đồ 3D Campus & Tinh gọn AI (`v1.3.0+15`) — 04/12/2026

Đối chiếu trực tiếp 18 ảnh UAT thực tế trên LDPlayer 9 cùng hợp đồng mới nhất của `ai-pms-backend` (`develop` @ `82ea7a3`, live Staging 636 OpenAPI paths gồm đủ 13 API `/api/v1/campus-map/*` và phê duyệt công việc 2 cấp PR #155) và `ai-pms-frontend` (`develop` @ `e73f76a5`, giữ read-only tuyệt đối):

- **Xóa sạch mã kỹ thuật & sửa toàn bộ lỗi UAT (`lib/core/formatting/vietnamese_humanizer.dart`, `lib/core/network/v4_error_mapper.dart`, `lib/ui/app_theme.dart`):**
  - Chuẩn hóa **50+ mã blocker** (`GATE_3_NOT_PASSED`, `FINAL_SUBMISSION_PERIOD_REQUIRED`, `DRAFT_REQUIRED`, `REQUIREMENTS_NOT_CONFIGURED`, `EMPTY_PACKAGE`, v.v.), 4 loại phụ thuộc (`FINISH_TO_START`), mã trạng thái/kỹ thuật (`PR_OPENED`, `IN_REVIEW`, `DONE`, `hasDraft=false`, `missingCount`, `POL-05`, `PRJ-xxx`) và đồng bộ 4 mã lỗi phê duyệt công việc 2 cấp (`TASK_APPROVAL_MANAGER_REQUIRED`, `TASK_CRITERIA_INCOMPLETE`, `LEADER_REPLACEMENT_REQUIRED`, `RESULT_ALREADY_EXISTS`).
  - Khắc phục triệt để **lỗi nút trắng tàng hình** trên cả 3 thẻ `NavyHeroCard` (`SubmissionPreflightScreen`, `MeetingAiCopilotScreen`, `ActivityScreen`) bằng `navyHeroOutlinedButtonStyle`.
  - Xử lý triệt để **2 lỗi 403**: ẩn `/ai/digest` & `/ai/progress-analysis` khỏi Sinh viên (N6) và thay `PortfolioOverviewSection` lỗi 403 trên Pure `ADMIN` bằng **`AdminPlatformOverviewSection`** gọi đúng các API nền tảng hợp lệ (`/system`, `/dashboards/me`, `/notifications/email-deliveries/summary`, `/security/roles`, `/security/audit-logs`).
  - Nâng cấp bố cục trực quan: khử trùng lặp Dashboard SV (`Việc cần xử lý ngay` top 4 + đếm ngược hạn), cân đều 100% hàng Bento `QuickActionGrid` (`IntrinsicHeight`), gọn bộ lọc Công việc còn 2 tầng, tái thiết kế `TaskDetailScreen` (Tiêu đề đầu tiên, lưới 2 cột, tra tên thật của công việc phụ thuộc, trục timeline dọc `Khởi tạo · Cần thực hiện`), gọn Hộp thư thông báo và danh sách đánh số `01..N` cho Pre-flight / Điểm yếu hội đồng.
- **Kích hoạt & nâng cấp Bản đồ 3D Campus (`ENABLE_CAMPUS_MAP: true`, `lib/features/campus_map/campus_map_screen.dart`):**
  - Bật chính thức ở cả `staging.json`, `production.json`, `example.json`, `web_app_config.dart`, `release-android.yml` và `EntityTarget.supportedTypes`.
  - Dựng **3D Isometric Extrusion** thuần Flutter 60fps + **Tách tầng 3D (`Exploded 3D`)** + **Mặt bằng 2D**, bổ sung chọn ngày (`?date=`), lọc trạng thái phòng, bảng chọn mã QR `FPTDN-*`, dẫn đường từng bước (**Guided Walkthrough** Play/Pause/Prev/Next) và hiển thị ảnh thật của phòng an toàn (`_CampusPhotoTile`).
- **Đồng bộ trọn bộ 3 Mascot FPT (`assets/mascots/`, `lib/ui/mascot_widgets.dart`) & Tinh gọn AI:**
  - **Cáo Cam Học thuật (`AipmsFoxLoader`)** chuẩn 1:1 `PageLoading.tsx` (hào quang + 2 quỹ đạo ngược chiều + nhún mượt + tuân thủ `disableAnimations`) tại Bootstrap, `RemotePage`, Chat, AI & Bản đồ 3D.
  - **Bạch tuộc Xanh Octo-AI (`OctoAiMascot`)** với 5 cảm xúc, tương tác chạm đổi câu cổ vũ, bảng lệnh nhanh `/` theo đúng vai trò, bong bóng đang suy nghĩ & avatar trả lời AI.
  - **Ếch Xanh F-Froggy (`FroggyChatMascot`)** tại danh sách trò chuyện, header phòng chat, trạng thái trống & thanh đang nhập.
  - Tinh gọn AI còn **4 công cụ thiết yếu cho Sinh viên** (0 lỗi 403, gộp `Bước tiếp theo & Gỡ điểm nghẽn` 2 tab), **4 công cụ cho Giảng viên**, và **Octo-AI + Bản đồ 3D cho Admin**.
- **Kết quả kiểm chứng tự động & E2E:**
  - `dart format --output=none --set-exit-if-changed lib test integration_test`: **Đạt** (**107 files, 0 diff**).
  - `flutter analyze`: **No issues found** (0 errors, 0 warnings, 0 infos).
  - `flutter test`: **147/147 PASSED** (gồm 7 bộ kiểm thử mới trong `test/v130_ux_mascot_3dmap_test.dart`, kiểm tra 0 màu cứng `design_tokens_guard_test.dart`, Zero-Overlap `320dp@2.0x` + `812×375+IME` & WCAG AA).
  - `flutter test integration_test/app_e2e_test.dart -d emulator-5554`: **4/4 PASSED** trên Android thật (`E2E-01` Student Full Journey, `E2E-02` First-login Gate, `E2E-03` Dual-Role Switcher, `E2E-04` Pure Admin 0-403 Dashboard → 3D Campus Map 3D/Tách tầng/2D → Octo-AI).
  - `flutter build apk --release --dart-define-from-file=config/staging.json`: **Đạt** (**100.7 MB**, 0 lỗi AAPT2/R8).
  - `flutter build web --release --dart-define-from-file=config/staging.json`: **Đạt** (Wasm dry run succeeded).

## Nâng cấp Toàn diện Mobile V5.2 — FPTU Edition (`v1.4.0+16`, `feat/v5.2-mobile-fptu`) — 11/12/2026

Thực hiện tuần tự Phase 0 → Phase 5 theo đặc tả `docs/V5.2_BAN_03_MOBILE_FLUTTER_PLAN.md`, cô lập 100% phạm vi trong `ai-pms-mobile/` (không chạm `ai-pms-backend`, `ai-pms-frontend`, giữ nguyên `pubspec.yaml` & `pubspec.lock` với 0 dependency ngoài mới). Các endpoint Backend V5.2 chưa triển khai được xử lý an toàn bằng fallback/placeholder (`404`/`405`/`501`/`410`, đánh dấu `TODO(BE-V5.2)`), sẵn sàng tích hợp khi Backend V5.2 lên sóng.

- **Phase 1 (5 Mobile Canvases & Motion Spec):** Dựng prototype tương tác `docs/uiux-canvas/index.html` (`390×844` / `360×800`, `textScale 1.0x / 1.3x`, `Reduced Motion`, Canvas `M1`–`M5` + Motion Lab) và tài liệu chuẩn `docs/uiux-canvas/MOBILE_CANVAS_SPEC_V5.2.md`.
- **Phase 2 (Vá HTTP `410` & Gỡ 6 màn/API V4 đã bỏ):**
  - Mở rộng `lib/core/network/v4_error_mapper.dart` hỗ trợ HTTP `410` và đủ 6 mã lỗi V5.2 (`FEATURE_DECOMMISSIONED_V5`, `PEER_VOTING_REQUIRED`, `MENTOR_MKT_REVIEW_REQUIRED`, `BOX_VOTING_SUM_INVALID`, `MAJOR_QUOTA_FULL`, `DEFENSE_NOT_ELIGIBLE`).
  - Xóa hoàn toàn `lib/features/campus_map/`, `lib/features/results/appeals_tracking_screen.dart`, `lib/features/lecturer/mentor_process_notes_screen.dart`, 13 token Campus Map chết trong `app_theme.dart`; gỡ toàn bộ lời gọi `/evaluation-assignments/my`, `/cold/progress`, `/result/history`, `/defense-sessions`, `/appeals`, `/campus-map`, `/mentor-notes`.
- **Phase 3 (Flutter SDK Motion System, Chuẩn hóa Thuật ngữ & App Shell V5.2):**
  - Xây dựng `lib/ui/app_motion.dart` và 6 widget chuyển động thuần Flutter SDK trong `lib/ui/motion_widgets.dart` (`PressableSurface`, `StaggeredFadeSlide`, `ErrorShakeBox`, `ShimmerSkeleton`, `CheckmarkDrawBadge`, `AppPageRoute`), hỗ trợ đầy đủ `MediaQuery.disableAnimationsOf(context)`, 0 màu cứng, 0 timer rò rỉ.
  - Chuẩn hóa 100% thuật ngữ FPTU V5.2 (`Chặng`, `Xác nhận`, `humanizeStageTitle`, bổ sung đủ nhãn/màu `StatusBadge` V5.2); bổ sung thanh Lộ trình 15 tuần (`_StudentJourneyStrip`), Thẻ hành động ưu tiên (Cảnh báo rủi ro hành động `HIGH/CRITICAL`, nhắc nộp EduNext, nhắc Box Voting) cho Sinh viên và 6 chip lọc 1 chạm (`Tất cả`, `Check MKT`, `Xác nhận cuối`, `Báo cáo tuần`, `Phản biện Chặng`, `Rủi ro AI`) cho Giảng viên.
- **Phase 4 (4 Tính năng Cốt lõi V5.2 kèm Placeholder BE-pending):**
  - **Vùng chờ FAP (`lib/features/results/student_result_screen.dart`):** Gọi `GET /api/v1/projects/{id}/external-result`, hiển thị mượt trạng thái chờ `404`/`501`/`410`, nút mở cổng FAP qua `launchUrl`.
  - **Champion Box Voting (`lib/features/peer_eval/champion_box_voting_screen.dart`):** Sticky Animated 100-pt Budget Bar + `Chia đều` + `ErrorShakeBox`, loại trừ tự chấm, nút `★ Bầu Champion` (`easeOutBack` + `mediumImpact`), slider & nút `−/+` 48dp, 3 trục 1–5 (`scheduleScore`/`qualityScore`/`collabScore`) 48dp, ô giải trình cam tự mở khi `< floor(70 / N_other)` kèm bộ đếm `x/30`, đủ 5 trạng thái (`NO_OPEN_ROUND`, `EXEMPT`, `OPEN`, `SUBMITTED`, `CLOSED / CLOSED_BY_OVERRIDE` — vinh danh Champion ẩn danh cho SV và bảng đối chiếu 2 cột Hệ thống vs Box Voting cho GVHD/Mentor MKT, có fallback `404` cho `/summary`).
  - **Bàn giao cuối kỳ (`lib/features/gates_final/final_lock_screen.dart`):** Stepper động (`Box Voting → Mentor MKT → GVHD Xác nhận → EduNext`), chặn SV chưa xong Box Voting, giao diện kiểm tra MKT cho `DISCIPLINE_MENTOR` (`POST .../mentor-review`), khóa nút xác nhận của GVHD Chính khi còn `PENDING_MENTOR_CHECK` (vẫn mở `Trả về sửa`), trạng thái `LOCKED` với `CheckmarkDrawBadge` + mở EduNext + lưu biên nhận (`PATCH .../edunext-receipt`, xử lý an toàn `404`/`405`/`501`).
  - **Link FLM, Lịch Phản biện Chặng & Cảnh báo Rủi ro (`gate_timeline_screen.dart`, `gate_detail_screen.dart`, `lecturer_assignments_screen.dart`, `ai_screen.dart`):** Trục dọc Chặng có mã màu, nút `Tải biểu mẫu FLM ↗` từ `GET .../external-portals` (ẩn an toàn khi `404`), thẻ lịch Online (Meet/Teams) & Offline (phòng), `Phản biện Chặng` không gọi `/evaluation-assignments/my`, và Banner Cảnh báo Rủi ro hành động trên Dashboard + `AiHomeScreen` (0 lỗi `403`).

| Cổng kiểm chứng V5.2 | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**106 files, 0 changed**) |
| Static analysis (`flutter analyze`) | **Đạt** | **No issues found** (0 errors, 0 warnings, 0 infos) |
| Unit / Widget / Motion / Responsive / A11y / Mock E2E (`flutter test`) | **Đạt (158 / 158)** | Toàn bộ 144 test hồi quy (đã cập nhật V5.2) + 14 test mới trong `test/v52_mobile_fptu_test.dart`: HTTP `410` & 6 mã V5.2, `AppMotion` & Reduced Motion trên 6 widget SDK, cả 4 tính năng V5.2 (200 contract & 404/405/501/410 placeholder), Responsive `360×800@1.3x` & `320×667@2.0x` + WCAG `androidTapTargetGuideline` (48dp), E2E Student & Lecturer `IT_MKT`, và Static Source Hygiene Guard (0 API `410`, 0 thuật ngữ V4, 0 `flutter/material.dart`). `design_tokens_guard_test.dart` (1:1 CSS FE + WCAG AA + 0 màu cứng) & `zero_overlap_uiux_matrix_test.dart` đều đạt. |
| Android Instrumented E2E (`Pixel_10_Pro` API 36) | **Đạt (6 / 6)** | `flutter test integration_test/app_e2e_test.dart -d emulator-5554` chạy trực tiếp trên Android 16 (`emulator-5554`, `build/app/outputs/flutter-apk/app-debug.apk`): `E2E-01` (Student Auth→Logout), `E2E-02` (`mustChangePassword`), `E2E-03` (Dual-Role Switcher), `E2E-04` (Pure Admin 0-403 & Campus Map decommissioned), `E2E-05` (V5.2 Student Journey Strip → Box Voting → EduNext → FAP), `E2E-06` (V5.2 Lecturer `IT_MKT` 6 Triage Chips → Mentor MKT Check → Phản biện Chặng). |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + Wasm dry run succeeded. |
| Backend V5.2 thật & Thiết bị vật lý / iOS | **Chưa xác minh (Ghi nhận trung thực)** | Các endpoint Backend V5.2 (`/external-result`, `/external-portals`, `/mentor-review`, `/edunext-receipt`, `/peer-evaluations/rounds/{id}/summary`, HTTP `410`) chưa triển khai trên BE thật; toàn bộ E2E & widget tests chạy trên `MockClient`. Thiết bị Android/iOS vật lý, push FCM/APNs thật, LiveKit 2 máy và bản ký phát hành store chưa kiểm chứng trong lượt này. |

## Nền Sóng FPT Tri-Ribbon, Tinh gọn Màn Chào/Đăng nhập & Bảo toàn Hiệu ứng Mascot (`v1.4.1+17`) — 11/12/2026

- **Hiệu ứng sóng nền FPT Tri-Ribbon (`lib/ui/tri_ribbon_wave_background.dart`):** Dựng nền sóng chảy 3 lớp sin ngược pha (`AppColors.attentionBorder` Cam · `AppColors.teal` Ngọc · `AppColors.assistantPrimary` Xanh Dương) thuần Flutter SDK (`CustomPainter` + `AnimationController` 11s + `RepaintBoundary`), chia 3 mức cường độ (`splash`, `auth`, `workspace`), tự dừng khi bật Reduced Motion (`MediaQuery.disableAnimationsOf(context)`), 0 màu cứng, 0 package ngoài. Áp dụng thống nhất lên màn Chào, toàn bộ luồng Auth (`SignIn`, `Forgot`, `Reset`, `ForceChangePassword`) và Workspace Shell.
- **Cắt chữ dư thừa:** Bỏ hộp Navy nặng cùng các đoạn mô tả/badge thừa trên màn Đăng nhập (`Quản lý tiến độ đồ án học phần`, `Theo dõi tiến độ...`, 3 badge vai trò, tiêu đề/ghi chú lặp), màn Chào và nhãn lặp phía trên lộ trình 15 tuần.
- **Giữ nguyên 100% hiệu ứng Octo-AI & F-Froggy (`lib/ui/mascot_widgets.dart`, `lib/features/ai/`, `lib/features/chat/`):** Bảo toàn nguyên vẹn toàn bộ tài sản ảnh, hiệu ứng chạm nhún + đổi câu cổ vũ, trạng thái đang gõ + 3 chấm FPT, 3 sắc thái halo của Octo-AI và hiệu ứng nhảy chào + chấm online của F-Froggy; bổ sung kiểm thử hoạt ảnh đầy đủ cho cả hai mascot.
- **Kiểm chứng:** `dart format --output=none --set-exit-if-changed lib test integration_test` (**107 files, 0 diff**), `flutter analyze` (**0 issues**), `flutter test` (**162/162 PASSED**), `flutter build web --release --dart-define-from-file=config/staging.json` (**Đạt + Wasm dry run**), CI & Signed Android Release `v1.4.1` trên GitHub Actions.

## Đồng bộ Contract Live BE `a8946af`/`e8fdcd2`, Vá Bug P0 `403` Box Voting & Bổ sung 4 Đầu nối API V5.2 (`v1.4.2+18`, `feat/v5.2-mobile-live-parity`) — 12/12/2026

Thực hiện đúng phạm vi delta của `docs/V5.2_BAN_03_MOBILE_FLUTTER_PLAN.md` (bảo toàn 100% toàn bộ nền tảng Mức 1 `v1.4.0+16`/`v1.4.1+17`: 5 Mobile Canvas, 6 Motion SDK widgets, sóng nền `TriRibbonWaveBackground`, bộ 3 Mascot `Octo-AI`/`F-Froggy`/`AipmsFoxLoader`, `v4_error_mapper.dart`, `vietnamese_humanizer.dart`, `pubspec.lock` với 0 dependency ngoài mới):

- **Phase 1 (P0 — Vá lỗi `403 Forbidden` Box Voting SV & Quản lý đợt Mốc 4 cho GVHD):**
  - `lib/features/peer_eval/champion_box_voting_screen.dart`: Chặn tuyệt đối Sinh viên gọi `GET .../summary` (BE thật trả `403 Forbidden` cho `STUDENT`) bằng màn hình xác nhận ẩn danh `_StudentClosedVotingScreen` đọc từ `round` DTO + `GET .../mine?roundId=` (0 request tới `/summary`, kèm `CheckmarkDrawBadge`, lý do `CLOSED_BY_OVERRIDE` nếu có và CTA `Sang Bàn giao cuối kỳ`).
  - Gỡ nhánh placeholder `_pendingBackend` (`TODO(BE-V5.2)`) ở `_BoxVotingSummaryScreen`, xử lý an toàn `403 Forbidden` bằng `EmptyStateCard`, đồng thời hiển thị rõ từng cờ bất thường `anomalyFlags` trên `_LecturerComparisonCard`.
  - Bổ sung 2 thao tác quản trị cho Giảng viên / Khoa (`!_isStudent`): **`Mở đợt Box Voting Mốc 4`** (`POST .../rounds/open-milestone4`) và **`Đóng đợt ngoại lệ`** (`POST .../rounds/{id}/override-close` gửi `{ concurrencyToken, reason }` tối thiểu 10 ký tự qua `showImpactDiffSheet`, tự reload token mới khi gặp `409 STALE_CONCURRENCY_TOKEN`).
- **Phase 2 (P1 — Nối 4 API mới từ `a8946af`/`e8fdcd2` & Vá thuật ngữ Lịch):**
  - `lib/features/gates_final/gate_timeline_screen.dart` & `gate_detail_screen.dart`: Nối song song `GET /api/v1/projects/{id}/stage-review-sessions`, ánh xạ `StageReviewSessionDto` (`ONLINE` badge `Trực tuyến` + nút `Tham gia phòng Review ↗` ≥ `48dp`; `OFFLINE` badge `Trực tiếp` + `Phòng: <roomCode>` + khung giờ) vào đúng Chặng 1–3.
  - Tạo `lib/features/gates_final/reference_rubric_sheet.dart`: Bottom sheet chỉ đọc `GET /api/v1/rubrics/reference?projectId=` hiển thị danh sách `ReferenceRubricDto` và tiêu chí sắp theo `sortOrder` (0 ô nhập điểm, 0 nút chấm điểm), gắn vào `GateDetailScreen` & AppBar `GateTimelineScreen`.
  - `lib/features/calendar/calendar_screen.dart`, `lib/features/workspace/workspace_models.dart`, `lib/core/routing/deep_link_router.dart`: Đổi `'Cổng đánh giá' → 'Chặng'`, thay `'DEFENSE_SESSION'` bằng `'STAGE_REVIEW_SESSION'` (`Review Chặng`), thêm nút AppBar **`Xuất lịch (.ics)`** gọi `GET /api/v1/calendar/export.ics` qua Bearer header (không gắn token lên URL).
  - Tạo `lib/features/calendar/lecturer_availability_sheet.dart`: Gắn nút **`Lịch bận GV`** trên AppBar `CalendarScreen` (chỉ hiện với `isLecturer`), hỗ trợ đủ `GET / POST / DELETE /api/v1/lecturer/availability-blocks` theo học kỳ hiện hành kèm kiểm tra `endAt > startAt` và hộp thoại xác nhận xóa.
- **Phase 3 (P1 — Gỡ 5 `TODO(BE-V5.2)` Placeholder, Siết Role Derivation & Nhãn AI Trung tính):**
  - Gỡ sạch cả 5 đoạn `TODO(BE-V5.2)` (`final_lock_screen.dart`, `gate_timeline_screen.dart`, `champion_box_voting_screen.dart`, `student_result_screen.dart`); hiển thị lỗi thật (`409`/`503`) và `lastSyncedAt` trực tiếp từ `ExternalResultDto`.
  - Chốt suy luận vai trò trên JSON thật của `PreDefenseLockStatusDto` (`final_lock_screen.dart`): ngăn Mentor MKT đã duyệt (`APPROVE_MENTOR_CHECK`) bị nhận nhầm thành GVHD Chính khi trạng thái chuyển sang `PENDING_SUPERVISOR_LOCK`.
  - Chuẩn hóa `SubmissionPreflightScreen` (`lib/features/ai/ai_suite_screens.dart`) sang 3 nhãn trung tính V5.2 (`Đầy đủ mục` · `Cần rà soát thêm` · `Chưa thấy`), xóa hoàn toàn nhãn AI `Sẵn sàng nộp` / `Đạt` và chuyển header thẻ sang `Wrap` chống tràn tại `320dp@2.0x`.

| Cổng kiểm chứng `v1.4.2+18` | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**109 files, 0 changed**) |
| Static analysis (`flutter analyze`) | **Đạt** | **No issues found** (0 errors, 0 warnings, 0 infos) |
| Full Automated Test Suite (`flutter test`) | **Đạt (163 / 163)** | Toàn bộ 162 test hiện có + 1 bộ kiểm thử mới bao phủ P0 Student 0-`/summary`, Lecturer `open-milestone4`/`override-close` (`409` reload + `200` + `403`), `stage-review-sessions` (`ONLINE`/`OFFLINE`), `ReferenceRubricSheet` (0 input), `CalendarScreen` (`STAGE_REVIEW_SESSION` + `Chặng` + `export.ics`), `LecturerAvailabilitySheet` (`GET/POST/DELETE`), Live `PreDefenseLockStatusDto`/`ExternalResultDto`, neutral AI Preflight labels, và Static Hygiene Guard (cấm `Cổng đánh giá`, `DEFENSE_SESSION`, `TODO(BE-V5.2)`, `_pendingBackend`, `Sẵn sàng nộp`, `DEFERRED`). `design_tokens_guard_test.dart` & `zero_overlap_uiux_matrix_test.dart` pass 100%. |
| OpenAPI Contract Parity (`ai-pms-backend` `a8946af`) | **Đạt (12 / 12)** | Đối chiếu trực tiếp 12/12 đường dẫn V5.2 với `ai-pms-backend/docs/contracts/cib-v4/openapi.json` (`676` paths) và mã nguồn C# DTO/Controller thật. |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + Wasm dry run succeeded (`53.4s`). |
| Android Debug APK Build (Staging) | **Đạt** | `flutter build apk --debug --dart-define-from-file=config/staging.json` (JDK 21 `F:\tools\jdk-21`) → `√ Built build\app\outputs\flutter-apk\app-debug.apk` (`56.4s`). |
| Staging Live Smoke & Android Emulator / Thiết bị vật lý | **Ghi nhận trung thực** | Kiểm tra kết nối trực tiếp tới `https://api-staging.khaidz.com/swagger/v1/swagger.json` bị timeout mạng tại thời điểm chạy và chưa có thiết bị/emulator Android kết nối (`adb devices` trống), nên smoke tương tác live với tài khoản SV/GV trên Staging và chạy lại `integration_test/app_e2e_test.dart` trên emulator/CI PR cần xác minh bổ sung khi Staging trực tuyến. |

## Triển khai Toàn diện FPT Academic Edition 02 (`v1.4.2+18`, `AI-PMS_HANDOFF`) — 12/12/2026

Triển khai trực tiếp toàn bộ bộ thiết kế chính thức **FPT Academic Edition (Bản duyệt 02)** trên repository `ai-pms-mobile` (từ baseline `645428d`, nhánh `develop`, giữ nguyên 0 dependency ngoài mới trong `pubspec.yaml`/`pubspec.lock`, giữ nguyên 100% kiến trúc Clean Feature Modules, API, phân quyền 4 vai trò × 3 tuyến `IT_ONLY`/`MKT_ONLY`/`IT_MKT`, logo & bộ 3 mascot gốc `AipmsFoxLoader`/`OctoAiMascot`/`FroggyChatMascot`, và không tự động push/merge/deploy).

- **Design System FPT Academic 02 (`lib/ui/app_theme.dart`, `lib/ui/aipms_colors.dart`, `lib/ui/mobile_components.dart`, `docs/mobile/academic/tokens.json`):**
  - Chuẩn hóa toàn bộ bảng màu học thuật sáng: Primary Blue `#0066B3`, Confirmation Green `#0B7B52`, Warning Amber `#A16207`, Danger Red `#BE2638`, Canvas `#F7F9FC`, Dark Call Stage `#111622`/`#1C2333`, giữ FPT Orange `#F37021` **chỉ dành cho nhận diện thương hiệu** (0 nút CTA cam, 0 viền cảnh báo cam ngoài nhận diện).
  - Bổ sung bộ component dùng chung: `AcademicHeroCard`, `AcademicAction` (`ActionIntent.primary`/`confirm`/`secondary`/`danger`), `AcademicNotice` (`NoticeTone.info`/`waiting`/`success`/`danger`), `AcademicFileRow` (ẩn chuỗi MIME thô, dùng định dạng ngắn `PDF`/`DOCX`/`XLSX`/`ZIP` + `ScanStatusBadge`), `AcademicTokens` (radius/spacing/`minTouch = 48dp`).
  - Bảo vệ tự động bằng `test/design_tokens_guard_test.dart` (**5/5 PASS**: 0 raw `Color(0x...)`/`Colors.*` ngoài file theme, 0 CTA/viền cam trong `lib/features/**`, đối chiếu WCAG 2.1 AA).
- **Khắc phục triệt để 6 lỗi P0 & toàn bộ hạng mục P1/P2 trên 161 khung giao diện (`docs/mobile/academic/coverage.csv`):**
  - **P0-1 (AI phi-chấm-điểm):** Chuẩn hóa copy `SubmissionPreflightScreen` & `DefenseMockScreen` (xóa nhãn chấm điểm/đạt, chỉ giữ luyện tập phản biện & rà soát mục).
  - **P0-2 (Octo-AI):** Đồng bộ định dạng đính kèm `PDF · DOCX · TXT · MD ≤ 10 MB` giữa UI và validator (không quảng cáo ảnh khi chưa hỗ trợ); gỡ lối tắt FAP lệch ngữ cảnh khỏi `AiHomeScreen`.
  - **P0-3 (Thuật ngữ V5.2 tiếng Việt):** Xóa sạch chuỗi kỹ thuật/thuật ngữ V4 (`Core Gate`, `Silent Member`, `Critical`, `Pinned`, `Gate`) trên Tasks, Anchored Comments, Pinned Resources, Health Heatmap, Supervisor Requests và Dashboard.
  - **P0-4 (Lộ trình 15 tuần SV):** Sửa bug highlight bước 4 (`Xác nhận`, index `3`), cho phép chạm điều hướng trực tiếp từng bước (chặn bước tương lai bằng bottom sheet rõ ràng), bổ sung dải nhịp tuần `T2..CN` & đổi Hero sang `AcademicHeroCard` sáng.
  - **P0-5 (Phê duyệt 2 cấp & Minh chứng):** Sửa lỗi kiểm tra `action['code'] == 'approve_task'`, bổ sung tab `Minh chứng` tải/xem trước/xóa tệp trực tiếp trên `TaskDetailScreen` (`GET/POST/DELETE /api/v1/tasks/{id}/evidence`), bổ sung gom/tải minh chứng trên `ReportEditorScreen` & `ReportDetailScreen` (`/api/v1/progress-reports/{id}/evidence`).
  - **P0-6 (Bàn giao cuối kỳ `IT_MKT` & SHA-256):** Phân nhóm 3 phần `Chung & Tích hợp` / `Phần Marketing (MKT)` / `Phần Kỹ thuật (IT)` trên `FinalLockScreen`, hiển thị đầy đủ mã kiểm chứng 64 ký tự SHA-256 kèm nút sao chép 1 chạm, nút xanh `ActionIntent.confirm` & nút trả về sửa viền đỏ, xem trước an toàn mọi tệp.
  - **P1/P2 (Nhóm 1–10):** `ChampionBoxVotingScreen` giữ 5 nút `1..5` (48dp) trên **1 hàng ngang duy nhất** tại `320dp` & `360dp@1.3x` + CTA `Sang Bàn giao cuối kỳ`; `SafeDocumentPreviewSheet` chặn `PENDING`/`SCANNING`/`QUARANTINED`/`INFECTED`/`FAILED` **trước khi gọi `/safe-preview` hoặc `/download`** và ẩn raw MIME; `VideoMeetingScreen` áp dụng Dark Call Stage (`#111622`) + đồng hồ `MM:SS` + lưới 2 cột; `ProjectChannelsScreen` tự ẩn tab ngoài phạm vi đơn ngành & thay chạm đơn bằng giữ lâu + nút `more_horiz`; `CalendarScreen` thêm dải tuần `T2..CN`; `InboxScreen` thêm chip lọc danh mục & huy hiệu quá hạn N1; `ProfileScreen` bổ sung sheet đổi/xóa ảnh đại diện & nút xóa bộ nhớ đệm cục bộ; `AdminPlatformOverviewSection` hiển thị `'Lỗi tải dữ liệu'` + nút thử lại khi API lỗi (**tuyệt đối không hiển thị số `0` giả**).
  - **Màn Đăng nhập Toàn màn hình (`SignInScreen` Mẫu 2 + Kiểu 2A & Mascot Cóc Vàng FPT):** Thêm tài sản `assets/mascots/aipms-golden-toad.png` (`512×512` nền trong suốt) cùng widget hiệu ứng `AipmsGoldenToadHero` (hào quang ánh kim, ánh lướt kim loại chéo, quỹ đạo sao xoay ngược chiều, bồng bềnh theo bóng đổ, chạm bật sao 6 cánh, tự dừng khi Reduced Motion); bố cục Bottom Sheet tràn đáy kèm dải hành trình 4 bước (`Nhóm → Tiến độ → Bảo vệ → ✦ Cóc Vàng`), lời chào tự nhiên `Chào mừng bạn!`, chân trang căn giữa và bỏ toàn bộ số phiên bản khỏi màn Đăng nhập.
  - **Audit Bảo toàn Tính năng, Không Chỉ số Ảo & Hiệu năng Tương tác:** Đối chiếu 100% route với `676` endpoint OpenAPI BE thật — sửa `StudentResultScreen` từ `/deliverables/lock-status` sang `/final-submission/lock-status` đúng `PreDefenseLockStatusDto` và chỉ hiển thị từng dòng checklist khi endpoint BE thực sự trả dữ liệu; gỡ thanh tiến độ `0%`/`0/100` giả khi giá trị số null trên `PortfolioOverviewSection` và `ai_suite_screens.dart`; bọc `RepaintBoundary` trên toàn bộ hoạt ảnh mascot (`AipmsFoxLoader`, `AipmsLoginFoxHero`, `AipmsGoldenToadHero`, `TriRibbonWaveBackground`).

| Cổng kiểm chứng FPT Academic 02 | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**110 files, 0 changed**) |
| Static analysis (`flutter analyze`) | **Đạt** | **No issues found** (`0 errors, 0 warnings, 0 infos`) |
| Unit / Widget / Design Guard / Acceptance (`flutter test`) | **Đạt (175 / 175)** | Toàn bộ 160 test hồi quy + 5 test `design_tokens_guard_test.dart` + 10 test `academic_edition_acceptance_test.dart` (A01–A30, P0-1..P0-6, kiểm tra không hiện checklist/chỉ số giả khi BE lỗi, 4-Viewport Matrix `390×844`, `360×800@1.3x`, `320×667@2.0x`, `812×375 + 244dp IME`). 0 test bị xóa hoặc vô hiệu hóa. |
| Android Instrumented E2E (`emulator-5554`) | **Đạt (6 / 6)** | `flutter test integration_test/app_e2e_test.dart -d emulator-5554`: `E2E-01` → `E2E-06` toàn bộ PASS (`43s`) trực tiếp trên Android emulator sau toàn bộ chỉnh sửa UI/UX & Login Cóc Vàng 2A. |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + Wasm dry run succeeded. |
| Android Release APK (R8 Minify + Shrink) | **Đạt** | `flutter build apk --release --dart-define-from-file=config/staging.json` (JDK 21 `F:\tools\jdk-21`) → `build/app/outputs/flutter-apk/app-release.apk` (**101.75 MB**, 98.1% icon tree-shake, 0 lỗi R8/ProGuard). |
| Android Debug APK Build (Staging) | **Đạt** | `flutter build apk --debug --dart-define-from-file=config/staging.json` → `build/app/outputs/flutter-apk/app-debug.apk` (**238.91 MB**). |
| Live Android Emulator Visual & Logcat Check | **Đạt (0 crash)** | Cài và mở `vn.edu.aipms.ai_pms_mobile/.MainActivity` trên `emulator-5554`; xác minh trực quan màn `Đăng nhập` (Cóc Vàng FPT + Kiểu 2A) và `Quên mật khẩu` (0 PII); `adb logcat -d -s AndroidRuntime:E flutter:E ActivityManager:E` ghi nhận **0 lỗi / 0 crash**. |
| Phụ thuộc Backend & Thiết bị vật lý | **Ghi nhận trung thực** | Các luồng cần tài khoản thật trên Staging (`api-staging.khaidz.com`), LiveKit media 2 thiết bị vật lý, push FCM/APNs nền, Google Sign-In OAuth thật, và build iOS (cần macOS/Xcode) chưa nghiệm thu vật lý; mọi màn đều có trạng thái lỗi/dự phòng an toàn, không dùng dữ liệu mock hay số `0` giả trong production. |

## Nâng cấp Đồng bộ Backend V5.3 Seamless Execution (`v1.4.3+19`) — 16/12/2026

Đối chiếu trực tiếp mã nguồn Backend mới nhất trên `ai-pms-backend` `origin/develop` (`244a4f7`: merge V5.3 Seamless Execution `e096c10` / `63d1f9e`, fix SQL `6b05d86`, bật `PeerEvaluation__Enabled=true` trên staging `244a4f7`) và tham chiếu `ai-pms-frontend` (`eb1e2d8f`), triển khai đầy đủ 4 trụ cột V5.3 + banner hướng dẫn tài khoản sinh viên chưa xác minh (`PENDING`) trên `ai-pms-mobile` (baseline `240ead7`, giữ nguyên 0 dependency ngoài mới, 100% tuân thủ FPT Academic Edition 02).

- **Pha 1 — Error Mappers V5.3, Trạng thái & Tài khoản SV chưa xác minh (`PENDING`):**
  - `lib/core/network/v4_error_mapper.dart`, `lib/core/formatting/vietnamese_humanizer.dart`, `lib/features/workspace/workspace_models.dart`: Bổ sung đầy đủ 6 mã lỗi V5.3 (`BROADCAST_PROJECT_OUT_OF_SCOPE`, `ANNOTATION_ALREADY_PUBLISHED`, `CHAT_MESSAGE_NOT_PROMOTABLE`, `WEEKLY_FOCUS_LIMIT_EXCEEDED`, `STREAM_PDF_UNSUPPORTED`, `OFFICE_PDF_PREVIEW_DISABLED`), 2 mã hồ sơ học vụ (`ACADEMIC_PROFILE_NOT_VERIFIED`, `STUDENT_PROFILE_INELIGIBLE`), bảng trạng thái V5.3 (giữ nguyên `'VERIFIED' => 'Đã xác minh'`), và mở rộng `EntityTarget.supportedTypes` cho mọi thông báo V5.3.
  - `lib/features/dashboard/dashboard_model.dart`, `lib/features/dashboard/dashboard_screen.dart`: Đọc an toàn `context.academic.issues` (tương thích ngược khi `academic` vắng mặt), hiển thị banner hướng dẫn (`Key('student-unverified-academic-banner')`) cho sinh viên chưa xác minh chưa có nhóm, và gắn nhãn `Trọng tâm tuần` lên thẻ Next Actions có `isWeeklyFocus: true`.
- **Pha 2 — Trụ cột 4: Trọng tâm tuần (`WeeklyFocusScreen`) & Đối chiếu Báo cáo tuần:**
  - Tạo `lib/features/workspace/weekly_focus_screen.dart` (`GET/POST/DELETE /api/v1/projects/{id}/weekly-focus`, giới hạn `studentLimit`/`totalLimit`, tôn trọng quyền bỏ ghim theo vai trò `SUPERVISOR` vs `STUDENT`, lối tắt 1 chạm từ `TaskDetailScreen`, đồng bộ `WorkspaceSyncBus`).
  - Nhúng `WeeklyFocusComparisonSection` (`WeeklyFocusComparisonDto`) chỉ khi BE trả dữ liệu thật vào `ReportDetailScreen` (`activity_screen.dart`) và `ReportEditorScreen` (`report_editor_screen.dart` cả bản prefill lẫn bản nháp cũ).
- **Pha 3 — Trụ cột 3: Mốc kiểm tra chung Đa nhóm (`SupervisorBroadcastsScreen`):**
  - Tạo `lib/features/broadcasts/supervisor_broadcasts_screen.dart`: `LecturerBroadcastsScreen` (`GET/POST /api/v1/lecturer/broadcasts`, chọn 1..30 đồ án `ACTIVE`, duyệt `VERIFIED`/`NEEDS_REVISION` kèm `concurrencyToken` + tự tải lại khi `409`, nhắc nhở kèm xử lý `429 RATE_LIMITED`) và `ProjectBroadcastsScreen` (`GET /api/v1/projects/{id}/broadcasts`, `StudentOnly` Tiếp nhận kèm tạo Task/ghim Trọng tâm tuần & Gửi phản hồi chọn tệp thuộc đồ án từ `/api/v1/projects/{id}/files` hoặc tải tệp mới lên `linkedTaskId` qua `ParentType: 'TASK'`).
- **Pha 4 — Trụ cột 2: Chat-to-Action & SignalR `MessageLinksChanged`:**
  - `lib/core/realtime_hub_manager.dart`, `lib/features/chat/chat_controller.dart`, `lib/features/chat/chat_screen.dart`: Lắng nghe sự kiện SignalR `MessageLinksChanged` trên `/hubs/chat` để cập nhật `links` (`TASK`/`DECISION`/`EVIDENCE`) trực tiếp trên bong bóng tin nhắn mà không refetch lịch sử; hỗ trợ `promote-task`, `promote-decision`, `promote-evidence` trên hội thoại `kind == 'PROJECT'` (parse `projectId` cả dạng `String` lẫn `int` theo đúng `ChatConversationDto` BE), ẩn tuyệt đối trên hội thoại `DIRECT` và giữ nguyên tương thích ngược các luồng hiện hữu.
- **Pha 5 — Trụ cột 1: Nhận xét trực tiếp trên tài liệu (`DocumentAnnotationsSheet`) & Tích hợp Xem trước:**
  - Tạo `lib/features/gates_final/document_annotations_sheet.dart` (`GET/POST/PATCH/DELETE /api/v1/projects/{id}/document-annotations`, `publish-batch`, `replies`, `convert-to-task`, chuẩn hóa `targetId` theo `GATE_EVIDENCE`/`PROJECT_FILE`, kiểm tra giải trình khắc phục `5..1000` ký tự của SV và xử lý `409` concurrency).
  - Mở rộng `SafeDocumentPreviewSheet` với nút `Nhận xét tài liệu` trên `GateDetailScreen`, `FinalLockScreen`, `ProjectScreen`; bổ sung `TextControllerScope` (`lib/ui/keyboard_safe_sheet.dart`) đảm bảo mọi `TextEditingController` trong bottom sheet chỉ giải phóng sau khi kết thúc hoạt ảnh đóng (triệt tiêu hoàn toàn lỗi `used after being disposed`).
  - Kết nối đầy đủ `DeepLinkRouter`, bộ lọc `InboxScreen`, `ProjectScreen`, `SupervisorDashboardScreen` và `SupervisorProjectDetailScreen`.

| Cổng kiểm chứng V5.3 (`v1.4.3+19`) | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**114 files, 0 changed**) |
| Static analysis (`flutter analyze`) | **Đạt** | **No issues found** (`0 errors, 0 warnings, 0 infos`) |
| Full Automated Test Suite (`flutter test`) | **Đạt (189 / 189)** | 175 test hồi quy + 14 test mới `test/v53_seamless_execution_test.dart` (positive + negative `403`/`409`/`422`/`429`, Unverified Student banner, Weekly Focus + Report Comparison, Supervisor Broadcasts, Chat-to-Action `PROJECT` vs `DIRECT` + SignalR `MessageLinksChanged`, Document Annotations Lecturer/Student, `320×667@2.0x` zero-overflow). |
| Android Instrumented E2E (`emulator-5554`) | **Đạt (6 / 6)** | `flutter test integration_test/app_e2e_test.dart -d emulator-5554` (`Pixel_10_Pro`): `E2E-01` → `E2E-06` PASS (`49s`). |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + Wasm dry run succeeded (`66.2s`, 98.1% icon tree-shake). |
| Android Release APK (R8 Minify + Shrink) | **Đạt** | `flutter build apk --release --dart-define-from-file=config/staging.json` → `build/app/outputs/flutter-apk/app-release.apk` (**102.7 MB**, 0 lỗi R8/ProGuard). |
| Android Staging Debug APK & Emulator Smoke | **Đạt (0 crash)** | Cài sạch `app-debug.apk` bản Staging (`v1.4.3+19`) lên `emulator-5554`, khởi chạy `MainActivity` và kiểm tra `adb logcat` ghi nhận **0 lỗi / 0 crash**. |
| Phụ thuộc Backend & Môi trường thực tế | **Ghi nhận trung thực** | Các tương tác ghi dữ liệu live trên Staging (`api-staging.khaidz.com`), LiveKit 2 thiết bị vật lý, OAuth Google thật và build iOS cần xác minh trực tiếp với tài khoản/môi trường mục tiêu; nếu người dùng chạy thêm LDPlayer trên Windows (cần quyền mở cửa sổ LDPlayer), có thể cài trực tiếp cùng file APK vừa build tại `build/app/outputs/flutter-apk/app-debug.apk` hoặc `app-release.apk`. |

## Nâng cấp Mobile Kanban, Đồng bộ BE `244a4f7..571f366`, Xem PDF & Tactile UI Polish (`v1.4.4+20`) — 17/12/2026

Đối chiếu trực tiếp các commit mới nhất của `ai-pms-backend` (`244a4f7..571f366`: `571f366` annotation summary & thông báo xác minh/mở lại, `da6932e` bound milestone + disciplines/labels cho convert-to-task & promote-task, `294fe28` ẩn báo cáo tiến độ `DRAFT` khỏi non-student) cùng 4 endpoint V5.3 còn thiếu trên Mobile (`revision-checklist`, `PATCH` sửa nháp annotation, `stream-pdf` qua `preview-token`, `GET /projects/{id}/decisions`) và tinh chỉnh giao diện Tactile UI thuần mobile (từ mẫu tham chiếu chuẩn hóa sang 100% bảng màu FPT Academic 02, 0 dependency ngoài mới):

- **Pha 1 — Đồng bộ hợp đồng BE mới nhất (`571f366`, `da6932e`, `294fe28`) & 4 endpoint còn lại:**
  - Tạo `lib/features/workspace/project_decisions_screen.dart` (`ProjectDecisionsScreen` gọi `GET /api/v1/projects/{id}/decisions`, lọc theo `ALL`/`CHAT`/`MEETING`/`MANUAL`, nhảy trực tiếp tới `MeetingDetailScreen` / `ChatThreadScreen`); nối vào `ProjectScreen`, `SupervisorProjectDetailScreen` và pill `DECISION` trong `ChatThreadScreen`.
  - Nâng cấp `lib/features/gates_final/document_annotations_sheet.dart`: xuất `fetchDocumentAnnotationSummary` & `buildAnnotationSummaryBadge` (`GET .../document-annotations/summary`), tải song song `revision-checklist` khi `fileVersion > 1`, bổ sung `Sửa nháp` cho Giảng viên (`PATCH`), và nâng cấp `Tạo Công việc` (`convert-to-task`) theo `da6932e` (khóa `boundMilestoneId`, bổ sung ưu tiên, hạn, người phụ trách, `disciplines` dùng `role: 'PRIMARY'|'SUPPORTING'` và `labels`).
  - `lib/features/workspace/activity_screen.dart`: Ẩn chip lọc `'Bản nháp'` (`DRAFT`) cho vai trò không phải Sinh viên (`BE 294fe28`), thay dialog `_recordDecision` sang `KeyboardSafeSheet` + `TextControllerScope` (bỏ hẳn chuỗi `(append-only)` và sửa triệt để disposal controller), đồng thời nối `streamPdfFileId` & `annotationBadge` cho tệp đính kèm trong `ReportDetailScreen`.
  - `lib/features/workspace/project_quick_actions_screen.dart`, `lib/features/chat/chat_screen.dart`, `lib/core/routing/deep_link_router.dart`: Thêm badge nguồn V5.3 trên `ActionItemsScreen` (`DOCUMENT_ANNOTATION`, `SUPERVISOR_BROADCAST`, `MEETING`, `PROGRESS_REPORT`), thêm trường `labels` cho Chat `promote-task`, thêm `DOCUMENT_ANNOTATION_VERIFIED` & `DOCUMENT_ANNOTATION_REOPENED` vào `DeepLinkRouter`/`EntityTarget`.
- **Pha 2 — Bảng Kanban Mobile, Tạo Công việc & Xem/Tải bản PDF (`stream-pdf`):**
  - Tạo `lib/features/workspace/tasks_kanban_view.dart` & nâng cấp `lib/features/workspace/tasks_screen.dart`: Chuyển đổi 1 chạm `Danh sách` ↔ `Bảng Kanban` (5 cột `TODO`/`IN_PROGRESS`/`IN_REVIEW`/`DONE`/`BLOCKED`, nạp `pageSize=60`, `RepaintBoundary` trên thẻ Kanban, nút `Chuyển cột` kiểm tra quyền + `taskTransitions` bảo vệ Core Gate không hủy, bắt buộc lý do khi sang `BLOCKED`, tự tải lại khi gặp `409 STALE_CONCURRENCY_TOKEN`, phát `WorkspaceSyncBus`).
  - Nâng cấp `lib/features/workspace/task_editor_screen.dart`: Thêm `Nhãn / Tags` (`labels` gửi lên `POST /api/v1/tasks`), công tắc `Ghim ngay vào Trọng tâm tuần` (best-effort `POST /weekly-focus`), và **vá lỗi thực tế `PageStorageKey` crash** khi mở `ExpansionTile` `Tùy chọn nâng cao` chứa `HorizontalChoices` (`type 'bool' is not a subtype of type 'double?'`).
  - Nâng cấp `lib/ui/safe_document_preview_sheet.dart`: Thêm nút `Tải bản PDF` thực hiện đúng luồng 2 bước của BE (`POST /api/v1/files/{id}/preview-token` → `GET /api/v1/files/{id}/stream-pdf?token=...`), tự ẩn khi tệp đang quét/cách ly, xử lý sạch `422 STREAM_PDF_UNSUPPORTED`, và nối `streamPdfFileId` trên toàn bộ 10 điểm xem trước tệp đồ án.
- **Pha 3 — Tactile UI Polish, Live Annotation Summary Badges & Cổng FPTU Quick Sheet:**
  - `lib/ui/mobile_components.dart`: Nâng cấp `AcademicHeroCard` với lớp phủ chuyển sắc mềm theo `AppColors.primarySoft` (0 màu cứng) và `AcademicFileRow` có mã màu viền/icon theo định dạng tệp (`PDF`, `XLSX`/`CSV`, `ZIP`, `DOCX`) cùng tham số `annotationBadge` gắn trực tiếp badge nhận xét thật từ BE `571f366` trên `ProjectScreen`, `GateDetailScreen`, `FinalLockScreen`, `ReportDetailScreen` và `ProjectTrackingScreen`.
  - Tạo `lib/ui/fptu_portal_sheet.dart` (`showFptuPortalSheet`: truy cập nhanh **FLM · EduNext · FAP**) và gắn lối tắt `Cổng FPTU` vào `DashboardScreen`.

| Cổng kiểm chứng V5.3.1 (`v1.4.4+20`) | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**118 files, 0 changed**) |
| Static analysis (`flutter analyze`) | **Đạt** | **No issues found** (`0 errors, 0 warnings, 0 infos`) |
| Full Automated Test Suite (`flutter test`) | **Đạt (200 / 200)** | 189 test hồi quy + 11 test mới `test/v531_kanban_parity_ui_test.dart` (Kanban 5 cột + `BLOCKED` validation + Core Gate + `409` reload, `TaskEditorScreen` labels + weekly focus + fix `ExpansionTile`/`PageStorageKey`, `stream-pdf` 2 bước + ẩn khi `QUARANTINED` + `422`, `DocumentAnnotationsSheet` `summary`/`revision-checklist`/`PATCH` draft/`convert-to-task` `boundMilestoneId` + `PRIMARY`/`SUPPORTING` + `labels`, ẩn chip `DRAFT` cho GV, `ProjectDecisionsScreen`, `ActionItemsScreen` source badges, `FptuPortalSheet`, và ma trận không tràn `320×667@2.0x`). `design_tokens_guard_test.dart` & `v52_mobile_fptu_test.dart` pass 100%. |
| Android Instrumented E2E (`emulator-5554`) | **Đạt (6 / 6)** | `flutter test integration_test/app_e2e_test.dart -d emulator-5554` (`Pixel_10_Pro` API 36): `E2E-01` → `E2E-06` PASS (`53s`). |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + Wasm dry run succeeded (`92.5s`, 98.1% icon tree-shake). |
| Android Release APK (R8 Minify + Shrink) | **Đạt** | `flutter build apk --release --dart-define-from-file=config/staging.json` → `build/app/outputs/flutter-apk/app-release.apk` (**102.9 MB**, 98.0% icon tree-shake, 0 lỗi R8/ProGuard). |
| Android Staging Debug APK & Emulator Smoke | **Đạt (0 crash)** | Build sạch cả `app-release.apk` & `app-debug.apk` (`v1.4.4+20`), cài đặt và khởi chạy trực tiếp `vn.edu.aipms.ai_pms_mobile/.MainActivity` trên `emulator-5554`, kiểm tra `dumpsys package` & `adb logcat` ghi nhận **0 lỗi / 0 crash**. |

## Hoàn thiện Phòng họp Video LiveKit & Kiểm chứng E2E Live trên Staging (`v1.4.4+20`) — 17/12/2026

Đối chiếu toàn diện hợp đồng Backend `MeetingVideoController` (5 route: `GET session`, `POST start`, `POST join`, `POST end`, `GET presence`) & `MeetingVideoAiController` (9 route) cùng Web `MeetingVideoPresencePanel.tsx` trên nhánh `develop` (từ `7a88452`, 0 dependency ngoài mới, không chạm BE/FE):

- **Dữ liệu hiện diện phòng họp (`lib/features/meetings/video_presence_sheet.dart`, `activity_screen.dart`, `video_meeting_screen.dart`):**
  - Bổ sung `showVideoPresenceSheet` & `formatVideoPresenceDuration` nối `GET /api/v1/meetings/{id}/video/presence`, hiển thị số người đã tham gia, số người đang kết nối realtime, thời lượng kết nối, số lần vào, thời điểm vào/rời cuối và đối chiếu trạng thái điểm danh (khớp 1:1 Web `MeetingVideoPresencePanel.tsx`), mở theo yêu cầu (on-demand) từ cả `MeetingDetailScreen` (`Dữ liệu hiện diện phòng họp`) và nút AppBar `Hiện diện` trên `VideoMeetingScreen`.
- **Nâng cấp Phòng họp Video LiveKit (`lib/features/meetings/video_meeting_screen.dart`):**
  - Bổ sung 2 chip tùy chọn trước khi vào phòng tại Lobby (`Micro: Tắt sẵn`, `Camera: Tắt sẵn`, mặc định tắt và bật best-effort sau khi kết nối mà không làm gián đoạn phiên họp khi thiết bị không có phần cứng).
  - Lắng nghe đầy đủ sự kiện LiveKit thời gian thực (`RoomReconnectingEvent`, `RoomReconnectedEvent`, `ParticipantConnectedEvent`, `ParticipantDisconnectedEvent`, `TrackSubscribedEvent`, `TrackUnsubscribedEvent`, `TrackMutedEvent`, `TrackUnmutedEvent`, `ActiveSpeakersChangedEvent`).
  - Bổ sung sân khấu riêng cho luồng chia sẻ màn hình từ Web (`TrackSource.screenShareVideo`) trong `_ScreenShareStageCard` hỗ trợ phóng to chụm 2 ngón (`InteractiveViewer 1.0x–3.0x`) + trang xem toàn màn hình `_FullscreenVideoTrackPage` (`1.0x–4.0x`, cũng hỗ trợ chạm mở rộng từ ô camera).
  - Khắc phục lỗi tương phản tiêu đề `AppBar` bị tối trên nền Dark Call Stage (`#111622`) phát hiện trực tiếp trong quá trình kiểm thử live trên LDPlayer 9 (cập nhật `titleTextStyle` & `shape` dùng `AppColors.onNavy` / `AppColors.callSurface` cho cả `VideoMeetingScreen` và `_FullscreenVideoTrackPage`).
- **Đồng bộ cấu hình phiên bản:** Cập nhật `"APP_VERSION": "1.4.4"` trong `config/staging.json` và `config/production.json`.

| Cổng kiểm chứng Video LiveKit (`v1.4.4+20`) | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**120 files, 0 changed**) |
| Static analysis (`flutter analyze`) | **Đạt** | **No issues found** (`0 errors, 0 warnings, 0 infos`) |
| Full Automated Test Suite (`flutter test`) | **Đạt (206 / 206)** | 200 test hồi quy + 6 test mới `test/video_meeting_v532_test.dart` (format thời lượng hiện diện, kiểm tra positive/negative `VideoCredential`, `showVideoPresenceSheet` xử lý `403` + thử lại thành công, Lobby pre-join chips + `POST /start` + on-demand Presence, nút Presence trên `MeetingDetailScreen`, và không tràn ở `320×667@2.0x`). `design_tokens_guard_test.dart` & `task_interaction_test.dart` pass 100%. |
| Live Staging LiveKit E2E (LDPlayer 9 `emulator-5554`) | **Đạt (0 crash)** | Kiểm chứng trực tiếp với Staging thật (`https://api-staging.khaidz.com`, `Meeting #100019`): `MeetingDetailScreen` → `Dữ liệu hiện diện` → `Lobby` → `Mở phòng họp` (`POST /video/start`) → `Tham gia phòng` (`POST /video/join` + bắt tay LiveKit WSS thực tế: `Đã kết nối · 00:04 · Trực tiếp`, đồng hồ đếm thực) → `Hiện diện trực tiếp` (webhook LiveKit cập nhật `1 đang kết nối` realtime) → `Meeting AI Copilot` (`Transcript` & `Tỷ lệ phát biểu`) → `Kết thúc phòng cho mọi người` (`POST /video/end`, khôi phục sạch trạng thái `ENDED`). Xác minh trực quan fix tương phản tiêu đề Dark Call Stage; `adb logcat -d -s AndroidRuntime:E flutter:E ActivityManager:E` ghi nhận **0 lỗi / 0 crash**. |
| Android Release APK (R8 Minify + Shrink) | **Đạt** | `flutter build apk --release --dart-define-from-file=config/staging.json` → `build/app/outputs/flutter-apk/app-release.apk` (**102.94 MB**, 98.0% icon tree-shake, 0 lỗi R8/ProGuard). |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + Wasm dry run succeeded (`76.3s`, 98.0% icon tree-shake). |
| Ghi nhận giới hạn môi trường emulator | **Trung thực** | Luồng kết nối 1 máy trên LDPlayer 9 xác minh trọn vẹn LiveKit WSS signaling, presence webhook, AI Copilot và điều khiển phòng; kiểm thử camera/micro 2 thiết bị thật (cùng Web/Mobile chia sẻ màn hình song song) nên chạy thêm trên thiết bị vật lý có phần cứng camera/mic. |

## Lộ trình Mốc 1–4, Thông báo Hệ thống Thực, Nhắc họp trước 30 phút & Bong bóng Chat Nổi (`v1.4.4+20`) — 17/12/2026

Triển khai trực tiếp trong `ai-pms-mobile/` (từ `dd0a518`, 0 dependency ngoài mới trong `pubspec.yaml`/`pubspec.lock`, không chạm BE/FE, 100% tuân thủ FPT Academic Edition 02):

- **Chuẩn hóa nhãn Lộ trình Đồ án (`dashboard_screen.dart`, `project_screen.dart`, `supervisor_screens.dart`):**
  - Cập nhật dải lộ trình 5 bước trên `DashboardScreen` (`_StudentJourneyStrip`) từ `Đề cương → Chặng 1–3 → Mốc 4 & Voting → Xác nhận → EduNext` sang **`Đề cương → Mốc 1–4 → Voting → Xác nhận → Nộp bài`**, đồng bộ thông điệp bước khóa (`_handleJourneyStepTap`) và lối tắt `Mốc 1–4` / `Tiến trình Mốc 1–4`.
- **Tầng Thông báo Hệ thống Thực, Báo nhắc Lịch họp trước 30 phút & Bong bóng Chat Nổi Ngoài App (Android Kotlin Native — API 23–35):**
  - Tạo 8 lớp native Kotlin dưới `android/app/src/main/kotlin/vn/edu/aipms/ai_pms_mobile/` (`AipmsNotificationPrefs.kt`, `AipmsNotificationHelper.kt`, `MeetingReminderReceiver.kt`, `BootCompletedReceiver.kt`, `NotificationReplyReceiver.kt`, `ChatHeadOverlayService.kt`, `AipmsBackgroundSyncService.kt`, `MainActivity.kt`) cùng biểu tượng thanh trạng thái đơn sắc `res/drawable/ic_stat_aipms.xml`, khai báo quyền & thành phần trong `AndroidManifest.xml`, `build.gradle.kts` (`androidx.core:core-ktx:1.13.1`) và giữ lớp R8 trong `proguard-rules.pro`.
  - **4 Notification Channels chuẩn Android:** `aipms_meetings` (HIGH — nhắc lịch họp trước 30 phút kèm nút `Mở chi tiết họp`), `aipms_chat_messages` (HIGH — `MessagingStyle` + `RemoteInput` `Trả lời nhanh` trực tiếp từ thanh thông báo + Android 11+ `ShortcutManagerCompat` & `BubbleMetadata`), `aipms_general` (HIGH — thông báo đồ án/công việc), `aipms_background_sync` (MIN, im lặng — giữ đồng bộ thông báo nền khi thoát app).
  - **Nhắc lịch họp chính xác trước 30 phút (`AlarmManager` + `BootCompletedReceiver`):** Tự động đồng bộ lịch `MEETING` & `STAGE_REVIEW_SESSION` từ `/api/v1/calendar`, đặt báo nhắc chính xác tại `startAt - 30 phút` (khôi phục lại sau khởi động lại máy, tự hủy sạch khi đăng xuất hoặc hủy họp).
  - **Bong bóng Chat Nổi ngoài màn hình kiểu Messenger (`ChatHeadOverlayService.kt`):** Hoạt động trực tiếp trên cả Android 9 (LDPlayer 9) lẫn Android 10–16 qua `SYSTEM_ALERT_WINDOW` (`TYPE_APPLICATION_OVERLAY`): nút tròn nổi có huy hiệu số tin chưa đọc, kéo thả hút cạnh màn hình + vùng `✕` đóng, thẻ xem trước tự hiện khi có tin mới, chạm mở hộp **Nhắn tin nhanh ngoài app** gửi thẳng `POST /api/v1/chat/conversations/{id}/messages` mà không cần mở ứng dụng.
  - **Dịch vụ nền `AipmsBackgroundSyncService` (`foregroundServiceType="dataSync"`):** Chạy nhẹ khi người dùng thu nhỏ app về màn hình chính để tiếp tục bắn thông báo hệ thống thực và bật bong bóng chat ngoài máy khi có tin nhắn/thông báo mới; tự dừng và xóa sạch phiên đăng nhập trên thiết bị khi đăng xuất hoặc gặp `401`.
- **Tích hợp Flutter (`native_notification_bridge.dart`, `device_notification_coordinator.dart`, `in_app_chat_bubble.dart`, `app.dart`, `chat_screen.dart`, `profile_screen.dart`):**
  - Cầu nối `MethodChannel` (`vn.edu.aipms/native_notifications`) an toàn đa nền tảng (Web/Test tự fallback), gắn trực tiếp vào `RealtimeHubManager` (bắn OS notification tức thì khi có sự kiện SignalR), `WorkspaceSyncBus` (tự đồng bộ lại báo nhắc họp 30 phút), vòng đời `AppLifecycleState` và deep-link khi chạm thông báo.
  - Bổ sung **Bong bóng Chat Nổi trong ứng dụng (`InAppChatBubbleOverlay`)** có biểu tượng F-Froggy kéo thả hút cạnh, huy hiệu chưa đọc, thẻ xem trước tin nhắn, bảng `Bong bóng chat nhanh` có nút ghim từng hội thoại ra ngoài màn hình (`Ghim ra bong bóng ngoài máy`) và nút ghim ngay trên AppBar `ChatThreadScreen`.
  - Bổ sung mục cài đặt **`Thông báo di động & Bong bóng chat`** trong `ProfileScreen` (trạng thái quyền, công tắc bật/tắt thông báo hệ thống, nhắc họp trước 30 phút kèm số lịch đã đặt, bong bóng chat nổi, chạy nền, nút cấp quyền 1 chạm và nút `Thử thông báo & bong bóng`).

| Cổng kiểm chứng Thông báo & Bong bóng Chat (`v1.4.4+20`) | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**124 files, 0 changed**) |
| Static analysis (`flutter analyze`) | **Đạt** | **No issues found** (`0 errors, 0 warnings, 0 infos`) |
| Full Automated Test Suite (`flutter test`) | **Đạt (211 / 211)** | 206 test hồi quy + 5 test mới `test/notifications_chat_bubble_v533_test.dart` (trích xuất lịch họp & tính mốc `startAt - 30 phút`, vòng đời `DeviceNotificationCoordinator` + xóa sạch khi đăng xuất, nhãn Lộ trình `Mốc 1–4` / `Voting` / `Xác nhận` / `Nộp bài`, `InAppChatBubbleOverlay` + bảng ghim bong bóng ngoài máy, và thẻ cài đặt `ProfileScreen` không tràn tại `320×667@2.0x`). `design_tokens_guard_test.dart` pass 100%. |
| Live Android E2E trên LDPlayer 9 (`emulator-5554`, API 28) | **Đạt (0 crash)** | Cài đặt Staging `app-debug.apk` trực tiếp lên LDPlayer 9, xác minh trực quan: Lộ trình `Đề cương → Mốc 1–4 → Voting → Xác nhận → Nộp bài`, bong bóng F-Froggy kéo thả trong app, bảng `Bong bóng chat nhanh`, mục cài đặt `ProfileScreen`, **thông báo hệ thống thực** trên thanh trạng thái + khay thông báo (biểu tượng đơn sắc AI-PMS "A", nhắc họp `Sắp họp sau 30 phút` kèm nút `Mở chi tiết họp`, tin nhắn có nút `Trả lời nhanh` Direct Reply), và **bong bóng chat nổi ngoài màn hình chính Android + hộp trả lời nhanh ngoài app** khi đã thoát ra Home Screen. `adb logcat -d -s AndroidRuntime:E flutter:E ActivityManager:E` ghi nhận **0 lỗi / 0 crash**. |
| Android Release APK (R8 Minify + Shrink) | **Đạt** | `flutter build apk --release --dart-define-from-file=config/staging.json` → `build/app/outputs/flutter-apk/app-release.apk` (**103.30 MB**, 98.0% icon tree-shake, 0 lỗi R8/ProGuard với toàn bộ 8 lớp Kotlin native). |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + Wasm dry run succeeded (`71.3s`, 98.0% icon tree-shake). |

## Tinh gọn 1 Bong bóng Chat Đủ tính năng, Việt hóa Toàn diện, Điểm danh Trưởng nhóm & Đủ thông tin Công việc (`v1.4.4+20`) — 18/12/2026

Triển khai trực tiếp trong `ai-pms-mobile/` (từ `02774ff`, 0 dependency ngoài mới, không chạm BE/FE):

- **Thống nhất đúng 1 bong bóng chat nổi & gỡ bỏ bong bóng cóc trùng lặp (`ChatHeadOverlayService.kt`, `MainActivity.kt`, `app.dart`, `profile_screen.dart`, `chat_screen.dart`):**
  - Xóa hoàn toàn `lib/features/chat/in_app_chat_bubble.dart` và gỡ lớp phủ `InAppChatBubbleOverlay` trong `app.dart` (chỉ giữ biểu tượng F-Froggy cố định trên AppBar).
  - Khắc phục lỗi góc vuông lộ ra quanh viền tròn trên Android 9 (`ChatHeadOverlayService.kt`) bằng `R.drawable.launch_logo` nền trong suốt kết hợp `clipToOutline = true` trong khung `GradientDrawable.OVAL` viền `#0066B3`.
  - Nâng cấp cửa sổ nổi của bong bóng chat duy nhất thành giao diện **3 chế độ đầy đủ chức năng ngoài app**:
    1. **Hội thoại & Nhóm** (`GET /api/v1/chat/conversations?pageSize=30`): lọc `Tất cả` / `Nhóm đồ án` / `Cá nhân`, hiện huy hiệu chưa đọc và xem trước tin cuối.
    2. **+ Nhắn người mới** (`GET /api/v1/chat/recipients?search=...` → `POST /api/v1/chat/conversations/direct`): tìm kiếm và chọn trực tiếp từng thành viên/giảng viên để mở hội thoại 1-1.
    3. **Đoạn chat trực tiếp**: tải lịch sử tin nhắn thật (`GET .../messages`), tự đánh dấu đã đọc (`PUT .../read`), gửi tin/trả lời (`POST .../messages` kèm `replyToMessageId`), chạm tin nhắn mở thanh thao tác thả biểu cảm `👍❤️😂🎉🙏` (`PUT`/`DELETE .../reactions`), `Trả lời`, `Sửa` (`PATCH`), `Thu hồi` (`POST .../recall`), nút `←` quay lại danh sách, `↻` làm mới và `Mở app`.
  - Bổ sung nút `Mở bong bóng chat` (`ProfileScreen`) và nút bật bong bóng trên AppBar `ChatInboxScreen` mở thẳng danh sách chọn nhóm/người nhắn.
- **Việt hóa triệt để `WEEKLY`, `Review Gate` & các nhãn tiếng Anh còn sót (`vietnamese_humanizer.dart`, `dashboard_screen.dart`, `calendar_screen.dart`, `supervisor_screens.dart`, `activity_screen.dart`, `meeting_ai_copilot_screen.dart`, `tasks_screen.dart`, `task_editor_screen.dart`, `task_v4_sheets.dart`, `tasks_kanban_view.dart`, `project_screen.dart`, `project_quick_actions_screen.dart`, `chat_screen.dart`, `document_annotations_sheet.dart`, `supervisor_broadcasts_screen.dart`, `deep_link_router.dart`):**
  - Mở rộng `humanizeDisplayText` chạy `humanizeStageTitle` trước (`Review Gate 1/2/3`, `Review Gate G1` → `Chặng 1/2/3`), chuyển `WEEKLY` → `tuần`, `BIWEEKLY` → `2 tuần`, `MONTHLY` → `tháng`, `AD_HOC` → `đột xuất`, `Action Item(s)` → `Việc cần làm`, `Meeting AI Copilot` → `Trợ lý họp AI`; áp dụng vào Việc cần xử lý ngay, Hạn cần theo dõi, Lịch tổng hợp, Hàng đợi GVHD và Tiêu đề cuộc họp.
  - Việt hóa toàn bộ nhãn cứng còn tiếng Anh: `RSVP` → `Điểm danh`, `Transcript` → `Lời thoại`, `Agenda` → `Nội dung họp`, `AI Coach` → `Cố vấn AI`, `Action Items` → `Việc cần làm`, `Sprint` → `Đợt làm việc`, `Backlog` → `Kho chờ`, `Story Points` / `SP` → `Điểm độ khó` / `điểm`, `Bảng Kanban` → `Bảng cột`, `Milestone` → `Mốc tiến độ`, `Task #` → `Công việc #`.
- **Điểm danh cuộc họp cho Trưởng nhóm / Người chủ trì / GVHD (`activity_screen.dart`, `workspace_models.dart`, `mobile_components.dart`):**
  - Bổ sung phân quyền `_canManageAttendance` nhận diện Trưởng nhóm (`team.leaderUserId` / `isLeader` / vai trò `LEADER`), người tạo lịch họp, GVHD/Admin hoặc quyền chỉnh sửa biên bản.
  - Bổ sung bảng **`Điểm danh cuộc họp`** (`_markAttendance`) mở từ ô `Điểm danh nhóm` hoặc nút `Điểm danh` ngay tại mục `Người tham gia & Điểm danh`: hỗ trợ nút 1 chạm `Đánh dấu có mặt đủ tất cả`, chuyển từng thành viên giữa `Có mặt` (`ATTENDED`) / `Vắng mặt` (`ABSENT`) / `Chưa điểm danh` (`INVITED`), hiển thị phản hồi trước họp và lưu qua `PUT /api/v1/meetings/{id}/notes` (`attendances`) mà vẫn bảo toàn biên bản & `concurrencyToken`.
- **Hoàn thiện đầy đủ trường dữ liệu & Quản lý phụ thuộc trên Chi tiết Công việc (`tasks_screen.dart`):**
  - Bổ sung đầy đủ các trường từ `TaskDto`: chip `#nhãn` ngay phần đầu, `Mốc tiến độ` (tự giải tên mốc qua `/api/v1/milestones/project/{projectId}`), `Đợt làm việc` (`Kho chờ` khi chưa gắn), `Hoàn thành lúc`, `Bị chặn từ`, `Người tạo` kèm thời điểm tạo, `Cập nhật gần nhất`, thẻ `Công việc cha` chạm mở trực tiếp khi có `parentTaskId`.
  - Bổ sung thêm/gỡ **Công việc phụ thuộc** (`POST /api/v1/tasks/dependency` & `DELETE /api/v1/tasks/{id}/dependency/{depId}`) cho người có quyền `update_task`.

| Cổng kiểm chứng Đợt hoàn thiện UI/Chat/Attendance/Task (`v1.4.4+20`) | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**123 files, 0 changed**) |
| Static analysis (`flutter analyze`) | **Đạt** | **No issues found** (`0 errors, 0 warnings, 0 infos`) |
| Full Automated Test Suite (`flutter test`) | **Đạt (213 / 213)** | 210 test hồi quy + 3 test mới (`humanizeDisplayText` cho `WEEKLY`/`Review Gate`/`Action Items`, luồng Trưởng nhóm điểm danh `PUT /meetings/{id}/notes`, và `TaskDetailScreen` hiển thị đủ trường `TaskDto` + `POST /tasks/dependency`), đồng thời gia cố `TC-PERF-01` tránh lệch múi giờ qua nửa đêm. `design_tokens_guard_test.dart` pass 100%. |
| Live Android E2E trên LDPlayer 9 (`emulator-5554`, API 28) | **Đạt (0 crash)** | Xác minh trực tiếp trên Staging: (1) Màn hình chính sạch, không còn bong bóng cóc trùng; (2) Việc cần xử lý ngay hiện `Hoàn tất báo cáo tuần` & `Chặng 1/2/3` (0 chữ `WEEKLY`/`Review Gate`); (3) `Meeting #100019` hiện nút `Điểm danh nhóm` & mở bảng `Điểm danh cuộc họp` đủ 3 thành viên cho Trưởng nhóm; (4) `TASK-70078` hiện đủ `#documentation`, `Mốc tiến độ`, `Đợt làm việc`, `Hoàn thành lúc`, `5 điểm`, `Công việc phụ thuộc + Thêm`; (5) Ngoài màn hình chính Android, bong bóng tròn AI-PMS sắc nét không còn góc vuông, mở cửa sổ chọn `Hội thoại & Nhóm` / `+ Nhắn người mới`, mở hội thoại 1-1 thật, gửi tin trực tiếp, chạm mở thanh `👍❤️😂🎉🙏 · Trả lời · Sửa · Thu hồi` và thu hồi tin thành công; `adb logcat` ghi nhận **0 lỗi / 0 crash**. |
| Android Release APK (R8 Minify + Shrink) | **Đạt** | `flutter build apk --release --dart-define-from-file=config/staging.json` → `build/app/outputs/flutter-apk/app-release.apk` (**103.3 MB**, 97.9% icon tree-shake, 0 lỗi R8/ProGuard). |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + Wasm dry run succeeded (`71.7s`, 98.0% icon tree-shake). |

## Cải thiện Đa vai trò (GV 3 mũ, Bộ môn/Admin), Chuông báo Lịch họp 30p Chạm tắt, Biểu đồ, Alert Đồng bộ & Quét lỗi Toàn diện (`v1.4.4+20`) — 18/12/2026

Triển khai trực tiếp trong `ai-pms-mobile/` (từ `7c7f655`, 0 dependency ngoài mới, 0 thay đổi `ai-pms-backend`/`ai-pms-frontend`, tuân thủ 100% FPT Academic Edition 02 & quy chế V5.2):

- **Kiến trúc Đa vai trò, Không gian Giảng viên 3 mũ (D17 COI) & Khả năng quan sát cho Bộ môn/Admin (`project_role_context.dart`, `auth_controller.dart`, `supervisor_screens.dart`, `lecturer_assignments_screen.dart`, `portfolio_dashboard_screen.dart`, `dashboard_screen.dart`, `deep_link_router.dart`, `app.dart`):**
  - Tạo `lib/core/auth/project_role_context.dart` cung cấp `ProjectRoleContext.resolve` (giải rõ quyền Trưởng nhóm, Thành viên, GVHD Chính, Mentor MKT, Phản biện Chặng theo D17 COI, Bộ môn chủ trì/phối hợp theo `V5-POL-03`, Admin) và `LecturerProjectRoster.load` gộp dữ liệu live từ `/dashboards/supervisor` + `/supervisors/assignments?status=ACTIVE` (hiện đầy đủ đồ án Mentor MKT trước đây bị ẩn) + `/reviewers/me/gate-assignments` (parse an toàn `AssignedReviewItemDto.ProjectId` dạng `String` và `ProjectName`, tách biệt chặt D17 COI).
  - Nâng cấp `SupervisorDashboardScreen` & `SupervisorProjectsScreen` với biểu đồ phân bổ 3 vai trò học vụ (`GVHD Chính` / `Mentor MKT` / `Phản biện`), bộ lọc theo vai trò học vụ đảm bảo lọc `Phản biện Chặng` không bao giờ hiển thị đồ án đang hướng dẫn chính, và lọc `Rủi ro` chỉ khớp cảnh báo rủi ro thật. Nâng cấp `LecturerAssignmentsScreen` cho phép chạm `Xem minh chứng & góp ý` vào thẳng `GateDetailScreen`.
  - Nâng cấp `SupervisorProjectDetailScreen` với vòng tiến độ `AcademicProgressRing`, tên GVHD Chính / Mentor MKT thật, chế độ xem giám sát cho Bộ môn (`DEPARTMENT_STAFF` / `HEAD_OF_DEPARTMENT`), lối tắt Chat nhóm gọn trên AppBar; nâng cấp `DashboardScreen` thêm bộ chuyển góc nhìn Bộ môn / Quản trị cho tài khoản kiêm nhiệm `ADMIN + DEPARTMENT_STAFF`, và bật F-Froggy Chat cho Bộ môn; nối bộ lọc `?riskLevel=` server-side trên `PortfolioOverviewSection`.
- **Chuông báo Lịch họp Trước 30 phút (Phát chuông thật + Rung + Chạm tắt tức thì) (`MeetingAlarmRingService.kt`, `AipmsNotificationHelper.kt`, `AipmsNotificationPrefs.kt`, `MeetingReminderReceiver.kt`, `MainActivity.kt`, `AndroidManifest.xml`, `native_notification_bridge.dart`, `device_notification_coordinator.dart`, `app.dart`, `activity_screen.dart`, `profile_screen.dart`):**
  - Tạo Foreground Service `MeetingAlarmRingService.kt` trên kênh `aipms_meeting_alarm` (`USAGE_ALARM`, lặp nhạc chuông `TYPE_ALARM`→`TYPE_RINGTONE`→`TYPE_NOTIFICATION` + rung theo nhịp + tự dừng an toàn sau 60s), thông báo ưu tiên cao kèm nút **`Tắt chuông`**, **`Mở lịch họp`** và chạm thân thông báo để tắt chuông + điều hướng ngay.
  - Bổ sung thanh **`_MeetingAlarmRingingBanner`** động trên đầu workspace (chạm **`Tắt chuông`** dừng tức thì service + chuông), thẻ **`Chuông báo trước 30 phút`** trong `MeetingDetailScreen` (hiện giờ reo cụ thể, tắt/bật chuông riêng từng cuộc họp, nút `Nghe thử chuông`), và công tắc `Chuông reo nhắc lịch họp (trước 30 phút)` + nút `Thử chuông báo họp` trong `ProfileScreen` (bảo đảm khi bấm thử điều hướng sạch sang `CalendarScreen`).
- **Biểu đồ/Sơ đồ Trực quan, Tinh gọn UI/UX & Hệ thống Alert/Báo lỗi Điều kiện Đồng bộ (`data_visuals.dart`, `app_theme.dart`, `mobile_components.dart`, `remote_page.dart`, `api_client.dart`, `v4_error_mapper.dart`, `project_screen.dart`, `tasks_screen.dart`, `gate_timeline_screen.dart`, `final_lock_screen.dart`):**
  - Tạo thư viện biểu đồ thuần Flutter SDK `lib/ui/data_visuals.dart` (0 package ngoài, 100% token `AppColors`, tuân thủ `disableAnimations`): `AcademicProgressRing`, `SegmentedDistributionBar`, `VisualFlowStepper` — triển khai trên Dashboard SV, Đồ án SV/GV, Danh sách Công việc, Điểm danh cuộc họp, Tiến trình Chặng, Bàn giao cuối kỳ, Giảng viên 3 mũ và Tổng quan Bộ môn.
  - Thống nhất toàn bộ cảnh báo (`FeedbackBanner`, `AttentionBanner`, `Notice`) về `AcademicNotice` có thanh nhấn sắc thái bên trái, badge icon và hoạt ảnh vào nhẹ; thêm `showAppFeedbackSnackBar`.
  - Siết `ApiException.requiresReload` chỉ kích hoạt với mã xung đột phiên bản thật (không ghi đè lỗi điều kiện nghiệp vụ `409` như `PEER_VOTING_REQUIRED`, `MENTOR_MKT_REVIEW_REQUIRED`, `EVIDENCE_REQUIRED`); mở rộng 30+ mã lỗi V5.2/V5.3, hiển thị `fieldErrors` ở cả `400`/`422` và giữ chi tiết tiếng Việt an toàn ở `410`.
- **Quét & Vá lỗi Toàn diện trên toàn bộ ứng dụng:**
  - Vá lỗi P0 **Bảng cột Kanban** (`tasks_kanban_view.dart`): đổi `PATCH` → `PUT`, `'status'` → `'newStatus'`, `'blockedReason'` → `'reason'` khớp đúng `TasksController` BE, bổ sung kiểm tra lý do khi mở lại công việc từ `DONE`.
  - Vá lỗi P0 **404 mốc tiến độ** (`/api/v1/projects/{id}/milestones` → `/api/v1/milestones/project/{id}`) trên `chat_screen.dart`, `document_annotations_sheet.dart`, `supervisor_broadcasts_screen.dart`; thêm tải danh sách thành viên cho `convert-to-task`.
  - Vá lỗi P0 **parse `latestArtifact` DTO** trên `gate_detail_screen.dart` và nối xem trước PDF/tải/nhận xét `GATE_EVIDENCE` (`safe_document_preview_sheet.dart`).
  - Gỡ form gọi endpoint `410` `defense/evaluate-answer` & điểm `/100` trên `ai_suite_screens.dart` (chuyển Pre-flight sang tỉ lệ mục đầy đủ trung tính); sửa ép kiểu `as num` không an toàn trên `tasks_screen.dart`, `lecturer_assignments_screen.dart`, `lecturer_health_heatmap_screen.dart`, `project_role_context.dart`; siết `https://` cho link EduNext & hiện biên nhận EduNext cho GVHD Chính; phân quyền Trưởng nhóm mở Box Voting Mốc 4 và ẩn nút khỏi Admin (tránh 403); Việt hóa `'DECIDED' => 'Đã kết luận'`.

| Cổng kiểm chứng Đợt Cải thiện Toàn diện V5.3.5 (`v1.4.4+20`) | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**126 files, 0 changed**) |
| Static analysis (`flutter analyze`) | **Đạt** | **No issues found** (`0 errors, 0 warnings, 0 infos`) |
| Full Automated Test Suite (`flutter test`) | **Đạt (223 / 223)** | 213 test hồi quy + 10 test mới trong `test/v535_roles_alarm_charts_audit_test.dart` (Error/409/422/410, Lecturer 3-Hat D17 COI với `projectId` dạng `String` thực tế, `LecturerAssignmentsScreen` → `GateDetailScreen` `latestArtifact`, Dual Admin+DeptStaff switcher & `?riskLevel=HIGH`, Alarm Bell banner & tap-to-silence, Meeting Bell card + mute + Leader attendance, Box Voting M4 Leader vs Admin, Kanban `PUT`/`newStatus`/`reason` + reopen, và Charts/Notice Zero-Overflow tại `320×667@2.0x`). `design_tokens_guard_test.dart` pass 100%. |
| Live Android Multi-Role E2E trên LDPlayer 9 (`emulator-5554`, API 28) | **Đạt (0 crash)** | Xác minh trực tiếp trên Staging với cả tài khoản Sinh viên Trưởng nhóm (Trang chủ `AcademicProgressRing`, Công việc biểu đồ phân bổ, Đồ án Hero + Bento cân đối, Chi tiết lịch họp hiện thẻ `Chuông báo trước 30 phút` + `Điểm danh nhóm`, kích hoạt `MeetingAlarmRingService` foreground thật trên kênh `aipms_meeting_alarm` kèm heads-up & shade `TẮT CHUÔNG`/`MỞ LỊCH HỌP` + banner trong app, chạm tắt dừng service tức thì về `(nothing)`) và tài khoản Giảng viên (`Phân bổ theo vai trò học vụ` hiển thị thực tế `GVHD Chính: 6 · Mentor MKT: 1 · Phản biện: 1`, bộ lọc 3 vai trò trên tab Đồ án, Chi tiết đồ án có `AcademicProgressRing` + tên GVHD Chính & Mentor MKT thật, màn `Phản biện Chặng` D17 COI với nút `Xem minh chứng & góp ý`). `adb logcat -d -s AndroidRuntime:E flutter:E MeetingAlarmRingService:E` ghi nhận **0 lỗi / 0 crash**. |
| Android Release APK (R8 Minify + Shrink) | **Đạt** | `flutter build apk --release --dart-define-from-file=config/staging.json` → `build/app/outputs/flutter-apk/app-release.apk` (**103.7 MB**, 97.9% icon tree-shake, 0 lỗi R8/ProGuard). |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + Wasm dry run succeeded (`74.3s`, 97.9% icon tree-shake). |
| Ghi nhận đồng bộ phía Backend (ngoài phạm vi Mobile) | **Lưu ý kỹ thuật** | Trên `ai-pms-backend`, `MeetingValidators.cs:77` yêu cầu trạng thái điểm danh `"ATTENDED"`/`"ABSENT"`, trong khi `PeerEvaluationService.cs:585` đang đếm `mp.AttendanceStatus == "PRESENT"`. Mobile gửi đúng `"ATTENDED"`/`"ABSENT"` theo validator hiện hành; đội BE cần chuẩn hóa `PeerEvaluationService.cs:585` chấp nhận `"ATTENDED" || "PRESENT"`. |

## Kiểm toán Toàn diện 10 Pha (5 Wave Dart + Native Android Kotlin) & Vòng hồi quy V5.4 (`v1.4.6+22`) — 18/12/2026

Thực hiện trọn vẹn chu trình kiểm toán chuyên sâu 10 pha trên toàn bộ mã nguồn `ai-pms-mobile` (92 file Dart, 10 file Android Kotlin, `AndroidManifest.xml`, `build.gradle.kts`, 36 file kiểm thử) đối chiếu 1:1 với mã nguồn C# Controllers/DTOs/Validators thực tế của `ai-pms-backend` (`origin/develop @ 571f366`), `ai-pms-frontend` và đặc tả `AI-PMS_CORE_BUSINESS_SPEC_V5_FPTU.md`. Phạm vi chỉnh sửa cô lập 100% trong `ai-pms-mobile` (`0` thay đổi BE/FE, `0` dependency ngoài mới, `0` thông tin đăng nhập/bí mật trong git).

- **Wave 1 (Core, Auth, RBAC, Push, Routing, Offline Cache, APK Updater):**
  - Tạo `lib/features/auth/password_policy.dart` chuẩn hóa quy tắc mật khẩu khớp `AuthLifecycleValidators.cs:44-52` (`10–128` ký tự, chữ hoa, chữ thường, chữ số, ký tự đặc biệt + `PasswordCriteriaBadges` trực quan trên Reset / Force Change / Change Password) và `lib/core/upload_policy_helper.dart` khớp 1:1 `UploadValidator.cs:13-21` (MIME chuẩn + giới hạn 20 MB tệp đồ án, 15 MB âm thanh họp, 10 MB tệp chat, 2 MB ảnh đại diện).
  - Vá P0 `PushNotificationPayload.fromMap` cho phép loại điều hướng không cần `entityId` (`INBOX`, `CHAT_INBOX`, `CALENDAR`, `MEETING`, `STAGE_REVIEW_SESSION`); vá `ProjectRoleContext` đọc đúng `academicScope['leadDepartmentId']` và fail-closed cho `DEPARTMENT_STAFF` phối hợp; vá thứ tự định tuyến `WEEKLY_FOCUS` trước `TASK` và không gán nhầm `DraftId`/`ReviewId` làm `projectId`; vá `ApkUpdateService` chọn đúng gói APK theo danh sách ABI thiết bị qua kênh `vn.edu.aipms/native_notifications`; vá lệch đồng hồ CORS (`hasServerDate`) và ngân sách lưu trữ `OfflineCacheStore` theo độ dài byte UTF-8 thật.
- **Wave 2 (Dashboard, Workspace, Tasks/Kanban, Meetings, Reports, Broadcasts, Channels):**
  - Vá P0 `MeetingEditorScreen` gửi đúng `meetingDeliveryMode: 'REMOTE'` (khớp `MeetingDeliveryRules.cs:13-14`, bỏ `'ONLINE'`) + kiểm tra chặt `https://`; vá P0 `DashboardScreen` kiểm tra các trường bên trong `edunextReceipt` thay vì chỉ `!= null` và hiện `'Quá hạn'` khi hạn đã qua; vá P0 `TasksScreen` truyền `projectId` đầy đủ khi ghim Trọng tâm tuần & chuẩn hóa MIME/20 MB tải minh chứng; vá `ActivityScreen` đọc `rawEv['attachedFiles']` trước và siết phân quyền `ProjectRoleContext` (chặn bẫy `403` cho Phản biện Chặng / Thành viên thường); vá `TasksKanbanView` (`approve_task` cho `DONE`, lý do `BLOCKED` 15–1000 ký tự, lý do mở lại cho cả `DONE` và `CANCELLED`); vá `ReportEditorScreen` giữ màn hình sau `Lưu nháp` & gắn `meetingIds`; vá `SupervisorBroadcastsScreen` chọn mốc hoạt động mặc định, giới hạn 12 giờ nhắc nhở và bắt buộc ghi chú khi `NEEDS_REVISION`; vá `ProjectChannelsScreen` nhận diện chuyên ngành từ `trackCode`/`majorCode` và giải tên người gửi từ thành viên nhóm.
- **Wave 3 (Review Gates, Annotations, Box Voting, Final Handover, Results):**
  - Vá P0 `GateDetailScreen` parse an toàn `StudentGateRequirementDto.Id` dạng `String` và `latestVersion` dạng `Map`/`num`, sử dụng `streamPdfTokenPath` 2 bước ký token tải PDF, dùng khóa ổn định `reqId` cho `GATE_EVIDENCE` (khớp lịch sử `v1→v2`), hỗ trợ `isLinkOnlyArtifact`, **và xử lý fallback sạch khi `/checklist` trả `403` (checklist ở trạng thái nháp theo quy chế BE N6 cho Sinh viên — lỗi P0 thực tế phát hiện trong E2E trên LDPlayer 9)**; vá `DocumentAnnotationsSheet` sửa giá trị ưu tiên `'URGENT'` → `'CRITICAL'` (khớp `CreateTaskCommandValidator.cs:8`) và khóa thao tác khi `readOnly` / offline; vá `PeerEvaluationScreen` dùng phép so sánh nguyên chính xác `pts * N < 70`, validate trước `PUT /mine`, fail-closed cho Admin, và tránh lỗi `RenderAnimatedSize` khi bật Reduce Motion (`disableAnimations: true`); vá `FinalLockScreen` tách `reviewConcurrencyToken` cho đa Mentor và giới hạn độ dài biên nhận EduNext.
- **Wave 4 (Admin/Department Portfolio, Health Heatmap, Supervisor, Calendar & Shared UI):**
  - Vá P0 `AdminPlatformOverviewSection` đọc `activeAccounts` từ `/dashboards/me`; vá `PortfolioOverviewSection` bổ sung chip lọc `CRITICAL` (`Nghiêm trọng`) và đọc `brief['meta']?['generatedAt']`; vá P0 `LecturerHealthHeatmapScreen` ánh xạ đủ 5 tín hiệu thật của BE `HealthPulseSignalsDto` (`evidenceReadyPercent`, `totalMandatoryGateRequirements`, `blockedOver48hCount`, `weeklyReportsLast14Days`, `interdisciplinaryBalanceRatio`), ẩn các thẻ số 0 giả khi `INSUFFICIENT_DATA` và tự tải lại trong `didUpdateWidget`; tinh gọn `SafeDocumentPreviewSheet` (nút PDF & Tải xuống xếp ngang tiết kiệm chiều cao) và `KeyboardSafeSheet` (ngưỡng cuộn đơn 360dp).
- **Wave 5 (Chat, Inbox, AI Suite, Copilot, Profile & Native Android 15 Kotlin):**
  - Đồng bộ danh sách cảm xúc chuẩn BE 6 biểu tượng (`👍 ❤️ 😂 😮 😢 🙏`) và độ ưu tiên `'CRITICAL'` ở cả `ChatThreadScreen` và `ChatHeadOverlayService.kt`; chuẩn hóa tải tệp Chat (10 MB, tối đa 10 tệp), Profile avatar (2 MB PNG/JPG, bỏ WebP), Meeting Audio Copilot (15 MB); sửa lọc `InboxScreen` theo `notificationType`/`relatedEntityType` kèm trạng thái trống sạch; nâng cấp `DeviceNotificationCoordinator` tự đồng bộ token JWT mới xoay vòng xuống tầng Native.
  - Hardening toàn diện Android 15 (`targetSdk 35`) trong Kotlin: mã hóa `accessToken` tại chỗ bằng Android Keystore `AES/GCM/NoPadding` (`AipmsNotificationPrefs.kt`); chuyển `MeetingAlarmRingService` sang `foregroundServiceType="mediaPlayback"` + `AudioFocusRequest` + `VibrationAttributes.USAGE_ALARM` + `MeetingAlarmStopReceiver` (BroadcastReceiver thay `getService` tránh lỗi Android 12+); thêm `onTimeout` API 35 & chuẩn hóa độ chính xác 7 chữ số thập phân `.NET` cho `parseIsoUtcMs` (xóa lệch +20,5 phút) + đồng bộ cả `STAGE_REVIEW_SESSION` và xóa lịch đã hủy trong `AipmsBackgroundSyncService.kt`; gỡ khởi chạy `dataSync` FGS khỏi `BootCompletedReceiver.kt`; bổ sung `getSupportedAbis`, `canScheduleExactAlarms`, `openExactAlarmSettings` trong `MainActivity.kt`; thêm xác nhận 2 chạm thu hồi, giới hạn 4000 ký tự, `try/catch` toàn bộ `windowManager.addView`, đổi thông báo lỗi sang tiếng Việt thân thiện và cập nhật biên khung xoay màn hình trong `ChatHeadOverlayService.kt`.

| Cổng kiểm chứng Đợt Kiểm toán Toàn diện 10 Pha (`v1.4.6+22`) | Trạng thái | Bằng chứng thực tế |
| --- | --- | --- |
| Dart format (CI Gate) | **Đạt** | `dart format --output=none --set-exit-if-changed lib test integration_test` (**129 files, 0 changed**) |
| Static analysis (`flutter analyze --no-pub`) | **Đạt** | **No issues found** (`0 errors, 0 warnings, 0 infos`) |
| Full Automated Test Suite (`flutter test --no-pub`) | **Đạt (239 / 239)** | 223 test hồi quy + **16 test mới** trong `test/v540_comprehensive_audit_regression_test.dart` phủ đủ 5 Wave + `320×667@2.0x` Zero-Overflow + trường hợp `/checklist` trả `403` cho Sinh viên; `design_tokens_guard_test.dart` pass 100%. |
| Live Android Multi-Role E2E trên LDPlayer 9 (`emulator-5554`, API 28) | **Đạt (0 crash)** | Xác minh trực tiếp trên Staging qua 3 vai trò: (1) **Giảng viên IT** (`Tổng quan 3 mũ`, `Chi tiết đồ án`, `Sức khỏe & Heatmap` hiện sống đủ 4 thẻ tín hiệu `HealthPulseSignalsDto`, `Phản biện Chặng` D17 COI, lọc `Hộp thư → Họp & Báo cáo`, Đăng xuất sạch); (2) **Sinh viên Trưởng nhóm** (`Tổng quan Mốc 1–4 / Voting / Xác nhận`, `Đồ án`, `Công việc & Bảng cột`, `Trò chuyện`); (3) **Sinh viên Thành viên** (xác nhận ẩn nút tạo cuộc họp tại `Lịch họp`, xem trước `SafeDocumentPreviewSheet` chân trang 2 nút gọn, và xác minh trực tiếp trước/sau bản vá P0 `Chặng 1` hiện đủ 3 yêu cầu minh chứng bắt buộc không còn lỗi `403`). `adb logcat -d -s AndroidRuntime:E flutter:E MeetingAlarmRingService:E ChatHeadOverlayService:E` ghi nhận **0 crash / 0 exception**. |
| Android Release APK (R8 Minify + Shrink) | **Đạt** | `flutter build apk --release --dart-define-from-file=config/staging.json` → `build/app/outputs/flutter-apk/app-release.apk` (**104.0 MB**, 89.8s, 97.9% icon tree-shake, 0 lỗi Kotlin/R8/ProGuard). |
| Web Release Build (Staging) | **Đạt** | `flutter build web --release --dart-define-from-file=config/staging.json` → `√ Built build\web` + `Wasm dry run succeeded` (`72.6s`, 97.9% icon tree-shake). |
| Cô lập phạm vi & Bảo mật | **Đạt** | `ai-pms-backend` và `ai-pms-frontend` giữ nguyên `0` file thay đổi; `pubspec.yaml` chỉ nâng phiên bản `1.4.5+21 → 1.4.6+22` (`0` dependency ngoài mới); không lưu mật khẩu/token/dữ liệu cá nhân trong repo. |
| Hạng mục phía Backend (chỉ ghi nhận, không chỉnh sửa BE) | **Đã liệt kê 20 mục** | Đã đối chiếu rõ từng `path:line` trên `ai-pms-backend` (gồm mật khẩu SQL cứng trong `appsettings.json:3`, tệp `AiSuiteService.Submissions.cs` còn nhãn V4, `ProjectHubService.ChatAndComments.cs:75-79` `Take(100)` từ đầu, lệch `PRESENT` vs `ATTENDED`, thiếu chuẩn hóa `TargetId` của `GATE_EVIDENCE`, thiếu `WithExposedHeaders("Date")` trên CORS, v.v.) để đội BE xử lý độc lập. |













## 1.5.0+26 · 20/12/2026

- Flutter 3.50.0 trên Windows. Baseline `33da78b` đạt 272 test. Vòng kiểm tra sau sửa đạt 276 test, `flutter analyze` sạch, Android debug và web release build được với `config/staging.json`. Xem kết quả CI trên PR cho commit cuối.
- `lib/features/workspace/task_editor_screen.dart:483` giữ kiểm tra quyền trước khi lưu. POST `/api/v1/tasks` tại dòng 600. Đã thử giờ UTC+7, thiếu ngành chính, nhãn, phân công và xung đột cập nhật bằng API giả lập.
- `lib/ui/safe_document_preview_sheet.dart:320` tìm trích dẫn, dòng 345 mở PDF có xác thực. Backend `9746634` khai báo GET `/api/v1/files/{id}/stream-pdf` trong `FilesController.cs:105`, bản minh chứng tại `ReviewGatesController.cs:156` và `/api/v1/projects/{projectId}/document-annotations` tại `DocumentAnnotationsController.cs:15`. Không thay đổi các bảng `tasks`, `files` và `document_annotations` (`AipmsDbContext.cs:1765,499` và `AipmsDbContext.V53SeamlessExecution.cs:32`).
- `lib/features/meetings/video_meeting_screen.dart:641,835` dùng LiveKit data cho chat trong phòng và phản ứng. Đã kiểm tra gói tin lỗi và quá dài. Chưa xác minh cuộc gọi nhiều thiết bị hoặc biến đổi nền camera.
- Cài đặt tại `lib/features/profile/profile_screen.dart:899`, màu tối tại `lib/ui/app_theme.dart:834`. Tiếng Anh áp dụng cho điều hướng và các nhãn chính, một số màn hình chuyên sâu và thông báo còn tiếng Việt.
- Chưa kiểm tra iOS, dữ liệu thật hoặc bản phát hành đã ký trong vòng test cục bộ này.

### LDPlayer 9 · Android 9 API 28

Dùng gói QA độc lập và MockClient, hai trang PDF mẫu có bảng. Đã mở trang 2 qua callback nhận xét và quay về trang 1, đổi theme tối và English, kiểm tra màn tạo việc với tên trống và thiếu ngành chính. Sửa kích thước nút điều hướng PDF, độ tương phản biểu tượng và dịch thêm lỗi nhập liệu sau vòng này. API thật và chất lượng truyền video nhiều máy chưa được xác nhận.
