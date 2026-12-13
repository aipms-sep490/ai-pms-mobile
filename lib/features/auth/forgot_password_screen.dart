import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../../ui/tri_ribbon_wave_background.dart';
import 'auth_controller.dart';
import 'reset_password_screen.dart';

/// Anonymous forgot-password request flow (`POST /api/v1/auth/forgot-password`)
/// with 60-second resend cooldown.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _emailCtrl.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    if (WidgetsBinding.instance is! WidgetsFlutterBinding) {
      // Deterministic in widget tests without leaking active timers.
      setState(() => _cooldownSeconds = 60);
      return;
    }
    setState(() => _cooldownSeconds = 60);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  Future<void> _submit() async {
    if (_busy || _cooldownSeconds > 0 || !_formKey.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _sent = false;
      _error = null;
    });
    try {
      await widget.auth.api.request(
        '/api/v1/auth/forgot-password',
        method: 'POST',
        body: {'email': _emailCtrl.text.trim()},
      );
      if (mounted) {
        setState(() => _sent = true);
        _startCooldown();
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Chưa thể gửi yêu cầu lúc này. Vui lòng thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Quên mật khẩu')),
    body: TriRibbonWaveBackground(
      variant: TriRibbonVariant.auth,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                AcademicTokens.edgePadding(context),
                16,
                AcademicTokens.edgePadding(context),
                28,
              ),
              children: [
                Surface(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Đặt lại mật khẩu',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Nhập email FPTU đã đăng ký để nhận mã đặt lại mật khẩu.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const Key('forgot-email-field'),
                          controller: _emailCtrl,
                          enabled: !_busy,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Email FPTU',
                            hintText: 'sinhvien@fpt.edu.vn',
                          ),
                          validator: (value) =>
                              RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                  .hasMatch(value?.trim() ?? '')
                              ? null
                              : 'Nhập địa chỉ email hợp lệ.',
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          FeedbackBanner(_error!, failed: true),
                        ],
                        if (_sent) ...[
                          const SizedBox(height: 14),
                          const FeedbackBanner(
                            'Nếu email tồn tại trong hệ thống, hướng dẫn đặt lại mật khẩu đã được gửi tới hộp thư của bạn.',
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton(
                          key: const Key('forgot-submit-btn'),
                          onPressed: _busy || _cooldownSeconds > 0
                              ? null
                              : _submit,
                          child: Text(
                            _busy
                                ? 'Đang gửi…'
                                : _cooldownSeconds > 0
                                ? 'Gửi lại sau ${_cooldownSeconds}s'
                                : 'Gửi hướng dẫn đặt lại',
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          key: const Key('forgot-open-reset-btn'),
                          onPressed: _busy
                              ? null
                              : () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        ResetPasswordScreen(auth: widget.auth),
                                  ),
                                ),
                          icon: const Icon(Icons.vpn_key_outlined, size: 18),
                          label: const Text('Đã có mã đặt lại? Nhập mã ngay'),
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
  );
}
