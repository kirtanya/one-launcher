import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_launcher/main.dart';
import 'package:one_launcher/prefs.dart';
import 'package:one_launcher/sheets.dart';
import 'package:one_launcher/top/pages.dart';
import 'package:one_launcher/top/world_clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Second clock: pick a place, it shows top right with its name; Off removes it', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.88;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('one_launcher/apps'), (call) async {
      if (call.method == 'zoneId') return 'Asia/Kolkata';
      if (call.method == 'zoneOffsets') {
        final zones = (call.arguments as Map)['zones'] as List;
        return {for (final z in zones) z: z == 'America/New_York' ? -300 : worldCity(z as String)!.standard};
      }
      return null;
    });
    SharedPreferences.setMockInitialValues({});
    final prefs = await Prefs.load();
    await tester.pumpWidget(OneLauncher(prefs: prefs));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('second-clock-time')), findsNothing, reason: 'off by default');

    // Pick New York in Settings → Second clock.
    showWorldClockPicker(tester.element(find.byType(ClockPage)), prefs: prefs);
    await tester.pumpAndSettle();
    expect(find.text('Second clock'), findsWidgets);
    await tester.enterText(find.byType(TextField).last, 'new york');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('world-clock:America/New_York')));
    await tester.pumpAndSettle();
    expect(prefs.worldClock, 'America/New_York');

    // Top right: the place, its time (10h 30m behind India), and the home clock says where it is.
    final place = find.byKey(const ValueKey('second-clock-place'));
    expect(tester.widget<Text>(place).data, 'New York');
    final time = find.byKey(const ValueKey('second-clock-time'));
    expect(time, findsOneWidget);
    final now = DateTime.now().toUtc().add(const Duration(hours: -5));
    final shown = tester.widget<Text>(time).data!;
    expect(shown.split(':').last, now.minute.toString().padLeft(2, '0'));
    expect(find.textContaining('−10h 30m'), findsOneWidget);
    expect(find.textContaining(' · India'), findsOneWidget, reason: 'the home clock names its place too');
    final clock = tester.getRect(find.byType(ClockPage));
    expect(tester.getRect(time).center.dx, greaterThan(clock.center.dx), reason: 'on the right');
    expect(tester.getRect(place).top, lessThan(tester.getRect(time).top), reason: 'name above its time');

    // Off again.
    await prefs.setWorldClock('');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('second-clock-time')), findsNothing);
    expect(find.textContaining(' · India'), findsNothing);
  });

  test('offset and day words', () {
    expect(offsetText(-630), '−10h 30m');
    expect(offsetText(150), '+2h 30m');
    expect(offsetText(60), '+1h');
    expect(offsetText(-30), '−30m');
    expect(offsetText(0), 'Same time');
    expect(dayText(DateTime(2026, 11, 25, 1), DateTime.utc(2026, 11, 24, 14)), 'Yesterday');
    expect(dayText(DateTime(2026, 11, 25, 23), DateTime.utc(2026, 11, 26, 4)), 'Tomorrow');
    expect(dayText(DateTime(2026, 11, 25, 12), DateTime.utc(2026, 11, 25, 2)), isNull);
  });
}
