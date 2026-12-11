# AI-PMS Mobile V5.2 (FPTU Edition) — UI/UX Canvas & Motion Architecture Specification

> **Target Platform:** Flutter `3.50.0 stable` · `package:material_ui/material_ui.dart` · Pure Flutter SDK Animations (0 third-party animation dependencies)  
> **Interactive Prototype:** Open [`index.html`](./index.html) in any browser to inspect all 5 canvases (`M1–M5`) across `390×844` / `360×800`, `textScale = 1.0x / 1.3x`, and `Reduced Motion`.  
> **Color Tokens:** Strictly locked 1:1 with `lib/ui/app_theme.dart` (`AppColors`) & `lib/ui/aipms_colors.dart` (`AipmsColors.light`) — WCAG AA ≥ 4.5:1 enforced by `test/design_tokens_guard_test.dart`.

---

## 1. Design Principles & Copywriting Budget (Thumb-Zone First)

| Constraint | Rule | Verification |
|---|---|---|
| **Touch Target** | ≥ `48×48dp` on every interactive chip, stepper, icon button, and CTA | Widget tests + `zero_overlap_uiux_matrix_test.dart` |
| **Safe Viewports** | Zero overflow at `360×800` & `320×667` with `textScale = 1.3x` (and `2.0x` resilience) | Responsive layout tests |
| **Copy Budget** | Card titles ≤ 5 words; subtitles ≤ 2 lines; 0 raw backend enum/policy codes | Humanizer + Terminology audit test |
| **CTA Hierarchy** | Max **1 Primary CTA** (`#C2410C` FPT Orange) per viewport, anchored in thumb zone | Canvas M1–M5 review |
| **Reduced Motion** | `AppMotion.duration(context, base)` → `Duration.zero` when `disableAnimations == true` | Unit & widget tests |
| **FPTU Terminology** | `Chặng` (not `Review Gate` / `Cổng kiểm duyệt`), `Xác nhận` (not `Ký khóa` / `Khóa`), 0 `Chấm nguội / Cold / Phúc khảo / Điểm quá trình 20%` | Automated grep guard test |

---

## 2. Five Mobile Canvases (`M1–M5`)

### Canvas M1 — App Shell, Clean AppBar & Bottom Navigation
- **AppBar:** Decluttered — removed 3D Campus Map button. Keeps short title (≤ 4 words), dual-role switch (if `LECTURER + DEPARTMENT_STAFF`), compact SignalR live dot, F-Froggy Chat badge, Octo-AI badge.
- **Bottom `NavigationBar`:**
  - `STUDENT` (5 tabs): *Tổng quan · Đồ án · Công việc · Hộp thư · Tài khoản*
  - `LECTURER` (4 tabs): *Tổng quan · Đồ án · Hộp thư · Tài khoản*
  - `BASIC` (`DEPARTMENT_STAFF` / `ADMIN`, 3 tabs): *Tổng quan · Hộp thư · Tài khoản*
- **Navigation Transitions:** `AppPageRoute<T>` (`280ms` enter / `200ms` exit, 24px horizontal slide + fade, instant when Reduced Motion is active).

### Canvas M2 — Smart Dashboard (Student & Lecturer)
- **Student:**
  1. **Thanh Lộ trình 15 tuần** (horizontal pill strip): *Đề cương → Chặng 1–3 → Mốc 4 & Box Voting → Xác nhận → EduNext* with live active highlight.
  2. **Next Action Card (1 Primary Priority Card):** Dynamically surfaces highest-urgency stage action:
     - `HIGH / CRITICAL` AI Risk Banner (actionable tasks overdue / blocked >48h)
     - Open Champion Box Voting round reminder
     - Confirmed `FINAL_SUBMISSION` without EduNext receipt → 1-tap jump to submit EduNext receipt
     - Fallback: top pending `/students/me/next-actions` item.
  3. **3 Clean KPI Cells:** `Nhãn + Số + Badge` (*Việc mở · Quá hạn · Thông báo*).
