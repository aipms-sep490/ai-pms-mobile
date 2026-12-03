import 'dart:async';

import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'meeting_ai_copilot_screen.dart';

class VideoCredential {
  VideoCredential(Json data, {DateTime? nowUtc}) {
    final uri = Uri.tryParse(textOf(data, 'serverUrl', ''));
    final expiry = parseApiUtcTimestamp(textOf(data, 'expiresAt', ''));
    final clock = nowUtc ?? DateTime.now().toUtc();
    if (data['provider'] != 'LIVEKIT' ||
        uri == null ||
        !['https', 'wss'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        textOf(data, 'accessToken', '').isEmpty ||
        expiry == null ||
        !expiry.isAfter(clock)) {
      throw const ApiException(
        'Thông tin phòng họp không hợp lệ hoặc đã hết hạn.',
      );
    }
    serverUrl = uri.toString();
    token = data['accessToken'] as String;
    final capabilities = objectOf(data['capabilities']);
    publishAudio = capabilities['publishAudio'] == true;
    publishVideo = capabilities['publishVideo'] == true;
  }
  late final String serverUrl;
  late final String token;
  late final bool publishAudio;
  late final bool publishVideo;
}

class VideoMeetingScreen extends StatefulWidget {
  const VideoMeetingScreen({
    super.key,
    required this.auth,
    required this.meetingId,
  });
  final AuthController auth;
  final int meetingId;
  @override
  State<VideoMeetingScreen> createState() => _VideoMeetingScreenState();
}

class _VideoMeetingScreenState extends State<VideoMeetingScreen> {
  Json? _session;
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _events;
  final Set<lk.Room> _disposedRooms = <lk.Room>{};
  bool _busy = false;
  bool _confirmingLeave = false;
  bool _publishAudio = false;
  bool _publishVideo = false;
  String? _error;
  Timer? _timer;
  int _sessionVersion = 0;
  String get _path => '/api/v1/meetings/${widget.meetingId}/video';
  Json get _capabilities => _session?['capabilities'] is Json
      ? _session!['capabilities'] as Json
      : {};

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_busy && (ModalRoute.of(context)?.isCurrent ?? false)) {
        _refresh(quiet: true);
      }
    });
  }

  Future<void> _refresh({bool quiet = false}) async {
    final version = ++_sessionVersion;
    if (!quiet) setState(() => _busy = true);
    try {
      final session = await widget.auth.getJson('$_path/session');
      if (!mounted || version != _sessionVersion) return;
      setState(() {
        _session = session;
        _error = null;
      });
      if (session['session'] is Json &&
          (session['session'] as Json)['status'] == 'ENDED' &&
          _room != null) {
        await _leave();
      }
    } catch (error) {
      if (!mounted || version != _sessionVersion) return;
      final accessLost =
          error is ApiException && [401, 403, 404].contains(error.statusCode);
      setState(() {
        _error = errorText(error);
        // Never keep actionable capabilities after access has been revoked;
        // preserve existing session metadata across brief transient glitches.
        if (accessLost || !quiet) {
          _session = null;
        }
      });
      if (accessLost) {
        await _leave();
      }
    } finally {
      if (mounted && !quiet && version == _sessionVersion) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _start() async {
    if (_busy || _capabilities['canStart'] != true) return;
    _sessionVersion++;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = objectOf(
        await widget.auth.request('$_path/start', method: 'POST'),
      );
      if (mounted) setState(() => _session = session);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cleanupRoom(lk.Room room) async {
    if (!_disposedRooms.add(room)) return;
    room.removeListener(_roomChanged);
    try {
      await room.disconnect();
    } catch (_) {
      /* Dispose still releases local media. */
    }
    try {
      await room.dispose();
    } catch (_) {}
  }

  Future<void> _join() async {
    if (_busy || _room != null || _capabilities['canJoin'] != true) return;
    _sessionVersion++;
    setState(() {
      _busy = true;
      _error = null;
    });
    lk.Room? connecting;
    try {
      final credential = VideoCredential(
        objectOf(await widget.auth.request('$_path/join', method: 'POST')),
        nowUtc: widget.auth.api.serverNowUtc(),
      );
      if (!mounted) return;
      final room = lk.Room(
        roomOptions: const lk.RoomOptions(adaptiveStream: true, dynacast: true),
      );
      connecting = room;
      _room = room;
      _publishAudio = credential.publishAudio;
      _publishVideo = credential.publishVideo;
      _events = room.createListener()
        ..on<lk.RoomEvent>((event) {
          if (mounted) setState(() {});
        });
      room.addListener(_roomChanged);
      // Credentials stay in this request/SDK session; devices start muted.
      await room.connect(credential.serverUrl, credential.token);
      if (!mounted || _room != room) {
        await _cleanupRoom(room);
        return;
      }
      setState(() {});
    } on ApiException catch (error) {
      if (connecting != null && _room == connecting) {
        await _leave();
      } else if (connecting != null) {
        await _cleanupRoom(connecting);
      }
      if (mounted) {
        setState(() => _error = error.message);
        if ([403, 404, 409].contains(error.statusCode)) {
          unawaited(_refresh(quiet: true));
        }
      }
    } catch (_) {
      // SDK exceptions may include connection credentials; never display/log them.
      if (connecting != null && _room == connecting) {
        await _leave();
      } else if (connecting != null) {
        await _cleanupRoom(connecting);
      }
      if (mounted) {
        setState(
          () => _error =
              'Chưa thể kết nối phòng họp. Kiểm tra mạng rồi thử tham gia lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _roomChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _leave() async {
    final room = _room;
    _room = null;
    final events = _events;
    _events = null;
    try {
      await events?.dispose();
    } catch (_) {}
    if (room != null) {
      await _cleanupRoom(room);
    }
    if (mounted) setState(() {});
  }

  Future<void> _leaveAndRefresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _leave();
      if (mounted) await _refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _end() async {
    if (_busy || _capabilities['canEnd'] != true) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Kết thúc phòng cho mọi người?'),
        content: const Text('Chọn Rời phòng nếu bạn chỉ muốn tự thoát.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Kết thúc phòng'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _sessionVersion++;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = objectOf(
        await widget.auth.request('$_path/end', method: 'POST'),
      );
      await _leave();
      if (mounted) setState(() => _session = session);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleMedia({required bool video}) async {
    final local = _room?.localParticipant;
    if (_busy || local == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (video) {
        await local.setCameraEnabled(!local.isCameraEnabled());
      } else {
        await local.setMicrophoneEnabled(!local.isMicrophoneEnabled());
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Chưa thể bật thiết bị. Kiểm tra quyền camera/micro trong cài đặt của thiết bị hoặc trình duyệt.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handlePop(bool didPop) async {
    if (didPop || _busy || _confirmingLeave) return;
    if (_room == null) {
      if (mounted && Navigator.canPop(context)) Navigator.pop(context);
      return;
    }
    _confirmingLeave = true;
    try {
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Rời phòng họp?'),
          content: const Text(
            'Kết nối âm thanh và hình ảnh hiện tại của bạn sẽ được ngắt.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Ở lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Rời phòng'),
            ),
          ],
        ),
      );
      if (leave == true && mounted) {
        await _leave();
        if (mounted && Navigator.canPop(context)) Navigator.pop(context);
      }
    } finally {
      _confirmingLeave = false;
    }
  }

  @override
  void dispose() {
    _sessionVersion++;
    _timer?.cancel();
    unawaited(_leave());
    super.dispose();
  }

  String get _sessionLabel {
    if (_session == null) {
      return _busy
          ? 'Đang kiểm tra phòng họp…'
          : 'Chưa tải được thông tin phòng';
    }
    final session = _session?['session'];
    if (session is! Json) return 'Phòng chưa mở';
    return switch (session['status']) {
      'CREATED' =>
        session['startedAt'] == null ? 'Phòng đang chuẩn bị' : 'Phòng đang mở',
      'LIVE' || 'ACTIVE' => 'Phòng đang mở',
      'ENDED' => 'Phòng đã kết thúc',
      'FAILED' => 'Phòng gặp sự cố',
      _ => 'Đang kiểm tra trạng thái phòng',
    };
  }

  String? get _joinWindow {
    final window = _session?['joinWindow'];
    if (window is! Json) return null;
    final lines = [
      if (textOf(window, 'availableFrom', '').isNotEmpty)
        'Từ ${displayDate(window['availableFrom'])}',
      if (textOf(window, 'availableUntil', '').isNotEmpty)
        'Đến ${displayDate(window['availableUntil'])}',
    ];
    return lines.isEmpty ? null : lines.join('\n');
  }

  Widget _dockControl({
    required String label,
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
    bool leave = false,
    bool expanded = true,
  }) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 22),
        const SizedBox(height: 6),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    final style = ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      ),
      minimumSize: const WidgetStatePropertyAll(Size(48, 70)),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
    final button = Tooltip(
      message: tooltip,
      child: leave
          ? FilledButton(
              style: style.copyWith(
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.disabled)
                      ? null
                      : AppColors.danger,
                ),
              ),
              onPressed: onPressed,
              child: content,
            )
          : OutlinedButton(style: style, onPressed: onPressed, child: content),
    );
    return expanded ? Expanded(child: button) : button;
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    final local = room?.localParticipant;
    final connected = room?.connectionState == lk.ConnectionState.connected;
    final participants = <lk.Participant>[
      ?local,
      ...?room?.remoteParticipants.values,
    ];
    final canJoin = _capabilities['canJoin'] == true;
    final canStart = _capabilities['canStart'] == true;
    final reasons = (_session?['denialReasons'] as List? ?? [])
        .whereType<String>()
        .where(
          (reason) => ![
            'VIDEO_START_FORBIDDEN',
            'VIDEO_END_FORBIDDEN',
          ].contains(reason),
        )
        .toList();
    final microphoneOn = local?.isMicrophoneEnabled() == true;
    final cameraOn = local?.isCameraEnabled() == true;
    return PopScope(
      canPop: !_busy && room == null,
      onPopInvokedWithResult: (didPop, _) => _handlePop(didPop),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Phòng họp'),
          automaticallyImplyLeading: !_busy,
          actions: [
            IconButton(
              tooltip: 'AI Copilot cuộc họp',
              onPressed: () => showMeetingAiCopilotSheet(
                context,
                auth: widget.auth,
                meetingId: widget.meetingId,
              ),
              icon: const Icon(Icons.auto_awesome_outlined),
            ),
            IconButton(
              tooltip: 'Cập nhật quyền tham gia',
              onPressed: _busy ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
            if (room != null || _capabilities['canEnd'] == true)
              PopupMenuButton<String>(
                tooltip: 'Tùy chọn phòng họp',
                enabled: !_busy,
                onSelected: (value) async {
                  if (value == 'end') {
                    await _end();
                  } else if (room != null) {
                    try {
                      await room.startAudio();
                    } catch (_) {
                      if (mounted) {
                        setState(
                          () => _error = 'Chưa phát được âm thanh. Kiểm tra thiết bị đầu ra.',
                        );
                      }
                    }
                  }
                },
                itemBuilder: (_) => [
                  if (room != null)
                    PopupMenuItem(
                      value: 'audio',
                      enabled: connected,
                      child: const Text('Bật âm thanh'),
                    ),
                  if (_capabilities['canEnd'] == true)
                    const PopupMenuItem(
                      value: 'end',
                      child: Text('Kết thúc phòng cho mọi người'),
                    ),
                ],
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_busy)
                    const LinearProgressIndicator(
                      semanticsLabel: 'Đang xử lý phòng họp',
                    ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Notice(
                              _error!,
                              retry: _busy ? null : _refresh,
                            ),
                          ),
                        if (room == null) ...[
                          NavyHeroCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const Text(
                                      'PHÒNG HỌP VIDEO',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.9,
                                        color: AppColors.amber,
                                      ),
                                    ),
                                    StatusBadge(
                                      canJoin
                                          ? 'Sẵn sàng vào phòng'
                                          : canStart
                                          ? 'Có thể mở phòng'
                                          : 'Đang chờ',
                                      tone: canJoin
                                          ? StatusTone.success
                                          : canStart
                                          ? StatusTone.primary
                                          : StatusTone.neutral,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  _sessionLabel,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    height: 1.3,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    color: AppColors.onNavy,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Mic và camera mặc định tắt. Bạn có thể bật sau khi vào phòng.',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.45,
                                    color: AppColors.onNavyMuted,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                const Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    HeroMetricPill(
                                      icon: Icons.mic_off_outlined,
                                      label: 'Micro',
                                      value: 'Tắt sẵn',
                                    ),
                                    HeroMetricPill(
                                      icon: Icons.videocam_off_outlined,
                                      label: 'Camera',
                                      value: 'Tắt sẵn',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_joinWindow != null) ...[
                            const SizedBox(height: 14),
                            InfoMetaGrid(
                              items: [
                                InfoMetaItem(
                                  label: 'Thời gian tham gia (giờ thiết bị)',
                                  value: _joinWindow!,
                                  icon: Icons.schedule_outlined,
                                  tone: StatusTone.info,
                                ),
                              ],
                            ),
                          ],
                          if (reasons.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            AttentionBanner(
                              title: 'Điều kiện tham gia',
                              message: reasons.map(videoDenial).join('\n'),
                              icon: Icons.info_outline,
                            ),
                          ] else if (_session != null &&
                              !canJoin &&
                              !canStart) ...[
                            const SizedBox(height: 14),
                            const AttentionBanner(
                              title: 'Chưa thể vào phòng',
                              message: 'Hiện bạn chưa thể tham gia. Cập nhật quyền hoặc đợi người chủ trì mở phòng.',
                              icon: Icons.hourglass_empty_outlined,
                            ),
                          ],
                        ] else ...[
                          Surface(
                            padding: const EdgeInsets.all(16),
                            accentColor: connected
                                ? AppColors.success
                                : AppColors.warning,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      connected
                                          ? Icons.wifi_tethering
                                          : Icons.sync_problem_outlined,
                                      size: 20,
                                      color: connected
                                          ? AppColors.success
                                          : AppColors.warning,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        switch (room.connectionState) {
                                          lk.ConnectionState.connected =>
                                            'Đã kết nối',
                                          lk.ConnectionState.reconnecting =>
                                            'Đang kết nối lại…',
                                          lk.ConnectionState.connecting =>
                                            'Đang kết nối…',
                                          _ => 'Kết nối đã đóng',
                                        },
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                    ),
                                    StatusBadge(
                                      connected ? 'Trực tiếp' : 'Đang đồng bộ',
                                      tone: connected
                                          ? StatusTone.success
                                          : StatusTone.warning,
                                    ),
                                  ],
                                ),
                                if (room.connectionState ==
                                    lk.ConnectionState.reconnecting) ...[
                                  const SizedBox(height: 12),
                                  const LinearProgressIndicator(
                                    semanticsLabel:
                                        'Đang kết nối lại phòng họp',
                                  ),
                                ],
                                if (!connected &&
                                    room.connectionState !=
                                        lk.ConnectionState.connecting) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    room.connectionState ==
                                            lk.ConnectionState.reconnecting
                                        ? 'Đang khôi phục kết nối. Chờ một chút để dùng mic và camera.'
                                        : 'Rời phòng rồi tham gia lại để kết nối.',
                                    style: const TextStyle(
                                      color: AppColors.textSoft,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          SectionHeader(
                            'Người trong phòng (${participants.length})',
                            icon: Icons.groups_outlined,
                          ),
                          const SizedBox(height: 10),
                          if (participants.isEmpty)
                            const EmptyStateCard(
                              icon: Icons.person_outline,
                              title: 'Đang tải người tham gia…',
                            ),
                          for (final participant in participants)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: _ParticipantView(participant: participant),
                            ),
                        ],
                      ],
                    ),
                  ),
                  if (room == null)
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        border: Border(
                          top: BorderSide(color: AppColors.border),
                        ),
                      ),
                      child: FilledButton.icon(
                        onPressed: _busy
                            ? null
                            : canJoin
                            ? _join
                            : canStart
                            ? _start
                            : null,
                        icon: Icon(
                          canJoin
                              ? Icons.video_call_outlined
                              : Icons.play_arrow,
                        ),
                        label: Text(
                          _busy
                              ? 'Đang xử lý…'
                              : canJoin
                              ? 'Tham gia phòng'
                              : canStart
                              ? 'Mở phòng họp'
                              : 'Chưa thể tham gia',
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        border: Border(
                          top: BorderSide(color: AppColors.border),
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final stacked =
                              constraints.maxWidth < 340 &&
                              MediaQuery.textScalerOf(context).scale(13) > 20;
                          final micBtn = _dockControl(
                            label: microphoneOn ? 'Mic bật' : 'Mic tắt',
                            tooltip: microphoneOn ? 'Tắt mic' : 'Bật mic',
                            icon: microphoneOn ? Icons.mic : Icons.mic_off,
                            expanded: !stacked,
                            onPressed: _busy || !connected || !_publishAudio
                                ? null
                                : () => _toggleMedia(video: false),
                          );
                          final camBtn = _dockControl(
                            label: cameraOn ? 'Camera bật' : 'Camera tắt',
                            tooltip: cameraOn ? 'Tắt camera' : 'Bật camera',
                            icon: cameraOn
                                ? Icons.videocam
                                : Icons.videocam_off,
                            expanded: !stacked,
                            onPressed: _busy || !connected || !_publishVideo
                                ? null
                                : () => _toggleMedia(video: true),
                          );
                          final leaveBtn = _dockControl(
                            label: 'Rời phòng',
                            tooltip: 'Rời phòng họp',
                            icon: Icons.call_end,
                            leave: true,
                            expanded: !stacked,
                            onPressed: _busy ? null : _leaveAndRefresh,
                          );
                          if (stacked) {
                            return Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [micBtn, camBtn, leaveBtn],
                            );
                          }
                          return IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                micBtn,
                                const SizedBox(width: 8),
                                camBtn,
                                const SizedBox(width: 8),
                                leaveBtn,
                              ],
                            ),
                          );
                        },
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
}

