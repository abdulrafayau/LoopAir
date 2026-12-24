import 'package:flutter_test/flutter_test.dart';
import 'package:loopair/data/achievements.dart';
import 'package:loopair/data/app_store.dart';
import 'package:loopair/data/models.dart';
import 'package:loopair/features/verify/scan_slip_screen.dart';
import 'package:loopair/services/clock.dart';
import 'package:loopair/services/exports.dart';
import 'package:loopair/services/location_service.dart';
import 'package:loopair/services/reminders.dart';
import 'package:shared_preferences/shared_preferences.dart';

AttendanceRecord rec(String id, DateTime at) => AttendanceRecord(
    id: id,
    eventId: 'e',
    userId: 'u',
    checkInAt: at,
    checkInLoc: const GeoStamp(),
    checkInMethod: CheckMethod.app,
    status: AttendanceStatus.recorded);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppStore> store() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppStore();
    await s.load();
    return s;
  }

  test('check-in codes match the ones the database computes', () {
    // Values from loopair_private.check_in_code in supabase/02_hardening.sql
    expect(CheckInToken.code('e1', 'secretkey', 89000000), '157361');
    expect(CheckInToken.code('ev_x9', '0123456789abcdef', 90210345), '306560');
  });

  test('event secrets are long and never repeat', () {
    final all = {for (var i = 0; i < 200; i++) AppStore.newSecret()};
    expect(all, hasLength(200));
    expect(all.every((s) => RegExp(r'^[0-9a-f]{32}$').hasMatch(s)), isTrue);
  });

  test('server date header', () {
    expect(Clock.parseHttpDate('Thu, 17 Dec 2026 07:08:09 GMT'), DateTime.utc(2026, 12, 17, 7, 8, 9));
    expect(Clock.parseHttpDate('nonsense'), isNull);
    expect(Clock.parseHttpDate(null), isNull);
  });

  test('only LoopAir slips scan', () {
    expect(ScanSlipScreen.parse('loopair://slip/LA-7K3D-92QX'), 'LA-7K3D-92QX');
    expect(ScanSlipScreen.parse('https://evil.example/LA-7K3D-92QX'), isNull);
    expect(ScanSlipScreen.parse('loopair://slip/../../x'), isNull);
  });

  test('week streak', () {
    final now = DateTime(2026, 12, 17); // Thursday
    expect(weekStreak([], now), 0);
    expect(weekStreak([rec('a', DateTime(2026, 12, 16))], now), 1);
    // nothing yet this week: last week still counts
    expect(weekStreak([rec('a', DateTime(2026, 12, 9)), rec('b', DateTime(2026, 12, 1))], now), 2);
    expect(weekStreak([rec('a', DateTime(2026, 12, 16)), rec('b', DateTime(2026, 12, 1))], now), 1);
  });

  test('rejected records earn no achievement', () async {
    final s = await store();
    await s.login('student@au.edu.pk', 'student123');
    for (final r in s.attendance) {
      r.status = AttendanceStatus.rejected;
    }
    final list = achievementsFor(s, s.currentUser!);
    expect(list.where((a) => a.title == 'First step').single.earned, isFalse);
  });

  test('reminders cover registrations, not past or cancelled events', () async {
    final s = await store();
    await s.login('student@au.edu.pk', 'student123');
    final now = DateTime.now();
    final plan = Reminders.plan(s, now);
    expect(plan.every((r) => r.at.isAfter(now)), isTrue);
    expect(plan.map((r) => r.id).toSet(), hasLength(plan.length));
    for (final e in s.myRegistrations) {
      e.status = EventStatus.cancelled;
    }
    expect(Reminders.plan(s, now).where((r) => r.title.contains('starts in')), isEmpty);
    await s.logout();
    expect(Reminders.plan(s, now), isEmpty);
  });

  test('CSV cells cannot run as spreadsheet formulas', () async {
    expect(Exports.csvCell('=HYPERLINK("x")'), isNot(startsWith('=')));
    expect(Exports.csvCell('=HYPERLINK("x")'), isNot(startsWith('"=')));
    expect(Exports.csvCell('a,"b"'), '"a,""b"""');
    final s = await store();
    final csv = Exports.attendanceCsv(s, s.attendance);
    expect(csv.trim().split('\n').length, greaterThan(s.attendance.length));
  });

  test('PDFs are produced', () async {
    final s = await store();
    await s.login('student@au.edu.pk', 'student123');
    final a = await Exports.transcript(s, s.currentUser!);
    final b = await Exports.attendanceSheet(s, s.events.first);
    expect(String.fromCharCodes(a.take(5)), '%PDF-');
    expect(String.fromCharCodes(b.take(5)), '%PDF-');
  });
}
