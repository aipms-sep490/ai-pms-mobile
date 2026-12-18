import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../auth/auth_controller.dart';
import '../auth/password_policy.dart';
import '../workspace/workspace_models.dart';

/// Opens a keyboard-safe modal bottom sheet allowing the authenticated user to
/// change their password via `POST /api/v1/auth/change-password`.
///
/// - Wrong current password (`401`) never triggers token refresh or forced logout.
/// - On success (`204`), cleanly signs out the invalidated session so the user
///   re-authenticates with their new password instead of entering a zombie session.
Future<bool> showChangePasswordSheet(
  BuildContext context,
  AuthController auth, {
  bool signOutOnSuccess = true,
}) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) =>
        _ChangePasswordSheet(auth: auth, signOutOnSuccess: signOutOnSuccess),
  );
  return changed == true;
}

class _ChangePasswordSheet extends StatefulWidget {
  const _ChangePasswordSheet({
    required this.auth,
    required this.signOutOnSuccess,
  });

  final AuthController auth;
  final bool signOutOnSuccess;

  @override
  State<_ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<_ChangePasswordSheet> {
  final _formKey = GlobalKey<FormState>();
  final _currentCtrl = TextEditingController();
  final _nextCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _currentFocus = FocusNode();
  final _nextFocus = FocusNode();
  final _confirmFocus = FocusNode();

  bool _saving = false;
  bool _hideCurrent = true;
  bool _hideNext = true;
  bool _hideConfirm = true;
  String? _error;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _nextCtrl.dispose();
    _confirmCtrl.dispose();
    _currentFocus.dispose();
    _nextFocus.dispose();
    _confirmFocus.dispose();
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
        retryOnAuthFailure: false,
        body: {
          'currentPassword': _currentCtrl.text,
          'newPassword': _nextCtrl.text,
        },
      );
      if (mounted) Navigator.pop(context, true);
      if (widget.signOutOnSuccess) {
        await widget.auth.completePasswordChangeLogout();
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.statusCode == 401
              ? 'Mật khẩu hiện tại không đúng. Vui lòng kiểm tra lại.'
              : errorText(error);
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = (MediaQuery.sizeOf(context).height - inset - 48).clamp(
      260.0,
      MediaQuery.sizeOf(context).height * 0.9,
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: AutofillGroup(
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Đổi mật khẩu',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Đóng',
                          onPressed: _saving
                              ? null
                              : () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Sau khi đổi mật khẩu thành công, bạn sẽ đăng nhập lại để bảo vệ phiên học thuật.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                        height: 1.4,
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      FeedbackBanner(_error!, failed: true),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      key: const Key('current-password-field'),
                      controller: _currentCtrl,
                      focusNode: _currentFocus,
                      enabled: !_saving,
                      obscureText: _hideCurrent,
                      autocorrect: false,
                      enableSuggestions: false,
                      autofillHints: const [AutofillHints.password],
                      textInputAction: TextInputAction.next,
                      onFieldSubmitted: (_) => _nextFocus.requestFocus(),
                      decoration: InputDecoration(
                        labelText: 'Mật khẩu hiện tại',
                        suffixIcon: IconButton(
                          tooltip: _hideCurrent
                              ? 'Hiện mật khẩu hiện tại'
                              : 'Ẩn mật khẩu hiện tại',
                          onPressed: () =>
                              setState(() => _hideCurrent = !_hideCurrent),
                          icon: Icon(
                            _hideCurrent
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (v) => v == null || v.isEmpty
                          ? 'Nhập mật khẩu hiện tại.'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('new-password-field'),
                      controller: _nextCtrl,
                      focusNode: _nextFocus,
                      enabled: !_saving,
                      obscureText: _hideNext,
                      autocorrect: false,
                      enableSuggestions: false,
                      autofillHints: const [AutofillHints.newPassword],
                      onChanged: (_) => setState(() {}),
                      textInputAction: TextInputAction.next,
                      onFieldSubmitted: (_) => _confirmFocus.requestFocus(),
                      decoration: InputDecoration(
                        labelText: 'Mật khẩu mới (10–128 ký tự)',
                        suffixIcon: IconButton(
                          tooltip: _hideNext
                              ? 'Hiện mật khẩu mới'
                              : 'Ẩn mật khẩu mới',
                          onPressed: () =>
                              setState(() => _hideNext = !_hideNext),
                          icon: Icon(
                            _hideNext
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (v) => PasswordPolicy.validateNewPassword(
                        v,
                        currentPassword: _currentCtrl.text,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('confirm-password-field'),
                      controller: _confirmCtrl,
                      focusNode: _confirmFocus,
                      enabled: !_saving,
                      obscureText: _hideConfirm,
                      autocorrect: false,
                      enableSuggestions: false,
                      autofillHints: const [AutofillHints.newPassword],
                      onChanged: (_) => setState(() {}),
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Xác nhận mật khẩu mới',
                        suffixIcon: IconButton(
                          tooltip: _hideConfirm
                              ? 'Hiện xác nhận mật khẩu'
                              : 'Ẩn xác nhận mật khẩu',
                          onPressed: () =>
                              setState(() => _hideConfirm = !_hideConfirm),
                          icon: Icon(
                            _hideConfirm
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (v) => v != _nextCtrl.text
                          ? 'Mật khẩu xác nhận không khớp.'
                          : null,
                    ),
                    const SizedBox(height: 10),
                    PasswordCriteriaBadges(
                      password: _nextCtrl.text,
                      confirmPassword: _confirmCtrl.text,
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      key: const Key('submit-change-password-btn'),
                      onPressed: _saving ? null : _submit,
                      child: Text(_saving ? 'Đang lưu…' : 'Cập nhật mật khẩu'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('Hủy'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
