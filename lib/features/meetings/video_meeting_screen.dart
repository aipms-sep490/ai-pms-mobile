import 'dart:async';

import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/push/device_notification_coordinator.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'meeting_ai_copilot_screen.dart';
import 'video_presence_sheet.dart';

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
    screenShare = capabilities['screenShare'] == true;
    moderator = capabilities['moderator'] == true;
  }
  late final String serverUrl;
  late final String token;
  late final bool publishAudio;
  late final bool publishVideo;
  late final bool screenShare;
  late final bool moderator;
}

class VideoMeetingScreen extends StatefulWidget {
  const VideoMeetingScreen({
    super.key,
    required this.auth,
    required this.meetingId,
    this.projectId,
    this.meetingTitle,
    this.concurrencyToken,
    this.participants = const <Json>[],
    this.roomFactory,
  });
  final AuthController auth;
  final int meetingId;
  final int? projectId;
  final String? meetingTitle;
  final String? concurrencyToken;
  final List<Json> participants;
  final lk.Room Function()? roomFactory;
  @override
  State<VideoMeetingScreen> createState() => _VideoMeetingScreenState();
}

class _VideoMeetingScreenState extends State<VideoMeetingScreen>
    with WidgetsBindingObserver {
  Json? _session;
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _events;
  final Set<lk.Room> _disposedRooms = <lk.Room>{};
  bool _busy = false;
  bool _confirmingLeave = false;
  bool _publishAudio = false;
  bool _publishVideo = false;
  bool _canScreenShare = false;
  bool _isModerator = false;
  bool _joinWithMic = false;
  bool _joinWithCamera = false;
  bool _frontCamera = true;
  bool _speakerOn = true;
  String? _error;
  Timer? _timer;
  Timer? _callClockTimer;
  DateTime? _connectedAt;
  Duration _elapsed = Duration.zero;
  int _sessionVersion = 0;
  String get _path => '/api/v1/meetings/${widget.meetingId}/video';
  Json get _capabilities => _session?['capabilities'] is Json
      ? _session!['capabilities'] as Json
      : {};
  int? get _resolvedProjectId {
    if (widget.projectId != null && widget.projectId! > 0) {
      return widget.projectId;
    }
    final top = _session?['projectId'];
    if (top is int && top > 0) return top;
    final inner = _session?['session'];
    if (inner is Json && inner['projectId'] is int) {
      final id = inner['projectId'] as int;
      if (id > 0) return id;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _startPolling();
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_busy && (ModalRoute.of(context)?.isCurrent ?? false)) {
        _refresh(quiet: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPolling();
      if (mounted && !_busy) {
        unawaited(_refresh(quiet: true));
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _timer?.cancel();
    }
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
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.project,
      }, projectId: _resolvedProjectId);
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
      final room =
          widget.roomFactory?.call() ??
          lk.Room(
            roomOptions: const lk.RoomOptions(
              adaptiveStream: true,
              dynacast: true,
            ),
          );
      connecting = room;
      _room = room;
      _publishAudio = credential.publishAudio;
      _publishVideo = credential.publishVideo;
      _canScreenShare = credential.screenShare;
      _isModerator = credential.moderator;
      _events = room.createListener()
        ..on<lk.RoomDisconnectedEvent>((event) {
          if (!mounted || _room != room) return;
          unawaited(() async {
            await _leave();
            if (mounted) {
              setState(
                () => _error = 'Kết nối phòng họp đã ngắt. Hãy cập nhật trạng thái hoặc tham gia lại.',
              );
              await _refresh(quiet: true);
            }
          }());
        })
        ..on<lk.RoomReconnectingEvent>((_) => _roomChanged())
        ..on<lk.RoomReconnectedEvent>((_) => _roomChanged())
        ..on<lk.ParticipantConnectedEvent>((_) => _roomChanged())
        ..on<lk.ParticipantDisconnectedEvent>((_) => _roomChanged())
        ..on<lk.TrackSubscribedEvent>((_) => _roomChanged())
        ..on<lk.TrackUnsubscribedEvent>((_) => _roomChanged())
        ..on<lk.TrackMutedEvent>((_) => _roomChanged())
        ..on<lk.TrackUnmutedEvent>((_) => _roomChanged())
        ..on<lk.ActiveSpeakersChangedEvent>((_) => _roomChanged());
      room.addListener(_roomChanged);
      // Credentials stay in this request/SDK session.
      await room.connect(credential.serverUrl, credential.token);
      if (!mounted || _room != room) {
        await _cleanupRoom(room);
        return;
      }
      // User has officially joined the live meeting room — silence any ringing
      // alarm and suppress the 2-minute unattended-start bell for this meeting.
      unawaited(
        DeviceNotificationCoordinator.activeInstance?.markMeetingAttended(
          widget.meetingId,
        ),
      );
      _startCallClock();
      final mediaWarnings = <String>[];
      if (_joinWithMic && _publishAudio) {
        try {
          await room.localParticipant?.setMicrophoneEnabled(true);
        } catch (_) {
          mediaWarnings.add('micro');
        }
      }
      if (_joinWithCamera && _publishVideo) {
        try {
          await room.localParticipant?.setCameraEnabled(true);
        } catch (_) {
          mediaWarnings.add('camera');
        }
      }
      if (mounted && mediaWarnings.isNotEmpty) {
        _error =
            'Đã vào phòng nhưng chưa thể tự bật ${mediaWarnings.join(' và ')}. Kiểm tra quyền thiết bị rồi bật lại ở thanh điều khiển.';
      }
      if (mounted) setState(() {});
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

  void _startCallClock() {
    _callClockTimer?.cancel();
    _connectedAt = DateTime.now();
    _elapsed = Duration.zero;
    _callClockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _connectedAt == null || _room == null) return;
      setState(() {
        _elapsed = DateTime.now().difference(_connectedAt!);
      });
    });
  }

  void _stopCallClock() {
    _callClockTimer?.cancel();
    _callClockTimer = null;
    _connectedAt = null;
    _elapsed = Duration.zero;
  }

  String get _elapsedLabel {
    final totalSec = _elapsed.inSeconds;
    final hrs = totalSec ~/ 3600;
    final mins = (totalSec % 3600) ~/ 60;
    final secs = totalSec % 60;
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    return hrs > 0 ? '${hrs.toString().padLeft(2, '0')}:$mm:$ss' : '$mm:$ss';
  }

  Future<void> _leave() async {
    _stopCallClock();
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
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.project,
      }, projectId: _resolvedProjectId);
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
          () => _error = video
              ? 'Chưa thể bật camera. Kiểm tra quyền Camera hoặc phần cứng trên thiết bị.'
              : 'Chưa thể bật micro. Kiểm tra quyền Micro trên thiết bị.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _flipCamera() async {
    final local = _room?.localParticipant;
    if (_busy || local == null || !local.isCameraEnabled()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final nextFront = !_frontCamera;
      final track = local.videoTrackPublications
          .map((pub) => pub.track)
          .whereType<lk.LocalVideoTrack>()
          .firstOrNull;
      if (track != null) {
        await track.restartTrack(
          lk.CameraCaptureOptions(
            cameraPosition: nextFront
                ? lk.CameraPosition.front
                : lk.CameraPosition.back,
          ),
        );
        if (mounted) setState(() => _frontCamera = nextFront);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Thiết bị không hỗ trợ chuyển đổi camera lúc này.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleSpeaker() async {
    final room = _room;
    if (_busy || room == null) return;
    final next = !_speakerOn;
    try {
      await lk.AudioManager.instance.setSpeakerOutputPreferred(next);
      if (mounted) setState(() => _speakerOn = next);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Không thể chuyển loa ngoài trên thiết bị này.',
        );
      }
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
    WidgetsBinding.instance.removeObserver(this);
    _sessionVersion++;
    _timer?.cancel();
    _callClockTimer?.cancel();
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
    bool active = false,
    bool darkStage = false,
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
        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
    );
    final button = Tooltip(
      message: tooltip,
      child: leave
          ? FilledButton(
              style: style.copyWith(
                foregroundColor: const WidgetStatePropertyAll(
                  AppColors.surface,
                ),
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.disabled)
                      ? AppColors.disabledFill
                      : AppColors.danger,
                ),
              ),
              onPressed: onPressed,
              child: content,
            )
          : darkStage
          ? OutlinedButton(
              style: style.copyWith(
                foregroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.disabled)
                      ? AppColors.onNavyMuted
                      : AppColors.onNavy,
                ),
                backgroundColor: WidgetStatePropertyAll(
                  active ? AppColors.primary : AppColors.callSurface,
                ),
                side: WidgetStatePropertyAll(
                  BorderSide(
                    color: active ? AppColors.primary : AppColors.textMuted,
                  ),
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
    final windowWarnings = (_session?['windowWarnings'] as List? ?? [])
        .whereType<String>()
        .map((w) => w.trim())
        .where((w) => w.isNotEmpty)
        .toList();
    final sessionObj = _session?['session'] is Json
        ? _session!['session'] as Json
        : null;
    final activeParticipantCount =
        (sessionObj?['activeParticipantCount'] as num?)?.toInt();
    final microphoneOn = local?.isMicrophoneEnabled() == true;
    final cameraOn = local?.isCameraEnabled() == true;
    final inCallStage = room != null;
    return PopScope(
      canPop: !_busy && room == null,
      onPopInvokedWithResult: (didPop, _) => _handlePop(didPop),
      child: Scaffold(
        backgroundColor: inCallStage
            ? AppColors.callStage
            : AppColors.background,
        appBar: AppBar(
          backgroundColor: inCallStage ? AppColors.callStage : null,
          foregroundColor: inCallStage ? AppColors.onNavy : null,
          shape: inCallStage
              ? const Border(bottom: BorderSide(color: AppColors.callSurface))
              : null,
          titleTextStyle: inCallStage
              ? Theme.of(context).appBarTheme.titleTextStyle
                    ?.copyWith(color: AppColors.onNavy)
              : null,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.meetingTitle?.isNotEmpty == true
                    ? widget.meetingTitle!
                    : 'Phòng họp',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inCallStage
                    ? const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onNavy,
                      )
                    : null,
              ),
              if (inCallStage && connected)
                Text(
                  'Đang họp · $_elapsedLabel${_isModerator ? ' · Chủ trì' : ''}${_canScreenShare ? ' · Xem/Chia sẻ' : ''}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onNavyMuted,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          automaticallyImplyLeading: !_busy,
          actions: [
            IconButton(
              key: const Key('video-presence-btn'),
              tooltip: 'Dữ liệu hiện diện phòng họp',
              onPressed: () => showVideoPresenceSheet(
                context,
                auth: widget.auth,
                meetingId: widget.meetingId,
                knownParticipants: widget.participants,
              ),
              icon: const Icon(Icons.sensors_outlined),
            ),
            IconButton(
              tooltip: 'Trợ lý họp AI',
              onPressed: () => showMeetingAiCopilotSheet(
                context,
                auth: widget.auth,
                meetingId: widget.meetingId,
                projectId: _resolvedProjectId,
                meetingTitle: widget.meetingTitle,
                concurrencyToken: widget.concurrencyToken,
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
                  } else if (value == 'flip_camera') {
                    await _flipCamera();
                  } else if (value == 'speaker') {
                    await _toggleSpeaker();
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
                  if (room != null) ...[
                    PopupMenuItem(
                      value: 'audio',
                      enabled: connected,
                      child: const Text('Bật âm thanh'),
                    ),
                    PopupMenuItem(
                      value: 'speaker',
                      enabled: connected,
                      child: Text(
                        _speakerOn ? 'Chuyển sang tai nghe' : 'Bật loa ngoài',
                      ),
                    ),
                    if (cameraOn)
                      PopupMenuItem(
                        value: 'flip_camera',
                        enabled: connected,
                        child: Text(
                          _frontCamera
                              ? 'Đổi sang camera sau'
                              : 'Đổi sang camera trước',
                        ),
                      ),
                  ],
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
                          AcademicHeroCard(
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
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.9,
                                        color: AppColors.primary,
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
                                    if (activeParticipantCount != null &&
                                        activeParticipantCount > 0)
                                      StatusBadge(
                                        '$activeParticipantCount người trong phòng',
                                        icon: Icons.groups_outlined,
                                        tone: StatusTone.info,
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
                                    color: AppColors.text,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Micro và camera mặc định tắt trước khi vào phòng. Bạn có thể chọn bật sẵn bên dưới hoặc bật sau khi kết nối.',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.45,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    FilterChip(
                                      key: const Key('video-prejoin-mic-chip'),
                                      avatar: Icon(
                                        _joinWithMic
                                            ? Icons.mic_outlined
                                            : Icons.mic_off_outlined,
                                        size: 16,
                                      ),
                                      label: Text(
                                        _joinWithMic
                                            ? 'Micro: Bật khi vào'
                                            : 'Micro: Tắt sẵn',
                                      ),
                                      selected: _joinWithMic,
                                      onSelected: _busy
                                          ? null
                                          : (v) => setState(
                                              () => _joinWithMic = v,
                                            ),
                                    ),
                                    FilterChip(
                                      key: const Key('video-prejoin-cam-chip'),
                                      avatar: Icon(
                                        _joinWithCamera
                                            ? Icons.videocam_outlined
                                            : Icons.videocam_off_outlined,
                                        size: 16,
                                      ),
                                      label: Text(
                                        _joinWithCamera
                                            ? 'Camera: Bật khi vào'
                                            : 'Camera: Tắt sẵn',
                                      ),
                                      selected: _joinWithCamera,
                                      onSelected: _busy
                                          ? null
                                          : (v) => setState(
                                              () => _joinWithCamera = v,
                                            ),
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
                          if (windowWarnings.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            AcademicNotice(
                              key: const Key('video-window-warnings-notice'),
                              tone: NoticeTone.waiting,
                              title: 'Lưu ý khung giờ phòng họp',
                              message: windowWarnings
                                  .map((w) => '• ${videoDenial(w)}')
                                  .join('\n'),
                            ),
                          ],
                          if (reasons.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            AcademicNotice(
                              tone: NoticeTone.info,
                              title: 'Điều kiện tham gia',
                              message: reasons.map(videoDenial).join('\n'),
                            ),
                          ] else if (_session != null &&
                              !canJoin &&
                              !canStart) ...[
                            const SizedBox(height: 14),
                            const AcademicNotice(
                              tone: NoticeTone.waiting,
                              title: 'Chưa thể vào phòng',
                              message: 'Hiện bạn chưa thể tham gia. Cập nhật quyền hoặc đợi người chủ trì mở phòng.',
                            ),
                          ],
                        ] else ...[
                          Semantics(
                            container: true,
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: AppColors.callSurface,
                                borderRadius: BorderRadius.circular(
                                  AcademicTokens.radiusCard,
                                ),
                                border: Border.all(
                                  color: connected
                                      ? AppColors.confirm
                                      : AppColors.warning,
                                ),
                              ),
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
                                            ? AppColors.brandGreen
                                            : AppColors.amber,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          switch (room.connectionState) {
                                            lk.ConnectionState.connected =>
                                              'Đã kết nối · $_elapsedLabel',
                                            lk.ConnectionState.reconnecting =>
                                              'Đang kết nối lại…',
                                            lk.ConnectionState.connecting =>
                                              'Đang kết nối…',
                                            _ => 'Kết nối đã đóng',
                                          },
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.onNavy,
                                          ),
                                        ),
                                      ),
                                      StatusBadge(
                                        connected
                                            ? 'Trực tiếp'
                                            : 'Đang đồng bộ',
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
                                        color: AppColors.onNavyMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          ...() {
                            final screenShares = <(String, lk.VideoTrack)>[];
                            for (final p in participants) {
                              final pName = p.name.isEmpty
                                  ? 'Người tham gia'
                                  : p.name;
                              for (final pub in p.videoTrackPublications) {
                                if (pub.source ==
                                        lk.TrackSource.screenShareVideo &&
                                    pub.track is lk.VideoTrack &&
                                    !pub.muted) {
                                  screenShares.add((
                                    pName,
                                    pub.track as lk.VideoTrack,
                                  ));
                                }
                              }
                            }
                            if (screenShares.isEmpty) {
                              return const <Widget>[];
                            }
                            return <Widget>[
                              for (final share in screenShares) ...[
                                _ScreenShareStageCard(
                                  presenterName: share.$1,
                                  track: share.$2,
                                ),
                                const SizedBox(height: 14),
                              ],
                            ];
                          }(),
                          Row(
                            children: [
                              const Icon(
                                Icons.groups_outlined,
                                size: 18,
                                color: AppColors.onNavyMuted,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Người trong phòng (${participants.length})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.onNavy,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (participants.isEmpty)
                            const EmptyStateCard(
                              icon: Icons.person_outline,
                              title: 'Đang tải người tham gia…',
                            )
                          else if (participants.length >= 2)
                            LayoutBuilder(
                              builder: (context, gridBox) {
                                final twoCols = gridBox.maxWidth >= 320;
                                if (!twoCols) {
                                  return Column(
                                    children: [
                                      for (final participant in participants)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 12,
                                          ),
                                          child: _ParticipantView(
                                            participant: participant,
                                            darkStage: true,
                                          ),
                                        ),
                                    ],
                                  );
                                }
                                final rows = <Widget>[];
                                for (
                                  var i = 0;
                                  i < participants.length;
                                  i += 2
                                ) {
                                  rows.add(
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 10,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: _ParticipantView(
                                              participant: participants[i],
                                              darkStage: true,
                                              compact: true,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: i + 1 < participants.length
                                                ? _ParticipantView(
                                                    participant:
                                                        participants[i + 1],
                                                    darkStage: true,
                                                    compact: true,
                                                  )
                                                : const SizedBox.shrink(),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }
                                return Column(children: rows);
                              },
                            )
                          else
                            for (final participant in participants)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: _ParticipantView(
                                  participant: participant,
                                  darkStage: true,
                                ),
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
                        color: AppColors.callSurface,
                        border: Border(
                          top: BorderSide(color: AppColors.textSoft),
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final stacked =
                              constraints.maxWidth < 360 ||
                              MediaQuery.textScalerOf(context).scale(13) > 20;
                          final micBtn = _dockControl(
                            label: microphoneOn ? 'Mic bật' : 'Mic tắt',
                            tooltip: microphoneOn ? 'Tắt mic' : 'Bật mic',
                            icon: microphoneOn ? Icons.mic : Icons.mic_off,
                            active: microphoneOn,
                            darkStage: true,
                            expanded: !stacked,
                            onPressed: _busy || !connected || !_publishAudio
                                ? null
                                : () => _toggleMedia(video: false),
                          );
                          final camBtn = _dockControl(
                            label: cameraOn ? 'Cam bật' : 'Cam tắt',
                            tooltip: cameraOn ? 'Tắt camera' : 'Bật camera',
                            icon: cameraOn
                                ? Icons.videocam
                                : Icons.videocam_off,
                            active: cameraOn,
                            darkStage: true,
                            expanded: !stacked,
                            onPressed: _busy || !connected || !_publishVideo
                                ? null
                                : () => _toggleMedia(video: true),
                          );
                          final speakerBtn = _dockControl(
                            label: _speakerOn ? 'Loa ngoài' : 'Tai nghe',
                            tooltip: _speakerOn
                                ? 'Chuyển sang tai nghe'
                                : 'Bật loa ngoài',
                            icon: _speakerOn
                                ? Icons.volume_up_outlined
                                : Icons.hearing_outlined,
                            active: _speakerOn,
                            darkStage: true,
                            expanded: !stacked,
                            onPressed: _busy || !connected
                                ? null
                                : _toggleSpeaker,
                          );
                          final leaveBtn = _dockControl(
                            label: 'Rời phòng',
                            tooltip: 'Rời phòng họp',
                            icon: Icons.call_end,
                            leave: true,
                            darkStage: true,
                            expanded: !stacked,
                            onPressed: _busy ? null : _leaveAndRefresh,
                          );
                          if (stacked) {
                            return Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [micBtn, camBtn, speakerBtn, leaveBtn],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              micBtn,
                              const SizedBox(width: 8),
                              camBtn,
                              const SizedBox(width: 8),
                              speakerBtn,
                              const SizedBox(width: 8),
                              leaveBtn,
                            ],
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
  const _ParticipantView({
    required this.participant,
    this.darkStage = false,
    this.compact = false,
  });
  final lk.Participant participant;
  final bool darkStage;
  final bool compact;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: participant,
    builder: (context, _) {
      final tracks = participant.videoTrackPublications
          .where(
            (p) =>
                p.source != lk.TrackSource.screenShareVideo &&
                p.track is lk.VideoTrack &&
                !p.muted,
          )
          .map((p) => p.track as lk.VideoTrack)
          .toList();
      final displayName = participant.name.isEmpty
          ? 'Người tham gia'
          : participant.name;
      final micOn = participant.isMicrophoneEnabled();
      final speaking = participant.isSpeaking;
      return Container(
        padding: EdgeInsets.all(compact ? 10 : 14),
        decoration: BoxDecoration(
          color: darkStage ? AppColors.callSurface : AppColors.surface,
          borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
          border: Border.all(
            color: speaking
                ? AppColors.brandGreen
                : darkStage
                ? AppColors.textSoft
                : AppColors.border,
            width: speaking ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InitialsAvatar(
                      name: displayName,
                      size: compact ? 28 : 34,
                      darkSurface: darkStage,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '$displayName${participant is lk.LocalParticipant ? ' · Bạn' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 13 : 14.5,
                          fontWeight: FontWeight.w700,
                          color: darkStage ? AppColors.onNavy : AppColors.text,
                        ),
                      ),
                    ),
                  ],
                ),
                Icon(
                  micOn ? Icons.mic : Icons.mic_off,
                  size: 16,
                  color: micOn ? AppColors.brandGreen : AppColors.onNavyMuted,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Semantics(
              container: true,
              excludeSemantics: true,
              label: tracks.isEmpty
                  ? 'Camera của $displayName đang tắt'
                  : 'Đang phát video của $displayName',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (tracks.isEmpty)
                    Container(
                      height: compact ? 96 : 120,
                      decoration: BoxDecoration(
                        color: AppColors.callStage,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: InitialsAvatar(
                        name: displayName,
                        size: compact ? 44 : 52,
                        darkSurface: true,
                        highlighted: speaking,
                      ),
                    ),
                  for (final track in tracks)
                    GestureDetector(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => _FullscreenVideoTrackPage(
                            title: displayName,
                            track: track,
                          ),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: lk.VideoTrackRenderer(track),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Dedicated pinch-to-zoom spotlight card for remote/local screen shares.
class _ScreenShareStageCard extends StatelessWidget {
  const _ScreenShareStageCard({
    required this.presenterName,
    required this.track,
  });

  final String presenterName;
  final lk.VideoTrack track;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('video-screenshare-stage'),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.callSurface,
      borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
      border: Border.all(color: AppColors.primary),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(
              Icons.present_to_all_outlined,
              size: 18,
              color: AppColors.onNavy,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Chia sẻ màn hình · $presenterName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.onNavy,
                ),
              ),
            ),
            IconButton(
              key: const Key('video-screenshare-fullscreen-btn'),
              tooltip: 'Xem toàn màn hình',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => _FullscreenVideoTrackPage(
                    title: 'Chia sẻ màn hình · $presenterName',
                    track: track,
                  ),
                ),
              ),
              icon: const Icon(
                Icons.fullscreen_outlined,
                color: AppColors.onNavy,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 3.0,
              child: lk.VideoTrackRenderer(track),
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Chụm hai ngón để phóng to slide/mã nguồn hoặc bấm Toàn màn hình.',
          style: TextStyle(fontSize: 11.5, color: AppColors.onNavyMuted),
        ),
      ],
    ),
  );
}

class _FullscreenVideoTrackPage extends StatelessWidget {
  const _FullscreenVideoTrackPage({required this.title, required this.track});

  final String title;
  final lk.VideoTrack track;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.callStage,
    appBar: AppBar(
      backgroundColor: AppColors.callStage,
      foregroundColor: AppColors.onNavy,
      shape: const Border(bottom: BorderSide(color: AppColors.callSurface)),
      titleTextStyle: Theme.of(context).appBarTheme.titleTextStyle
          ?.copyWith(color: AppColors.onNavy),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AppColors.onNavy,
        ),
      ),
    ),
    body: SafeArea(
      child: Center(
        child: InteractiveViewer(
          minScale: 1.0,
          maxScale: 4.0,
          child: lk.VideoTrackRenderer(track),
        ),
      ),
    ),
  );
}

String videoDenial(String reason) => switch (reason) {
  'VIDEO_NOT_ENABLED' => 'Dịch vụ họp video hiện chưa được bật.',
  'PROJECT_NOT_ACTIVE' => 'Đồ án hiện không ở trạng thái đang thực hiện.',
  'MEETING_NOT_SCHEDULED' => 'Lịch họp đã kết thúc hoặc đã hủy.',
  'VIDEO_JOIN_TOO_EARLY' => 'Chưa đến thời gian được tham gia.',
  'VIDEO_JOIN_WINDOW_CLOSED' => 'Đã qua thời gian được tham gia.',
  'VIDEO_SESSION_NOT_STARTED' => 'Người chủ trì chưa mở phòng họp.',
  'VIDEO_SESSION_NOT_LIVE' => 'Phòng họp hiện chưa ở trạng thái trực tiếp.',
  'VIDEO_HOST_ONLY_START' =>
    'Chỉ người chủ trì cuộc họp mới có thể mở phòng video.',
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
