import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import 'workspace_models.dart';

/// Shared team & supervisor pinned resources screen backed by
/// `/api/v1/projects/{projectId}/hub/pinned-resources`.
class PinnedResourcesScreen extends StatefulWidget {
  const PinnedResourcesScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.readOnly = false,
  });

  final AuthController auth;
  final int projectId;
  final bool readOnly;

  @override
  State<PinnedResourcesScreen> createState() => _PinnedResourcesScreenState();
}

class _PinnedResourcesScreenState extends State<PinnedResourcesScreen> {
  int _revision = 0;
  bool _saving = false;
  String? _notice;
  bool _failed = false;

  Future<void> _addResource() async {
    if (_saving) return;
    final payload = await showDialog<Json>(
      context: context,
      builder: (_) => const _AddPinnedResourceDialog(),
    );
    if (!mounted || payload == null) return;
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/hub/pinned-resources',
        method: 'POST',
        body: payload,
      );
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã ghim tài nguyên mới cho đồ án.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteResource(Json item) async {
    if (_saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Bỏ ghim tài nguyên?'),
        content: Text('Xóa "${textOf(item, 'title')}" khỏi danh sách ghim?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Bỏ ghim'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/hub/pinned-resources/${idOf(item)}',
        method: 'DELETE',
      );
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã xóa tài nguyên khỏi danh sách ghim.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openUrl(String rawUrl) async {
    final uri = externalUri(rawUrl);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      setState(() {
        _failed = true;
        _notice =
            'Liên kết không hợp lệ (cần dùng giao thức http:// hoặc https://).';
      });
      return;
    }
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        await Clipboard.setData(ClipboardData(text: rawUrl));
        if (mounted) {
          setState(() {
            _failed = false;
            _notice = 'Không mở được trình duyệt; đã sao chép liên kết.';
          });
        }
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: rawUrl));
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã sao chép liên kết vào bộ nhớ tạm.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canMutate =
        !widget.readOnly && !OfflineReadOnlyScope.isOfflineOf(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tài nguyên ghim'),
        actions: [
          if (canMutate)
            IconButton(
              key: const Key('pinned-resource-add-btn'),
              tooltip: 'Ghim tài nguyên mới',
              onPressed: _saving ? null : _addResource,
              icon: const Icon(Icons.add_link),
            ),
        ],
      ),
      body: RemotePage<List<Json>>(
        title: 'Tài nguyên ghim',
        showHeading: false,
        revision: _revision,
        load: () async {
          final raw = await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/hub/pinned-resources',
          );
          return raw is List ? recordsOf(raw) : const <Json>[];
        },
        content: (context, items, refresh) => [
          if (_notice != null) ...[
            FeedbackBanner(_notice!, failed: _failed),
            const SizedBox(height: 14),
          ],
          if (items.isEmpty)
            EmptyStateCard(
              icon: Icons.push_pin_outlined,
              tone: StatusTone.primary,
              title: 'Chưa có tài nguyên nào được ghim.',
              subtitle: 'Ghim liên kết FLM, EduNext, Figma, Google Drive hoặc tài liệu SRS để nhóm và GVHD truy cập nhanh.',
              action: canMutate
                  ? FilledButton.icon(
                      onPressed: _saving ? null : _addResource,
                      icon: const Icon(Icons.add_link, size: 18),
                      label: const Text('Ghim tài nguyên đầu tiên'),
                    )
                  : null,
            )
          else
            for (final item in items)
              Builder(
                builder: (context) {
                  final type = textOf(
                    item,
                    'resourceType',
                    'OTHER',
                  ).toUpperCase();
                  final url = textOf(item, 'url', '');
                  final createdBy = textOf(
                    item,
                    'createdByName',
                    textOf(item, 'createdByFullName', ''),
                  );
                  final createdAt = item['createdAt'];
                  final metaLine = [
                    if (createdBy.isNotEmpty) 'Ghim bởi $createdBy',
                    if (createdAt != null) displayDate(createdAt),
                  ].join(' · ');
                  return RecordTile(
                    title: textOf(item, 'title'),
                    subtitle: metaLine.isEmpty ? url : '$url\n$metaLine',
                    icon: _resourceIcon(type),
                    badge: _resourceTypeLabel(type),
                    badgeTone: _resourceTone(type),
                    onTap: () => _openUrl(url),
                    footer: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: url));
                            setState(() {
                              _failed = false;
                              _notice = 'Đã sao chép liên kết.';
                            });
                          },
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('Sao chép'),
                        ),
                        if (canMutate)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.danger,
                            ),
                            onPressed: _saving
                                ? null
                                : () => _deleteResource(item),
                            icon: const Icon(Icons.delete_outline, size: 16),
                            label: const Text('Bỏ ghim'),
                          ),
                      ],
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }
}

