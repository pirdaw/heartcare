import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/main.dart';
import 'package:heartcare/pages/pengaturan_page.dart';
import 'package:heartcare/services/session_service.dart';
import 'package:heartcare/widgets/auth_gate.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/mock_firebase.dart';

void main() {
  setUpAll(() async {
    await setupMockFirebase();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SessionService.saveSessionNotifier.value = true;
  });

  testWidgets('HeartCare app smoke test renders AuthGate', (WidgetTester tester) async {
    await tester.pumpWidget(const HeartCareApp());
    expect(find.byType(HeartCareApp), findsOneWidget);
    expect(find.byType(AuthGate), findsOneWidget);
  });

  test('SessionService defaults Save Session to true and persists toggle', () async {
    SharedPreferences.setMockInitialValues({});
    await SessionService.init();
    expect(SessionService.isSaveSessionEnabled, isTrue);

    await SessionService.setSaveSession(false);
    expect(SessionService.isSaveSessionEnabled, isFalse);

    await SessionService.init();
    expect(SessionService.isSaveSessionEnabled, isFalse);

    await SessionService.setSaveSession(true);
    await SessionService.init();
    expect(SessionService.isSaveSessionEnabled, isTrue);
  });

  testWidgets('PengaturanPage displays and toggles Save Session switch', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: PengaturanPage()));
    expect(find.textContaining('Simpan Sesi Login'), findsOneWidget);
    expect(SessionService.isSaveSessionEnabled, isTrue);

    await tester.tap(find.textContaining('Simpan Sesi Login'));
    await tester.pump();
    expect(SessionService.isSaveSessionEnabled, isFalse);
  });
}
