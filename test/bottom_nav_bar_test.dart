import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/widgets/heartcare_bottom_nav_bar.dart';
import 'package:heartcare/services/theme_service.dart';

void main() {
  setUp(() {
    ThemeService.themeModeNotifier.value = ThemeMode.light;
  });

  testWidgets('HeartCareBottomNavBar uses consistent icons and colors for active/inactive items',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          bottomNavigationBar: HeartCareBottomNavBar(currentIndex: 3),
        ),
      ),
    );

    // Active tab (Riwayat, index 3)
    expect(find.byIcon(Icons.description_rounded), findsOneWidget);
    final activeIcon =
        tester.widget<Icon>(find.byIcon(Icons.description_rounded));
    expect(activeIcon.color, const Color(0xFF1479F5));

    // Inactive tabs use consistent outlined icons and #64748B color
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byIcon(Icons.medical_services_outlined), findsOneWidget);
    expect(find.byIcon(Icons.person_outline), findsOneWidget);

    final dokterIcon =
        tester.widget<Icon>(find.byIcon(Icons.medical_services_outlined));
    expect(dokterIcon.color, const Color(0xFF64748B));
  });

  testWidgets('HeartCareBottomNavBar navigates from menu A to menu B and from subpages',
      (WidgetTester tester) async {
    int? tappedIndex;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: HeartCareBottomNavBar(
            currentIndex: 2,
            isSubpage: true,
            onTap: (i) => tappedIndex = i,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Riwayat'));
    await tester.pump();
    expect(tappedIndex, 3);

    await tester.tap(find.text('Dokter'));
    await tester.pump();
    expect(tappedIndex, 2);

    await tester.tap(find.text('Home'));
    await tester.pump();
    expect(tappedIndex, 0);
  });
}

