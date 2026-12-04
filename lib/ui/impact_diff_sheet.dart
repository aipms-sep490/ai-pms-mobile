import 'package:material_ui/material_ui.dart';

import '../core/formatting/vietnamese_humanizer.dart';
import 'app_theme.dart';
import 'mobile_components.dart';
import 'remote_page.dart';

/// Result returned when the user confirms a high-impact V4 action in [showImpactDiffSheet].
class ImpactDiffResult {
  const ImpactDiffResult({required this.confirmed, this.reason});

  final bool confirmed;
  final String? reason;
}

/// High-impact V4 confirmation modal displaying state diff (Before -> After),
/// immutable consequences, and optional mandatory reason validation.
Future<ImpactDiffResult?> showImpactDiffSheet(
  BuildContext context, {
  required String title,
  required String summary,
  String? beforeLabel,
  String? afterLabel,
  List<String> consequences = const [],
  String confirmLabel = 'Xác nhận',
  String cancelLabel = 'Hủy',
  bool dangerous = false,
  bool requireReason = false,
  int minReasonLength = 10,
  String reasonLabel = 'Lý do / Ghi chú',
  String? reasonHint,
}) {
  return showModalBottomSheet<ImpactDiffResult>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => _ImpactDiffSheetBody(
      title: title,
      summary: summary,
      beforeLabel: beforeLabel,
      afterLabel: afterLabel,
      consequences: consequences,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      dangerous: dangerous,
      requireReason: requireReason,
      minReasonLength: minReasonLength,
      reasonLabel: reasonLabel,
      reasonHint: reasonHint,
    ),
  );
}

class _ImpactDiffSheetBody extends StatefulWidget {
  const _ImpactDiffSheetBody({
    required this.title,
    required this.summary,
    this.beforeLabel,
    this.afterLabel,
    required this.consequences,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.dangerous,
    required this.requireReason,
    required this.minReasonLength,
    required this.reasonLabel,
    this.reasonHint,
  });

  final String title;
  final String summary;
  final String? beforeLabel;
  final String? afterLabel;
  final List<String> consequences;
  final String confirmLabel;
  final String cancelLabel;
  final bool dangerous;
  final bool requireReason;
  final int minReasonLength;
  final String reasonLabel;
  final String? reasonHint;

  @override
  State<_ImpactDiffSheetBody> createState() => _ImpactDiffSheetBodyState();
}

