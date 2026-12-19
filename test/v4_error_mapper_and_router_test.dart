import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/network/v4_error_mapper.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/core/routing/deep_link_router.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/workspace/workspace_models.dart';
import 'package:ai_pms_mobile/ui/impact_diff_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

void main() {
  test('parseV4ApiError maps 403/409/422 V4 error codes and blockingRequirements without leaking internals', () {
    final expected = <String, (int, String)>{
      'RESULT_NOT_PUBLISHED': (403, 'cổng FAP'),
      'ASSIGNMENT_REVOKED': (403, 'đã bị thu hồi'),
      'SCOPE_ACCESS_DENIED': (403, 'phạm vi chuyên ngành'),
      'EVALUATOR_ROLE_CONFLICT': (409, 'Xung đột vai trò'),
      'GATE_3_NOT_PASSED': (409, 'Chặng 3'),
      'UNRESOLVED_CRITICAL_COMMENTS': (422, 'Nghiêm trọng'),
      'ACADEMIC_PROFILE_LOCKED': (409, 'cố định'),
      'TASK_REOPEN_REASON_REQUIRED': (409, 'mở lại'),
      'PROJECT_ARCHIVED': (409, 'đã lưu trữ'),
      'INVALID_CATEGORY_FOR_MAJOR': (422, 'chuyên ngành'),
      'MEETING_NOTES_LOCKED': (409, 'Biên bản cuộc họp'),
      'PRIMARY_SUPERVISOR_REQUIRED': (403, 'hướng dẫn chính'),
      'LOW_RATING_COMMENT_REQUIRED': (422, '30 ký tự'),
      'FEATURE_DECOMMISSIONED_V5': (410, 'ngừng áp dụng'),
      'PEER_VOTING_REQUIRED': (409, 'Champion Box Voting'),
      'MENTOR_MKT_REVIEW_REQUIRED': (409, 'Mentor MKT'),
      'BOX_VOTING_SUM_INVALID': (422, '100 điểm'),
      'MAJOR_QUOTA_FULL': (409, 'đủ số lượng'),
      'DEFENSE_NOT_ELIGIBLE': (409, 'đủ điều kiện bảo vệ'),
    };

    for (final entry in expected.entries) {
      final payload = utf8.encode(
        jsonEncode({
          'code': entry.key,
          'detail': 'System.Data.SqlClient.SqlException: SECRET_LEAK',
          'blockingRequirements': [
            {'code': 'GATE_3_NOT_PASSED', 'message': 'Raw server message'},
            {'code': 'CUSTOM_OK', 'message': 'Thiếu báo cáo minh chứng G3'},
            {
              'code': 'LEAKY',
              'message': 'Npgsql.PostgresException: SELECT * FROM users',
            },
          ],
        }),
      );
      final parsed = parseV4ApiError(
        entry.value.$1,
        Uint8List.fromList(payload),
      );
      expect(parsed.errorCode, entry.key);
      expect(parsed.message, contains(entry.value.$2));
      expect(parsed.message, isNot(contains('SECRET_LEAK')));
      expect(parsed.message, isNot(contains('SqlException')));
      expect(parsed.blockingRequirements, contains(contains('Chặng 3')));
      expect(
        parsed.blockingRequirements,
        contains('Thiếu báo cáo minh chứng G3'),
      );
      expect(
        parsed.blockingRequirements.join(' '),
        isNot(contains('SELECT *')),
      );
    }
  });

  testWidgets(
    'showImpactDiffSheet validates mandatory reason and returns result',
    (tester) async {
      ImpactDiffResult? outcome;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    outcome = await showImpactDiffSheet(
                      context,
                      title: 'Trả hồ sơ về nhóm?',
                      summary: 'Nhóm sẽ cần bổ sung minh chứng còn thiếu.',
                      beforeLabel: 'Chờ khóa',
                      afterLabel: 'Đang mở',
                      consequences: const ['Hồ sơ mở lại để nhóm sửa'],
                      requireReason: true,
                      minReasonLength: 10,
                      confirmLabel: 'Xác nhận trả về',
                    );
                  },
                  child: const Text('Mở xác nhận'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Mở xác nhận'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng nhập lý do xác nhận.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('impact-diff-reason-field')),
        'Quá ngắn',
      );
      await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Cần nhập tối thiểu 10 ký tự.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('impact-diff-reason-field')),
        'Cần bổ sung phụ lục kiểm thử cho Gate 3.',
      );
      await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
      await tester.pumpAndSettle();

      expect(outcome?.confirmed, isTrue);
      expect(outcome?.reason, 'Cần bổ sung phụ lục kiểm thử cho Gate 3.');
    },
  );

  testWidgets(
    'DeepLinkRouter routes V4 notifications & triage items safely without crashes',
    (tester) async {
      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          final p = request.url.path;
          if (p == '/api/v1/auth/login') {
            return json({
              ...loginFixture(),
              'user': {
                'id': 99,
                'email': 'lecturer@example.test',
                'fullName': 'TS. Giảng viên',
                'roles': ['LECTURER'],
              },
            });
          }
          if (p == '/api/v1/auth/me') {
            return json({
              'id': 99,
              'email': 'lecturer@example.test',
              'fullName': 'TS. Giảng viên',
              'roles': ['LECTURER'],
            });
          }
          if (p == '/api/v1/projects/1/final-submission/lock-status') {
            return json({
              'status': 'PENDING_SUPERVISOR_LOCK',
              'draftItems': [],
              'blockers': [],
              'isPrimarySupervisor': true,
            });
          }
          if (p == '/api/v1/projects/1/individual-process-scores') {
            return json({'gates': []});
          }
          if (p == '/api/v1/reviewers/me/gate-assignments') {
            return json(pageFixture([]));
          }
          if (p == '/api/v1/evaluation-assignments/my') {
            return json(pageFixture([]));
          }
          if (p == '/api/v1/progress-reports/55') {
            return json({
              'id': 55,
              'projectId': 1,
              'reportType': 'WEEKLY',
              'status': 'SUBMITTED',
              'periodStart': '2026-11-01',
              'periodEnd': '2026-11-07',
              'summary': 'Báo cáo tuần 5',
              'feedbacks': [],
            });
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      addTearDown(auth.dispose);
      addTearDown(api.close);
      await auth.signIn('lecturer@example.test', 'secret');

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  FilledButton(
                    onPressed: () =>
                        DeepLinkRouter.openTriageItem(context, auth, {
                          'kind': 'PROGRESS_REVIEW',
                          'id': 55,
                          'projectId': 1,
                          'title': 'Báo cáo tuần 5',
                        }, () {}),
                    child: const Text('Open Progress Review'),
                  ),
                  FilledButton(
                    onPressed: () =>
                        DeepLinkRouter.openTriageItem(context, auth, {
                          'kind': 'FINAL_LOCK_APPROVAL',
                          'id': 1,
                          'projectId': 1,
                          'title': 'Khóa Final',
                        }, () {}),
                    child: const Text('Open Final Lock'),
                  ),
                  FilledButton(
                    onPressed: () =>
                        DeepLinkRouter.openTriageItem(context, auth, {
                          'kind': 'GATE_REVIEW_ASSIGNMENT',
                          'id': '404',
                          'projectId': 1,
                          'title': 'Thẩm định Gate 2',
                        }, () {}),
                    child: const Text('Open Gate Assignment'),
                  ),
                  FilledButton(
                    onPressed: () => DeepLinkRouter.openEntity(
                      context,
                      auth,
                      const EntityTarget('UNKNOWN_WEB_ONLY', 1),
                      () {},
                    ),
                    child: const Text('Open Unknown'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Progress Review'));
      await tester.pumpAndSettle();
      expect(find.text('Báo cáo tiến độ'), findsOneWidget);
      Navigator.of(tester.element(find.text('Báo cáo tiến độ'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Final Lock'));
      await tester.pumpAndSettle();
      expect(find.text('Bàn giao cuối kỳ'), findsOneWidget);
      Navigator.of(tester.element(find.text('Bàn giao cuối kỳ'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Gate Assignment'));
      await tester.pumpAndSettle();
      expect(find.text('Phản biện Chặng'), findsOneWidget);
      Navigator.of(tester.element(find.text('Phản biện Chặng'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Unknown'));
      await tester.pumpAndSettle();
      expect(
        find.text('Nội dung này hiện xem đầy đủ trên AI-PMS web.'),
        findsOneWidget,
      );
    },
  );
}
