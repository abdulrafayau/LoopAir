import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:loopair/core/theme.dart';
import 'package:loopair/data/app_store.dart';
import 'package:loopair/data/models.dart';
import 'package:loopair/features/events/event_actions.dart';
import 'package:loopair/features/events/event_form_screen.dart';
import 'package:loopair/features/events/events_screen.dart';
import 'package:loopair/features/notifications/notifications_screen.dart';
import 'package:loopair/features/playground/gestures_screen.dart';
import 'package:loopair/features/playground/headcount_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppStore> signedIn(WidgetTester t, String email, String pw) async {
  late AppStore s;
  await t.runAsync(() async {
    SharedPreferences.setMockInitialValues({});
    s = AppStore();
    await s.load();
    expect(await s.login(email, pw), isNull);
  });
  return s;
}

Future<void> pumpApp(WidgetTester t, AppStore s, Widget home) async {
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ChangeNotifierProvider.value(
    value: s,
    child: MaterialApp(theme: buildTheme(), home: home),
  ));
  await t.pump();
}

/// pumpAndSettle never settles while a "Live" dot pulses, so pump a fixed time.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('gestures lab detects tap, double-tap and long-press', (t) async {
    final s = await signedIn(t, 'student@au.edu.pk', 'student123');
    await pumpApp(t, s, const GesturesScreen());
    expect(find.text('0 of 5 gestures detected'), findsOneWidget);
    final pad = find.text('Tap, double-tap or long-press');

    await t.tap(pad);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Tapped!'), findsOneWidget);

    await t.tap(find.text('Tapped!'));
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(find.text('Tapped!'));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(find.text('Double-tapped — favourite!'), findsOneWidget);

    await t.longPress(find.text('Double-tapped — favourite!'));
    await t.pumpAndSettle();
    expect(find.text('Long press detected'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(find.text('3 of 5 gestures detected'), findsOneWidget);
    await t.pump(const Duration(seconds: 3)); // let the banner timer finish
  });

  testWidgets('headcount counter respects step and reset', (t) async {
    final s = await signedIn(t, 'seerah@au.edu.pk', 'society123');
    await pumpApp(t, s, const HeadcountScreen());
    await t.tap(find.byIcon(Icons.add_rounded));
    await t.pumpAndSettle();
    expect(find.text('1'), findsWidgets);
    await t.tap(find.text('10'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.add_rounded));
    await t.pumpAndSettle();
    expect(find.text('11'), findsOneWidget);
    await t.tap(find.text('Reset'));
    await t.pumpAndSettle();
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('tapping one notification marks only that one read; swipe deletes', (t) async {
    final s = await signedIn(t, 'student@au.edu.pk', 'student123');
    for (final n in s.myNotifications()) {
      n.read = false;
    }
    final before = s.myNotifications().length;
    expect(before, greaterThanOrEqualTo(2));
    await pumpApp(t, s, const NotificationsScreen());
    final first = s.myNotifications().first;
    await t.tap(find.text(first.title).first);
    await t.pumpAndSettle();
    if (find.byType(NotificationsScreen).evaluate().isEmpty || t.widgetList(find.byType(BackButton)).length > 1) {
      // opened the linked page; go back
      Navigator.of(t.element(find.byType(Scaffold).last)).pop();
      await t.pumpAndSettle();
    }
    expect(first.read, isTrue);
    expect(s.unreadCount, before - 1);

    final last = s.myNotifications().last;
    await t.drag(find.text(last.title), const Offset(-400, 0));
    await t.pumpAndSettle();
    expect(find.text('Delete notification?'), findsOneWidget);
    await t.tap(find.text('Delete').last);
    await t.pumpAndSettle();
    expect(s.myNotifications().length, before - 1);
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('events: double-tap saves, Saved only filters, long-press shows options', (t) async {
    final s = await signedIn(t, 'student@au.edu.pk', 'student123');
    await pumpApp(t, s, const Scaffold(body: EventsScreen()));
    await t.tap(find.text('Show all'));
    await settle(t);
    final e = s.visibleEvents.first;
    final tile = find.text(e.title).first;
    await t.ensureVisible(tile);
    await settle(t);

    await t.tap(tile);
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(tile);
    await settle(t);
    expect(s.isSaved(e), isTrue);

    await t.drag(find.byType(CustomScrollView), const Offset(0, 2000));
    await settle(t);
    await t.tap(find.byType(CupertinoSwitch));
    await settle(t);
    expect(find.text('1 saved'), findsOneWidget);

    await t.longPress(find.text(e.title).first);
    await settle(t);
    expect(find.text('View details'), findsOneWidget);
    expect(find.text('Remove from saved'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await settle(t);
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('registrations sheet: swipe cancels a seat', (t) async {
    final s = await signedIn(t, 'student@au.edu.pk', 'student123');
    final regs = s.myRegistrations;
    expect(regs, isNotEmpty);
    await pumpApp(
        t,
        s,
        Scaffold(
          body: Builder(
              builder: (c) => Center(
                  child: TextButton(onPressed: () => showMyRegistrations(c), child: const Text('open')))),
        ));
    await t.tap(find.text('open'));
    await settle(t);
    final target = regs.first;
    await t.drag(find.text(target.title).last, const Offset(-400, 0));
    await settle(t);
    expect(find.text('Cancel registration?'), findsOneWidget);
    await t.tap(find.text('Delete').last);
    await settle(t);
    expect(target.registeredIds.contains(s.currentUser!.id), isFalse);
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('event form: live preview, stepper, validation banner, publish', (t) async {
    final s = await signedIn(t, 'seerah@au.edu.pk', 'society123');
    final sid = s.currentUser!.societyId!;
    final before = s.events.length;
    await pumpApp(t, s, EventFormScreen(societyId: sid));
    expect(find.text('Event title'), findsOneWidget); // empty preview

    final list = find.byType(Scrollable).first;
    await t.scrollUntilVisible(find.text('Publish event'), 300, scrollable: list);
    await t.tap(find.text('Publish event'));
    await settle(t);
    expect(find.text('Please fix the highlighted fields'), findsOneWidget);
    expect(s.events.length, before);

    await t.drag(list, const Offset(0, 3000));
    await settle(t);
    await t.enterText(find.byType(TextFormField).first, 'Quran Circle Meetup');
    await settle(t);
    expect(find.text('Quran Circle Meetup'), findsNWidgets(2)); // field + preview

    await t.scrollUntilVisible(find.text('No seat limit'), 300, scrollable: list);
    await t.tap(find.byIcon(Icons.add_rounded));
    await settle(t);
    expect(find.text('10 seats'), findsWidgets);

    await t.enterText(
        find.widgetWithText(TextFormField, 'What will happen, who should attend, what to bring'),
        'Weekly gathering for all members.');
    await t.scrollUntilVisible(find.text('Publish event'), 300, scrollable: list);
    await t.tap(find.text('Publish event'));
    await settle(t);
    expect(s.events.length, before + 1);
    expect(s.events.last.capacity, 10);
    await t.pump(const Duration(seconds: 3));
  });

  test('saved events persist across reload', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppStore();
    await s.load();
    await s.login('student@au.edu.pk', 'student123');
    final e = s.visibleEvents.first;
    expect(s.toggleSaved(e), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final r = AppStore();
    await r.load();
    expect(r.currentUser?.savedEventIds, contains(e.id));
    expect(r.currentUser?.role, UserRole.student);
  });
}