class _ParticipantView extends StatelessWidget {
  const _ParticipantView({required this.participant});
  final lk.Participant participant;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: participant,
    builder: (context, _) {
      final tracks = participant.videoTrackPublications
          .where((p) => p.track is lk.VideoTrack && !p.muted)
          .map((p) => p.track as lk.VideoTrack)
          .toList();
      final displayName = participant.name.isEmpty
          ? 'Người tham gia'
          : participant.name;
      final micOn = participant.isMicrophoneEnabled();
      return Surface(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                InitialsAvatar(name: displayName, size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$displayName${participant is lk.LocalParticipant ? ' · Bạn' : ''}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                StatusBadge(
                  micOn ? 'Mic đang bật' : 'Mic đang tắt',
                  tone: micOn ? StatusTone.success : StatusTone.neutral,
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (tracks.isEmpty)
              Container(
                height: 112,
                decoration: BoxDecoration(
                  color: AppColors.navyDeep,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: InitialsAvatar(
                  name: displayName,
                  size: 52,
                  highlighted: true,
                ),
              ),
            for (final track in tracks)
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: lk.VideoTrackRenderer(track),
                ),
              ),
          ],
        ),
      );
    },
  );
}

String videoDenial(String reason) => switch (reason) {
  'VIDEO_NOT_ENABLED' => 'Dịch vụ họp video hiện chưa được bật.',
  'PROJECT_NOT_ACTIVE' => 'Đồ án hiện không ở trạng thái đang thực hiện.',
  'MEETING_NOT_SCHEDULED' => 'Lịch họp đã kết thúc hoặc đã hủy.',
  'VIDEO_JOIN_TOO_EARLY' => 'Chưa đến thời gian được tham gia.',
  'VIDEO_JOIN_WINDOW_CLOSED' => 'Đã qua thời gian được tham gia.',
  'VIDEO_SESSION_NOT_STARTED' => 'Người chủ trì chưa mở phòng họp.',
  'VIDEO_SESSION_ENDED' => 'Phòng họp đã kết thúc.',
  'VIDEO_SESSION_FAILED' => 'Phòng gặp lỗi. Người chủ trì cần mở lại phòng.',
  'MEETING_PARTICIPANT_REQUIRED' =>
    'Bạn chưa thuộc danh sách người tham gia lịch họp.',
  'VIDEO_JOIN_FORBIDDEN' => 'Bạn hiện không có quyền tham gia phòng họp này.',
  'VIDEO_START_FORBIDDEN' => 'Chỉ người có quyền chủ trì được mở phòng.',
  'VIDEO_END_FORBIDDEN' => 'Chỉ người có quyền chủ trì được kết thúc phòng.',
  'NOT_IN_APP_VIDEO' => 'Lịch này không dùng phòng video tích hợp.',
  _ => 'Phòng chưa khả dụng theo quyền và lịch họp hiện tại.',
};
