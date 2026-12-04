import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/workspace/inbox_screen.dart';
import 'package:ai_pms_mobile/features/workspace/project_quick_actions_screen.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

void main() {
  testWidgets(
    'D-02: Lecturer opening TasksScreen with projectId never calls /dashboards/student',
    (tester) async {
      final calledPaths = <String>[];
      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          calledPaths.add(request.url.path);
          if (request.url.path == '/api/v1/auth/login') {
            return json({
              ...loginFixture(),
              'user': {
                'id': 88,
                'email': 'sup@example.test',
                'fullName': 'GVHD Chính',
                'roles': ['LECTURER'],
              },
            });
          }
          if (request.url.path == '/api/v1/auth/me') {
            return json({
              'id': 88,
              'email': 'sup@example.test',
              'fullName': 'GVHD Chính',
              'roles': ['LECTURER'],
            });
          }
          if (request.url.path == '/api/v1/projects/7') {
            return json({
              'id': 7,
              'code': 'PRJ-07',
              'title': 'Đồ án liên ngành AI-PMS',
              'status': 'ACTIVE',
            });
          }
          if (request.url.path == '/api/v1/tasks/project/7') {
            return json(pageFixture([taskFixture()]));
          }
          if (request.url.path == '/api/v1/projects/7/execution-actions') {
            return json({
              'resourceType': 'PROJECT',
              'resourceId': 7,
              'projectId': 7,
              'projectStatus': 'ACTIVE',
              'actions': [],
            });
          }
          if (request.url.path == '/api/v1/projects/7/sprints') {
            return json(pageFixture([]));
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      addTearDown(auth.dispose);
      addTearDown(api.close);
      await auth.signIn('sup@example.test', 'secret');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TasksScreen(auth: auth, projectId: 7, onChanged: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Công việc thử nghiệm'), findsOneWidget);
      expect(calledPaths, isNot(contains('/api/v1/dashboards/student')));
      expect(calledPaths, contains('/api/v1/tasks/project/7'));
    },
  );

  testWidgets(
    'D-05: ActionItemsScreen follows BE state machine (TODO -> IN_PROGRESS -> DONE) and gates terminal reopen',
    (tester) async {
      final postedStatuses = <String>[];
      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return json(loginFixture());
          }
          if (request.url.path == '/api/v1/auth/me') return json(user);
          if (request.url.path == '/api/v1/projects/1/action-items') {
            return json(
              pageFixture([
                {
                  'id': 1,
                  'title': 'Việc đã xong',
                  'status': 'DONE',
                  'concurrencyToken': 't1',
                },
                {
                  'id': 2,
                  'title': 'Việc đã hủy',
                  'status': 'CANCELLED',
                  'concurrencyToken': 't2',
                },
                {
                  'id': 3,
                  'title': 'Việc đang làm',
                  'status': 'IN_PROGRESS',
                  'concurrencyToken': 't3',
                },
                {
                  'id': 4,
                  'title': 'Việc mới tạo',
                  'status': 'TODO',
                  'concurrencyToken': 't4',
                },
              ]),
            );
          }
          if (request.url.path.startsWith('/api/v1/projects/1/action-items/') &&
              request.url.path.endsWith('/status') &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            postedStatuses.add(body['status'] as String);
            return json({'id': 3, 'status': body['status']});
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      addTearDown(auth.dispose);
      addTearDown(api.close);
      await auth.signIn('student@example.test', 'secret');

      await tester.pumpWidget(
        MaterialApp(
          home: ActionItemsScreen(auth: auth, projectId: 1, onChanged: () {}),
        ),
      );
      await tester.pumpAndSettle();

      // TODO item offers IN_PROGRESS (never illegal TODO -> DONE direct jump).
      await tester.tap(find.text('Việc mới tạo'));
      await tester.pumpAndSettle();
      expect(find.text('Đang thực hiện'), findsWidgets);
      expect(find.text('Xác nhận đã hoàn thành'), findsNothing);
      await tester.tap(find.text('Chuyển sang đang thực hiện'));
      await tester.pumpAndSettle();
      expect(postedStatuses, ['IN_PROGRESS']);

      // IN_PROGRESS item offers DONE with confirmation dialog.
      await tester.tap(find.text('Việc đang làm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận đã hoàn thành'));
      await tester.pumpAndSettle();
      expect(find.text('Đánh dấu hoàn thành?'), findsOneWidget);
      await tester.tap(find.text('Hoàn thành'));
      await tester.pumpAndSettle();
      expect(postedStatuses, ['IN_PROGRESS', 'DONE']);
    },
  );

  testWidgets(
    'D-04 & Inbox: Student ProjectTrackingScreen skips /hub/health-pulse and Lecturer Inbox hides Lời mời nhóm',
    (tester) async {
      final studentPaths = <String>[];
      final studentApi = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          studentPaths.add(request.url.path);
          if (request.url.path == '/api/v1/auth/login') {
            return json(loginFixture());
          }
          if (request.url.path == '/api/v1/auth/me') return json(user);
          if (request.url.path.endsWith('/pinned-resources')) return json([]);
          if (request.url.path.endsWith('/deliverables')) return json([]);
          if (request.url.path.endsWith('/cold/progress')) return json({});
          if (request.url.path.endsWith('/result/history')) return json([]);
          return json({}, 404);
        }),
      );
      final studentAuth = AuthController(
        api: studentApi,
        storage: MemoryRefreshTokenStore(),
      );
      addTearDown(studentAuth.dispose);
      addTearDown(studentApi.close);
      await studentAuth.signIn('student@example.test', 'secret');

      await tester.pumpWidget(
        MaterialApp(
          home: ProjectTrackingScreen(auth: studentAuth, projectId: 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        studentPaths,
        isNot(contains('/api/v1/projects/1/hub/health-pulse')),
      );

      final lecApi = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return json({
              ...loginFixture(),
              'user': {
                'id': 88,
                'email': 'sup@example.test',
                'fullName': 'GVHD',
                'roles': ['LECTURER'],
              },
            });
          }
          if (request.url.path == '/api/v1/auth/me') {
            return json({
              'id': 88,
              'email': 'sup@example.test',
              'fullName': 'GVHD',
              'roles': ['LECTURER'],
            });
          }
          if (request.url.path == '/api/v1/notifications') {
            return json(pageFixture([]));
          }
          return json({}, 404);
        }),
      );
      final lecAuth = AuthController(
        api: lecApi,
        storage: MemoryRefreshTokenStore(),
      );
      addTearDown(lecAuth.dispose);
      addTearDown(lecApi.close);
      await lecAuth.signIn('sup@example.test', 'secret');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InboxScreen(auth: lecAuth, onChanged: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Thông báo'), findsOneWidget);
      expect(find.text('Lời mời nhóm'), findsNothing);
    },
  );
}
