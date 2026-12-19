import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

const _proficiencyLevels = <String, String>{
  'BEGINNER': 'Cơ bản',
  'INTERMEDIATE': 'Trung cấp',
  'ADVANCED': 'Nâng cao',
  'EXPERT': 'Chuyên gia',
};

/// Opens a sheet allowing a Lecturer (`LECTURER`) to view and update their
/// Supervisor Profile (`bio`, `isAvailable`) and `expertise[]` catalog.
///
/// Backed by:
/// - `GET /api/v1/supervisors?page=1&pageSize=100`
/// - `PUT /api/v1/supervisors/users/{userId}/profile`
/// - `PUT /api/v1/supervisors/{profileId}/expertise`
Future<bool> showSupervisorProfileSheet(
  BuildContext context,
  AuthController auth,
) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _SupervisorProfileSheet(auth: auth),
  );
  return changed == true;
}

class _ExpertiseItem {
  _ExpertiseItem({required this.name, this.proficiencyLevel = 'INTERMEDIATE'});

  final String name;
  final String proficiencyLevel;

  Json toJson() => {'name': name, 'proficiencyLevel': proficiencyLevel};
}

class _SupervisorProfileSheet extends StatefulWidget {
  const _SupervisorProfileSheet({required this.auth});

  final AuthController auth;

  @override
  State<_SupervisorProfileSheet> createState() =>
      _SupervisorProfileSheetState();
}

class _SupervisorProfileSheetState extends State<_SupervisorProfileSheet> {
  final _bioCtrl = TextEditingController();
  final _skillCtrl = TextEditingController();
  final List<_ExpertiseItem> _expertise = <_ExpertiseItem>[];

