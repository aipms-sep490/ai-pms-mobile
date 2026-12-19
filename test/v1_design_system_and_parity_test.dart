import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/formatting/vietnamese_humanizer.dart';
import 'package:ai_pms_mobile/core/network/offline_cache_store.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/final_lock_screen.dart';
import 'package:ai_pms_mobile/features/lecturer/lecturer_assignments_screen.dart';
import 'package:ai_pms_mobile/features/peer_eval/champion_box_voting_screen.dart';
import 'package:ai_pms_mobile/features/supervisor/supervisor_screens.dart';
import 'package:ai_pms_mobile/features/workspace/project_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/pms_v1_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Widget _themed(Widget home, {bool reduceMotion = false}) {
  final app = MaterialApp(key: UniqueKey(), theme: buildAppTheme(), home: home);
  if (!reduceMotion) return app;
  return MediaQuery(
    data: const MediaQueryData(disableAnimations: true),
    child: app,
  );
}

Future<AuthController> _signedInAs(
  Map<String, Object?> account,
  Future<http.Response> Function(http.Request) handler,
) async {
  OfflineCacheStore.instance.wipeAll();
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((req) async {
      if (req.url.path == '/api/v1/auth/login') {
        return _json({...loginFixture(), 'user': account});
      }
      if (req.url.path == '/api/v1/auth/me') return _json(account);
      if (req.url.path == '/api/v1/auth/logout') return http.Response('', 204);
      return handler(req);
    }),
  );
  final auth = AuthController(
    api: api,
    storage: MemoryRefreshTokenStore(),
    ownsApi: true,
  );
  await auth.signIn(account['email']! as String, 'TestPass@123');
  return auth;
}

