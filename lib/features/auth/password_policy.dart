import 'package:material_ui/material_ui.dart';

import '../../ui/mobile_components.dart';

/// Backend-aligned strong password policy matching
/// `AIPMS.Application.Features.Auth.Validators.PasswordValidationRules.StrongPassword`:
/// 10–128 characters, at least 1 uppercase, 1 lowercase, 1 digit, and 1 special character.
abstract final class PasswordPolicy {
  static const int minLength = 10;
  static const int maxLength = 128;

  static final RegExp _upper = RegExp(r'[A-Z]');
  static final RegExp _lower = RegExp(r'[a-z]');
  static final RegExp _digit = RegExp(r'[0-9]');
  static final RegExp _special = RegExp(r'[^a-zA-Z0-9]');

  static bool hasValidLength(String value) =>
      value.length >= minLength && value.length <= maxLength;

  static bool hasUppercase(String value) => _upper.hasMatch(value);
  static bool hasLowercase(String value) => _lower.hasMatch(value);
  static bool hasDigit(String value) => _digit.hasMatch(value);
  static bool hasSpecial(String value) => _special.hasMatch(value);

  static bool isStrong(String value) =>
      hasValidLength(value) &&
      hasUppercase(value) &&
      hasLowercase(value) &&
      hasDigit(value) &&
      hasSpecial(value);

  static String? validateNewPassword(String? value, {String? currentPassword}) {
    if (value == null || value.isEmpty) {
      return 'Nhập mật khẩu mới.';
    }
    if (value.length < minLength) {
      return 'Mật khẩu mới cần tối thiểu $minLength ký tự.';
    }
    if (value.length > maxLength) {
      return 'Mật khẩu mới tối đa $maxLength ký tự.';
    }
    if (!hasUppercase(value)) {
      return 'Mật khẩu mới cần ít nhất 1 chữ cái in hoa (A–Z).';
    }
    if (!hasLowercase(value)) {
      return 'Mật khẩu mới cần ít nhất 1 chữ cái thường (a–z).';
    }
    if (!hasDigit(value)) {
      return 'Mật khẩu mới cần ít nhất 1 chữ số (0–9).';
    }
    if (!hasSpecial(value)) {
      return 'Mật khẩu mới cần ít nhất 1 ký tự đặc biệt (vd: @, #, !, \$).';
    }
    if (currentPassword != null &&
        currentPassword.isNotEmpty &&
        value == currentPassword) {
      return 'Mật khẩu mới phải khác mật khẩu hiện tại.';
    }
    return null;
  }
}

/// Live checklist badges showing strong-password compliance across Reset,
/// Force Change, and Profile Change Password flows.
class PasswordCriteriaBadges extends StatelessWidget {
  const PasswordCriteriaBadges({
    super.key,
    required this.password,
    this.confirmPassword,
  });

  final String password;
  final String? confirmPassword;

  Widget _badge(String label, bool ok) => StatusBadge(
    label,
    tone: ok ? StatusTone.success : StatusTone.neutral,
    icon: ok ? Icons.check_circle_outline : Icons.radio_button_unchecked,
  );

  @override
  Widget build(BuildContext context) {
    final matchesConfirm =
        confirmPassword != null &&
        password.isNotEmpty &&
        password == confirmPassword;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        _badge('10–128 ký tự', PasswordPolicy.hasValidLength(password)),
        _badge('Chữ hoa (A–Z)', PasswordPolicy.hasUppercase(password)),
        _badge('Chữ thường (a–z)', PasswordPolicy.hasLowercase(password)),
        _badge('Chữ số (0–9)', PasswordPolicy.hasDigit(password)),
        _badge('Ký tự đặc biệt', PasswordPolicy.hasSpecial(password)),
        if (confirmPassword != null)
          _badge('Khớp mật khẩu xác nhận', matchesConfirm),
      ],
    );
  }
}
