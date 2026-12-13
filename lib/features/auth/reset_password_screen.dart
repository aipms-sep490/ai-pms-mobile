import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../../ui/tri_ribbon_wave_background.dart';
import 'auth_controller.dart';

/// Anonymous password reset flow (`POST /api/v1/auth/reset-password`)
/// with 1-tap Paste token button and live password criteria checklist.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, required this.auth, this.initialToken});

  final AuthController auth;
  final String? initialToken;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _tokenCtrl = TextEditingController(
    text: widget.initialToken ?? '',
  );
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  bool _showNew = false;
  bool _showConfirm = false;
  bool _busy = false;
  bool _done = false;
  String? _error;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteToken() async {
    final data = await Clipboard.getData('text/plain');
    final pasted = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (pasted.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bộ nhớ tạm chưa có mã đặt lại.')),
      );
      return;
    }
    setState(() => _tokenCtrl.text = pasted);
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.api.request(
        '/api/v1/auth/reset-password',
        method: 'POST',
        body: {
          'token': _tokenCtrl.text.trim(),
          'newPassword': _newPassCtrl.text,
        },
      );
      if (!mounted) return;
      setState(() => _done = true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Chưa thể đặt lại mật khẩu lúc này. Vui lòng kiểm tra mã và thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasMinLen = _newPassCtrl.text.length >= 8;
    final matchesConfirm =
        _newPassCtrl.text.isNotEmpty &&
        _newPassCtrl.text == _confirmPassCtrl.text;

    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Đặt lại mật khẩu'),
          automaticallyImplyLeading: !_busy,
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
                    padding: EdgeInsets.fromLTRB(
                      AcademicTokens.edgePadding(context),
                      16,
                      AcademicTokens.edgePadding(context),
                      28,
                    ),
                    children: [
                      Surface(
                        child: _done
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const FeedbackBanner(
                                    'Đặt lại mật khẩu thành công. Bạn có thể đăng nhập bằng mật khẩu mới ngay bây giờ.',
                                  ),
                                  const SizedBox(height: 16),
                                  FilledButton(
                                    key: const Key(
                                      'reset-password-back-login-btn',
                                    ),
                                    onPressed: () =>
                                        Navigator.of(context)
                                            .popUntil((route) => route.isFirst),
                                    child: const Text('Quay lại đăng nhập'),
                                  ),
                                ],
                              )
                            : Form(
                                key: _formKey,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'Nhập mã đặt lại từ email',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Dán mã khôi phục đã nhận trong email và thiết lập mật khẩu mới tối thiểu 8 ký tự.',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium,
                                    ),
                                    const SizedBox(height: 16),
                                    TextFormField(
                                      key: const Key('reset-token-field'),
                                      controller: _tokenCtrl,
                                      enabled: !_busy,
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      textInputAction: TextInputAction.next,
                                      decoration: InputDecoration(
                                        labelText:
                                            'Mã đặt lại mật khẩu (Token)',
                                        hintText: 'Dán mã trong email…',
                                        suffixIcon: TextButton(
                                          key: const Key(
                                            'reset-paste-token-btn',
                                          ),
                                          onPressed: _busy ? null : _pasteToken,
                                          child: const Text('Dán mã'),
                                        ),
                                      ),
                                      validator: (v) =>
                                          (v?.trim().isEmpty ?? true)
                                          ? 'Nhập mã đặt lại mật khẩu từ email.'
                                          : null,
                                    ),
                                    const SizedBox(height: 14),
                                    TextFormField(
                                      key: const Key(
                                        'reset-new-password-field',
                                      ),
                                      controller: _newPassCtrl,
                                      enabled: !_busy,
                                      obscureText: !_showNew,
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      onChanged: (_) => setState(() {}),
                                      autofillHints: const [
                                        AutofillHints.newPassword,
                                      ],
                                      textInputAction: TextInputAction.next,
                                      decoration: InputDecoration(
                                        labelText: 'Mật khẩu mới',
                                        suffixIcon: IconButton(
                                          tooltip: _showNew
                                              ? 'Ẩn mật khẩu'
                                              : 'Hiện mật khẩu',
                                          constraints: const BoxConstraints(
                                            minWidth: 48,
                                            minHeight: 48,
                                          ),
                                          onPressed: _busy
                                              ? null
                                              : () => setState(
                                                  () => _showNew = !_showNew,
                                                ),
                                          icon: Icon(
                                            _showNew
                                                ? Icons.visibility_off_outlined
                                                : Icons.visibility_outlined,
                                          ),
                                        ),
                                      ),
                                      validator: (v) {
                                        if (v == null || v.isEmpty) {
                                          return 'Nhập mật khẩu mới.';
                                        }
                                        if (v.length < 8) {
                                          return 'Mật khẩu mới cần tối thiểu 8 ký tự.';
                                        }
                                        return null;
                                      },
                                    ),
                                    const SizedBox(height: 14),
                                    TextFormField(
                                      key: const Key(
                                        'reset-confirm-password-field',
                                      ),
                                      controller: _confirmPassCtrl,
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
                                              ? 'Ẩn mật khẩu'
                                              : 'Hiện mật khẩu',
                                          constraints: const BoxConstraints(
                                            minWidth: 48,
                                            minHeight: 48,
                                          ),
                                          onPressed: _busy
                                              ? null
                                              : () => setState(
                                                  () => _showConfirm =
                                                      !_showConfirm,
                                                ),
                                          icon: Icon(
                                            _showConfirm
                                                ? Icons.visibility_off_outlined
                                                : Icons.visibility_outlined,
                                          ),
                                        ),
                                      ),
                                      validator: (v) => v != _newPassCtrl.text
                                          ? 'Mật khẩu nhập lại không khớp.'
                                          : null,
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        StatusBadge(
                                          'Tối thiểu 8 ký tự',
                                          tone: hasMinLen
                                              ? StatusTone.success
                                              : StatusTone.neutral,
                                          icon: hasMinLen
                                              ? Icons.check_circle_outline
                                              : Icons.radio_button_unchecked,
                                        ),
                                        StatusBadge(
                                          'Khớp mật khẩu xác nhận',
                                          tone: matchesConfirm
                                              ? StatusTone.success
                                              : StatusTone.neutral,
                                          icon: matchesConfirm
                                              ? Icons.check_circle_outline
                                              : Icons.radio_button_unchecked,
                                        ),
                                      ],
                                    ),
                                    if (_error != null) ...[
                                      const SizedBox(height: 14),
                                      FeedbackBanner(_error!, failed: true),
                                    ],
                                    const SizedBox(height: 18),
                                    FilledButton(
                                      key: const Key('reset-submit-btn'),
                                      onPressed: _busy ? null : _submit,
                                      child: Text(
                                        _busy
                                            ? 'Đang cập nhật…'
                                            : 'Xác nhận đặt lại mật khẩu',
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
      ),
    );
  }
}
