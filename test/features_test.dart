import 'package:flutter_test/flutter_test.dart';
import 'package:loopair/data/app_store.dart';
import 'package:loopair/data/models.dart';
import 'package:loopair/services/security.dart';
import 'package:shared_preferences/shared_preferences.dart';

const admin = ('dev@loopair.app', 'admin123');
const student = ('student@au.edu.pk', 'student123');
const aucis = ('aucis@au.edu.pk', 'society123');
const focal = ('faculty@au.edu.pk', 'faculty123');

Future<AppStore> fresh([(String, String)? who, Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final s = AppStore();
  await s.load();
  if (who != null) expect(await s.login(who.$1, who.$2), isNull);
  return s;
}

Future<void> as(AppStore s, (String, String) who) async {
  await s.logout();
  expect(await s.login(who.$1, who.$2), isNull);
}

Ad ad(String id, {AdAudience audience = AdAudience.everyone, Duration from = Duration.zero, Duration length = const Duration(days: 3), String link = ''}) {
  final start = DateTime.now().subtract(const Duration(minutes: 1)).add(from);
  return Ad(
    id: id,
    title: 'Ad $id',
    body: 'Body',
    link: link,
    audience: audience,
    startAt: start,
    endAt: start.add(length),
    createdBy: 'u_admin',
    createdAt: DateTime.now(),
  );
}

CampusEvent meetingOf(AppStore s, String societyId, {Duration startIn = const Duration(days: 2)}) {
  final start = DateTime.now().add(startIn);
  return CampusEvent(
    id: s.newId('e'),
    societyId: societyId,
    title: 'Committee sync',
    description: 'Weekly meeting',
    kind: EventKind.meeting,
    mode: AttendanceMode.facultyVerified,
    venue: 'Room 101',
    lat: 33.7,
    lng: 73.0,
    startAt: start,
    endAt: start.add(const Duration(hours: 1)),
    createdBy: s.currentUser!.id,
    secret: AppStore.newSecret(),
  );
}

void main() {
  group('ads', () {
    test('only an admin posts, with sane times and https links', () async {
      final s = await fresh(student);
      expect(() => s.saveAd(ad('x')), throwsA(isA<PermissionDenied>()));
      await as(s, admin);
      expect(() => s.saveAd(ad('x', length: -const Duration(hours: 1))), throwsA(isA<PermissionDenied>()));
      expect(() => s.saveAd(ad('x', link: 'http://example.com')), throwsA(isA<PermissionDenied>()));
      expect(() => s.saveAd(ad('x', length: const Duration(days: 400))), throwsA(isA<PermissionDenied>()));
      s.saveAd(ad('ok', link: 'https://au.edu.pk'));
      expect(s.ads.any((a) => a.id == 'ok'), isTrue);
      expect(s.audit.first.action, contains('Posted ad'));
    });

    test('shown only while running, to the right people, never to the admin', () async {
      final s = await fresh(admin);
      s.ads.clear();
      s.saveAd(ad('now'));
      s.saveAd(ad('later', from: const Duration(days: 1)));
      s.saveAd(ad('staff', audience: AdAudience.staff));
      s.saveAd(ad('paused')..paused = true);
      expect(s.adsFor(s.currentUser), isEmpty, reason: 'admins post ads, they do not see them');
      await as(s, student);
      expect(s.adsFor(s.currentUser).map((a) => a.id), ['now']);
      expect(s.adsFor(s.currentUser, DateTime.now().add(const Duration(days: 2))).map((a) => a.id).toSet(),
          {'now', 'later'});
      expect(s.adsFor(s.currentUser, DateTime.now().add(const Duration(days: 5))), isEmpty, reason: 'over');
      await as(s, focal);
      expect(s.adsFor(s.currentUser).map((a) => a.id).toSet(), {'now', 'staff'});
    });

    test('the cross hides an ad for that user, and it stays hidden after a restart', () async {
      final s = await fresh(admin);
      s.ads.clear();
      s.saveAd(ad('a1'));
      await as(s, student);
      await s.hideAd(s.adsFor(s.currentUser).single);
      expect(s.adsFor(s.currentUser), isEmpty);
      final hidden = (await SharedPreferences.getInstance()).getStringList('loopair_hidden_ads')!;
      expect(hidden, ['u_s1|a1']);
      // another user on the same phone still sees it
      await as(s, ('ayesha@au.edu.pk', 'student123'));
      expect(s.adsFor(s.currentUser).map((a) => a.id), ['a1']);
    });

    test('ads survive a save and reload', () async {
      final s = await fresh(admin);
      s.saveAd(ad('keep'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final p = await SharedPreferences.getInstance();
      final again = AppStore();
      SharedPreferences.setMockInitialValues({for (final k in p.getKeys()) k: p.get(k)!});
      await again.load();
      expect(again.ads.any((a) => a.id == 'keep'), isTrue);
    });
  });

  group('members-only meetings', () {
    test('other students neither see, register for nor mark a society meeting', () async {
      final s = await fresh(aucis);
      final m = meetingOf(s, 's_aucis');
      s.saveEvent(m);
      await as(s, ('saad@au.edu.pk', 'student123'));
      final u = s.currentUser!;
      if (s.isMember('s_aucis', u.id)) s.societyById('s_aucis')!.memberIds.remove(u.id);
      expect(s.visibleEvents.any((e) => e.id == m.id), isFalse);
      expect(s.toggleRegistration(s.eventById(m.id)!), contains('members'));
      s.societyById('s_aucis')!.memberIds.add(u.id);
      expect(s.visibleEvents.any((e) => e.id == m.id), isTrue);
      expect(s.toggleRegistration(s.eventById(m.id)!), isNull);
    });

    test('a request is not membership: only the society account accepts', () async {
      final s = await fresh(aucis);
      final m = meetingOf(s, 's_aucis');
      s.saveEvent(m);
      await as(s, ('saad@au.edu.pk', 'student123'));
      final me = s.currentUser!;
      final soc = s.societyById('s_aucis')!;
      soc.memberIds.remove(me.id);
      soc.pendingMemberIds.remove(me.id);
      s.requestJoin(soc);
      expect(s.isMember('s_aucis', me.id), isFalse, reason: 'asked, not accepted');
      expect(s.societyById('s_aucis')!.pendingMemberIds, contains(me.id));
      expect(s.visibleEvents.any((e) => e.id == m.id), isFalse);
      final decider = soc.accountUserId ?? 'u_admin';
      expect(s.notifications.any((n) => n.userId == decider && n.title == 'New join request'), isTrue,
          reason: 'the society account (or the admin) hears about it');
      await as(s, focal);
      expect(() => s.decideMember(s.societyById('s_aucis')!, me.id, true), throwsA(isA<PermissionDenied>()),
          reason: 'the focal person does not accept members');
      await as(s, aucis);
      s.decideMember(s.societyById('s_aucis')!, me.id, true);
      await as(s, ('saad@au.edu.pk', 'student123'));
      expect(s.isMember('s_aucis', me.id), isTrue);
      expect(s.visibleEvents.any((e) => e.id == m.id), isTrue);
    });

    test('public seminars stay visible to everyone', () async {
      final s = await fresh(student);
      expect(s.visibleEvents.where((e) => !e.isMeeting).length,
          s.events.where((e) => !e.isMeeting && e.status == EventStatus.published).length);
    });
  });

  group('event updates', () {
    test('an update about a public event reaches registered students and the whole notice board', () async {
      final s = await fresh(aucis);
      final e = s.events.firstWhere((e) => e.societyId == 's_aucis' && !e.isMeeting && !e.isPast(DateTime.now()),
          orElse: () {
        final m = meetingOf(s, 's_aucis');
        final t = CampusEvent.fromJson({...m.toJson(), 'mode': AttendanceMode.checkInOut.name, 'kind': EventKind.seminar.name});
        s.saveEvent(t);
        return t;
      });
      s.eventById(e.id)!.registeredIds.add('u_s2');
      s.saveAnnouncement(Announcement(
          id: 'up1', societyId: 's_aucis', eventId: e.id, title: 'Room change', body: 'Now in Hall B.',
          authorId: s.currentUser!.id, createdAt: DateTime.now()));
      expect(s.updatesFor(e.id).single.title, 'Room change');
      expect(s.notifications.any((n) => n.userId == 'u_s2' && n.title.contains(e.title)), isTrue);
      await as(s, ('saad@au.edu.pk', 'student123'));
      expect(s.announcementsFor(s.currentUser!).any((a) => a.id == 'up1'), isTrue,
          reason: 'news about a public event is for everyone');
    });

    test("a meeting's update stays with members", () async {
      final s = await fresh(aucis);
      final m = meetingOf(s, 's_aucis');
      s.saveEvent(m);
      s.saveAnnouncement(Announcement(
          id: 'up2', societyId: 's_aucis', eventId: m.id, title: 'Agenda', body: 'Bring the budget.',
          authorId: s.currentUser!.id, createdAt: DateTime.now()));
      await as(s, ('saad@au.edu.pk', 'student123'));
      final u = s.currentUser!;
      s.societyById('s_aucis')!.memberIds.remove(u.id);
      expect(s.announcementsFor(u).any((a) => a.id == 'up2'), isFalse);
    });

    test('moving an event tells the people registered', () async {
      final s = await fresh(aucis);
      final m = meetingOf(s, 's_aucis');
      s.saveEvent(m);
      s.eventById(m.id)!.registeredIds.add('u_s1');
      final moved = CampusEvent.fromJson(s.eventById(m.id)!.toJson())
        ..startAt = m.startAt.add(const Duration(days: 1))
        ..endAt = m.endAt.add(const Duration(days: 1));
      s.saveEvent(moved);
      expect(s.notifications.any((n) => n.userId == 'u_s1' && n.title == 'Event changed'), isTrue);
    });

    test('no new events in the past, and capacity never below those registered', () async {
      final s = await fresh(aucis);
      expect(() => s.saveEvent(meetingOf(s, 's_aucis', startIn: const Duration(days: -2))),
          throwsA(isA<PermissionDenied>()));
      final m = meetingOf(s, 's_aucis');
      s.saveEvent(m);
      s.eventById(m.id)!.registeredIds.addAll(['u_s1', 'u_s2', 'u_s3']);
      final smaller = CampusEvent.fromJson(s.eventById(m.id)!.toJson())..capacity = 2;
      expect(() => s.saveEvent(smaller), throwsA(isA<PermissionDenied>()));
    });
  });

  group('people', () {
    test('a student edits their own name and program, nothing else', () async {
      final s = await fresh(student);
      final before = s.currentUser!;
      expect(await s.updateMyProfile(name: '  Hamza   Tariq Khan ', department: 'BS Data Science'), isNull);
      expect(s.currentUser!.name, 'Hamza Tariq Khan');
      expect(s.currentUser!.department, 'BS Data Science');
      expect(s.currentUser!.role, before.role);
      expect(await s.updateMyProfile(name: 'H', department: 'x'), isNotNull);
    });

    test('a forgotten Leave shows as "No leave" once the event is over', () async {
      final s = await fresh(student);
      final e = CampusEvent.fromJson({
        ...s.events.firstWhere((e) => !e.isMeeting).toJson(),
        'startAt': DateTime.now().subtract(const Duration(hours: 5)).toIso8601String(),
        'endAt': DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
      });
      final r = AttendanceRecord(
          id: 'r1',
          eventId: e.id,
          userId: 'u_s1',
          checkInAt: e.startAt,
          checkInLoc: const GeoStamp(),
          checkInMethod: CheckMethod.qr,
          status: AttendanceStatus.recorded);
      expect(r.missedLeave(e), isTrue);
      expect(r.insideAt(e), isFalse);
      final live = CampusEvent.fromJson({...e.toJson(), 'endAt': DateTime.now().add(const Duration(hours: 1)).toIso8601String()});
      expect(r.insideAt(live), isTrue);
      expect(r.missedLeave(live), isFalse);
    });

    test('a flagged scan or a forgotten Leave waits for the focal person', () async {
      final s = await fresh();
      final e = s.events.firstWhere((e) => !e.isMeeting && e.isPast(DateTime.now()));
      AttendanceRecord rec({List<String>? flags, DateTime? out}) => AttendanceRecord(
          id: 'r1',
          eventId: e.id,
          userId: 'u_s1',
          checkInAt: e.startAt,
          checkInLoc: const GeoStamp(),
          checkInMethod: CheckMethod.qr,
          checkOutAt: out,
          flags: flags,
          status: AttendanceStatus.recorded);
      expect(rec(out: e.endAt).toDecide(e), isFalse, reason: 'a clean visit is already valid');
      expect(rec(out: e.endAt, flags: ['Left early (5 min)']).toDecide(e), isTrue);
      expect(rec().toDecide(e), isTrue, reason: 'never tapped Leave');
      final done = rec(flags: ['Outside venue (400 m away)'])..status = AttendanceStatus.verified;
      expect(done.toDecide(e), isFalse, reason: 'someone already decided');

      // a decision also takes it off the admin's anomaly list
      s.attendance.add(done);
      expect(s.anomalies.where((a) => a.record?.id == 'r1' && a.title.startsWith('Outside')), isEmpty);
      done.status = AttendanceStatus.recorded;
      expect(s.anomalies.where((a) => a.record?.id == 'r1' && a.title.startsWith('Outside')), isNotEmpty);
    });

    test('an unlinked focal person can take a post with a guardian key', () async {
      final s = await fresh(admin);
      final soc = s.societies.firstWhere((x) => x.focalFacultyId != null);
      final holder = s.userById(soc.focalFacultyId)!;
      await s.saveSocietyWithPeople(Society.fromJson(soc.toJson())..focalFacultyId = null);
      expect(s.userById(holder.id)!.societyId, isNull, reason: 'the post was freed');
      final key = await s.guardianKey(s.societyById(soc.id)!, UserRole.faculty);
      final socKey = await s.guardianKey(s.societyById(soc.id)!, UserRole.society);
      await s.logout();
      expect(await s.login(holder.email, 'faculty123'), isNull);
      if (socKey.code != null) {
        expect(() => s.claimGuardianKey(socKey.code!), throwsA(isA<PermissionDenied>()),
            reason: 'a focal person cannot become a society account');
      }
      await s.claimGuardianKey(key.code!);
      expect(s.currentUser!.societyId, soc.id);
      expect(() => s.claimGuardianKey(key.code!), throwsA(isA<PermissionDenied>()), reason: 'now linked');
    });
  });
}
