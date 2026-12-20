import '../../ui/preferences.dart';

import 'dart:convert';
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
      _chat.clear();
      _room = room;
      _publishAudio = credential.publishAudio;
      _publishVideo = credential.publishVideo;
      _canScreenShare = credential.screenShare;
      _isModerator = credential.moderator;
      _events = room.createListener()
        ..on<lk.DataReceivedEvent>((e) => _receive(room, e))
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
    _messages.clear();
    _hideReaction?.cancel();
    _reaction = null;
    _panel = null;
    _pinned = null;
    _filter = '';
    _sending = false;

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
            child: Text(context.tr('Hủy')),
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
    _chat.dispose();
    _hideReaction?.cancel();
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

  final _chat = TextEditingController();
  final _messages = <(String, String)>[];
  String _filter = '';
  int? _panel;
  String? _reaction;
  Timer? _hideReaction;
  bool _sending = false;
  bool _fit = false;
  String? _pinned;
  static const _topic = 'aipms.call.v1';

  void _receive(lk.Room room, lk.DataReceivedEvent event) {
    if (!mounted ||
        _room != room ||
        event.topic != _topic ||
        event.participant == null) {
      return;
    }
    final msg = decodeCallMessage(event.data);
    if (msg != null) _append(event.participant!.name, msg);
  }

  void _append(String name, String message) {
    setState(() {
      _messages.insert(0, (
        name.isEmpty ? context.tr('Người tham gia') : name,
        message,
      ));
      if (_messages.length > 100) _messages.removeLast();
      if (callReactions.contains(message)) {
        _reaction = '$name  $message';
        _hideReaction?.cancel();
        _hideReaction = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _reaction = null);
        });
      }
    });
  }

  Future<void> _send(String raw) async {
    final room = _room;
    final local = room?.localParticipant;
    final message = raw.trim();
    if (local == null || _sending || message.isEmpty || message.length > 500) {
      return;
    }
    setState(() => _sending = true);
    try {
      await local.publishData(
        utf8.encode(message),
        reliable: true,
        topic: _topic,
      );
      if (!mounted || _room != room) return;
      _append(context.tr('Bạn'), message);
      if (_panel == 1 && _chat.text == raw) _chat.clear();
    } catch (_) {
      if (mounted && _room == room) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không gửi được tin nhắn.')),
        );
      }
    } finally {
      if (mounted && _room == room) setState(() => _sending = false);
    }
  }

  Widget _tools(List<lk.Participant> people) {
    return Material(
      color: CallPalette.panel,
      borderRadius: BorderRadius.circular(24),
      child: Theme(
        data: ThemeData.dark(),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final entry in [
                          context.tr('Mọi người'),
                          context.tr('Trò chuyện'),
                          context.tr('Công cụ'),
                        ].indexed)
                          TextButton(
                            onPressed: () => setState(() => _panel = entry.$1),
                            child: Text(
                              entry.$2,
                              style: TextStyle(
                                color: _panel == entry.$1
                                    ? CallPalette.active
                                    : AppColors.onNavy,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: context.tr('Đóng'),
                  onPressed: () => setState(() => _panel = null),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Expanded(
              child: switch (_panel) {
                0 => ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    TextField(
                      onChanged: (v) =>
                          setState(() => _filter = v.toLowerCase()),
                      decoration: InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: context.tr('Tìm người tham gia'),
                      ),
                    ),
                    for (final person in people)
                      if (person.name.toLowerCase().contains(_filter))
                        ListTile(
                          leading: Icon(
                            person.isMicrophoneEnabled()
                                ? Icons.mic
                                : Icons.mic_off,
                          ),
                          title: Text(
                            person.name.isEmpty
                                ? context.tr('Người tham gia')
                                : person.name,
                          ),
                          trailing: Icon(
                            _pinned == person.identity
                                ? Icons.push_pin
                                : Icons.push_pin_outlined,
                          ),
                          onTap: () => setState(() {
                            _pinned = _pinned == person.identity
                                ? null
                                : person.identity;
                            _panel = null;
                          }),
                        ),
                  ],
                ),
                1 => Column(
                  children: [
                    Expanded(
                      child: _messages.isEmpty
                          ? Center(
                              child: Text(
                                context.tr('Tin nhắn chỉ lưu trong cuộc gọi.'),
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppColors.onNavy),
                              ),
                            )
                          : ListView.builder(
                              reverse: true,
                              itemCount: _messages.length,
                              itemBuilder: (_, i) => ListTile(
                                title: Text(_messages[i].$1),
                                subtitle: Text(_messages[i].$2),
                              ),
                            ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _chat,
                            maxLength: 500,
                            onSubmitted: _send,
                            decoration: InputDecoration(
                              hintText: context.tr('Gửi tin nhắn'),
                              counterText: '',
                              contentPadding: EdgeInsets.all(16),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr('Gửi'),
                          onPressed: _sending ? null : () => _send(_chat.text),
                          icon: const Icon(Icons.send),
                        ),
                      ],
                    ),
                  ],
                ),
                _ => ListView(
                  children: [
                    SwitchListTile(
                      value: _fit,
                      title: Text(context.tr('Hiện toàn bộ khung hình')),
                      onChanged: (v) => setState(() => _fit = v),
                    ),
                    ListTile(
                      leading: const Icon(Icons.cameraswitch),
                      title: Text(context.tr('Đổi camera')),
                      enabled:
                          _room?.localParticipant?.isCameraEnabled() == true,
                      onTap: _flipCamera,
                    ),
                    ListTile(
                      leading: const Icon(Icons.volume_up),
                      title: Text(
                        _speakerOn
                            ? context.tr('Chuyển sang tai nghe')
                            : context.tr('Bật loa ngoài'),
                      ),
                      onTap: _toggleSpeaker,
                    ),
                    ListTile(
                      leading: const Icon(Icons.pan_tool_outlined),
                      title: Text(context.tr('Giơ tay')),
                      onTap: () {
                        setState(() => _panel = null);
                        _send('✋');
                      },
                    ),
                  ],
                ),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _stage(List<lk.Participant> people) {
    if (_panel != null && _panel != 3) return _tools(people);
    final shares = [
      for (final p in people)
        for (final pub in p.videoTrackPublications)
          if (pub.source == lk.TrackSource.screenShareVideo &&
              pub.track is lk.VideoTrack &&
              !pub.muted)
            (p.name, pub.track as lk.VideoTrack),
    ];
    final main =
        people.where((p) => p.identity == _pinned).firstOrNull ??
        people.skip(1).where((p) => p.isSpeaking).firstOrNull ??
        people.skip(1).firstOrNull ??
        people.firstOrNull;
    if (main == null) return const Center(child: CircularProgressIndicator());
    final others = people.where((p) => p != main).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (shares.isNotEmpty)
            ListView(
              children: [
                for (final share in shares)
                  _ScreenShareStageCard(
                    presenterName: share.$1,
                    track: share.$2,
                  ),
              ],
            )
          else
            _CallTile(main, fit: _fit),
          if (others.isNotEmpty && shares.isEmpty)
            Positioned(
              right: 8,
              bottom: 8,
              child: SizedBox(
                width: 110,
                height: 154,
                child: PageView(
                  children: [
                    for (final p in others)
                      GestureDetector(
                        onTap: () => setState(() => _pinned = p.identity),
                        child: _CallTile(p, fit: _fit),
                      ),
                  ],
                ),
              ),
            ),
          if (_reaction != null)
            Positioned(top: 12, left: 12, child: _Caption(_reaction!)),
          if (_error != null)
            Align(alignment: Alignment.topCenter, child: _Caption(_error!)),
          if (_panel == 3)
            Align(
              alignment: Alignment.bottomCenter,
              child: Material(
                color: AppColors.callSurface,
                borderRadius: BorderRadius.circular(28),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final emoji in callReactions)
                        IconButton(
                          tooltip: emoji,
                          onPressed: () {
                            setState(() => _panel = null);
                            _send(emoji);
                          },
                          icon: Text(
                            emoji,
                            style: const TextStyle(fontSize: 24),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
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
            : context.pmsBackground,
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
                    : context.tr('Phòng họp'),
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
            if (room != null)
              IconButton(
                tooltip: context.tr('Trò chuyện'),
                onPressed: () => setState(() => _panel = 1),
                icon: const Icon(Icons.chat_bubble_outline),
              )
            else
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
                        _speakerOn
                            ? context.tr('Chuyển sang tai nghe')
                            : context.tr('Bật loa ngoài'),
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
                  if (room != null)
                    Expanded(child: _stage(participants))
                  else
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
                          ...[
                            AcademicHeroCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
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
                                        key: const Key(
                                          'video-prejoin-mic-chip',
                                        ),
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
                                        key: const Key(
                                          'video-prejoin-cam-chip',
                                        ),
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
                              ? context.tr('Tham gia phòng')
                              : canStart
                              ? context.tr('Mở phòng họp')
                              : 'Chưa thể tham gia',
                        ),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final action
                              in <(String, IconData, VoidCallback?, Color)>[
                                (
                                  cameraOn
                                      ? context.tr('Tắt camera')
                                      : context.tr('Bật camera'),
                                  cameraOn
                                      ? Icons.videocam
                                      : Icons.videocam_off,
                                  connected && _publishVideo
                                      ? () => _toggleMedia(video: true)
                                      : null,
                                  cameraOn
                                      ? AppColors.callSurface
                                      : CallPalette.muted,
                                ),
                                (
                                  microphoneOn
                                      ? context.tr('Tắt mic')
                                      : context.tr('Bật mic'),
                                  microphoneOn ? Icons.mic : Icons.mic_off,
                                  connected && _publishAudio
                                      ? () => _toggleMedia(video: false)
                                      : null,
                                  microphoneOn
                                      ? AppColors.callSurface
                                      : CallPalette.muted,
                                ),
                                (
                                  context.tr('Cảm xúc'),
                                  Icons.emoji_emotions_outlined,
                                  connected
                                      ? () => setState(
                                          () => _panel = _panel == 3 ? null : 3,
                                        )
                                      : null,
                                  _panel == 3
                                      ? AppColors.primary
                                      : AppColors.callSurface,
                                ),
                                (
                                  context.tr('Mọi người và trò chuyện'),
                                  Icons.more_horiz,
                                  () => setState(() {
                                    _filter = '';
                                    _panel = _panel == null ? 0 : null;
                                  }),
                                  AppColors.callSurface,
                                ),
                                (
                                  context.tr('Rời phòng họp'),
                                  Icons.call_end,
                                  _leaveAndRefresh,
                                  CallPalette.leave,
                                ),
                              ])
                            IconButton.filled(
                              tooltip: action.$1,
                              onPressed: _busy ? null : action.$3,
                              style: IconButton.styleFrom(
                                minimumSize: const Size(50, 50),
                                backgroundColor: action.$4,
                                foregroundColor: AppColors.onNavy,
                                disabledForegroundColor: CallPalette.disabled,
                              ),
                              icon: Icon(action.$2),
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
    );
  }
}

const callReactions = ['❤️', '👍', '🎉', '👏', '😂', '😮', '✋'];
String? decodeCallMessage(List<int> bytes) {
  if (bytes.length > 2000) return null;
  try {
    final value = utf8.decode(bytes).trim();
    return value.isEmpty || value.length > 500 ? null : value;
  } on FormatException {
    return null;
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: CallPalette.shadow,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: AppColors.onNavy, fontSize: 13),
    ),
  );
}

class _CallTile extends StatelessWidget {
  const _CallTile(this.person, {required this.fit});
  final lk.Participant person;
  final bool fit;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: person,
    builder: (context, _) {
      final video = person.videoTrackPublications
          .where((p) => p.source != lk.TrackSource.screenShareVideo && !p.muted)
          .map((p) => p.track)
          .whereType<lk.VideoTrack>()
          .firstOrNull;
      final name = person.name.isEmpty
          ? context.tr('Người tham gia')
          : person.name;
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppColors.callSurface,
          borderRadius: BorderRadius.circular(18),
          border: person.isSpeaking
              ? Border.all(color: CallPalette.speaking, width: 2)
              : null,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (video != null)
              lk.VideoTrackRenderer(
                video,
                key: ValueKey(video),
                fit: fit ? lk.VideoViewFit.contain : lk.VideoViewFit.cover,
              )
            else
              Center(
                child: InitialsAvatar(
                  name: name,
                  size: 56,
                  darkSurface: true,
                  highlighted: person.isSpeaking,
                ),
              ),
            if (!person.isMicrophoneEnabled())
              const Positioned(
                top: 8,
                right: 8,
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: CallPalette.shadow,
                  child: Icon(Icons.mic_off, size: 18, color: AppColors.onNavy),
                ),
              ),
            Positioned(
              bottom: 8,
              left: 8,
              right: 8,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _Caption(
                  person is lk.LocalParticipant ? context.tr('Bạn') : name,
                ),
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
