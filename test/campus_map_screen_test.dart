import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/campus_map/campus_map_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

http.Response _jsonRes(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

const _studentUser = <String, dynamic>{
  'id': 101,
  'email': 'student@fpt.local',
  'fullName': 'Nguyễn Minh SV',
  'roles': ['STUDENT'],
};

const _lecturerUser = <String, dynamic>{
  'id': 201,
  'email': 'lecturer@fpt.local',
  'fullName': 'TS. Chủ Tọa',
  'roles': ['LECTURER'],
};

Future<AuthController> _signedInAuth(
  Map<String, dynamic> user,
  Future<http.Response> Function(http.Request) handler,
) async {
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((req) async {
      if (req.url.path == '/api/v1/auth/login') {
        return json({...loginFixture(), 'user': user});
      }
      if (req.url.path == '/api/v1/auth/me') return json(user);
      if (req.url.path == '/api/v1/auth/logout') return http.Response('', 204);
      return handler(req);
    }),
  );
  final auth = AuthController(
    api: api,
    storage: MemoryRefreshTokenStore(),
    ownsApi: true,
  );
  await auth.signIn('${user['email']}', 'Aipms@123');
  return auth;
}

Future<http.Response> _campusApiMock(
  http.Request req, {
  bool hasAssignment = true,
  bool canMarkAttendance = false,
  void Function(Map<String, dynamic>)? onAttendancePut,
}) async {
  final path = req.url.path;
  if (path == '/api/v1/campus-map/buildings') {
    return _jsonRes([
      {
        'id': 'bldg-alpha',
        'code': 'ALPHA',
        'name': 'Tòa nhà Alpha',
        'description': 'Tòa Alpha 13 tầng',
        'designFloorCount': 13,
        'totalRooms': 72,
        'myAssignedRoomCount': hasAssignment ? 1 : 0,
        'conflictRoomCount': 0,
      },
      {
        'id': 'bldg-gamma',
        'code': 'GAMMA',
        'name': 'Tòa nhà Gamma',
        'description': 'Tòa Gamma 5 tầng',
        'designFloorCount': 5,
        'totalRooms': 30,
        'myAssignedRoomCount': 0,
        'conflictRoomCount': 0,
      },
    ]);
  }
  if (path == '/api/v1/campus-map/buildings/bldg-alpha/floors') {
    return _jsonRes([
      {
        'id': 'floor-alpha-03',
        'buildingId': 'bldg-alpha',
        'buildingCode': 'ALPHA',
        'floorNumber': 3,
        'name': 'Tầng 3 — Hội đồng Bảo vệ & Cầu nối Gamma',
        'slabW': 30.0,
        'slabD': 29.0,
        'hasAtrium': true,
        'roomCount': 2,
        'myAssignedCount': hasAssignment ? 1 : 0,
      },
    ]);
  }
  if (path == '/api/v1/campus-map/floors/floor-alpha-03/rooms') {
    return _jsonRes([
      {
        'id': 'db-1',
        'code': 'AL-301',
        'name': 'Phòng IT (AL-301)',
        'floorId': 'floor-alpha-03',
        'buildingId': 'bldg-alpha',
        'buildingCode': 'ALPHA',
        'floorNumber': 3,
        'roomType': 'defense_room',
        'capacity': 25,
        'position': [-10.8, 0.0, -5.2],
        'dimensions': [5.4, 3.1, 5.8],
        'status': {
          'operationalState': 'ACTIVE',
          'scheduleState': 'UPCOMING',
          'assignmentState': hasAssignment ? 'ASSIGNED_TO_ME' : 'NONE',
          'hasConflict': false,
          'conflictCount': 0,
          'activeScheduleCount': 1,
        },
      },
    ]);
  }
  if (path == '/api/v1/campus-map/my-assignments') {
    return _jsonRes({
      'userState': hasAssignment ? 'HAS_ASSIGNMENTS' : 'NO_ASSIGNED_ROOM',
      'roomSchedulingEnabled': hasAssignment,
      'teamCode': 'SE26-G01',
      'teamName': 'Nhóm G01',
      'projectCode': 'SEP490-G01',
      'projectTitle': 'Hệ thống AI-PMS',
      'supervisorName': 'TS. Nguyễn Hướng Dẫn',
      'assignments': hasAssignment
          ? [
              {
                'sessionKey': 'DEFENSE-10',
                'sessionKind': 'DEFENSE',
                'sessionId': 10,
                'roomId': 'db-1',
                'roomCode': 'AL-301',
                'roomName': 'Phòng IT (AL-301)',
                'buildingId': 'bldg-alpha',
                'buildingCode': 'ALPHA',
                'buildingName': 'Tòa nhà Alpha',
                'floorId': 'floor-alpha-03',
                'floorNumber': 3,
                'projectCode': 'SEP490-G01',
                'projectTitle': 'Hệ thống AI-PMS',
                'committeeName': 'Hội đồng SE-01',
                'gateLabel': 'Bảo vệ Đồ án (Gate 4)',
                'date': '2026-12-04',
                'startTime': '09:00',
                'endTime': '10:00',
              },
            ]
          : [],
    });
  }
  if (path == '/api/v1/campus-map/rooms/AL-301') {
    return _jsonRes({
      'summary': {
        'id': 'db-1',
        'code': 'AL-301',
        'name': 'Phòng IT (AL-301)',
        'floorId': 'floor-alpha-03',
        'buildingId': 'bldg-alpha',
        'buildingCode': 'ALPHA',
        'floorNumber': 3,
        'roomType': 'defense_room',
        'capacity': 25,
        'position': [-10.8, 0.0, -5.2],
        'dimensions': [5.4, 3.1, 5.8],
        'status': {
          'operationalState': 'ACTIVE',
          'scheduleState': 'UPCOMING',
          'assignmentState': 'ASSIGNED_TO_ME',
          'hasConflict': false,
          'conflictCount': 0,
          'activeScheduleCount': 1,
        },
      },
      'buildingName': 'Tòa nhà Alpha',
      'floorName': 'Tầng 3',
      'sessions': [
        {
          'sessionKey': 'DEFENSE-10',
          'sessionKind': 'DEFENSE',
          'sessionId': 10,
          'projectId': 99,
          'projectCode': 'SEP490-G01',
          'projectTitle': 'Hệ thống AI-PMS',
          'gateLabel': 'Bảo vệ Đồ án (Gate 4)',
          'date': '2026-12-04',
          'startTime': '09:00',
          'endTime': '10:00',
          'teamCode': 'SE26-G01',
          'teamName': 'Nhóm G01',
          'committeeName': 'Hội đồng SE-01',
          'groupMembers': [
            {
              'userId': 101,
              'fullName': 'Nguyễn Minh SV',
              'studentCode': 'DE180001',
              'isLeader': true,
            },
          ],
          'evaluators': [
            {'userId': 201, 'fullName': 'TS. Chủ Tọa', 'role': 'CHAIR'},
            {'userId': 202, 'fullName': 'ThS. Thư Ký', 'role': 'SECRETARY'},
          ],
        },
      ],
      'equipment': [
        {
          'id': 501,
          'roomCode': 'AL-301',
          'name': 'Màn hình 75 inch',
          'category': 'DISPLAY',
          'quantity': 1,
          'status': 'WORKING',
          'notes': 'Đồng bộ từ danh mục phòng AI-PMS',
        },
      ],
      'equipmentReadiness': {'ready': true, 'issues': []},
      'images': [
        {
          'id': 701,
          'roomCode': 'AL-301',
          'url': '/assets/campus-3d/photos/al-301-360.jpg',
          'caption': 'Ảnh 360 phòng AL-301',
          'cameraAngle': 'center',
          'verificationStatus': 'verified',
          'is360Equirectangular': true,
        },
      ],
      'canReportEquipment': canMarkAttendance,
      'canManageEquipment': false,
      'canEditSpatial': false,
    });
  }
  if (path == '/api/v1/campus-map/sessions/DEFENSE/10/attendance') {
    if (req.method == 'PUT') {
      final decoded = jsonDecode(req.body) as Map<String, dynamic>;
      onAttendancePut?.call(decoded);
    }
    return _jsonRes({
      'sessionKind': 'DEFENSE',
      'sessionId': 10,
      'roomCode': 'AL-301',
      'canMarkAttendance': canMarkAttendance,
      'summary': {
        'presentCouncil': req.method == 'PUT' ? 2 : 1,
        'totalCouncil': 2,
        'quorumRequired': 2,
        'quorumMet': req.method == 'PUT',
      },
      'councilAttendees': [
        {
          'userId': 201,
          'fullName': 'TS. Chủ Tọa',
          'councilRole': 'CHAIR',
          'attendeeType': 'COUNCIL_MEMBER',
          'status': 'PRESENT',
          'checkedInAt': '09:05',
          'note': '',
        },
      ],
      'studentAttendees': [
        {
          'userId': 101,
          'fullName': 'Nguyễn Minh SV',
          'studentCode': 'DE180001',
          'attendeeType': 'STUDENT',
          'status': 'ABSENT',
          'checkedInAt': '08:55',
          'note': 'Vắng bảo vệ (AI-PMS): Báo ốm có giấy',
        },
      ],
    });
  }
  if (path == '/api/v1/campus-map/navigation') {
    return _jsonRes({
      'startPoints': [],
      'route': {
        'found': true,
        'totalDistanceM': 77.5,
        'estimatedMinutes': 1,
        'estimatedSeconds': 77,
        'usedElevator': true,
        'usedSkybridge': false,
        'startNodeLabel': 'Cổng chính Đại học FPT Đà Nẵng',
        'targetNodeLabel': 'Cửa phòng AL-301',
        'steps': [
          {
            'stepNumber': 1,
            'label': 'Cổng chính',
            'maneuver': 'START',
            'distanceFromPrevM': 0.0,
            'instruction': 'Xuất phát từ Cổng chính Đại học FPT Đà Nẵng',
          },
          {
            'stepNumber': 2,
            'label': 'Cửa phòng AL-301',
            'maneuver': 'ARRIVE',
            'distanceFromPrevM': 77.5,
            'instruction': 'Đi thang máy lên Tầng 3 và tới phòng AL-301',
          },
        ],
      },
    });
  }
  return _jsonRes({}, 404);
}

