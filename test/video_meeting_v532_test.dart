import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/meetings/video_meeting_screen.dart';
import 'package:ai_pms_mobile/features/meetings/video_presence_sheet.dart';
import 'package:ai_pms_mobile/features/workspace/activity_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

Widget _app(Widget child, {double textScale = 1.0}) => MaterialApp(
  theme: buildAppTheme(),
  builder: (context, w) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: w!,
  ),
  home: child,
);

Future<AuthController> _signedInAuth(
  Future<http.Response> Function(http.Request) handler,
) async {
  final client = MockClient((req) async {
    if (req.url.path == '/api/v1/auth/login') {
      return json(loginFixture());
    }
    if (req.url.path == '/api/v1/auth/me') {
      return json(user);
    }
    return handler(req);
  });
  final api = ApiClient(origin: 'https://api.example.test', client: client);
  final auth = AuthController(
    api: api,
    storage: MemoryRefreshTokenStore(),
    ownsApi: true,
  );
  addTearDown(auth.dispose);
  await auth.signIn('mobile-smoke@example.test', 'fixture-password');
  return auth;
}

void main() {
  group('VideoCredential & Presence Duration Formatter', () {
    test('formatVideoPresenceDuration matches Vietnamese thresholds', () {
      expect(formatVideoPresenceDuration(null), 'Dưới 1 phút');
      expect(formatVideoPresenceDuration(0), 'Dưới 1 phút');
      expect(formatVideoPresenceDuration(59), 'Dưới 1 phút');
      expect(formatVideoPresenceDuration(60), '1 phút');
      expect(formatVideoPresenceDuration(185), '3 phút');
      expect(formatVideoPresenceDuration(3600), '1 giờ');
      expect(formatVideoPresenceDuration(5400), '1 giờ 30 phút');
    });

    test(
      'VideoCredential accepts valid LIVEKIT wss/https and rejects invalid',
      () {
        final now = DateTime.utc(2026, 12, 17, 10, 0, 0);
        final cred = VideoCredential({
          'provider': 'LIVEKIT',
          'serverUrl': 'wss://livekit.khaidz.com',
          'accessToken': 'jwt-token-123',
          'expiresAt': '2026-12-17T10:05:00Z',
          'capabilities': {
            'publishAudio': true,
            'publishVideo': true,
            'screenShare': true,
            'moderator': true,
          },
        }, nowUtc: now);
        expect(cred.serverUrl, 'wss://livekit.khaidz.com');
        expect(cred.token, 'jwt-token-123');
        expect(cred.publishAudio, isTrue);
        expect(cred.publishVideo, isTrue);

        // Expired token rejected
        expect(
          () => VideoCredential({
            'provider': 'LIVEKIT',
            'serverUrl': 'wss://livekit.khaidz.com',
            'accessToken': 'jwt-token-123',
            'expiresAt': '2026-12-17T09:59:00Z',
            'capabilities': {'publishAudio': true, 'publishVideo': true},
          }, nowUtc: now),
          throwsA(isA<ApiException>()),
        );

        // Insecure ws:// rejected
        expect(
          () => VideoCredential({
            'provider': 'LIVEKIT',
            'serverUrl': 'ws://livekit.khaidz.com',
            'accessToken': 'jwt-token-123',
            'expiresAt': '2026-12-17T10:05:00Z',
            'capabilities': {'publishAudio': true, 'publishVideo': true},
          }, nowUtc: now),
          throwsA(isA<ApiException>()),
        );

        // Non-LIVEKIT provider rejected
        expect(
          () => VideoCredential({
            'provider': 'ZOOM',
            'serverUrl': 'https://zoom.us',
            'accessToken': 'jwt-token-123',
            'expiresAt': '2026-12-17T10:05:00Z',
            'capabilities': {'publishAudio': true, 'publishVideo': true},
          }, nowUtc: now),
          throwsA(isA<ApiException>()),
        );
      },
    );
  });

  group('VideoPresenceSheet & MeetingDetailScreen Integration', () {
    testWidgets(
      'showVideoPresenceSheet renders live participants, connected status, duration, and handles 403/503 errors with retry',
      (tester) async {
        var calls = 0;
        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/meetings/55/video/presence') {
            calls++;
            if (calls == 1) {
              return json({'detail': 'Forbidden'}, 403);
            }
            return json({
              'meetingId': 55,
              'participants': [
                {
                  'userId': 17,
                  'firstJoinedAt': '2026-12-17T09:00:00Z',
                  'lastLeftAt': null,
                  'totalConnectedSeconds': 1500,
                  'connectionCount': 2,
                },
                {
                  'userId': 9,
                  'firstJoinedAt': '2026-12-17T09:02:00Z',
                  'lastLeftAt': '2026-12-17T09:15:00Z',
                  'totalConnectedSeconds': 780,
                  'connectionCount': 1,
                },
              ],
            });
          }
          return json({});
        });

        await tester.pumpWidget(
          _app(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => showVideoPresenceSheet(
                      context,
                      auth: auth,
                      meetingId: 55,
                      knownParticipants: const [
                        {
                          'userId': 17,
                          'fullName': 'Sinh viên Test 1',
                          'attendanceStatus': 'PRESENT',
                        },
                        {
                          'userId': 9,
                          'fullName': 'TS. Lê Minh Đức',
                          'attendanceStatus': 'ACCEPTED',
                        },
                      ],
                    ),
                    child: const Text('Mở hiện diện'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Mở hiện diện'));
        await tester.pumpAndSettle();

        // First call returns 403 -> clean Vietnamese message + retry
        expect(find.byKey(const Key('video-presence-sheet')), findsOneWidget);
        expect(find.textContaining('không được phép xem'), findsOneWidget);

        // Retry succeeds with 2 participants
        await tester.tap(find.byKey(const Key('video-presence-refresh-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Sinh viên Test 1'), findsOneWidget);
        expect(find.text('TS. Lê Minh Đức'), findsOneWidget);
        expect(find.text('Đang kết nối'), findsOneWidget);
        expect(find.text('Đã rời phòng'), findsOneWidget);
        expect(find.text('25 phút'), findsOneWidget);
        expect(find.text('13 phút'), findsOneWidget);
        expect(find.text('2 lần vào'), findsOneWidget);
      },
    );

    testWidgets(
      'VideoMeetingScreen Lobby toggles pre-join mic/cam, calls POST /start, and opens Presence sheet on demand',
      (tester) async {
        var started = false;
        var presenceCalls = 0;

        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/meetings/88/video/session') {
            return json({
              'meetingId': 88,
              'meetingStatus': 'SCHEDULED',
              'meetingDeliveryMode': 'REMOTE',
              'videoChannel': 'IN_APP_VIDEO',
              'session': started
                  ? {
                      'id': 1,
                      'status': 'LIVE',
                      'provider': 'LIVEKIT',
                      'startedAt': '2026-12-17T10:00:00Z',
                      'concurrencyToken': 'tok-1',
                    }
                  : null,
              'capabilities': {
                'canStart': !started,
                'canJoin': started,
                'canEnd': started,
                'canRecord': false,
              },
              'denialReasons': started
                  ? const []
                  : const ['VIDEO_SESSION_NOT_STARTED'],
            });
          }
          if (req.url.path == '/api/v1/meetings/88/video/start' &&
              req.method == 'POST') {
            started = true;
            return json({
              'meetingId': 88,
              'meetingStatus': 'SCHEDULED',
              'meetingDeliveryMode': 'REMOTE',
              'videoChannel': 'IN_APP_VIDEO',
              'session': {
                'id': 1,
                'status': 'LIVE',
                'provider': 'LIVEKIT',
                'startedAt': '2026-12-17T10:00:00Z',
                'concurrencyToken': 'tok-1',
              },
              'capabilities': {
                'canStart': false,
                'canJoin': true,
                'canEnd': true,
                'canRecord': false,
              },
              'denialReasons': const [],
            });
          }
          if (req.url.path == '/api/v1/meetings/88/video/presence') {
            presenceCalls++;
            return json({'meetingId': 88, 'participants': const []});
          }
          return json({});
        });

        await tester.pumpWidget(
          _app(
            VideoMeetingScreen(
              auth: auth,
              meetingId: 88,
              projectId: 1,
              meetingTitle: 'Họp rà soát Chặng 2',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Presence is NOT called automatically on lobby load
        expect(presenceCalls, 0);
        expect(find.text('Micro: Tắt sẵn'), findsOneWidget);
        expect(find.text('Camera: Tắt sẵn'), findsOneWidget);

        // Toggle pre-join mic & camera chips
        await tester.tap(find.byKey(const Key('video-prejoin-mic-chip')));
        await tester.pumpAndSettle();
        expect(find.text('Micro: Bật khi vào'), findsOneWidget);

        // Start room -> transitions cleanly to Tham gia phòng
        await tester.tap(find.widgetWithText(FilledButton, 'Mở phòng họp'));
        await tester.pumpAndSettle();
        expect(started, isTrue);
        expect(
          find.widgetWithText(FilledButton, 'Tham gia phòng'),
          findsOneWidget,
        );

        // Open Presence sheet from AppBar
        await tester.tap(find.byKey(const Key('video-presence-btn')));
        await tester.pumpAndSettle();
        expect(presenceCalls, 1);
        expect(find.byKey(const Key('video-presence-sheet')), findsOneWidget);
        expect(find.text('Chưa có dữ liệu kết nối nào.'), findsOneWidget);
      },
    );

    testWidgets(
      'MeetingDetailScreen shows Dữ liệu hiện diện phòng họp button for IN_APP_VIDEO',
      (tester) async {
        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/meetings/77') {
            return json({
              'id': 77,
              'projectId': 1,
              'title': 'Họp trực tuyến tuần 8',
              'status': 'SCHEDULED',
              'videoChannel': 'IN_APP_VIDEO',
              'scheduledAt': '2026-12-20T10:00:00Z',
              'concurrencyToken': 'm-77',
              'feedbacks': const <Object>[],
              'participants': [
                {
                  'userId': 17,
                  'fullName': 'Sinh viên Test 1',
                  'rsvpStatus': 'ACCEPTED',
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/meetings/77/collaboration') {
            return json({'myRsvp': null, 'feedbacks': const []});
          }
          if (req.url.path == '/api/v1/projects/1') {
            return json({'id': 1, 'status': 'ACTIVE', 'title': 'EcoCart AI'});
          }
          if (req.url.path == '/api/v1/projects/1/decisions') {
            return json(const []);
          }
          return json({});
        });

        await tester.pumpWidget(
          _app(MeetingDetailScreen(auth: auth, id: 77, onChanged: () {})),
        );
        await tester.pumpAndSettle();

        expect(find.text('Vào phòng họp video'), findsOneWidget);
        expect(
          find.byKey(const Key('meeting-video-presence-btn')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'VideoMeetingScreen & VideoPresenceSheet have zero overflow at 320x667 @ 2.0x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 667);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/meetings/88/video/session') {
            return json({
              'meetingId': 88,
              'meetingStatus': 'SCHEDULED',
              'videoChannel': 'IN_APP_VIDEO',
              'session': {
                'id': 1,
                'status': 'LIVE',
                'provider': 'LIVEKIT',
                'startedAt': '2026-12-17T10:00:00Z',
                'concurrencyToken': 'tok-1',
              },
              'capabilities': {
                'canStart': false,
                'canJoin': true,
                'canEnd': true,
                'canRecord': false,
              },
              'denialReasons': const [],
            });
          }
          if (req.url.path == '/api/v1/meetings/88/video/presence') {
            return json({
              'meetingId': 88,
              'participants': [
                {
                  'userId': 17,
                  'firstJoinedAt': '2026-12-17T09:00:00Z',
                  'lastLeftAt': null,
                  'totalConnectedSeconds': 3900,
                  'connectionCount': 3,
                },
              ],
            });
          }
          return json({});
        });

        await tester.pumpWidget(
          _app(
            VideoMeetingScreen(
              auth: auth,
              meetingId: 88,
              projectId: 1,
              meetingTitle: 'Cuộc họp rà soát đồ án liên ngành rất dài',
              participants: const [
                {
                  'userId': 17,
                  'fullName': 'Nguyễn Trần Minh Anh Sinh Viên Trưởng Nhóm',
                  'attendanceStatus': 'PRESENT',
                },
              ],
            ),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('video-presence-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('video-presence-sheet')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
