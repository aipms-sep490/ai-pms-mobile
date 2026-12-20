import '../../ui/preferences.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/tri_ribbon_wave_background.dart';
import 'auth_controller.dart';
import 'forgot_password_screen.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _showPassword = false;
  bool _busy = false;
  bool _googleBusy = false;
  bool _restoring = false;
  String? _error;
  String? _consumedNotice;

  bool get _anyBusy => _busy || _googleBusy || _restoring;

  @override
  void initState() {
    super.initState();
    _consumedNotice = widget.auth.consumePendingSignInNotice();
    widget.auth.addListener(_onAuthChanged);
  }

  void _onAuthChanged() {
    if (!mounted) return;
    final fresh = widget.auth.consumePendingSignInNotice();
    if (fresh != null) {
      setState(() => _consumedNotice = fresh);
    } else {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant SignInScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.auth != widget.auth) {
      oldWidget.auth.removeListener(_onAuthChanged);
      widget.auth.addListener(_onAuthChanged);
    }
    final fresh = widget.auth.consumePendingSignInNotice();
    if (fresh != null) _consumedNotice = fresh;
  }

  @override
  void dispose() {
    widget.auth.removeListener(_onAuthChanged);
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _retryRestore() async {
    if (_anyBusy) return;
    setState(() {
      _restoring = true;
      _error = null;
    });
    try {
      await widget.auth.restore();
      if (mounted &&
          widget.auth.status != SessionStatus.authenticated &&
          widget.auth.hasOfflineRestorePending) {
        setState(
          () => _error = 'Vẫn chưa kết nối được máy chủ để khôi phục phiên. Vui lòng kiểm tra mạng.',
        );
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _submit() async {
    if (_anyBusy || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.signIn(_email.text, _password.text);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa thể đăng nhập. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitGoogle() async {
    if (_anyBusy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _googleBusy = true;
      _error = null;
    });
    try {
      await widget.auth.signInWithGoogle();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Chưa thể đăng nhập bằng Google. Bạn có thể đăng nhập bằng mật khẩu.',
        );
      }
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingNotice = _consumedNotice;
    final offlineRestorePending = widget.auth.hasOfflineRestorePending;
    final media = MediaQuery.of(context);
    final textScale = media.textScaler.scale(1.0);
    final isCompact = media.size.width < 360 || textScale >= 1.5;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: TriRibbonWaveBackground(
        variant: TriRibbonVariant.auth,
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: AutofillGroup(
                child: CustomScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Top Hero Region: Brand Pill + Universal Greeting + Animated Fox Mascot
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              20,
                              isCompact ? 16 : 26,
                              16,
                              isCompact ? 18 : 26,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: context.pmsSurface,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          border: Border.all(
                                            color: context.pmsBorder,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: AppColors.cardShadow,
                                              blurRadius: 10,
                                              offset: Offset(0, 3),
                                            ),
                                          ],
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: Image.asset(
                                                'assets/branding/app_logo.png',
                                                fit: BoxFit.contain,
                                                filterQuality:
                                                    FilterQuality.medium,
                                                semanticLabel: 'Logo AI-PMS',
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Flexible(
                                              child: Text(
                                                'AI-PMS',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: -0.2,
                                                  color: context.pmsNavy,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      SizedBox(height: isCompact ? 12 : 16),
                                      Semantics(
                                        header: true,
                                        child: Text(
                                          'Chào mừng bạn!',
                                          style: TextStyle(
                                            fontSize: isCompact ? 22 : 26,
                                            height: 1.18,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.4,
                                            color: context.pmsNavy,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Đồng hành cùng đồ án tốt nghiệp của bạn.',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          height: 1.4,
                                          color: context.pmsTextMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                AipmsGoldenToadHero(
                                  stageSize: isCompact ? 86 : 114,
                                ),
                              ],
                            ),
                          ),
                          // Full-Height Bottom Sheet stretching cleanly to the bottom edge
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: context.pmsSurface,
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(28),
                                ),
                                border: Border(
                                  top: BorderSide(color: context.pmsBorder),
                                  left: BorderSide(color: context.pmsBorder),
                                  right: BorderSide(color: context.pmsBorder),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.cardShadow,
                                    blurRadius: 24,
                                    offset: Offset(0, -6),
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: SafeArea(
                                      top: false,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          20,
                                          14,
                                          20,
                                          16,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Center(
                                              child: ExcludeSemantics(
                                                child: Container(
                                                  width: 40,
                                                  height: 4,
                                                  decoration: BoxDecoration(
                                                    color: context.pmsBorder,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 18),
                                            if (pendingNotice != null) ...[
                                              FeedbackBanner(
                                                pendingNotice,
                                                tone: StatusTone.info,
                                              ),
                                              const SizedBox(height: 14),
                                            ],
                                            if (offlineRestorePending) ...[
                                              AttentionBanner(
                                                title: 'Không thể kết nối để khôi phục phiên',
                                                message: 'Phiên đăng nhập trước đó vẫn được giữ an toàn. Kiểm tra mạng rồi thử khôi phục lại.',
                                                icon: Icons.wifi_off_outlined,
                                                action: OutlinedButton.icon(
                                                  key: const Key(
                                                    'retry-restore-btn',
                                                  ),
                                                  onPressed: _anyBusy
                                                      ? null
                                                      : _retryRestore,
                                                  icon: _restoring
                                                      ? const SizedBox.square(
                                                          dimension: 16,
                                                          child:
                                                              CircularProgressIndicator(
                                                                strokeWidth: 2,
                                                              ),
                                                        )
                                                      : const Icon(
                                                          Icons.refresh,
                                                          size: 18,
                                                        ),
                                                  label: Text(
                                                    _restoring
                                                        ? 'Đang khôi phục…'
                                                        : 'Thử khôi phục phiên',
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 14),
                                            ],
                                            OutlinedButton(
                                              key: const Key(
                                                'google-sign-in-button',
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                backgroundColor:
                                                    context.pmsInfoBg,
                                                foregroundColor:
                                                    AppColors.primary,
                                                side: const BorderSide(
                                                  color: AppColors.infoBorder,
                                                ),
                                                minimumSize: const Size(
                                                  0,
                                                  AcademicTokens.minTouch,
                                                ),
                                                textStyle: const TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              onPressed: _anyBusy
                                                  ? null
                                                  : _submitGoogle,
                                              child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  if (_googleBusy) ...[
                                                    const SizedBox.square(
                                                      dimension: 18,
                                                      child:
                                                          CircularProgressIndicator(
                                                            strokeWidth: 2,
                                                            semanticsLabel: 'Đang đăng nhập Google',
                                                          ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                  ] else ...[
                                                    ExcludeSemantics(
                                                      child: Container(
                                                        constraints:
                                                            const BoxConstraints(
                                                              minWidth: 22,
                                                              minHeight: 22,
                                                            ),
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 5,
                                                              vertical: 1,
                                                            ),
                                                        alignment:
                                                            Alignment.center,
                                                        decoration: BoxDecoration(
                                                          color: context
                                                              .adaptive(
                                                                AppColors
                                                                    .surface,
                                                                const Color(
                                                                  0xff1b2636,
                                                                ),
                                                              ),
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                6,
                                                              ),
                                                          border: Border.all(
                                                            color: AppColors
                                                                .infoBorder,
                                                          ),
                                                        ),
                                                        child: const Text(
                                                          'G',
                                                          style: TextStyle(
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            fontSize: 13,
                                                            color: AppColors
                                                                .primary,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                  ],
                                                  Flexible(
                                                    child: Text(
                                                      _googleBusy
                                                          ? 'Đang xác thực Google…'
                                                          : 'Đăng nhập nhanh với Google FPTU',
                                                      textAlign:
                                                          TextAlign.center,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 20),
                                            Stack(
                                              alignment: Alignment.center,
                                              children: [
                                                const Divider(),
                                                Container(
                                                  color: context.pmsSurface,
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                      ),
                                                  child: Text(
                                                    'hoặc bằng mật khẩu',
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      color:
                                                          context.pmsTextMuted,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 20),
                                            Form(
                                              key: _formKey,
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                  TextFormField(
                                                    key: const Key(
                                                      'email-field',
                                                    ),
                                                    controller: _email,
                                                    enabled: !_anyBusy,
                                                    keyboardType: TextInputType
                                                        .emailAddress,
                                                    textInputAction:
                                                        TextInputAction.next,
                                                    autofillHints: const [
                                                      AutofillHints.username,
                                                      AutofillHints.email,
                                                    ],
                                                    autocorrect: false,
                                                    decoration:
                                                        const InputDecoration(
                                                          hintText: 'sinhvien@fpt.edu.vn',
                                                          labelText:
                                                              'Email FPTU',
                                                          prefixIcon: Icon(
                                                            Icons.mail_outline,
                                                            size: 20,
                                                          ),
                                                          floatingLabelBehavior:
                                                              FloatingLabelBehavior
                                                                  .always,
                                                        ),
                                                    onFieldSubmitted: (_) =>
                                                        _passwordFocus
                                                            .requestFocus(),
                                                    validator: (value) =>
                                                        RegExp(
                                                          r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                                        ).hasMatch(
                                                          value?.trim() ?? '',
                                                        )
                                                        ? null
                                                        : 'Nhập địa chỉ email hợp lệ.',
                                                  ),
                                                  const SizedBox(height: 16),
                                                  TextFormField(
                                                    key: const Key(
                                                      'password-field',
                                                    ),
                                                    controller: _password,
                                                    focusNode: _passwordFocus,
                                                    enabled: !_anyBusy,
                                                    obscureText: !_showPassword,
                                                    autofillHints: const [
                                                      AutofillHints.password,
                                                    ],
                                                    autocorrect: false,
                                                    enableSuggestions: false,
                                                    textInputAction:
                                                        TextInputAction.done,
                                                    decoration: InputDecoration(
                                                      hintText: 'Nhập mật khẩu',
                                                      labelText: context.tr(
                                                        'Mật khẩu',
                                                      ),
                                                      prefixIcon: const Icon(
                                                        Icons.lock_outline,
                                                        size: 20,
                                                      ),
                                                      floatingLabelBehavior:
                                                          FloatingLabelBehavior
                                                              .always,
                                                      suffixIcon: IconButton(
                                                        tooltip: _showPassword
                                                            ? 'Ẩn mật khẩu'
                                                            : 'Hiện mật khẩu',
                                                        constraints:
                                                            const BoxConstraints(
                                                              minWidth: 48,
                                                              minHeight: 48,
                                                            ),
                                                        onPressed: _anyBusy
                                                            ? null
                                                            : () => setState(
                                                                () => _showPassword =
                                                                    !_showPassword,
                                                              ),
                                                        icon: Icon(
                                                          _showPassword
                                                              ? Icons
                                                                    .visibility_off_outlined
                                                              : Icons
                                                                    .visibility_outlined,
                                                        ),
                                                      ),
                                                    ),
                                                    onFieldSubmitted: (_) =>
                                                        _submit(),
                                                    validator: (value) =>
                                                        value == null ||
                                                            value.isEmpty
                                                        ? 'Nhập mật khẩu tài khoản của bạn.'
                                                        : null,
                                                  ),
                                                  Align(
                                                    alignment:
                                                        Alignment.centerRight,
                                                    child: TextButton(
                                                      key: const Key(
                                                        'forgot-password-button',
                                                      ),
                                                      onPressed: _anyBusy
                                                          ? null
                                                          : () => Navigator.push(
                                                              context,
                                                              AppPageRoute<
                                                                void
                                                              >(
                                                                builder: (_) =>
                                                                    ForgotPasswordScreen(
                                                                      auth: widget
                                                                          .auth,
                                                                    ),
                                                              ),
                                                            ),
                                                      child: Text(
                                                        context.tr(
                                                          'Quên mật khẩu?',
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  if (_error != null) ...[
                                                    const SizedBox(height: 12),
                                                    FeedbackBanner(
                                                      _error!,
                                                      failed: true,
                                                    ),
                                                  ],
                                                  const SizedBox(height: 14),
                                                  FilledButton(
                                                    key: const Key(
                                                      'sign-in-button',
                                                    ),
                                                    onPressed: _anyBusy
                                                        ? null
                                                        : _submit,
                                                    child: Row(
                                                      mainAxisAlignment:
                                                          MainAxisAlignment
                                                              .center,
                                                      children: [
                                                        if (_busy) ...[
                                                          const SizedBox.square(
                                                            dimension: 20,
                                                            child: CircularProgressIndicator(
                                                              strokeWidth: 2,
                                                              color: AppColors
                                                                  .onNavy,
                                                              semanticsLabel: 'Đang đăng nhập',
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            width: 12,
                                                          ),
                                                        ],
                                                        Flexible(
                                                          child: Text(
                                                            _busy
                                                                ? 'Đang đăng nhập…'
                                                                : context.tr(
                                                                    'Đăng nhập',
                                                                  ),
                                                            textAlign: TextAlign
                                                                .center,
                                                          ),
                                                        ),
                                                        if (!_busy) ...[
                                                          const SizedBox(
                                                            width: 10,
                                                          ),
                                                          const Icon(
                                                            Icons.arrow_forward,
                                                            size: 18,
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 20),
                                            const Spacer(),
                                            _LoginJourneyStepper(
                                              compact: isCompact,
                                            ),
                                            const Spacer(),
                                            const SizedBox(height: 14),
                                            const Divider(height: 1),
                                            const SizedBox(height: 14),
                                            Wrap(
                                              alignment: WrapAlignment.center,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              spacing: 8,
                                              runSpacing: 4,
                                              children: [
                                                ExcludeSemantics(
                                                  child: Container(
                                                    width: 8,
                                                    height: 8,
                                                    decoration:
                                                        const BoxDecoration(
                                                          color:
                                                              AppColors.confirm,
                                                          shape:
                                                              BoxShape.circle,
                                                        ),
                                                  ),
                                                ),
                                                Text(
                                                  'Dành cho Sinh viên, Giảng viên & Bộ môn FPTU',
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w500,
                                                    color: context.pmsTextMuted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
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
}

/// Kiểu 2A: Minimal 4-step academic journey strip (`Nhóm -> Tiến độ -> Bảo vệ -> Cóc Vàng`)
/// filling the lower section of the Sign-In sheet with clean FPT Academic 02 balance.
class _LoginJourneyStepper extends StatelessWidget {
  const _LoginJourneyStepper({required this.compact});

  final bool compact;

  static const _steps = <({String badge, String label, _JourneyStepTone tone})>[
    (badge: '1', label: 'Nhóm', tone: _JourneyStepTone.primary),
    (badge: '2', label: 'Tiến độ', tone: _JourneyStepTone.primary),
    (badge: '3', label: 'Bảo vệ', tone: _JourneyStepTone.confirm),
    (badge: '✦', label: 'Cóc Vàng', tone: _JourneyStepTone.gold),
  ];

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Hành trình đồ án: Nhóm, Tiến độ, Bảo vệ, hướng tới Cóc Vàng FPT',
      child: Container(
        key: const Key('login-journey-stepper'),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: compact ? 12 : 14,
        ),
        decoration: BoxDecoration(
          color: context.pmsBackground,
          borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
          border: Border.all(color: context.pmsBorder),
        ),
        child: compact
            ? Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [for (final step in _steps) _JourneyNode(step: step)],
              )
            : Stack(
                alignment: Alignment.topCenter,
                children: [
                  Positioned(
                    left: 34,
                    right: 34,
                    top: 13,
                    child: Container(
                      height: 2,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: LinearGradient(
                          colors: [
                            AppColors.primary.withAlpha(115),
                            AppColors.confirm.withAlpha(135),
                            AppColors.warning.withAlpha(165),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final step in _steps)
                        Expanded(child: _JourneyNode(step: step)),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

enum _JourneyStepTone { primary, confirm, gold }

class _JourneyNode extends StatelessWidget {
  const _JourneyNode({required this.step});

  final ({String badge, String label, _JourneyStepTone tone}) step;

  @override
  Widget build(BuildContext context) {
    final isGold = step.tone == _JourneyStepTone.gold;
    final bg = switch (step.tone) {
      _JourneyStepTone.primary => context.pmsInfoBg,
      _JourneyStepTone.confirm => AppColors.successBg,
      _JourneyStepTone.gold => AppColors.warningBg,
    };
    final border = switch (step.tone) {
      _JourneyStepTone.primary => AppColors.primary,
      _JourneyStepTone.confirm => AppColors.confirm,
      _JourneyStepTone.gold => AppColors.warning,
    };
    final ink = switch (step.tone) {
      _JourneyStepTone.primary => AppColors.primary,
      _JourneyStepTone.confirm => AppColors.confirm,
      _JourneyStepTone.gold => AppColors.warning,
    };
    final labelColor = isGold ? AppColors.warning : context.pmsTextSoft;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: isGold ? 28 : 26,
          height: isGold ? 28 : 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: Border.all(color: border, width: 1.5),
            boxShadow: isGold
                ? [
                    BoxShadow(
                      color: AppColors.warningBorder.withAlpha(190),
                      blurRadius: 10,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Text(
            step.badge,
            style: TextStyle(
              fontSize: isGold ? 13 : 12,
              fontWeight: FontWeight.w800,
              color: ink,
              height: 1,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          step.label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isGold ? FontWeight.w700 : FontWeight.w600,
            color: labelColor,
            height: 1.2,
          ),
        ),
      ],
    );
  }
}