class _AddPinnedResourceDialog extends StatefulWidget {
  const _AddPinnedResourceDialog();

  @override
  State<_AddPinnedResourceDialog> createState() =>
      _AddPinnedResourceDialogState();
}

class _AddPinnedResourceDialogState extends State<_AddPinnedResourceDialog> {
  final _form = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _urlCtrl = TextEditingController();
  String _type = 'DOC';

  @override
  void dispose() {
    _titleCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Ghim tài nguyên đồ án'),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _type,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Loại tài nguyên'),
            items: const [
              DropdownMenuItem(value: 'DOC', child: Text('Tài liệu (FLM/SRS)')),
              DropdownMenuItem(value: 'DRIVE', child: Text('Thư mục Drive')),
              DropdownMenuItem(value: 'FIGMA', child: Text('Thiết kế (Figma)')),
              DropdownMenuItem(
                value: 'REPO_LINK',
                child: Text('Kho lưu trữ / Liên kết kỹ thuật'),
              ),
              DropdownMenuItem(value: 'OTHER', child: Text('Liên kết khác')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _type = v);
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('pinned-title-input'),
            controller: _titleCtrl,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'Tiêu đề',
              hintText: 'Ví dụ: Tài liệu SRS / Biểu mẫu FLM',
            ),
            validator: (v) =>
                (v?.trim().isEmpty ?? true) ? 'Nhập tiêu đề tài nguyên.' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('pinned-url-input'),
            controller: _urlCtrl,
            maxLength: 1000,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Liên kết (http:// hoặc https://)',
              hintText: 'https://flm.fpt.edu.vn/…',
            ),
            validator: (v) {
              final uri = externalUri(v);
              if (uri == null ||
                  (uri.scheme != 'https' && uri.scheme != 'http')) {
                return 'Nhập liên kết http:// hoặc https:// hợp lệ.';
              }
              return null;
            },
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        key: const Key('pinned-save-btn'),
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop<Json>(context, {
              'resourceType': _type,
              'title': _titleCtrl.text.trim(),
              'url': _urlCtrl.text.trim(),
            });
          }
        },
        child: const Text('Ghim'),
      ),
    ],
  );
}

IconData _resourceIcon(String type) => switch (type) {
  'FIGMA' => Icons.design_services_outlined,
  'DRIVE' => Icons.cloud_outlined,
  'DOC' => Icons.description_outlined,
  'REPO_LINK' => Icons.code_outlined,
  _ => Icons.link_outlined,
};

String _resourceTypeLabel(String type) => switch (type) {
  'FIGMA' => 'Figma',
  'DRIVE' => 'Drive',
  'DOC' => 'Tài liệu',
  'REPO_LINK' => 'Kho mã nguồn',
  _ => 'Khác',
};

StatusTone _resourceTone(String type) => switch (type) {
  'FIGMA' => StatusTone.primary,
  'DRIVE' => StatusTone.warning,
  'DOC' => StatusTone.info,
  'REPO_LINK' => StatusTone.success,
  _ => StatusTone.neutral,
};
