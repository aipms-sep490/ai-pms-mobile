import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../../ui/tri_ribbon_wave_background.dart';
import 'auth_controller.dart';
import 'password_policy.dart';

/// Mandatory first-login password change gate shown whenever
/// `AuthUser.mustChangePassword == true`.
class ForceChangePasswordScreen extends StatefulWidget {
  const ForceChangePasswordScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<ForceChangePasswordScreen> createState() =>
      _ForceChangePasswordScreenState();
}

class _ForceChangePasswordScreenState extends State<ForceChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _showCurrent = false;
  bool _showNew = false;
  bool _showConfirm = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/auth/change-password',
        method: 'POST',
        retryOnAuthFailure: false,
        body: {
          'currentPassword': _currentCtrl.text,
          'newPassword': _newCtrl.text,
        },
      );
      await widget.auth.completePasswordChangeLogout(
        'Đã đổi mật khẩu lần đầu thành công. Vui lòng đăng nhập lại bằng mật khẩu mới.',
      );
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Chưa thể đổi mật khẩu lúc này. Vui lòng thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Đổi mật khẩu bắt buộc'),
      automaticallyImplyLeading: false,
      actions: [
        TextButton(
          onPressed: _busy ? null : () => widget.auth.signOut(),
          child: const Text('Đăng xuất'),
        ),
      ],
    ),
    body: TriRibbonWaveBackground(
      variant: TriRibbonVariant.auth,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: AutofillGroup(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                children: [
                  const AttentionBanner(
                    title: 'Đổi mật khẩu trước khi tiếp tục',
                    message: 'Sau khi cập nhật, bạn sẽ đăng nhập lại bằng mật khẩu mới.',
                    icon: Icons.security_outlined,
                    tone: NoticeTone.waiting,
                  ),
                  const SizedBox(height: 16),
                  Surface(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            key: const Key('force-current-password'),
                            controller: _currentCtrl,
                            enabled: !_busy,
                            obscureText: !_showCurrent,
                            autocorrect: false,
                            enableSuggestions: false,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: 'Mật khẩu hiện tại',
                              suffixIcon: IconButton(
                                tooltip: _showCurrent
                                    ? 'Ẩn mật khẩu hiện tại'
                                    : 'Hiện mật khẩu hiện tại',
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => setState(
                                        () => _showCurrent = !_showCurrent,
                                      ),
                                icon: Icon(
                                  _showCurrent
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                            ),
                            validator: (v) => (v == null || v.isEmpty)
                                ? 'Nhập mật khẩu hiện tại.'
                                : null,
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            key: const Key('force-new-password'),
                            controller: _newCtrl,
                            enabled: !_busy,
                            obscureText: !_showNew,
                            autocorrect: false,
                            enableSuggestions: false,
                            autofillHints: const [AutofillHints.newPassword],
                            onChanged: (_) => setState(() {}),
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: 'Mật khẩu mới',
                              helperText: '10–128 ký tự: chữ hoa, chữ thường, số, ký tự đặc biệt và khác mật khẩu cũ.',
                              suffixIcon: IconButton(
                                tooltip: _showNew
                                    ? 'Ẩn mật khẩu mới'
                                    : 'Hiện mật khẩu mới',
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                onPressed: _busy
                                    ? null
                                    : () =>
                                          setState(() => _showNew = !_showNew),
                                icon: Icon(
                                  _showNew
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                            ),
                            validator: (v) =>
                                PasswordPolicy.validateNewPassword(
                                  v,
                                  currentPassword: _currentCtrl.text,
                                ),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            key: const Key('force-confirm-password'),
                            controller: _confirmCtrl,
                            enabled: !_busy,
                            obscureText: !_showConfirm,
                            autocorrect: false,
                            enableSuggestions: false,
                            onChanged: (_) => setState(() {}),
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              labelText: 'Nhập lại mật khẩu mới',
                              suffixIcon: IconButton(
                                tooltip: _showConfirm
                                    ? 'Ẩn xác nhận mật khẩu mới'
                                    : 'Hiện xác nhận mật khẩu mới',
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => setState(
                                        () => _showConfirm = !_showConfirm,
                                      ),
                                icon: Icon(
                                  _showConfirm
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                            ),
                            validator: (v) => v != _newCtrl.text
                                ? 'Mật khẩu nhập lại không khớp.'
                                : null,
                          ),
                          const SizedBox(height: 10),
                          PasswordCriteriaBadges(
                            password: _newCtrl.text,
                            confirmPassword: _confirmCtrl.text,
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 14),
                            FeedbackBanner(_error!, failed: true),
                          ],
                          const SizedBox(height: 18),
                          FilledButton.icon(
                            key: const Key('force-change-submit'),
                            onPressed: _busy ? null : _submit,
                            icon: _busy
                                ? const ExcludeSemantics(
                                    child: SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : const Icon(Icons.lock_reset_outlined),
                            label: Text(
                              _busy ? 'Đang cập nhật…' : 'Cập nhật mật khẩu',
                            ),
                          ),
                        ],
                      ),
                    ),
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