  int? _profileId;
  String? _departmentName;
  bool _isAvailable = true;
  String _newSkillLevel = 'INTERMEDIATE';
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _bioCtrl.dispose();
    _skillCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final uid = widget.auth.user?.id;
    if (uid == null) {
      setState(() {
        _loading = false;
        _error = 'Không xác định được tài khoản giảng viên.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.auth.request(
        '/api/v1/supervisors?page=1&pageSize=100',
      );
      if (!mounted) return;
      final items = raw is Map && raw['items'] is List
          ? recordsOf(raw['items'])
          : raw is List
          ? recordsOf(raw)
          : const <Json>[];
      Json? mine;
      for (final row in items) {
        final rowUid = (row['userId'] as num?)?.toInt();
        if (rowUid == uid) {
          mine = row;
          break;
        }
      }
      if (mine != null) {
        _profileId = (mine['id'] as num?)?.toInt();
        _departmentName = textOf(mine, 'departmentName', '');
        _bioCtrl.text = textOf(mine, 'bio', '');
        _isAvailable = mine['isAvailable'] != false;
        _expertise.clear();
        if (mine['expertise'] is List) {
          for (final item in recordsOf(mine['expertise'])) {
            final name = textOf(item, 'name', '').trim();
            if (name.isEmpty) continue;
            final level = textOf(
              item,
              'proficiencyLevel',
              'INTERMEDIATE',
            ).toUpperCase();
            _expertise.add(
              _ExpertiseItem(
                name: name,
                proficiencyLevel: _proficiencyLevels.containsKey(level)
                    ? level
                    : 'INTERMEDIATE',
              ),
            );
          }
        }
      }
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errorText(error);
      });
    }
  }

  void _addExpertise() {
    final name = _skillCtrl.text.trim();
    if (name.isEmpty) return;
    if (name.length > 255) {
      setState(() => _error = 'Tên lĩnh vực chuyên môn tối đa 255 ký tự.');
      return;
    }
    if (_expertise.length >= 50) {
      setState(() => _error = 'Tối đa 50 lĩnh vực chuyên môn.');
      return;
    }
    final exists = _expertise.any(
      (e) => e.name.toLowerCase() == name.toLowerCase(),
    );
    if (exists) {
      setState(() => _error = 'Lĩnh vực "$name" đã có trong danh sách.');
      return;
    }
    setState(() {
      _expertise.add(
        _ExpertiseItem(name: name, proficiencyLevel: _newSkillLevel),
      );
      _skillCtrl.clear();
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final uid = widget.auth.user?.id;
    if (uid == null) return;
    final bio = _bioCtrl.text.trim();
    if (bio.length > 4000) {
      setState(() => _error = 'Giới thiệu giảng viên tối đa 4000 ký tự.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final updatedProfile = objectOf(
        await widget.auth.request(
          '/api/v1/supervisors/users/$uid/profile',
          method: 'PUT',
          body: {'bio': bio.isEmpty ? null : bio, 'isAvailable': _isAvailable},
        ),
      );
      final resolvedProfileId =
          (updatedProfile['id'] as num?)?.toInt() ?? _profileId;
      _profileId = resolvedProfileId;
      if (resolvedProfileId != null && resolvedProfileId > 0) {
        await widget.auth.request(
          '/api/v1/supervisors/$resolvedProfileId/expertise',
          method: 'PUT',
          body: {'expertise': _expertise.map((e) => e.toJson()).toList()},
        );
      }
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.dashboard,
        SyncTopic.project,
      });
      if (!mounted) return;
      _dirty = true;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = errorText(error);
        if (error is ApiException && error.statusCode == 409) {
          _notice = 'Dữ liệu có thay đổi từ máy chủ — vui lòng kiểm tra lại.';
        }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _dirty && !_saving) {
          Navigator.pop(context, true);
        }
      },
      child: KeyboardSafeSheet(
        title: 'Hồ sơ Giảng viên & Chuyên môn',
        subtitle: _departmentName != null && _departmentName!.isNotEmpty
            ? 'Khoa / Bộ môn: $_departmentName'
            : 'Cấu hình trạng thái nhận nhóm, giới thiệu và lĩnh vực chuyên môn',
        child: _loading
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null) ...[
                    FeedbackBanner(
                      _error!,
                      failed: true,
                      onDismiss: () => setState(() => _error = null),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_notice != null) ...[
                    FeedbackBanner(
                      _notice!,
                      onDismiss: () => setState(() => _notice = null),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_profileId == null) ...[
                    const AcademicNotice(
                      tone: NoticeTone.info,
                      message: 'Bạn chưa thiết lập hồ sơ giảng viên. Nhấn "Lưu hồ sơ" để kích hoạt hồ sơ và mở nhận nhóm hướng dẫn.',
                    ),
                    const SizedBox(height: 12),
                  ],
                  Surface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: SwitchListTile(
                      key: const Key('supervisor-profile-available-switch'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Đang nhận nhóm hướng dẫn',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        _isAvailable
                            ? 'Sinh viên có thể tìm thấy và gửi yêu cầu hướng dẫn cho bạn.'
                            : 'Tạm dừng nhận yêu cầu hướng dẫn mới.',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                      value: _isAvailable,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _isAvailable = v),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('supervisor-profile-bio-field'),
                    controller: _bioCtrl,
                    enabled: !_saving,
                    minLines: 3,
                    maxLines: 6,
                    maxLength: 4000,
                    decoration: const InputDecoration(
                      labelText: 'Giới thiệu & định hướng hướng dẫn',
                      hintText: 'Mô tả kinh nghiệm, lĩnh vực nghiên cứu hoặc kỳ vọng với nhóm đồ án…',
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Lĩnh vực chuyên môn',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      StatusBadge(
                        '${_expertise.length}/50',
                        tone: StatusTone.neutral,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('supervisor-expertise-name-field'),
                    controller: _skillCtrl,
                    enabled: !_saving,
                    maxLength: 255,
                    decoration: const InputDecoration(
                      labelText: 'Tên lĩnh vực / kỹ năng',
                      hintText: 'VD: Machine Learning, Digital Marketing…',
                      counterText: '',
                    ),
                    onSubmitted: (_) => _addExpertise(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: const Key('supervisor-expertise-level-dropdown'),
                          initialValue: _newSkillLevel,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Mức độ thành thạo',
                          ),
                          items: [
                            for (final entry in _proficiencyLevels.entries)
                              DropdownMenuItem<String>(
                                value: entry.key,
                                child: Text(entry.value),
                              ),
                          ],
                          onChanged: _saving
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setState(() => _newSkillLevel = v);
                                  }
                                },
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        key: const Key('supervisor-expertise-add-btn'),
                        onPressed: _saving ? null : _addExpertise,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Thêm'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_expertise.isEmpty)
                    const Text(
                      'Chưa khai báo lĩnh vực chuyên môn nào.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < _expertise.length; i++)
                          InputChip(
                            label: Text(
                              '${_expertise[i].name} · ${_proficiencyLevels[_expertise[i].proficiencyLevel] ?? _expertise[i].proficiencyLevel}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onDeleted: _saving
                                ? null
                                : () => setState(() => _expertise.removeAt(i)),
                          ),
                      ],
                    ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context),
                        child: const Text('Đóng'),
                      ),
                      AcademicAction(
                        buttonKey: const Key('save-supervisor-profile-btn'),
                        label: 'Lưu hồ sơ giảng viên',
                        intent: ActionIntent.primary,
                        loading: _saving,
                        onPressed: _save,
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
