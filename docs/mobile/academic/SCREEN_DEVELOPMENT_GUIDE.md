# Quy chuẩn phát triển màn hình mới — AI-PMS Mobile V5.2 (FPT Academic 02)

> Áp dụng bắt buộc cho mọi màn hình, bottom sheet, dialog và component mới trên `ai-pms-mobile`.  
> Nguồn chân lý token: `docs/mobile/academic/tokens.json` · Triển khai Flutter: `lib/ui/app_theme.dart`, `lib/ui/aipms_colors.dart`, `lib/ui/mobile_components.dart`.

---

## 1. Phân tách màu sắc bắt buộc (FPT Academic 02)

Mọi màu sắc **phải** gọi qua `AppColors.*` hoặc `AipmsColors` theme extension. **Cấm** dùng `Color(0x...)` hoặc `Colors.*` trực tiếp trong `lib/features/**` (được khóa cứng bởi `test/design_tokens_guard_test.dart`).

### 1.1 Màu hành động (`ActionIntent` — dùng cho `AcademicAction` / nút chính)

| Ý định | Token | Mã màu | Khi dùng |
|---|---|---|---|
| **Primary (Hành động chính)** | `ActionIntent.primary` (`AppColors.primary`) | `#0066B3` (pressed `#00538F`) | Đăng nhập, Lưu, Tạo, Gửi duyệt, Nộp báo cáo, Mở cổng FLM/EduNext/FAP, Thử lại |
| **Confirm (Xác nhận tích cực)** | `ActionIntent.confirm` (`AppColors.confirm`) | `#0B7B52` (pressed `#075F3F`) | Nghiệm thu việc, Chấp nhận lời mời / yêu cầu hướng dẫn, Xác nhận phần MKT đạt, Xác nhận phiên bản cuối, Khóa biên bản (tự động gắn icon dấu tích `Icons.check`) |
| **Danger (Cảnh báo phá hủy / Trả về)** | `ActionIntent.danger` (`AppColors.danger`) | `#BE2638` (pressed `#94182A`) | Nút xác nhận cuối bên trong Dialog/Sheet Trả về sửa, Xóa công việc, Hủy lịch họp, Kết thúc phòng |
| **Secondary Danger (trên màn chính)** | `OutlinedButton` viền `AppColors.dangerBorder` + chữ `AppColors.danger` | Nền trong suốt | Nút **Trả về sửa**, **Từ chối**, **Đăng xuất** trên màn hình chính (không dùng nút đỏ đặc chen ngang nút chính) |
| **Disabled (Vô hiệu hóa)** | `AppColors.disabledFill` / `AppColors.disabledInk` | `#DFE7EE` / `#526175` | Luôn có nền xám + chữ xám tương phản ≥ 4.5:1 (không chỉ hạ `Opacity`) |

### 1.2 Màu trạng thái (`NoticeTone` — dùng cho `AcademicNotice`, `StatusBadge`)

| Trạng thái | Token | Nền / Chữ | Nguyên tắc |
|---|---|---|---|
| **Thông tin** | `NoticeTone.info` | `#EFF6FF` / `#005B9E` | Hướng dẫn, gợi ý FLM/Web, bối cảnh |
| **Đang chờ / Cần chú ý** | `NoticeTone.waiting` | `#FFFBEB` / `#A16207` | Chờ Mentor MKT, sắp hạn, chờ quét virus — **không bao giờ dùng màu hổ phách cho nút bấm** |
| **Thành công / Đạt** | `NoticeTone.success` | `#E8F9F1` / `#086644` | Đạt Chặng, Đã xác nhận, Tệp an toàn |
| **Lỗi / Chặn / Quá hạn** | `NoticeTone.problem` | `#FFF1F2` / `#B52033` | Quá hạn, bị chặn, từ chối quyền, tệp cách ly |

### 1.3 Màu nhận diện thương hiệu & Ngoại lệ

