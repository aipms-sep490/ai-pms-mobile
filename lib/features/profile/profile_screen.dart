import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

const _appVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '1.0.0',
);

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.auth, this.showHeading = true});

  final AuthController auth;
  final bool showHeading;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _busy = false;
  bool _avatarBusy = false;
  bool _googleBusy = false;
  bool _loadingExtras = false;
  int _extrasVersion = 0;
  String? _error;
  String? _notice;
  String? _externalLoginsError;
  Uint8List? _avatarBytes;
  String? _avatarToken;
  bool _hasAvatar = false;
  List<Json>? _externalLogins;

  bool get _anyBusy => _busy || _avatarBusy || _googleBusy;

  @override
  void initState() {
    super.initState();
    _loadAccountExtras();
  }

  Future<void> _loadAccountExtras() async {
    final version = ++_extrasVersion;
    if (mounted) {
      setState(() {
        _loadingExtras = true;
        _externalLoginsError = null;
      });
    }
    String? loginsError;
    try {
      final results = await Future.wait<Object?>([
        widget.auth
            .request('/api/v1/users/me/avatar/metadata')
            .catchError((_) => null),
        widget.auth.request('/api/v1/auth/external-logins').catchError((
          Object e,
        ) {
          if (e is ApiException && e.statusCode == 404) return null;
          loginsError = errorText(e);
          return null;
        }),
      ]);
      if (!mounted || version != _extrasVersion) return;
      final meta = results[0] is Json ? results[0] as Json : null;
      final hasAvatar = meta?['hasAvatar'] == true;
      Uint8List? bytes;
      if (hasAvatar) {
        final raw = await widget.auth
            .request('/api/v1/users/me/avatar', binary: true)
            .catchError((_) => null);
        if (raw is Uint8List && raw.isNotEmpty) bytes = raw;
      }
      if (!mounted || version != _extrasVersion) return;
      setState(() {
        _hasAvatar = hasAvatar;
        _avatarToken = meta?['concurrencyToken'] as String?;
        _avatarBytes = bytes;
        if (results[1] is List) {
          _externalLogins = recordsOf(results[1]);
          _externalLoginsError = null;
        } else {
          _externalLoginsError = loginsError;
        }
        _loadingExtras = false;
      });
    } catch (_) {
      if (mounted && version == _extrasVersion) {
        setState(() => _loadingExtras = false);
      }
    }
  }

  Future<void> _uploadAvatar() async {
    if (_anyBusy) return;
    setState(() {
      _avatarBusy = true;
      _error = null;
      _notice = null;
    });
    try {
      final file = await FilePicker.pickFile();
      if (file == null || !mounted) return;
      final dot = file.name.lastIndexOf('.');
      final ext = dot > 0 && dot < file.name.length - 1
          ? file.name.substring(dot + 1).toLowerCase()
          : '';
      const mime = {
        'png': 'image/png',
        'jpg': 'image/jpeg',
        'jpeg': 'image/jpeg',
        'webp': 'image/webp',
      };
      if (!mime.containsKey(ext)) {
        throw const ApiException('Chọn ảnh định dạng PNG, JPG hoặc WebP.');
      }
      final length = await file.length();
      if (length == null || length <= 0 || length > 3 * 1024 * 1024) {
        throw const ApiException('Ảnh đại diện tối đa 3 MB.');
      }
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        throw const ApiException('Không đọc được nội dung tệp ảnh.');
      }
      final updated = objectOf(
        await widget.auth.request(
          '/api/v1/users/me/avatar',
          method: 'POST',
          upload: ApiUpload(
            file.name,
            bytes,
            field: 'File',
            contentType: mime[ext]!,
          ),
          body: {'ConcurrencyToken': ?_avatarToken},
        ),
      );
      if (!mounted) return;
      setState(() {
        _hasAvatar = updated['hasAvatar'] != false;
        _avatarToken = updated['concurrencyToken'] as String?;
        _avatarBytes = bytes;
        _notice = 'Đã cập nhật ảnh đại diện.';
      });
    } catch (error) {
      if (error is ApiException && error.requiresReload) {
        await _loadAccountExtras();
      }
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _removeAvatar() async {
    if (_anyBusy || !_hasAvatar) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Xóa ảnh đại diện?'),
        content: const Text('Ảnh đại diện hiện tại sẽ được gỡ khỏi tài khoản.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xóa ảnh'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _avatarBusy = true;
      _error = null;
      _notice = null;
    });
    try {
      final updated = objectOf(
        await widget.auth.request(
          '/api/v1/users/me/avatar/remove',
          method: 'POST',
          body: {'concurrencyToken': _avatarToken},
        ),
      );
      if (!mounted) return;
      setState(() {
        _hasAvatar = false;
        _avatarToken = updated['concurrencyToken'] as String?;
        _avatarBytes = null;
        _notice = 'Đã xóa ảnh đại diện.';
      });
    } catch (error) {
      if (error is ApiException && error.requiresReload) {
        await _loadAccountExtras();
      }
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _manageGoogleLink({required bool linked}) async {
    if (_anyBusy) return;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _GooglePasswordDialog(linked: linked),
    );
    if (!mounted || password == null || password.isEmpty) return;
    setState(() {
      _googleBusy = true;
      _error = null;
      _notice = null;
    });
    try {
      if (linked) {
        await widget.auth.unlinkGoogleAccount(password);
      } else {
        await widget.auth.linkGoogleAccount(password);
      }
      await _loadAccountExtras();
      if (mounted) {
        setState(() {
          _notice = linked
              ? 'Đã hủy liên kết tài khoản Google.'
              : 'Đã liên kết tài khoản Google thành công.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  Future<void> _signOut() async {
    if (_anyBusy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.signOut();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa thể đóng phiên. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.user;
    final textTheme = Theme.of(context).textTheme;
    const roleNames = {
      'STUDENT': 'Sinh viên',
      'LECTURER': 'Giảng viên',
      'SUPERVISOR': 'Giảng viên hướng dẫn',
      'DEPARTMENT_STAFF': 'Cán bộ bộ môn',
      'ADMIN': 'Quản trị viên',
    };
    final googleLogin = _externalLogins?.cast<Json?>().firstWhere(
      (row) =>
          textOf(row ?? const {}, 'provider', '').toUpperCase() == 'GOOGLE',
      orElse: () => null,
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: RefreshIndicator(
          color: AppColors.primary,
          onRefresh: _loadAccountExtras,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
            children: [
              if (widget.showHeading) ...[
                Semantics(
                  header: true,
                  child: Text('Tài khoản', style: textTheme.headlineMedium),
                ),
                const SizedBox(height: 14),
              ],
              NavyHeroCard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: AppColors.navyRaised,
                      backgroundImage: _avatarBytes != null
                          ? MemoryImage(_avatarBytes!)
                          : null,
                      onBackgroundImageError: _avatarBytes != null
                          ? (_, _) {
                              if (mounted) {
                                setState(() => _avatarBytes = null);
                              }
                            }
                          : null,
                      child: _avatarBytes == null
                          ? const Icon(
                              Icons.person_outline,
                              size: 28,
                              color: AppColors.amber,
                            )
                          : null,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user?.fullName ?? '',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: AppColors.onNavy,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            user?.email ?? '',
                            style: const TextStyle(
                              fontSize: 13.5,
                              color: AppColors.onNavyMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _anyBusy ? null : _uploadAvatar,
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: Text(
                      _avatarBusy ? 'Đang xử lý…' : 'Đổi ảnh đại diện',
                    ),
                  ),
                  if (_hasAvatar)
                    TextButton.icon(
                      onPressed: _anyBusy ? null : _removeAvatar,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Xóa ảnh'),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Vai trò', style: textTheme.bodyMedium),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final role in user?.roles ?? const <String>[])
                          StatusBadge(
                            roleNames[role] ?? role,
                            tone: role == 'STUDENT'
                                ? StatusTone.primary
                                : role == 'LECTURER' || role == 'SUPERVISOR'
                                ? StatusTone.info
                                : StatusTone.neutral,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_externalLogins != null) ...[
                const SizedBox(height: 14),
                Surface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            const Text(
                              'Đăng nhập bằng Google',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            StatusBadge(
                              googleLogin != null
                                  ? 'Đã liên kết'
                                  : 'Chưa liên kết',
                              tone: googleLogin != null
                                  ? StatusTone.success
                                  : StatusTone.neutral,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        googleLogin != null
                            ? textOf(
                                googleLogin,
                                'email',
                                'Tài khoản Google đã được liên kết.',
                              )
                            : 'Liên kết Google để đăng nhập nhanh hơn trên web và di động.',
                        style: textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _anyBusy
                            ? null
                            : () => _manageGoogleLink(
                                linked: googleLogin != null,
                              ),
                        child: Text(
                          _googleBusy
                              ? 'Đang xử lý…'
                              : googleLogin != null
                              ? 'Hủy liên kết Google'
                              : 'Liên kết Google',
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (_externalLoginsError != null) ...[
                const SizedBox(height: 14),
                Notice(
                  _externalLoginsError!,
                  retry: _loadingExtras ? null : _loadAccountExtras,
                ),
              ],
              if (_notice != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _notice!,
                      style: const TextStyle(
                        color: AppColors.success,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: const TextStyle(color: AppColors.danger),
                    ),
                  ),
                ),
              const SizedBox(height: 22),
              OutlinedButton.icon(
                key: const Key('sign-out-button'),
                onPressed: _anyBusy ? null : _signOut,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: const BorderSide(color: AppColors.dangerBorder),
                ),
                icon: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.logout),
                label: const Text('Đăng xuất'),
              ),
              const SizedBox(height: 20),
              const Text(
                'AI-PMS · Phiên bản $_appVersion',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GooglePasswordDialog extends StatefulWidget {
  const _GooglePasswordDialog({required this.linked});
  final bool linked;

  @override
  State<_GooglePasswordDialog> createState() => _GooglePasswordDialogState();
}

class _GooglePasswordDialogState extends State<_GooglePasswordDialog> {
  final _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_ctrl.text.isEmpty) {
      setState(() => _error = 'Nhập mật khẩu tài khoản hiện tại.');
      return;
    }
    Navigator.pop(context, _ctrl.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.linked ? 'Hủy liên kết Google?' : 'Liên kết Google'),
    content: TextField(
      controller: _ctrl,
      obscureText: true,
      decoration: InputDecoration(
        labelText: 'Mật khẩu tài khoản hiện tại',
        errorText: _error,
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(widget.linked ? 'Hủy liên kết' : 'Tiếp tục'),
      ),
    ],
  );
}