class _ImpactDiffSheetBodyState extends State<_ImpactDiffSheetBody> {
  final _formKey = GlobalKey<FormState>();
  final _reasonCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_submitting) return;
    if (widget.requireReason && !(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    setState(() => _submitting = true);
    final text = _reasonCtrl.text.trim();
    Navigator.pop(
      context,
      ImpactDiffResult(confirmed: true, reason: text.isEmpty ? null : text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final inset = media.viewInsets.bottom;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: media.size.height * 0.90),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + inset),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: widget.dangerous
                            ? AppColors.dangerSoft
                            : AppColors.attentionBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        widget.dangerous
                            ? Icons.warning_amber_rounded
                            : Icons.verified_user_outlined,
                        color: widget.dangerous
                            ? AppColors.danger
                            : AppColors.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  widget.summary,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                if (widget.beforeLabel != null &&
                    widget.afterLabel != null) ...[
                  const SizedBox(height: 14),
                  Surface(
                    color: AppColors.surfaceMuted,
                    padding: const EdgeInsets.all(14),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusBadge(
                          widget.beforeLabel!,
                          tone: StatusTone.neutral,
                        ),
                        const Icon(
                          Icons.arrow_forward,
                          size: 16,
                          color: AppColors.textMuted,
                        ),
                        StatusBadge(
                          widget.afterLabel!,
                          tone: widget.dangerous
                              ? StatusTone.danger
                              : StatusTone.primary,
                        ),
                      ],
                    ),
                  ),
                ],
                if (widget.consequences.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Surface(
                    color: widget.dangerous
                        ? AppColors.dangerSoft
                        : AppColors.warningBg,
                    borderColor: widget.dangerous
                        ? AppColors.dangerBorder
                        : AppColors.warningBorder,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ảnh hưởng sau khi xác nhận:',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            color: widget.dangerous
                                ? AppColors.danger
                                : AppColors.warning,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final line in widget.consequences)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '• ',
                                  style: TextStyle(height: 1.45),
                                ),
                                Expanded(
                                  child: Text(
                                    line,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      height: 1.45,
                                      color: AppColors.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (widget.requireReason || widget.reasonHint != null) ...[
                  const SizedBox(height: 14),
                  TextFormField(
                    key: const Key('impact-diff-reason-field'),
                    controller: _reasonCtrl,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 1000,
                    decoration: InputDecoration(
                      labelText: widget.requireReason
                          ? '${widget.reasonLabel} (bắt buộc)'
                          : '${widget.reasonLabel} (không bắt buộc)',
                      hintText: widget.reasonHint,
                    ),
                    validator: (value) {
                      if (!widget.requireReason) return null;
                      final trimmed = value?.trim() ?? '';
                      if (trimmed.isEmpty) {
                        return 'Vui lòng nhập lý do xác nhận.';
                      }
                      if (trimmed.length < widget.minReasonLength) {
                        return 'Cần nhập tối thiểu ${widget.minReasonLength} ký tự.';
                      }
                      return null;
                    },
                  ),
                ],
                const SizedBox(height: 18),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final compact =
                        constraints.maxWidth < 320 ||
                        MediaQuery.textScalerOf(context).scale(14) > 19;
                    final cancelBtn = OutlinedButton(
                      key: const Key('impact-diff-cancel-btn'),
                      onPressed: _submitting
                          ? null
                          : () => Navigator.pop(context),
                      child: Text(widget.cancelLabel),
                    );
                    final confirmBtn = FilledButton(
                      key: const Key('impact-diff-confirm-btn'),
                      style: widget.dangerous
                          ? FilledButton.styleFrom(
                              backgroundColor: AppColors.danger,
                              foregroundColor: AppColors.surface,
                            )
                          : null,
                      onPressed: _submitting ? null : _confirm,
                      child: Text(widget.confirmLabel),
                    );
                    if (compact) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          confirmBtn,
                          const SizedBox(height: 8),
                          cancelBtn,
                        ],
                      );
                    }
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.end,
                      children: [cancelBtn, confirmBtn],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders structured server `blockingRequirements` or validation blockers clearly.
class ContextualBlockerBanner extends StatelessWidget {
  const ContextualBlockerBanner({
    super.key,
    required this.title,
    this.message,
    this.blockers = const [],
    this.isDanger = true,
  });

  final String title;
  final String? message;
  final List<String> blockers;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final fg = isDanger ? AppColors.danger : AppColors.warning;
    final bg = isDanger ? AppColors.dangerSoft : AppColors.warningBg;
    final border = isDanger ? AppColors.dangerBorder : AppColors.warningBorder;
    final normalizedBlockers = <String>[];
    for (final raw in blockers) {
      final clean = humanizeBlockerCode(raw);
      if (clean.isNotEmpty && !normalizedBlockers.contains(clean)) {
        normalizedBlockers.add(clean);
      }
    }
    return Semantics(
      liveRegion: true,
      child: Surface(
        color: bg,
        borderColor: border,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isDanger ? Icons.block_outlined : Icons.info_outline,
                  color: fg,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
              ],
            ),
            if (message != null && message!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: AppColors.text,
                ),
              ),
            ],
            if (normalizedBlockers.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final item in normalizedBlockers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('• ', style: TextStyle(color: fg, height: 1.45)),
                      Expanded(
                        child: Text(
                          item,
                          style: const TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
