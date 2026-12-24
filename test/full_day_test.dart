import 'package:flutter_test/flutter_test.dart';
import 'package:loopair/data/app_store.dart';
import 'package:loopair/data/models.dart';
import 'package:loopair/services/location_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One whole day on campus, every role in turn, on one copy of the data.
void main() {
  test('admin sets up, society runs events, students attend, faculty and instructors check', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppStore();
    await s.load();

    // ---- admin: societies, their accounts, and a focal person
    expect(await s.login('dev@loopair.app', 'admin123'), isNull);
    await s.addCatalogSocieties();
    final logins = <NewLogin>[];
    await s.createSocietyLogins(onEach: (l, _, _) => logins.add(l));
    final robo = s.societies.singleWhere((x) => x.shortName == 'Robotics');
    final roboLogin = logins.singleWhere((l) => l.society == robo.name);
    final focal = AppUser(
      id: s.newId('u'),
      name: 'Dr Robotics',
      email: 'dr.robotics@au.edu.pk',
      passwordHash: '',
      role: UserRole.faculty,
      department: 'Mechatronics',
      societyId: robo.id,
    );
    await s.saveUser(focal, newPassword: 'Focal1234');
    expect(s.societyById(robo.id)!.focalFacultyId, focal.id);
    await s.logout();

    // ---- society account, with the password made for it
    expect(await s.login(roboLogin.email, roboLogin.password), isNull);
    expect(s.currentUser!.societyId, robo.id);
    final now = DateTime.now();
    CampusEvent event(String id, AttendanceMode mode) => CampusEvent(
      id: s.newId(id),
      societyId: robo.id,
      title: mode == AttendanceMode.facultyVerified ? 'Robotics weekly meeting' : 'Intro to ROS',
      description: 'Hands-on session',
      kind: mode == AttendanceMode.facultyVerified ? EventKind.meeting : EventKind.workshop,
      mode: mode,
      venue: 'Main Auditorium',
      lat: 33.7137,
      lng: 73.0256,
      startAt: now.subtract(const Duration(minutes: 10)),
      endAt: now.add(const Duration(hours: 1)),
      createdBy: s.currentUser!.id,
      secret: AppStore.newSecret(),
    );
    final talk = event('e', AttendanceMode.values.firstWhere((m) => m != AttendanceMode.facultyVerified));
    final meeting = event('m', AttendanceMode.facultyVerified);
    s.saveEvent(talk);
    s.saveEvent(meeting);
    s.setCheckInOpen(talk, true);
    s.setCheckInOpen(meeting, true);
    final qr = CheckInToken.current(s.eventById(talk.id)!);
    await s.logout();

    // ---- student: QR at the door, leaves, then marks the meeting
    const atVenue = GeoStamp(lat: 33.7137, lng: 73.0256, accuracy: 8);
    expect(await s.login('student@au.edu.pk', 'student123'), isNull);
    final me = s.currentUser!;
    expect(s.checkIn(s.eventById(talk.id)!, CheckMethod.qr, atVenue, token: '000000').ok, isFalse);
    final inTalk = s.checkIn(s.eventById(talk.id)!, CheckMethod.qr, atVenue, token: qr);
    expect(inTalk.ok, isTrue, reason: inTalk.message);
    expect(s.checkIn(s.eventById(meeting.id)!, CheckMethod.marked, atVenue).ok, isFalse,
        reason: 'still inside the talk');
    expect(s.checkOut(inTalk.record!, atVenue).ok, isTrue);
    // meetings are for members: ask to join, the society accepts
    expect(s.checkIn(s.eventById(meeting.id)!, CheckMethod.marked, atVenue).message, contains('members'));
    expect(s.visibleEvents.any((e) => e.id == meeting.id), isFalse, reason: 'not a member yet');
    s.requestJoin(s.societyById(robo.id)!);
    await s.logout();
    expect(await s.login(roboLogin.email, roboLogin.password), isNull);
    s.decideMember(s.societyById(robo.id)!, me.id, true);
    await s.logout();
    expect(await s.login('student@au.edu.pk', 'student123'), isNull);
    expect(s.visibleEvents.any((e) => e.id == meeting.id), isTrue);
    final inMeeting = s.checkIn(s.eventById(meeting.id)!, CheckMethod.marked, atVenue);
    expect(inMeeting.ok, isTrue, reason: inMeeting.message);
    expect(inMeeting.record!.status, AttendanceStatus.pending);
    final talkSlip = s.recordById(inTalk.record!.id)!.slipCode;
    await s.logout();

    // ---- society account cannot verify; its focal person can
    expect(await s.login(roboLogin.email, roboLogin.password), isNull);
    expect(() => s.review(s.recordById(inMeeting.record!.id)!, true), throwsA(anything));
    await s.logout();
    expect(await s.login('dr.robotics@au.edu.pk', 'Focal1234'), isNull);
    s.review(s.recordById(inMeeting.record!.id)!, true);
    expect(s.recordById(inMeeting.record!.id)!.status, AttendanceStatus.verified);
    await s.logout();

    // ---- an instructor, not signed in, checks both slips
    final meetingSlip = s.recordById(inMeeting.record!.id)!.slipCode;
    final a = await s.lookupSlip(talkSlip);
    final b = await s.lookupSlip(meetingSlip);
    expect(a?.record.userId, me.id);
    expect(b?.record.status, AttendanceStatus.verified);
    expect(await s.lookupSlip('LA-ZZZZ-ZZZZ'), isNull);

    // ---- admin sees all of it
    expect(await s.login('dev@loopair.app', 'admin123'), isNull);
    expect(s.recordsForEvent(talk.id).single.checkOutAt, isNotNull);
    expect(s.recordsForEvent(meeting.id).single.status, AttendanceStatus.verified);
  });
}