- **Cam FPT (`#F37021` — `AppColors.brandOrange`)**: **CHỈ** dùng cho yếu tố trang trí thương hiệu (Logo, thanh `FptTriRibbonBar` thứ tự `#0066B3 → #0DB14B → #F37021`, sóng nền `TriRibbonWaveBackground`, linh vật `AipmsFoxLoader`). **Cấm tuyệt đối** dùng màu cam cho CTA, chữ nhỏ hoặc viền trạng thái.
- **Thẻ chuyên ngành (`MajorTag`)**: Tách biệt khỏi màu trạng thái — `IT/SE` dùng xanh học thuật (`#005B9E` trên `#EFF6FF`), `MKT` dùng tím (`#6435A8` trên `#F3EFFF`).
- **Phòng họp video LiveKit**: Ngoại lệ duy nhất sử dụng nền tối `AppColors.callStage` (`#111622`) và bề mặt `AppColors.callSurface` (`#1C2333`) khi đã kết nối phòng họp.

---

## 2. Hình học, Kiểu chữ & Chạm tối thiểu

- **Nhịp khoảng cách (`AcademicTokens`)**: `4 / 8 / 12 / 16 / 20 / 24 dp`. Lề ngang màn hình dùng `AcademicTokens.edgePadding(context)` (`16 dp` chuẩn, tự co `12 dp` dưới `360 dp`).
- **Bo góc**: Control/input/nút `12 dp` (`radiusControl`), thẻ `16 dp` (`radiusCard`), bottom sheet `24 dp` (`radiusSheet`).
- **Vùng chạm tối thiểu**: Mọi nút, chip, hàng tương tác tối thiểu `48 × 48 dp` (`AcademicTokens.minTouch`).
- **Chữ số đồng bộ cột**: Mọi số điểm (Box Voting 100 điểm), bộ đếm giờ cuộc họp, phần trăm tiến độ dùng `FontFeature.tabularFigures()`.
- **Nền sáng làm chủ đạo**: Dùng `AcademicHeroCard` (thẻ trắng trên nền `#F6F8FB` kèm dải FPT Tri-Ribbon `3 dp` ở đỉnh) thay cho `NavyHeroCard` nền tối.
- **Tương phản WCAG AA**: Mọi cặp chữ trên nền bắt buộc đạt tỷ lệ tương phản ≥ `4.5:1`.

---

## 3. Bộ Component Chuẩn Tái Sử Dụng

| Mục đích | Widget chuẩn | File |
|---|---|---|
| Tiêu đề khối đầu màn hình | `AcademicHeroCard` | `lib/ui/mobile_components.dart` |
| Nút hành động chính có ngữ nghĩa | `AcademicAction(intent: ...)` | `lib/ui/app_theme.dart` |
| Thông báo trạng thái / cảnh báo tách khỏi nút | `AcademicNotice(tone: ...)` | `lib/ui/app_theme.dart` |
| Tệp đính kèm + định dạng ngắn + trạng thái quét | `AcademicFileRow` + `humanizeFileFormat` | `lib/ui/mobile_components.dart` |
| Xem trước tệp an toàn (PDF/DOCX/XLSX/ZIP/Ảnh) | `showSafeDocumentPreviewSheet(...)` | `lib/ui/safe_document_preview_sheet.dart` |
| Xác nhận thao tác tác động cao (before → after) | `showImpactDiffSheet(confirmIntent: ...)` | `lib/ui/impact_diff_sheet.dart` |
| Bottom sheet có ô nhập liệu / nút sticky | `KeyboardSafeSheet(footer: ...)` | `lib/ui/keyboard_safe_sheet.dart` |
| Màn tải dữ liệu từ API có pull-to-refresh & retry | `RemotePage<T>` / `PagedRecords` | `lib/ui/remote_page.dart` / `paged_records.dart` |
| Mascot thương hiệu (giữ nguyên) | `AipmsFoxLoader`, `OctoAiMascot`, `FroggyChatMascot` | `lib/ui/mascot_widgets.dart` |

---

## 4. Hợp đồng 6 Trạng thái & Dự phòng An toàn

