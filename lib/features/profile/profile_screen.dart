import '../../ui/preferences.dart';

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/network/offline_cache_store.dart';
import '../../core/push/device_notification_coordinator.dart';
import '../../core/update/apk_update_service.dart';
import '../../core/web_app_config.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'academic_profile_sheet.dart';
import 'change_password_sheet.dart';
import 'supervisor_profile_sheet.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.auth,
    this.showHeading = true,
    this.updateService,
    this.notificationCoordinator,
  });

  final AuthController auth;
  final bool showHeading;
  final ApkUpdateService? updateService;
  final DeviceNotificationCoordinator? notificationCoordinator;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _busy = false;
  bool _avatarBusy = false;
  bool _googleBusy = false;
  bool _loadingExtras = false;
  int _extrasVersion = 0;
  int _academicRevision = 0;
  String? _error;
  String? _notice;
  String? _externalLoginsError;
  String? _updateMessage;
  bool _updateCheckFailed = false;
  Uint8List? _avatarBytes;

  ApkUpdateService get _updates =>
      widget.updateService ?? ApkUpdateService.instance;

  DeviceNotificationCoordinator? get _notifCoord =>
      widget.notificationCoordinator ??
      DeviceNotificationCoordinator.activeInstance;

  Future<void> _checkForApkUpdate() async {
    if (_updates.status == ApkUpdateCheckStatus.checking) return;
    setState(() {
      _updateMessage = null;
      _updateCheckFailed = false;
    });
    final release = await _updates.checkForUpdate(force: true);
    if (!mounted) return;
    setState(() {
      if (release != null) {
        _updateMessage = null;
        _updateCheckFailed = false;
      } else if (_updates.status == ApkUpdateCheckStatus.upToDate) {
        _updateMessage =
            'Bạn đang dùng phiên bản mới nhất (v${_updates.currentVersion}).';
        _updateCheckFailed = false;
      } else {
        _updateMessage = 'Chưa kiểm tra được bản cập nhật lúc này. Kiểm tra mạng rồi thử lại.';
        _updateCheckFailed = true;
      }
    });
  }

  Future<void> _openApkDownload(ApkReleaseInfo release) async {
    final launched = await launchUrl(
      release.downloadUri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && mounted) {
      setState(() {
        _updateMessage =
            'Không mở được trình duyệt tải bản cập nhật v${release.versionName}. Vui lòng thử lại sau.';
        _updateCheckFailed = true;
      });
    }
  }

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
        widget.auth.hydrateProfileIfNeeded().catchError((_) {}),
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

  Future<void> _refreshAll() async {
    if (mounted) setState(() => _academicRevision++);
    await Future.wait([
      widget.auth.refreshCurrentUser().catchError((Object _) {}),
      widget.auth.hydrateProfileIfNeeded(force: true).catchError((Object _) {}),
      _loadAccountExtras(),
    ]);
  }

  Future<void> _openEditProfileSheet() async {
    final user = widget.auth.user;
    if (user == null || _anyBusy) return;
    final pureStudent =
        user.isStudent &&
        !user.isLecturer &&
        !user.isDepartmentStaff &&
        !user.isAdmin;
    final updated = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _EditMyProfileSheet(
        auth: widget.auth,
        initialFullName: user.fullName,
        initialPhone: user.phone ?? '',
        initialTitle: user.title ?? '',
        fullNameReadOnly: pureStudent,
        showTitleField: !pureStudent,
      ),
    );
    if (!mounted || updated == null) return;
    widget.auth.mergeUserProfile(updated);
    setState(() {
      _error = null;
      _notice = 'Đã cập nhật thông tin hồ sơ cá nhân.';
    });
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
      };
      if (!mime.containsKey(ext)) {
        throw const ApiException('Chọn ảnh định dạng PNG hoặc JPG.');
      }
      final length = await file.length();
      const maxAvatarBytes =
          2 * 1024 * 1024; // 2 MiB matching BE UploadPolicies.AvatarLimit
      if (length == null || length <= 0 || length > maxAvatarBytes) {
        throw const ApiException('Ảnh đại diện tối đa 2 MB.');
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
            child: Text(context.tr('Hủy')),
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

  Future<void> _openAvatarSheet() async {
    if (_anyBusy) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => KeyboardSafeSheet(
        title: 'Ảnh đại diện',
        subtitle: 'Hỗ trợ PNG hoặc JPG (tối đa 2 MB)',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.photo_camera_outlined,
                color: AppColors.primary,
              ),
              title: const Text('Tải ảnh đại diện mới'),
              onTap: () => Navigator.pop(sheet, 'upload'),
            ),
            if (_hasAvatar)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.delete_outline,
                  color: AppColors.danger,
                ),
                title: const Text(
                  'Xóa ảnh đại diện hiện tại',
                  style: TextStyle(color: AppColors.danger),
                ),
                onTap: () => Navigator.pop(sheet, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'upload') {
      await _uploadAvatar();
    } else if (choice == 'remove') {
      await _removeAvatar();
    }
  }

  Future<void> _clearOfflineCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Xóa bộ nhớ đệm cục bộ?'),
        content: const Text(
          'Dữ liệu xem ngoại tuyến đã lưu trên thiết bị sẽ bị xóa. Lần mở tiếp theo sẽ tải mới từ máy chủ.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(context.tr('Hủy')),
          ),
          FilledButton(
            style: ActionIntent.danger.style,
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xóa bộ nhớ đệm'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    OfflineCacheStore.instance.wipeAll();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã xóa toàn bộ dữ liệu đệm cục bộ.')),
    );
  }

  Future<void> _signOut() async {
    if (_anyBusy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      OfflineCacheStore.instance.wipeAll();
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
          onRefresh: _refreshAll,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              AcademicTokens.edgePadding(context),
              14,
              AcademicTokens.edgePadding(context),
              28,
            ),
            children: [
              if (widget.showHeading) ...[
                Semantics(
                  header: true,
                  child: Text(
                    context.tr('Tài khoản'),
                    style: textTheme.headlineMedium,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              AcademicHeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Semantics(
                          button: true,
                          label: 'Đổi ảnh đại diện',
                          child: InkWell(
                            key: const Key('profile-avatar-edit-btn'),
                            borderRadius: BorderRadius.circular(999),
                            onTap: _anyBusy ? null : _openAvatarSheet,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                InitialsAvatar(
                                  name: user?.fullName ?? 'AI-PMS',
                                  size: 62,
                                  imageBytes: _avatarBytes,
                                  onImageError: () {
                                    if (mounted) {
                                      setState(() => _avatarBytes = null);
                                    }
                                  },
                                ),
                                Positioned(
                                  right: -2,
                                  bottom: -2,
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: context.pmsSurface,
                                        width: 2,
                                      ),
                                    ),
                                    child: _avatarBusy
                                        ? Padding(
                                            padding: EdgeInsets.all(4),
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: context.pmsSurface,
                                            ),
                                          )
                                        : Icon(
                                            Icons.camera_alt_outlined,
                                            size: 13,
                                            color: context.pmsSurface,
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user?.fullName ?? '',
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: context.pmsText,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                user?.email ?? '',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: context.pmsTextMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if ((user?.roles ?? const <String>[]).isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final role in user?.roles ?? const <String>[])
                            StatusBadge(
                              roleDisplayName(role),
                              tone: roleStatusTone(role),
                            ),
                        ],
                      ),
                    ],
                    if (user != null) ...[
                      if ((user.studentCode ?? '').isNotEmpty ||
                          (user.employeeCode ?? '').isNotEmpty ||
                          (user.title ?? '').isNotEmpty ||
                          (user.phone ?? '').isNotEmpty ||
                          user.lastLoginAt != null) ...[
                        const SizedBox(height: 12),
                        Divider(height: 1, color: context.pmsBorder),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            if ((user.studentCode ?? '').isNotEmpty)
                              _ProfileMetaChip(
                                icon: Icons.badge_outlined,
                                text: 'MSSV: ${user.studentCode}',
                              ),
                            if ((user.employeeCode ?? '').isNotEmpty)
                              _ProfileMetaChip(
                                icon: Icons.badge_outlined,
                                text: 'Mã CB/GV: ${user.employeeCode}',
                              ),
                            if ((user.title ?? '').isNotEmpty &&
                                (!user.isStudent || user.isLecturer))
                              _ProfileMetaChip(
                                icon: Icons.school_outlined,
                                text: user.title!,
                              ),
                            if ((user.phone ?? '').isNotEmpty)
                              _ProfileMetaChip(
                                icon: Icons.phone_outlined,
                                text: user.phone!,
                              ),
                            if (user.lastLoginAt != null &&
                                user.lastLoginAt!.isNotEmpty)
                              _ProfileMetaChip(
                                icon: Icons.schedule_outlined,
                                text:
                                    'Đăng nhập gần nhất: ${displayDate(user.lastLoginAt)}',
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            key: const Key('edit-my-profile-btn'),
                            onPressed: _anyBusy ? null : _openEditProfileSheet,
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            label: Text(context.tr('Chỉnh sửa hồ sơ')),
                          ),
                          if (user.isLecturer)
                            OutlinedButton.icon(
                              key: const Key('open-supervisor-profile-btn'),
                              onPressed: _anyBusy
                                  ? null
                                  : () async {
                                      final changed =
                                          await showSupervisorProfileSheet(
                                            context,
                                            widget.auth,
                                          );
                                      if (changed && mounted) {
                                        setState(() {
                                          _error = null;
                                          _notice = 'Đã cập nhật hồ sơ Giảng viên & chuyên môn.';
                                        });
                                      }
                                    },
                              icon: const Icon(
                                Icons.workspace_premium_outlined,
                                size: 17,
                              ),
                              label: const Text('Hồ sơ Giảng viên'),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (_notice != null) ...[
                const SizedBox(height: 12),
                FeedbackBanner(
                  _notice!,
                  onDismiss: () => setState(() => _notice = null),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                FeedbackBanner(
                  _error!,
                  failed: true,
                  onDismiss: () => setState(() => _error = null),
                ),
              ],
              if (user != null &&
                  (user.isStudent ||
                      user.isLecturer ||
                      user.isDepartmentStaff)) ...[
                const SizedBox(height: 14),
                AcademicProfileCard(
                  auth: widget.auth,
                  revision: _academicRevision,
                ),
              ],
              const SizedBox(height: 14),
              FormSectionCard(
                title: context.tr('Bảo mật & Đăng nhập'),
                subtitle: context.tr(
                  'Đổi mật khẩu định kỳ và quản lý liên kết Google FPTU.',
                ),
                icon: Icons.verified_user_outlined,
                trailing: _externalLogins != null
                    ? StatusBadge(
                        googleLogin != null
                            ? context.tr('Đã liên kết')
                            : context.tr('Chưa liên kết'),
                        tone: googleLogin != null
                            ? StatusTone.success
                            : StatusTone.neutral,
                      )
                    : null,
                children: [
                  if (_externalLogins != null) ...[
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
                  ],
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('open-change-password-btn'),
                        onPressed: _anyBusy
                            ? null
                            : () async {
                                final changed = await showChangePasswordSheet(
                                  context,
                                  widget.auth,
                                );
                                if (changed && mounted) {
                                  setState(() {
                                    _error = null;
                                    _notice = 'Đã đổi mật khẩu thành công.';
                                  });
                                }
                              },
                        icon: const Icon(Icons.lock_reset_outlined, size: 18),
                        label: Text(context.tr('Đổi mật khẩu')),
                      ),
                      if (_externalLogins != null)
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
                                : context.tr('Liên kết Google'),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              if (_externalLogins == null && _externalLoginsError != null) ...[
                const SizedBox(height: 14),
                Notice(
                  _externalLoginsError!,
                  retry: _loadingExtras ? null : _loadAccountExtras,
                ),
              ],
              const SizedBox(height: 16),
              Material(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(18),
                child: ListTile(
                  key: const Key('profile-settings'),
                  leading: const Icon(Icons.settings_outlined),
                  title: Text(context.tr('Cài đặt')),
                  subtitle: Text(
                    context.tr('Giao diện, ngôn ngữ và thông báo'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => _settingsPage()),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FormSectionCard(
                title: context.tr('Phiên đăng nhập & ứng dụng'),
                subtitle: 'AI-PMS · ${context.tr('Phiên bản')} $appVersion',
                icon: Icons.settings_outlined,
                children: [
                  if (!kIsWeb)
                    ListenableBuilder(
                      listenable: _updates,
                      builder: (context, _) {
                        final checking =
                            _updates.status == ApkUpdateCheckStatus.checking;
                        final release = _updates.availableRelease;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (release != null) ...[
                              AcademicNotice(
                                tone: NoticeTone.info,
                                title:
                                    'Đã có bản APK mới v${release.versionName}',
                                message: release.assetName != null
                                    ? 'Tệp cài đặt: ${release.assetName}. Nhấn để tải bản mới và cài đè trực tiếp.'
                                    : 'Nhấn để mở trang tải bản cập nhật APK mới nhất.',
                              ),
                              const SizedBox(height: 8),
                              AcademicAction(
                                buttonKey: const Key('download-apk-update-btn'),
                                label: 'Tải APK v${release.versionName}',
                                intent: ActionIntent.primary,
                                glyph: const Icon(
                                  Icons.download_outlined,
                                  size: 18,
                                ),
                                onPressed: () => _openApkDownload(release),
                              ),
                              const SizedBox(height: 10),
                            ],
                            if (_updateMessage != null) ...[
                              FeedbackBanner(
                                _updateMessage!,
                                failed: _updateCheckFailed,
                                tone: _updateCheckFailed
                                    ? StatusTone.danger
                                    : StatusTone.success,
                              ),
                              const SizedBox(height: 10),
                            ],
                            OutlinedButton.icon(
                              key: const Key('check-apk-update-btn'),
                              onPressed: checking || _anyBusy
                                  ? null
                                  : _checkForApkUpdate,
                              icon: checking
                                  ? const ExcludeSemantics(
                                      child: SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    )
                                  : const Icon(
                                      Icons.system_update_alt_outlined,
                                      size: 18,
                                    ),
                              label: Text(
                                checking
                                    ? 'Đang kiểm tra cập nhật…'
                                    : context.tr('Kiểm tra cập nhật APK'),
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                        );
                      },
                    ),
                  OutlinedButton.icon(
                    key: const Key('clear-offline-cache-btn'),
                    onPressed: _anyBusy ? null : _clearOfflineCache,
                    icon: const Icon(
                      Icons.cleaning_services_outlined,
                      size: 18,
                    ),
                    label: Text(context.tr('Xóa bộ nhớ đệm cục bộ')),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const Key('sign-out-button'),
                    onPressed: _anyBusy ? null : _signOut,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      backgroundColor: AppColors.dangerSoft,
                      side: const BorderSide(color: AppColors.dangerBorder),
                    ),
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.logout),
                    label: Text(context.tr('Đăng xuất')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingsPage() => ListenableBuilder(
    listenable: preferences,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: Text(context.tr('Cài đặt'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    key: const Key('dark-mode'),
                    secondary: const Icon(Icons.dark_mode_outlined),
                    title: Text(context.tr('Chế độ tối')),
                    value: preferences.dark,
                    onChanged: (v) => preferences.update(dark: v),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.translate),
                    title: Text(context.tr('Ngôn ngữ')),
                    subtitle: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        key: const Key('language'),
                        isExpanded: true,
                        value: preferences.language,
                        items: const [
                          DropdownMenuItem(
                            value: 'vi',
                            child: Text('Tiếng Việt'),
                          ),
                          DropdownMenuItem(value: 'en', child: Text('English')),
                        ],
                        onChanged: (v) => preferences.update(language: v),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_notifCoord != null) ...[
              const SizedBox(height: 16),
              ListenableBuilder(
                listenable: _notifCoord!,
                builder: (context, _) {
                  final coord = _notifCoord!;
                  final st = coord.status;
                  return FormSectionCard(
                    key: const Key('profile-notifications-card'),
                    title: context.tr('Thông báo di động & Bong bóng chat'),
                    subtitle: context.tr(
                      'Nhận thông báo trên thiết bị, nhắc lịch họp trước 30 phút & 2 phút (nếu chưa tham dự) và bong bóng tin nhắn nổi.',
                    ),
                    icon: Icons.notifications_active_outlined,
                    children: [
                      if (coord.isSupported) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            StatusBadge(
                              st.notificationsGranted
                                  ? context.tr('Thông báo: Đã cấp quyền')
                                  : context.tr('Thông báo: Chưa cấp quyền'),
                              tone: st.notificationsGranted
                                  ? StatusTone.success
                                  : StatusTone.warning,
                            ),
                            StatusBadge(
                              st.overlayGranted
                                  ? context.tr('Bong bóng ngoài máy: Sẵn sàng')
                                  : context.tr(
                                      'Bong bóng ngoài máy: Cần cấp quyền',
                                    ),
                              tone: st.overlayGranted
                                  ? StatusTone.success
                                  : StatusTone.info,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                      SwitchListTile(
                        key: const Key('pref-notifications-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          context.tr('Thông báo ra màn hình thiết bị'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          context.tr(
                            'Hiển thị thanh thông báo, rung và âm báo ngay cả khi đóng ứng dụng.',
                          ),
                        ),
                        value: st.notificationsEnabled,
                        onChanged: (v) => unawaited(
                          coord.updatePreferences(notificationsEnabled: v),
                        ),
                      ),
                      SwitchListTile(
                        key: const Key('pref-meeting-reminder-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          context.tr('Nhắc lịch họp trước 30 phút'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          st.scheduledMeetingsCount > 0
                              ? 'Đã đặt báo nhắc cho ${st.scheduledMeetingsCount} lịch họp sắp tới.'
                              : context.tr(
                                  'Tự động báo trước 30 phút cho mọi lịch họp & phản biện Chặng.',
                                ),
                        ),
                        value: st.meetingRemindersEnabled,
                        onChanged: st.notificationsEnabled
                            ? (v) => unawaited(
                                coord.updatePreferences(
                                  meetingRemindersEnabled: v,
                                ),
                              )
                            : null,
                      ),
                      SwitchListTile(
                        key: const Key('pref-meeting-start-soon-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          context.tr('Nhắc khẩn trước 2 phút nếu chưa tham dự'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          context.tr(
                            'Báo & reo chuông trước 1–2 phút khi cuộc họp sắp bắt đầu mà bạn chưa vào phòng hoặc chưa điểm danh.',
                          ),
                        ),
                        value: st.meetingStartSoonAlertEnabled,
                        onChanged:
                            st.notificationsEnabled &&
                                st.meetingRemindersEnabled
                            ? (v) => unawaited(
                                coord.updatePreferences(
                                  meetingStartSoonAlertEnabled: v,
                                ),
                              )
                            : null,
                      ),
                      SwitchListTile(
                        key: const Key('pref-meeting-alarm-sound-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          context.tr('Chuông reo nhắc lịch họp (30p & 2p)'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          context.tr(
                            'Phát chuông & rung khi sắp đến giờ họp (trước 30p và trước 2p nếu chưa tham dự); chạm để dừng.',
                          ),
                        ),
                        value: st.meetingAlarmSoundEnabled,
                        onChanged:
                            st.notificationsEnabled &&
                                st.meetingRemindersEnabled
                            ? (v) => unawaited(
                                coord.updatePreferences(
                                  meetingAlarmSoundEnabled: v,
                                ),
                              )
                            : null,
                      ),
                      SwitchListTile(
                        key: const Key('pref-chat-bubble-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          context.tr('Bong bóng chat nổi'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          context.tr(
                            'Bật bong bóng chat AI-PMS nổi trên màn hình để nhắn cho từng người và nhóm mọi lúc.',
                          ),
                        ),
                        value: st.chatBubbleEnabled,
                        onChanged: (v) {
                          unawaited(
                            coord.updatePreferences(chatBubbleEnabled: v),
                          );
                        },
                      ),
                      if (coord.isSupported) ...[
                        SwitchListTile(
                          key: const Key('pref-bg-sync-switch'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            context.tr('Nhận thông báo khi chạy nền'),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            context.tr(
                              'Giữ đồng bộ nhẹ để bật thông báo & bong bóng chat ngoài máy.',
                            ),
                          ),
                          value: st.backgroundSyncEnabled,
                          onChanged: st.notificationsEnabled
                              ? (v) => unawaited(
                                  coord.updatePreferences(
                                    backgroundSyncEnabled: v,
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (!st.notificationsGranted)
                              OutlinedButton.icon(
                                key: const Key('profile-grant-notif-btn'),
                                onPressed: () async {
                                  final ok = await coord
                                      .requestNotificationPermission();
                                  if (!ok) {
                                    await coord.openNotificationSettings();
                                  }
                                },
                                icon: const Icon(
                                  Icons.notifications_outlined,
                                  size: 18,
                                ),
                                label: Text(context.tr('Cấp quyền thông báo')),
                              ),
                            if (!st.overlayGranted)
                              OutlinedButton.icon(
                                key: const Key('profile-grant-overlay-btn'),
                                onPressed: () => unawaited(
                                  coord.openOverlayPermissionSettings(),
                                ),
                                icon: const Icon(
                                  Icons.picture_in_picture_alt_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  context.tr('Cấp quyền bong bóng ngoài máy'),
                                ),
                              ),
                            if (st.overlayGranted && st.chatBubbleEnabled)
                              OutlinedButton.icon(
                                key: const Key('profile-open-chat-bubble-btn'),
                                onPressed: () async {
                                  final ok = await coord.popOutChatBubble(
                                    conversationId: '',
                                    conversationTitle: 'Tin nhắn AI-PMS',
                                    senderName: 'AI-PMS',
                                    body: '',
                                    autoExpand: true,
                                  );
                                  if (!mounted) return;
                                  if (ok) {
                                    setState(() {
                                      _notice = 'Đã mở bong bóng chat AI-PMS. Bạn có thể chọn từng người hoặc nhóm để nhắn tin.';
                                      _error = null;
                                    });
                                  }
                                },
                                icon: const Icon(
                                  Icons.chat_bubble_outline,
                                  size: 18,
                                ),
                                label: Text(context.tr('Mở bong bóng chat')),
                              ),
                            if (coord.isMeetingAlarmRinging)
                              FilledButton.icon(
                                key: const Key(
                                  'profile-test-meeting-alarm-btn',
                                ),
                                style: ActionIntent.danger.style,
                                onPressed: () async {
                                  await coord.silenceMeetingAlarm();
                                  if (!context.mounted) return;
                                  showAppFeedbackSnackBar(
                                    context,
                                    'Đã tắt chuông báo lịch họp.',
                                    tone: NoticeTone.success,
                                  );
                                },
                                icon: const Icon(
                                  Icons.notifications_off_outlined,
                                  size: 18,
                                ),
                                label: Text(context.tr('Tắt chuông đang reo')),
                              ),
                            TextButton.icon(
                              key: const Key('profile-test-notif-bubble-btn'),
                              onPressed: () async {
                                await coord.sendTestNotificationAndBubble();
                                if (!mounted) return;
                                setState(() {
                                  _notice =
                                      'Đã gửi thông báo kiểm tra lên thiết bị.';
                                  _error = null;
                                });
                              },
                              icon: const Icon(
                                Icons.notifications_none_outlined,
                                size: 18,
                              ),
                              label: Text(context.tr('Kiểm tra thông báo')),
                            ),
                          ],
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _ProfileMetaChip extends StatelessWidget {
  const _ProfileMetaChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: context.pmsTextMuted),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          text,
          style: TextStyle(fontSize: 12.5, color: context.pmsTextSoft),
        ),
      ),
    ],
  );
}

class _EditMyProfileSheet extends StatefulWidget {
  const _EditMyProfileSheet({
    required this.auth,
    required this.initialFullName,
    required this.initialPhone,
    required this.initialTitle,
    required this.fullNameReadOnly,
    required this.showTitleField,
  });

  final AuthController auth;
  final String initialFullName;
  final String initialPhone;
  final String initialTitle;
  final bool fullNameReadOnly;
  final bool showTitleField;

  @override
  State<_EditMyProfileSheet> createState() => _EditMyProfileSheetState();
}

class _EditMyProfileSheetState extends State<_EditMyProfileSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _nameCtrl = TextEditingController(text: widget.initialFullName);
  late final _phoneCtrl = TextEditingController(text: widget.initialPhone);
  late final _titleCtrl = TextEditingController(text: widget.initialTitle);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final body = <String, Object?>{
        'fullName': widget.fullNameReadOnly
            ? widget.initialFullName
            : _nameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
        if (widget.showTitleField)
          'title': _titleCtrl.text.trim().isEmpty
              ? null
              : _titleCtrl.text.trim(),
      };
      final raw = await widget.auth.request(
        '/api/v1/users/me/profile',
        method: 'PUT',
        body: body,
      );
      if (!mounted) return;
      Navigator.pop(context, raw is Map ? objectOf(raw) : body);
    } catch (error) {
      if (mounted) {
        setState(() => _error = errorText(error));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: KeyboardSafeSheet(
      title: 'Chỉnh sửa hồ sơ cá nhân',
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              FeedbackBanner(_error!, failed: true),
              const SizedBox(height: 12),
            ],
            TextFormField(
              key: const Key('edit-profile-fullname-field'),
              controller: _nameCtrl,
              readOnly: widget.fullNameReadOnly,
              enabled: !_saving,
              maxLength: 255,
              decoration: InputDecoration(
                labelText: 'Họ và tên',
                helperText: widget.fullNameReadOnly
                    ? 'Họ tên sinh viên được đồng bộ theo hồ sơ Nhà trường.'
                    : null,
              ),
              validator: (v) {
                if (widget.fullNameReadOnly) return null;
                if (v == null || v.trim().isEmpty) {
                  return 'Nhập họ và tên của bạn.';
                }
                return null;
              },
            ),
            const SizedBox(height: 10),
            TextFormField(
              key: const Key('edit-profile-phone-field'),
              controller: _phoneCtrl,
              enabled: !_saving,
              maxLength: 30,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Số điện thoại liên hệ',
                hintText: 'Ví dụ: 0912345678',
              ),
            ),
            if (widget.showTitleField) ...[
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('edit-profile-title-field'),
                controller: _titleCtrl,
                enabled: !_saving,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Học vị / Chức danh',
                  hintText: 'Ví dụ: ThS., TS., Giảng viên CNTT…',
                ),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: Text(context.tr('Hủy')),
                ),
                AcademicAction(
                  buttonKey: const Key('save-my-profile-btn'),
                  label: context.tr('Lưu thay đổi'),
                  intent: ActionIntent.primary,
                  loading: _saving,
                  onPressed: _submit,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _GooglePasswordDialog extends StatefulWidget {
  const _GooglePasswordDialog({required this.linked});
  final bool linked;

  @override
  State<_GooglePasswordDialog> createState() => _GooglePasswordDialogState();
}

class _GooglePasswordDialogState extends State<_GooglePasswordDialog> {
  final _ctrl = TextEditingController();
  bool _obscure = true;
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
    title: Text(
      widget.linked ? 'Hủy liên kết Google?' : context.tr('Liên kết Google'),
    ),
    content: TextField(
      controller: _ctrl,
      obscureText: _obscure,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: 'Mật khẩu tài khoản hiện tại',
        errorText: _error,
        suffixIcon: IconButton(
          tooltip: _obscure ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () => setState(() => _obscure = !_obscure),
          icon: Icon(
            _obscure
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
          ),
        ),
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Hủy')),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(widget.linked ? 'Hủy liên kết' : 'Tiếp tục'),
      ),
    ],
  );
}