void main() {
  group('V1 Design System Primitives & Data Integrity', () {
    testWidgets(
      'PmsV1CountProgress and PmsV1ArcGauge never invent 0% for invalid counts',
      (tester) async {
        for (final pair in const <(int?, int?)>[
          (null, 4),
          (0, 0),
          (5, 3),
          (-1, 4),
        ]) {
          await tester.pumpWidget(
            _themed(
              Scaffold(
                body: Column(
                  children: [
                    PmsV1CountProgress(
                      done: pair.$1,
                      total: pair.$2,
                      caption: 'việc đã xong',
                      unavailable: 'Chưa có dữ liệu',
                    ),
                    PmsV1ArcGauge(
                      done: pair.$1,
                      total: pair.$2,
                      unavailableText: 'Thiếu dữ liệu cung',
                    ),
                  ],
                ),
              ),
            ),
          );
          expect(find.text('Chưa có dữ liệu'), findsOneWidget);
          expect(find.text('Thiếu dữ liệu cung'), findsOneWidget);
          expect(find.byType(LinearProgressIndicator), findsNothing);
        }

        await tester.pumpWidget(
          _themed(
            const Scaffold(
              body: Column(
                children: [
                  PmsV1CountProgress(
                    done: 3,
                    total: 4,
                    caption: 'việc đã xong',
                    unavailable: 'Chưa có dữ liệu',
                  ),
                  PmsV1ArcGauge(
                    done: 4,
                    total: 6,
                    centerCaption: 'đã hoàn thành',
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('75%'), findsOneWidget);
        expect(find.text('4/6'), findsOneWidget);
      },
    );

    testWidgets(
      'PmsV1RoleHeader only renders role picker when multiple roles exist',
      (tester) async {
        await tester.pumpWidget(
          _themed(
            const Scaffold(
              body: PmsV1RoleHeader(
                title: 'ThS. Nguyễn Văn A',
                roleLabel: 'Mentor Marketing',
              ),
            ),
          ),
        );
        expect(find.byKey(const Key('v1-role-picker-btn')), findsNothing);

        var picked = 0;
        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: PmsV1RoleHeader(
                title: 'TS. Trần Thị B',
                roleLabel: 'Hướng dẫn chính',
                onPickRole: () => picked++,
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('v1-role-picker-btn')));
        expect(picked, 1);
      },
    );

    testWidgets(
      'PmsV1TrendChart rejects single-point history and renders multi-period with gaps',
      (tester) async {
        await tester.pumpWidget(
          _themed(
            const Scaffold(
              body: PmsV1TrendChart(
                points: [PmsV1TrendPoint(label: 'Tuần 8', value: 72)],
                unavailableText: 'Cần ít nhất 2 kỳ',
              ),
            ),
          ),
        );
        expect(find.text('Cần ít nhất 2 kỳ'), findsOneWidget);

        await tester.pumpWidget(
          _themed(
            const Scaffold(
              body: PmsV1TrendChart(
                points: [
                  PmsV1TrendPoint(label: 'T5', value: 30, detail: '30%'),
                  PmsV1TrendPoint(label: 'T6', value: null),
                  PmsV1TrendPoint(label: 'T7', value: 65, detail: '65%'),
                  PmsV1TrendPoint(label: 'T8', value: 80, detail: '80%'),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('T8: 80%'), findsOneWidget);
        await tester.tap(find.text('T5'));
        await tester.pumpAndSettle();
        expect(find.text('T5: 30%'), findsOneWidget);
      },
    );

    test('humanizeBoxVotingAnomaly translates HIGH_DISCREPANCY to Vietnamese (68.02)', () {
      expect(humanizeBoxVotingAnomaly('HIGH_DISCREPANCY'), 'Chênh lệch lớn');
      expect(humanizeBoxVotingAnomaly('LOW_PARTICIPATION'), 'Ít tham gia');
      expect(
        humanizeDisplayText('Cảnh báo HIGH_DISCREPANCY ở nhóm'),
        contains('Chênh lệch lớn'),
      );
    });
  });

  group('V1 Pilot & Role Screens Parity (05, 38, 08, 45, 47, 68, 69)', () {
    testWidgets(
      '05 Leader vs 38 Member Dashboards reflect real role and layout',
      (tester) async {
        final leaderAuth = await _signedInAs(
          {...user, 'fullName': 'Nguyễn Minh Anh'},
          (req) async {
            if (req.url.path == '/api/v1/dashboards/student') {
              return _json(dashboard());
            }
            if (req.url.path == '/api/v1/students/me/next-actions') {
              return _json({'items': []});
            }
            return _json({}, 404);
          },
        );
        addTearDown(leaderAuth.dispose);

        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: DashboardScreen(auth: leaderAuth, onOpenProject: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Trưởng nhóm · SE28'), findsOneWidget);
        expect(
          find.byKey(const Key('student-campus-hero-card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('member-focus-arc-card')), findsNothing);

        final memberDash = dashboard();
        ((memberDash['context'] as Map<String, Object?>)['currentTeam']
                as Map<String, Object?>)['isLeader'] =
            false;
        memberDash['assignedDoneTasks'] = 4;
        memberDash['assignedTotalTasks'] = 6;
        final memberAuth = await _signedInAs(
          {...user, 'id': 18, 'fullName': 'Trần Thảo Linh'},
          (req) async {
            if (req.url.path == '/api/v1/dashboards/student') {
              return _json(memberDash);
            }
            if (req.url.path == '/api/v1/students/me/next-actions') {
              return _json({'items': []});
            }
            return _json({}, 404);
          },
        );
        addTearDown(memberAuth.dispose);

        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: DashboardScreen(
                key: const ValueKey('member-dash'),
                auth: memberAuth,
                onOpenProject: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Thành viên · SE28'), findsOneWidget);
        expect(find.byKey(const Key('member-focus-arc-card')), findsOneWidget);
        expect(find.text('4/6'), findsOneWidget);
      },
    );

    testWidgets(
      '08 Project Hub 3-tab switcher preserves all Tiến độ / Hồ sơ / Nhóm entries',
      (tester) async {
        final auth = await _signedInAs(user, (req) async {
          final p = req.url.path;
          if (p == '/api/v1/dashboards/student') return _json(dashboard());
          if (p == '/api/v1/projects/1') {
            return _json({
              'id': 1,
              'code': 'SE28',
              'title': 'EcoCart AI — Thương mại xanh',
              'status': 'ACTIVE',
              'teamId': 9,
              'supervisorName': 'TS. Lê Quốc Bảo',
              'progressPercentage': 72,
            });
          }
          if (p == '/api/v1/teams/9') {
            return _json({
              'id': 9,
              'code': 'TEAM-SE28',
              'name': 'Nhóm SE28',
              'status': 'ACTIVE',
              'members': [
                {'userId': 17, 'fullName': 'Nguyễn Minh Anh', 'isLeader': true},
                {'userId': 18, 'fullName': 'Trần Thảo Linh', 'isLeader': false},
              ],
            });
          }
          if (p == '/api/v1/milestones/project/1') return _json([]);
          if (p == '/api/v1/milestones/project/1/progress') return _json([]);
          if (p == '/api/v1/projects/1/files') return _json({'items': []});
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: ProjectScreen(auth: auth, onChanged: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tab 0 (Tiến độ)
        expect(find.text('Lộ trình đồ án'), findsOneWidget);
        expect(find.text('Báo cáo & phản hồi'), findsOneWidget);
        expect(find.text('Lịch họp'), findsOneWidget);

        // Switch to Tab 1 (Hồ sơ)
        await tester.tap(find.byKey(const ValueKey('v1-tab-1')));
        await tester.pumpAndSettle();
        expect(find.text('Kho sản phẩm & Tài liệu'), findsOneWidget);
        expect(find.text('Tài nguyên ghim'), findsOneWidget);
        expect(find.text('Kết quả đồ án (FAP)'), findsOneWidget);

        // Switch to Tab 2 (Nhóm)
        await tester.tap(find.byKey(const ValueKey('v1-tab-2')));
        await tester.pumpAndSettle();
        expect(find.text('Kênh thảo luận'), findsOneWidget);
        expect(find.text('Quy ước nhóm'), findsOneWidget);
        expect(find.text('Đánh giá chéo (Box Voting)'), findsOneWidget);
        expect(find.text('Mở Octo-AI'), findsOneWidget);
      },
    );

    testWidgets(
      '45 Lecturer 3-Hat Role Picker, 47 Reviewer Week Strip & 68 Vietnamese Anomaly',
      (tester) async {
        const lecturer = {
          'id': 42,
          'email': 'gv.multi@fpt.edu.vn',
          'fullName': 'TS. Lê Quốc Bảo',
          'roles': ['LECTURER'],
        };
        final auth = await _signedInAs(lecturer, (req) async {
          final p = req.url.path;
          if (p == '/api/v1/dashboards/supervisor') {
            return _json({
              'workload': {
                'assignedProjects': 2,
                'profileMaxActiveProjects': 5,
                'hasProfile': true,
                'isAvailable': true,
              },
              'pendingProgressReviews': 2,
              'overdueTasks': 1,
              'projects': pageFixture([
                {
                  'id': 10,
                  'code': 'PRJ-IT10',
                  'title': 'Hệ thống học vụ',
                  'status': 'ACTIVE',
                  'supervisorRole': 'PRIMARY',
                },
              ]),
            });
          }
          if (p == '/api/v1/supervisors/assignments') {
            return _json([
              {
                'projectId': 10,
                'projectCode': 'PRJ-IT10',
                'projectTitle': 'Hệ thống học vụ',
                'assignmentType': 'PRIMARY',
                'status': 'ACTIVE',
              },
              {
                'projectId': 20,
                'projectCode': 'PRJ-MKT20',
                'projectTitle': 'Chiến dịch IT-MKT',
                'assignmentType': 'DISCIPLINE_MENTOR',
                'status': 'ACTIVE',
              },
            ]);
          }
          if (p == '/api/v1/reviewers/me/gate-assignments') {
            return _json([
              {
                'id': 301,
                'projectId': 30,
                'projectCode': 'SE-21',
                'projectName': 'StudySpace',
                'gateCode': 'G2',
                'status': 'ASSIGNED',
                'scheduledAt': '2026-12-20T03:00:00Z',
                'roomName': 'Phòng 305',
              },
              {
                'id': 302,
                'projectId': 31,
                'projectCode': 'SE-22',
                'projectName': 'FreshBox',
                'gateCode': 'G1',
                'status': 'COMPLETED',
                'scheduledAt': '2026-12-21T06:30:00Z',
                'roomName': 'Phòng 302',
              },
            ]);
          }
          if (p == '/api/v1/supervisors/me/triage-queue') {
            return _json({'totalCount': 0, 'items': []});
          }
          if (p == '/api/v1/projects/1/peer-evaluations/rounds') {
            return _json(
              pageFixture([
                {
                  'id': 3,
                  'projectId': 1,
                  'title': 'Box Voting Mốc 4',
                  'status': 'OPEN',
                  'canManage': true,
                  'canSubmit': false,
                },
              ]),
            );
          }
          if (p == '/api/v1/projects/1/peer-evaluations/rounds/3/summary') {
            return _json({
              'roundId': 3,
              'status': 'OPEN',
              'submittedCount': 2,
              'activeMemberCount': 4,
              'pendingVoterNames': ['Phạm Gia Bảo'],
              'championUserIds': [18],
              'members': [
                {
                  'userId': 20,
                  'fullName': 'Phạm Gia Bảo',
                  'majorCode': 'SE',
                  'systemMetrics': {'tasksDone': 3, 'tasksTotal': 10},
                  'boxVoting': {
                    'avgAllocationPoints': 18.0,
                    'championVotesReceived': 0,
                    'anomalyFlags': ['HIGH_DISCREPANCY'],
                  },
                },
              ],
            });
          }
          if (p.endsWith('/final-submission/lock-status')) {
            return _json({
              'projectId': 1,
              'projectStatus': 'ACTIVE',
              'trackCode': 'IT_MKT',
              'lockWorkflowStatus': 'PENDING_MENTOR_CHECK',
              'boxVotingStatus': 'CLOSED',
              'mentorReviews': [
                {
                  'id': 10,
                  'reviewerUserId': 42,
                  'reviewerName': 'TS. Lê Quốc Bảo',
                  'majorCode': 'MKT',
                  'decision': 'PENDING',
                  'concurrencyToken': 'tok-1',
                },
              ],
              'draftItems': [],
            });
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        // 45: Multi-hat lecturer sees V1 role picker + Campus Hero
        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: SupervisorDashboardScreen(
                auth: auth,
                onChanged: () {},
                onOpenProjects: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('v1-role-picker-btn')), findsOneWidget);
        expect(
          find.byKey(const Key('lecturer-campus-hero-card')),
          findsOneWidget,
        );

        // 47: Reviewer week strip shows both upcoming AND completed sessions + Lịch bận
        await tester.pumpWidget(
          _themed(LecturerAssignmentsScreen(auth: auth, onChanged: () {})),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('stage-reviews-availability-btn')),
          findsOneWidget,
        );
        expect(find.text('StudySpace'), findsOneWidget);
        expect(find.text('FreshBox'), findsOneWidget);

        // 68: Lecturer Box Voting comparison translates HIGH_DISCREPANCY -> Chênh lệch lớn
        await tester.pumpWidget(
          _themed(
            PeerEvaluationScreen(auth: auth, projectId: 1, onChanged: () {}),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Box Voting Mốc 4'));
        await tester.pumpAndSettle();
        expect(find.text('Chênh lệch lớn'), findsOneWidget);
        expect(find.text('HIGH_DISCREPANCY'), findsNothing);

        // 69: Mentor MKT sees explicit role context header + IT_MKT subtitle
        await tester.pumpWidget(
          _themed(FinalLockScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Mentor Marketing'), findsOneWidget);
        expect(find.text('Đồ án liên ngành IT & Marketing'), findsOneWidget);
      },
    );
  });
}
