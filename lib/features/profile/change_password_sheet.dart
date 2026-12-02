import 'package:material_ui/material_ui.dart';

import '../../ui/app_theme.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

/// Opens a modal bottom sheet allowing the authenticated user to change their password
/// via `POST /api/v1/auth/change-password`.
Future<bool> showChangePasswordSheet(
  BuildContext context,
  AuthController auth,
) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _ChangePasswordSheet(auth: auth),
  );
  return changed == true;
}

class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet({required this.auth});
  final AuthController auth;

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  final _formKey = GlobalKey<FormState>();
  final _currentCtrl = TextEditingController();
  final _nextCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _nextCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/auth/change-password',
        method: 'POST',
        body: {
          'currentPassword': _currentCtrl.text,
          'newPassword': _nextCtrl.text,
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + inset),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Đổi mật khẩu',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('current-password-field'),
                controller: _currentCtrl,
                enabled: !_saving,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Mật khẩu hiện tại',
                ),
                validator: (v) =>
                    v == null || v.isEmpty ? 'Nhập mật khẩu hiện tại.' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('new-password-field'),
                controller: _nextCtrl,
                enabled: !_saving,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Mật khẩu mới (tối thiểu 8 ký tự)',
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) return 'Nhập mật khẩu mới.';
                  if (v.length < 8) {
                    return 'Mật khẩu mới cần tối thiểu 8 ký tự.';
                  }
                  if (v == _currentCtrl.text) {
                    return 'Mật khẩu mới cần khác mật khẩu hiện tại.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('confirm-password-field'),
                controller: _confirmCtrl,
                enabled: !_saving,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Xác nhận mật khẩu mới',
                ),
                validator: (v) => v != _nextCtrl.text
                    ? 'Mật khẩu xác nhận không khớp.'
                    : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Hủy'),
                  ),
                  FilledButton(
                    key: const Key('submit-change-password-btn'),
                    onPressed: _saving ? null : _submit,
                    child: Text(_saving ? 'Đang lưu…' : 'Cập nhật mật khẩu'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