Mọi màn hình mới bắt buộc hỗ trợ đầy đủ **6 trạng thái**:
1. **Đang tải**: Dùng `ShimmerSkeleton` hoặc `AipmsFoxLoader` (không để màn trắng).
2. **Có dữ liệu**: Hiển thị đầy đủ theo vai trò & tuyến đồ án (`IT_ONLY`, `MKT_ONLY`, `IT_MKT`).
3. **Trống**: Dùng `EmptyStateCard` có icon, câu hướng dẫn ngắn và nút hành động tiếp theo (nếu hợp lệ).
4. **Lỗi + Thử lại**: Dùng `Notice(errorText(error), retry: ...)` — **tuyệt đối không hiển thị số `0` giả hoặc tự giả lập kết quả thành công** khi endpoint lỗi (`404`/`500`/`503`).
5. **Ngoại tuyến chỉ đọc**: Dùng `OfflineCacheStore` + `OfflineCacheBanner(savedAtUtc:, onRetry:)`, tự vô hiệu hóa thao tác ghi khi ngoại tuyến.
6. **Hạn chế quyền (`403` / `410` / `D18` / `N1` / `D17`)**: Xóa sạch buffer dữ liệu cũ (không rò rỉ giữa các đồ án/kênh) và hiển thị lý do rõ ràng bằng `AcademicNotice`.

---

## 5. Ràng buộc Kỹ thuật & Nghiệp vụ V5.2

1. **Import Flutter Material**: Chỉ dùng `import 'package:material_ui/material_ui.dart';` — cấm `package:flutter/material.dart` trong `lib/` (kiểm tra tự động bởi `v52_mobile_fptu_test.dart`).
2. **Xem trước tệp an toàn**: Mọi điểm chạm xem tệp (Công việc, Báo cáo, Chặng, Bàn giao cuối, Kho tài liệu, Chat, Tài liệu Bộ môn) **bắt buộc** đi qua `showSafeDocumentPreviewSheet`. Các trạng thái `PENDING`, `SCANNING`, `QUARANTINED`, `INFECTED`, `FAILED` phải bị chặn **trước khi gọi** `/safe-preview` hoặc `/download`. Không bao giờ hiển thị chuỗi MIME thô (`application/vnd.openxmlformats...`).
3. **Từ vựng V5.2 Phi-chấm-điểm**: Không sử dụng các cụm từ chấm điểm nội bộ hoặc V4 (`Cổng đánh giá`, `Đánh giá đồ án`, `Hội đồng chấm`, `Chấm nguội`, `Phúc khảo`, `Đánh giá chính thức`, `Chấm bởi AI`, `PASS / READY`). Luôn dùng `Chặng 1–3`, `Mốc 4`, `Phản biện Chặng`, `Bàn giao cuối kỳ`, `Xác nhận phiên bản cuối`, `Đề xuất Hội đồng`, `Kết quả đồ án (FAP)`.
4. **Giảm chuyển động (Reduced Motion)**: Mọi animation phải đi qua `AppMotion.duration(context, ...)` hoặc kiểm tra `MediaQuery.disableAnimationsOf(context)`.
5. **Tác động đồng thời**: Luôn truyền `concurrencyToken` trên các mutation và tự tải lại khi gặp `409 STALE_CONCURRENCY_TOKEN`.

---

## 6. Checklist Kiểm thử Trước Khi Merge

Mọi màn hình mới cần bổ sung widget test phủ tối thiểu **Ma trận 4 kích thước**:
- `390 × 844 @ 1.0x` (chuẩn điện thoại)
- `360 × 800 @ 1.3x` (màn nhỏ + chữ lớn)
- `320 × 667 @ 2.0x` (khả năng tiếp cận cực đại, zero overflow)
- `812 × 375` ngang kèm bàn phím `244 dp` (form & sheet nhập liệu)

Và chạy đủ 5 lệnh kiểm chứng:
```powershell
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
flutter build web --release --dart-define-from-file=config/staging.json
flutter build apk --debug --dart-define-from-file=config/staging.json
```