- **Lecturer:**
  1. **1-Tap Triage Filter Chips:** *Tất cả · Check MKT · Xác nhận cuối · Báo cáo tuần · Phản biện Chặng · Rủi ro AI* (zero Evaluator / Cold Grading categories).
  2. **Compact Quick Actions:** *Yêu cầu hướng dẫn · Phản biện Chặng · Lịch tổng hợp · Tất cả đồ án · Trợ lý Octo-AI*.

### Canvas M3 — Tiến trình các Chặng (`Chặng 1–3 & Mốc 4`) & Lịch Review
- **Top Utility Strip:** Compact **`Tải biểu mẫu FLM ↗`** action (shown when backend `external-portals` returns `flmUrl`; gracefully hidden/neutral placeholder while BE V5.2 endpoint is pending).
- **Vertical Color-Coded Timeline:** Connected rail nodes:
  - Green (`AppColors.success`): `PASSED` (Đạt)
  - Amber/Orange (`AppColors.warning`): `UNDER_REVIEW` / `IN_REVIEW` (Đang thẩm định)
  - Red (`AppColors.danger`): `REVISE_REQUIRED` / `FAILED` (Cần sửa)
  - Muted (`AppColors.textMuted`): `NOT_STARTED` / `PLANNED` (Chưa mở)
- **Review Session Card:** Embedded per-stage review schedule with 1-tap `Mở phòng họp ↗` (Online Meet/Teams) or crisp room code badge (Offline).

### Canvas M4 — Champion Box Voting (`PeerEvaluationScreen`)
- **Sticky Animated Budget Header:**
  - Displays `Đã chia X/100 · Còn lại 100-X`, smooth animated progress fill transitioning to `AppColors.success` with subtle celebration pulse at exactly `100`, plus `Chia đều` button.
- **Teammate Voting Cards (Self strictly excluded):**
  - Header: Avatar + Name + Major badge (`SE`, `MKT`, etc.) + animated `★ Bầu Champion` toggle (`Curves.easeOutBack` pop + `HapticFeedback.mediumImpact`).
  - Point Allocator: Smooth `Slider` + `−` / `+` buttons (≥ `48×48dp` with `HapticFeedback.selectionClick`).
  - 3 Quick-Tap Axis Rows (`1..5`): *Đúng hạn (`scheduleScore`) · Chất lượng (`qualityScore`) · Phối hợp (`collabScore`)*.
  - Auto-Expanding Justification (`AnimatedSize`): Opens automatically with orange warning border and live `x/30` counter whenever `allocationPoints < (70 / N_other).floor()`.
- **Validation & Completion Feedback:**
  - Submitting when total ≠ 100 or Champion count ≠ 1 triggers `ErrorShakeBox` (`±8px`, `320ms`, `HapticFeedback.heavyImpact()`).
  - Successful submit plays `CheckmarkDrawBadge` (`320ms` custom stroke draw + scale pop).
- **All 5 V5.2 States:** `NO_OPEN_ROUND`, `EXEMPT` (< 2 active students), `OPEN`, `SUBMITTED`, `CLOSED / CLOSED_BY_OVERRIDE` (shows anonymous `🏆 Vinh danh Champion` for students; 2-column System Metrics vs Box Voting comparison for Primary Supervisor / Mentor MKT).

### Canvas M5 — Bàn giao Cuối kỳ (`Xác nhận` + Mentor MKT + EduNext) & Vùng chờ FAP
- **3-Step Vertical Stepper (`AnimatedSwitcher`):**
  1. Kiểm tra Đánh giá chéo (Box Voting) & Danh mục tài liệu
  2. Mentor MKT kiểm tra phần MKT (`PENDING_MENTOR_CHECK`, interdisciplinary `IT_MKT` only)
  3. GVHD Chính Xác nhận phiên bản cuối (`PENDING_SUPERVISOR_LOCK` → `LOCKED`)
- **Role-Aware Actions:**
  - **Student:** Box Voting readiness card (with 1-tap shortcut) → Live Mentor/Supervisor status → When `LOCKED`, shows `CheckmarkDrawBadge` + `[Mở EduNext nộp bài chính thức ↗]` + EduNext receipt code/URL form (`PATCH .../edunext-receipt`).
  - **Mentor MKT:** When `PENDING_MENTOR_CHECK`, shows Common & MKT items + `Xác nhận phần MKT đạt` / `Trả về sửa` (`POST .../mentor-review`).
  - **Primary Supervisor:** Disables confirm button with 1-line note during `PENDING_MENTOR_CHECK` (keeps `Trả về sửa` active); enables Primary CTA `Xác nhận phiên bản cuối` during `PENDING_SUPERVISOR_LOCK`.
