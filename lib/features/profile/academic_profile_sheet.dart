import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

/// Displays and optionally edits the Student Academic Profile (`/api/v1/users/me/academic-profile`).
/// Fails gracefully if the endpoint is unavailable so core Profile / Sign-Out never breaks.
class AcademicProfileCard extends StatefulWidget {
  const AcademicProfileCard({super.key, required this.auth, this.revision = 0});

  final AuthController auth;
  final int revision;

  @override
  State<AcademicProfileCard> createState() => _AcademicProfileCardState();
}

class _AcademicProfileCardState extends State<AcademicProfileCard> {
  Json? _profile;
  bool _loading = true;
  bool _saving = false;
  bool _openingSheet = false;
  String? _loadError;
  String? _notice;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AcademicProfileCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final data = await widget.auth.getJson(
        '/api/v1/users/me/academic-profile',
      );
      if (!mounted) return;
      setState(() {
        _profile = data;
        _loadError = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final notApplicable =
          error is ApiException &&
          (error.statusCode == 404 || error.statusCode == 403);
      setState(() {
        _loadError = notApplicable ? null : errorText(error);
        _loading = false;
      });
    }
  }

  Future<void> _openEditSheet() async {
    final profile = _profile;
    if (profile == null || _saving || _openingSheet) return;
    final status = textOf(profile, 'status', '').toUpperCase();
    if (status == 'VERIFIED') return;
    _openingSheet = true;

    List<Json> specializations = const [];
    ({String classCode, int? specId})? updated;
    try {
      try {
        final depId = profile['departmentId'];
        final majId = profile['majorId'];
        final query = Uri(
          queryParameters: {
            if (depId is int && depId > 0) 'departmentId': '$depId',
            if (majId is int && majId > 0) 'majorId': '$majId',
          },
        ).query;
        final raw = await widget.auth.request(
          '/api/v1/departments/specializations${query.isEmpty ? '' : '?$query'}',
        );
        if (raw is List) {
          specializations = recordsOf(raw)
              .where((row) => row['isActive'] != false)
              .toList();
        }
      } catch (_) {
        // Allow editing classCode even if specialization catalog is empty.
      }
      if (!mounted) return;

      updated = await showModalBottomSheet<({String classCode, int? specId})>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (_) => _AcademicProfileEditSheet(
          initialClassCode: textOf(profile, 'classCode', ''),
          initialSpecId: profile['specializationId'] is int
              ? profile['specializationId'] as int
              : null,
          specializations: specializations,
        ),
      );
    } finally {
      _openingSheet = false;
    }
    if (!mounted || updated == null) return;

    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final raw = await widget.auth.request(
        '/api/v1/users/me/academic-profile',
        method: 'PUT',
        body: {
          'classCode': updated.classCode,
          'specializationId': updated.specId,
        },
      );
      if (raw is Json && raw.containsKey('status')) {
        if (mounted) {
          setState(() {
            _profile = raw;
            _notice = 'Đã cập nhật hồ sơ học vụ.';
          });
        }
      } else {
        await _load();
        if (mounted) {
          setState(() {
            _notice = 'Đã cập nhật hồ sơ học vụ.';
          });
        }
      }
    } catch (error) {
      if (mounted) {
        final isLocked =
            error is ApiException &&
            (error.errorCode?.toUpperCase() == 'ACADEMIC_PROFILE_LOCKED' ||
                error.statusCode == 409);
        setState(() {
          _error = isLocked
              ? 'Hồ sơ học vụ đã bị khóa (đã được Bộ môn xác minh hoặc bạn đang tham gia nhóm đồ án hoạt động). Liên hệ Cán bộ Bộ môn nếu cần điều chỉnh.'
              : errorText(error);
        });
        if (error is ApiException && error.statusCode == 409) {
          await _load();
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _profile == null) {
      return const ShimmerSkeleton(itemCount: 1);
    }
    if (_profile == null) {
      if (_loadError == null) return const SizedBox.shrink();
      return Notice(_loadError!, retry: _loading ? null : _load);
    }
    final profile = _profile!;
    final isStudent = widget.auth.user?.isStudent == true;
    final status = textOf(profile, 'status', 'PENDING').toUpperCase();
    final verified = status == 'VERIFIED';
    final rejectedReason = textOf(profile, 'rejectionReason', '');
    final specCode = textOf(profile, 'specializationCode', '').trim();
    final specName = textOf(profile, 'specializationName', '').trim();
    final specLabel = specCode.isNotEmpty && specName.isNotEmpty
        ? '$specCode · $specName'
        : specName.isNotEmpty
        ? specName
        : specCode.isNotEmpty
        ? specCode
        : 'Chưa chọn';

    return Surface(
      accentColor: verified
          ? AppColors.success
          : status == 'REJECTED'
          ? AppColors.danger
          : AppColors.warning,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Hồ sơ học vụ',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
              ),
              if (isStudent)
                StatusBadge(
                  statusText(status),
                  tone: StatusBadge.toneForStatus(status),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (textOf(profile, 'studentCode', '').isNotEmpty)
            _InfoRow('Mã sinh viên', textOf(profile, 'studentCode')),
          if (textOf(profile, 'employeeCode', '').isNotEmpty)
            _InfoRow('Mã giảng viên / CB', textOf(profile, 'employeeCode')),
          _InfoRow('Khoa / Bộ môn', textOf(profile, 'departmentName')),
          _InfoRow('Ngành', textOf(profile, 'majorName')),
          if (isStudent) ...[
            _InfoRow('Lớp', textOf(profile, 'classCode', 'Chưa khai báo')),
            _InfoRow('Chuyên ngành hẹp', specLabel),
          ],
          if (textOf(profile, 'curriculumCode', '').isNotEmpty)
            _InfoRow('Chương trình đào tạo', textOf(profile, 'curriculumCode')),
          if (rejectedReason.isNotEmpty) ...[
            const SizedBox(height: 10),
            Surface(
              color: AppColors.dangerSoft,
              borderColor: AppColors.dangerBorder,
              padding: const EdgeInsets.all(12),
              child: Text(
                'Lý do từ chối: $rejectedReason',
                style: const TextStyle(
                  color: AppColors.danger,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
            ),
          ],
          if (_notice != null) ...[
            const SizedBox(height: 10),
            Text(
              _notice!,
              style: const TextStyle(
                color: AppColors.success,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (isStudent) ...[
            const SizedBox(height: 12),
            if (verified)
              const Row(
                children: [
                  Icon(Icons.lock_outline, size: 16, color: AppColors.success),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Hồ sơ học vụ đã được xác minh và khóa cố định.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ],
              )
            else
              OutlinedButton.icon(
                key: const Key('edit-academic-profile-btn'),
                onPressed: _saving ? null : _openEditSheet,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.edit_outlined, size: 18),
                label: Text(
                  _saving ? 'Đang lưu…' : 'Cập nhật lớp & chuyên ngành',
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: const TextStyle(fontSize: 13.5, color: AppColors.textMuted),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
          ),
        ),
      ],
    ),
  );
}

class _AcademicProfileEditSheet extends StatefulWidget {
  const _AcademicProfileEditSheet({
    required this.initialClassCode,
    required this.initialSpecId,
    required this.specializations,
  });

  final String initialClassCode;
  final int? initialSpecId;
  final List<Json> specializations;

  @override
  State<_AcademicProfileEditSheet> createState() =>
      _AcademicProfileEditSheetState();
}

class _AcademicProfileEditSheetState extends State<_AcademicProfileEditSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _classCtrl = TextEditingController(text: widget.initialClassCode);
  int? _specId;

  @override
  void initState() {
    super.initState();
    final validIds = widget.specializations.map((r) => idOf(r)).toSet();
    _specId = validIds.contains(widget.initialSpecId)
        ? widget.initialSpecId
        : null;
  }

  @override
  void dispose() {
    _classCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KeyboardSafeSheet(
    title: 'Cập nhật hồ sơ học vụ',
    child: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            key: const Key('academic-class-code-field'),
            controller: _classCtrl,
            maxLength: 50,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Mã lớp sinh hoạt',
              hintText: 'Ví dụ: SE1801',
            ),
            validator: (value) {
              final trimmed = value?.trim().toUpperCase() ?? '';
              if (trimmed.isEmpty) {
                return 'Nhập mã lớp của bạn.';
              }
              if (!RegExp(r'^[A-Z0-9][A-Z0-9._ /-]{0,49}$').hasMatch(trimmed)) {
                return 'Mã lớp chỉ gồm chữ hoa, số, dấu cách, ., _, /, - (tối đa 50 ký tự).';
              }
              return null;
            },
          ),
          if (widget.specializations.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              key: const Key('academic-specialization-dropdown'),
              initialValue: _specId,
              isExpanded: true,
              itemHeight: null,
              decoration: const InputDecoration(labelText: 'Chuyên ngành hẹp'),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Chưa chọn'),
                ),
                for (final row in widget.specializations)
                  DropdownMenuItem<int?>(
                    value: idOf(row),
                    child: Text(
                      '${textOf(row, 'code')} · ${textOf(row, 'name')}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _specId = v),
            ),
          ],
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.end,
            children: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Hủy'),
              ),
              FilledButton(
                key: const Key('save-academic-profile-btn'),
                onPressed: () {
                  if (_formKey.currentState!.validate()) {
                    Navigator.pop(context, (
                      classCode: _classCtrl.text.trim().toUpperCase(),
                      specId: _specId,
                    ));
                  }
                },
                child: const Text('Lưu thay đổi'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