void main() {
  testWidgets(
    'Student views assigned defense room, opens detail with core absence sync, and navigates',
    (tester) async {
      final auth = await _signedInAuth(
        _studentUser,
        (req) => _campusApiMock(req, hasAssignment: true),
      );
      addTearDown(auth.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: CampusMapScreen(auth: auth),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AL-301'), findsOneWidget);
      expect(find.textContaining('SEP490-G01'), findsWidgets);

      // Open Room Detail
      await tester.tap(find.text('Chi tiết phòng'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Chủ tọa'), findsWidgets);
      expect(find.textContaining('Thư ký'), findsWidgets);
      expect(
        find.textContaining('Vắng bảo vệ (AI-PMS): Báo ốm có giấy'),
        findsOneWidget,
      );
      expect(find.textContaining('09:05'), findsOneWidget);

      // Tap navigate from Room Detail -> returns to Navigation tab with route steps
      await tester.tap(find.text('Chỉ đường đến đây'));
      await tester.pumpAndSettle();

      expect(find.text('77.5 m'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('Đi thang máy lên Tầng 3'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.textContaining('Đi thang máy lên Tầng 3'), findsOneWidget);
    },
  );

  testWidgets(
    'Handles non-blocking optional defense empty state and Council attendance marking',
    (tester) async {
      Map<String, dynamic>? putBody;
      final auth = await _signedInAuth(
        _lecturerUser,
        (req) => _campusApiMock(
          req,
          hasAssignment: false,
          canMarkAttendance: true,
          onAttendancePut: (body) => putBody = body,
        ),
      );
      addTearDown(auth.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: CampusMapScreen(auth: auth),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chưa có phòng được phân công'), findsOneWidget);

      final verticalList = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      await tester.tap(find.text('Khám phá sơ đồ'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('AL-301'),
        250,
        scrollable: verticalList.last,
      );
      expect(find.text('AL-301'), findsOneWidget);

      await tester.tap(find.text('AL-301'));
      await tester.pumpAndSettle();

      // Mark Council member present via ChoiceChip
      final lateChip = find.text('Muộn').first;
      await tester.scrollUntilVisible(
        lateChip,
        250,
        scrollable: verticalList.last,
      );
      await tester.ensureVisible(lateChip);
      await tester.pumpAndSettle();
      await tester.tap(lateChip);
      await tester.pumpAndSettle();

      expect(putBody, isNotNull);
      expect((putBody!['entries'] as List).first['status'], 'LATE');
    },
  );

  testWidgets(
    'Zero-Overlap certification at 320x667@2.0x and 812x375+IME on CampusMapScreen & Detail',
    (tester) async {
      final auth = await _signedInAuth(
        _studentUser,
        (req) => _campusApiMock(req, hasAssignment: true),
      );
      addTearDown(auth.dispose);

      final viewports = [
        (size: const Size(320, 667), scale: 2.0, ime: 0.0),
        (size: const Size(812, 375), scale: 1.0, ime: 244.0),
      ];

      final errors = <FlutterErrorDetails>[];
      final prev = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        for (final screen in [
          CampusMapScreen(auth: auth),
          CampusRoomDetailScreen(auth: auth, roomCode: 'AL-301'),
        ]) {
          for (final vp in viewports) {
            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = vp.size;
            await tester.pumpWidget(
              MaterialApp(
                theme: buildAppTheme(),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(vp.scale),
                    viewInsets: EdgeInsets.only(bottom: vp.ime),
                  ),
                  child: child!,
                ),
                home: screen,
              ),
            );
            await tester.pump(const Duration(milliseconds: 250));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(
              errors,
              isEmpty,
              reason: errors.map((e) => e.exceptionAsString()).join('\n'),
            );
          }
        }
      } finally {
        FlutterError.onError = prev;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    },
  );
}