- **FAP Waiting Screen (`StudentResultScreen`):** Clean minimal empty state (`Kết quả đồ án (FAP)`, polite 1-sentence copy, Primary CTA `Mở cổng FAP ↗`).

---

## 3. Brand Motion Identity (`lib/ui/app_motion.dart` & `lib/ui/motion_widgets.dart`)

| Token / Widget | Specification | Personality |
|---|---|---|
| `AppMotion.quick` | `140ms` | Press, toggle, chip feedback |
| `AppMotion.standard` | `260ms` | Card entrance, expand, state switch |
| `AppMotion.slow` | `420ms` | Page transition, success reveal |
| `AppMotion.enterCurve` | `Cubic(0.05, 0.7, 0.1, 1.0)` | Emphasized decelerate (MD3) |
| `AppMotion.exitCurve` | `Cubic(0.3, 0.0, 1.0, 1.0)` | Emphasized accelerate (MD3) |
| `AppMotion.standardCurve` | `Cubic(0.2, 0.0, 0.0, 1.0)` | Corporate-Warm primary UI |
| `AppMotion.celebrateCurve` | `Curves.easeOutBack` | Playful-Light Champion & Success |
| `PressableSurface` | Scale `0.97` (`120ms`) → settle `1.0` (`200ms`) + `selectionClick` | Tactile card/button press |
| `StaggeredFadeSlide` | Max 5 items, `40ms` step (< `380ms` total), `16px` slide + fade | Screen entrance choreography |
| `ErrorShakeBox` | `±8px` horizontal, 2.5 cycles, `320ms`, 0 overshoot + `heavyImpact` | Validation alert |
| `ShimmerSkeleton` | `1200ms` sine ease-in-out ambient sweep (static in Reduced Motion) | Loading placeholder |
| `CheckmarkDrawBadge` | `CustomPainter` stroke draw `320ms` `easeOutCubic` + pop | Confirmation celebration |
| `AppPageRoute<T>` | `24px` horizontal slide + fade (`280ms` in / `200ms` out) | Detail route transitions |

---

## 4. Backend V5.2 Readiness & Safe Placeholder Contract

Because `ai-pms-backend` is currently on V4 while Mobile is upgraded independently:

| Endpoint / Field | Current BE Status | Mobile V5.2 Behavior |
|---|---|---|
| `GET /projects/{id}/external-result` | **Pending BE V5.2** (404 today) | Calls contract cleanly; on `404` renders FAP waiting state with neutral "Đang chờ kết nối Backend V5.2 / FAP" notice & `Mở cổng FAP` button. |
| `GET /projects/{id}/external-portals` | **Pending BE V5.2** (404 today) | Best-effort fetch; if `404`, keeps FLM button hidden/optional with clean fallback so Chặng screens never error. |
| `PUT/POST /peer-evaluations/rounds/{rid}/mine*` | **V4 exists; Box Voting fields pending BE V5.2** | Sends full V5.2 Box Voting contract (backward-compatible `rating` included alongside `allocationPoints`, `isChampionVote`, `scheduleScore`, `qualityScore`, `collabScore`). |
| `GET /peer-evaluations/rounds/{rid}/summary` | **Pending BE V5.2** (404 today) | Best-effort fetch on closed rounds; falls back cleanly to round status banner when `404`. |
| `POST /final-submission/mentor-review` | **Pending BE V5.2** (404 today) | Wired to exact contract; surfaces friendly "Chức năng đang chờ Backend V5.2 kích hoạt" if `404/405/501`. |
| `PATCH /final-submission/edunext-receipt` | **Pending BE V5.2** (404 today) | Wired to exact contract; surfaces friendly BE-pending notice if `404/405/501`. |
| Student `Actionable Risk Banner` fields | **Pending BE V5.2** | Reads `analysis.riskLevel` / `riskBanner` from dashboard & AI digest when present; never triggers `403` error banner on V4 BE. |
