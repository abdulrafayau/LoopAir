import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';

/// Snapshot loaded from Supabase Postgres on app start / login.
class CloudSnapshot {
  final List<AppUser> users;
  final List<Society> societies;
  final List<CampusEvent> events;
  final List<AttendanceRecord> attendance;
  final List<SocietyRequest> requests;
  final List<LostItem> lostItems;
  final List<Announcement> announcements;
  final List<EventFeedback> feedback;
  final List<AuditEntry> audit;
  final List<AppNotification> notifications;

  const CloudSnapshot({
    required this.users,
    required this.societies,
    required this.events,
    required this.attendance,
    required this.requests,
    required this.lostItems,
    required this.announcements,
    required this.feedback,
    required this.audit,
    required this.notifications,
  });
}

/// Instructor slip lookup result returned by the public `verify_slip` RPC.
class SlipVerification {
  final AttendanceRecord record;
  final String studentName;
  final String? studentRegNo;
  final String eventTitle;
  final DateTime eventStartAt;
  final DateTime eventEndAt;

  const SlipVerification({
    required this.record,
    required this.studentName,
    required this.studentRegNo,
    required this.eventTitle,
    required this.eventStartAt,
    required this.eventEndAt,
  });
}

/// Maps LoopAir domain models to and from Supabase Postgres tables.
class CloudSync {
  final SupabaseClient _db;
  const CloudSync(this._db);

  Future<CloudSnapshot> fetchAll({required bool isAdmin}) async {
    final results = await Future.wait([
      _db.from('profiles').select().order('created_at'),
      _db.from('societies').select().order('short_name'),
      _db.from('society_members').select(),
      _db.from('events').select().order('start_at'),
      _db.from('event_registrations').select(),
      _db.from('attendance_records').select().order('check_in_at', ascending: false),
      _db.from('society_requests').select().order('submitted_at', ascending: false),
      _db.from('lost_items').select().order('created_at', ascending: false),
      _db.from('announcements').select().order('created_at', ascending: false),
      _db.from('event_feedback').select().order('created_at', ascending: false),
      _db.from('notifications').select().order('created_at', ascending: false).limit(300),
      if (isAdmin) _db.from('audit_entries').select().order('at', ascending: false).limit(400),
    ]);

    final profilesRaw = List<Map<String, dynamic>>.from(results[0] as List);
    final societiesRaw = List<Map<String, dynamic>>.from(results[1] as List);
    final membersRaw = List<Map<String, dynamic>>.from(results[2] as List);
    final eventsRaw = List<Map<String, dynamic>>.from(results[3] as List);
    final regsRaw = List<Map<String, dynamic>>.from(results[4] as List);
    final attendanceRaw = List<Map<String, dynamic>>.from(results[5] as List);
    final requestsRaw = List<Map<String, dynamic>>.from(results[6] as List);
    final lostRaw = List<Map<String, dynamic>>.from(results[7] as List);
    final announcementsRaw = List<Map<String, dynamic>>.from(results[8] as List);
    final feedbackRaw = List<Map<String, dynamic>>.from(results[9] as List);
    final notificationsRaw = List<Map<String, dynamic>>.from(results[10] as List);
    final auditRaw = isAdmin ? List<Map<String, dynamic>>.from(results[11] as List) : <Map<String, dynamic>>[];

    final membersBySoc = <String, List<String>>{};
    final pendingBySoc = <String, List<String>>{};
    for (final m in membersRaw) {
      final sid = m['society_id'] as String;
      final uid = m['user_id'] as String;
      if (m['status'] == 'pending') {
        pendingBySoc.putIfAbsent(sid, () => []).add(uid);
      } else {
        membersBySoc.putIfAbsent(sid, () => []).add(uid);
      }
    }

    final regsByEvent = <String, List<String>>{};
    for (final r in regsRaw) {
      regsByEvent.putIfAbsent(r['event_id'] as String, () => []).add(r['user_id'] as String);
    }

    return CloudSnapshot(
      users: profilesRaw.map(profileFromRow).toList(),
      societies: societiesRaw
          .map((row) => societyFromRow(row, membersBySoc[row['id']], pendingBySoc[row['id']]))
          .toList(),
      events: eventsRaw.map((row) => eventFromRow(row, regsByEvent[row['id']])).toList(),
      attendance: attendanceRaw.map(attendanceFromRow).toList(),
      requests: requestsRaw.map(requestFromRow).toList(),
      lostItems: lostRaw.map(lostFromRow).toList(),
      announcements: announcementsRaw.map(announcementFromRow).toList(),
      feedback: feedbackRaw.map(feedbackFromRow).toList(),
      notifications: notificationsRaw.map(notificationFromRow).toList(),
      audit: auditRaw.map(auditFromRow).toList(),
    );
  }

  Future<AppUser?> fetchProfile(String uid) async {
    final row = await _db.from('profiles').select().eq('id', uid).maybeSingle();
    return row == null ? null : profileFromRow(row);
  }

  Future<SlipVerification?> verifySlip(String code) async {
    final clean = code.trim().toUpperCase().replaceAll(' ', '');
    if (clean.isEmpty) return null;
    final res = await _db.rpc('verify_slip', params: {'p_code': clean});
    final list = List<Map<String, dynamic>>.from(res as List);
    if (list.isEmpty) return null;
    final row = list.first;
    final record = AttendanceRecord(
      id: row['id'] as String,
      eventId: row['event_id'] as String,
      userId: row['user_id'] as String,
      checkInAt: DateTime.parse(row['check_in_at'] as String).toLocal(),
      checkInLoc: const GeoStamp(),
      checkInMethod: CheckMethod.app,
      checkOutAt: row['check_out_at'] == null
          ? null
          : DateTime.parse(row['check_out_at'] as String).toLocal(),
      status: AttendanceStatus.values.byName(row['status'] as String),
      flags: List<String>.from(row['flags'] ?? const []),
    );
    return SlipVerification(
      record: record,
      studentName: row['student_name'] as String,
      studentRegNo: row['student_reg_no'] as String?,
      eventTitle: row['event_title'] as String,
      eventStartAt: DateTime.parse(row['event_start_at'] as String).toLocal(),
      eventEndAt: DateTime.parse(row['event_end_at'] as String).toLocal(),
    );
  }

  // ------------------------------------------------------------------ writes
  Future<void> updateSavedEvents(String uid, List<String> savedIds) =>
      _db.from('profiles').update({'saved_event_ids': savedIds}).eq('id', uid);

  Future<void> upsertEvent(CampusEvent e) => _db.from('events').upsert(eventToRow(e));

  Future<void> setCheckInOpen(String eventId, bool open) =>
      _db.from('events').update({'check_in_open': open}).eq('id', eventId);

  Future<void> cancelEvent(String eventId) =>
      _db.from('events').update({'status': 'cancelled', 'check_in_open': false}).eq('id', eventId);

  Future<void> deleteEvent(String eventId) => _db.from('events').delete().eq('id', eventId);

  Future<void> addRegistration(String eventId, String userId) => _db
      .from('event_registrations')
      .upsert({'event_id': eventId, 'user_id': userId}, onConflict: 'event_id,user_id');

  Future<void> removeRegistration(String eventId, String userId) =>
      _db.from('event_registrations').delete().eq('event_id', eventId).eq('user_id', userId);

  Future<void> insertAttendance(AttendanceRecord r) =>
      _db.from('attendance_records').insert(attendanceToRow(r));

  Future<void> updateAttendance(AttendanceRecord r) =>
      _db.from('attendance_records').update(attendanceToRow(r)).eq('id', r.id);

  Future<void> deleteAttendance(String id) => _db.from('attendance_records').delete().eq('id', id);

  Future<void> upsertFeedback(EventFeedback f) =>
      _db.from('event_feedback').upsert(feedbackToRow(f), onConflict: 'event_id,user_id');

  Future<void> requestJoinSociety(String societyId, String userId) => _db.from('society_members').upsert(
        {'society_id': societyId, 'user_id': userId, 'status': 'pending'},
        onConflict: 'society_id,user_id',
      );

  Future<void> approveSocietyMember(String societyId, String userId) => _db
      .from('society_members')
      .update({'status': 'member'})
      .eq('society_id', societyId)
      .eq('user_id', userId);

  Future<void> addSocietyMember(String societyId, String userId) => _db.from('society_members').upsert(
        {'society_id': societyId, 'user_id': userId, 'status': 'member'},
        onConflict: 'society_id,user_id',
      );

  Future<void> removeSocietyMember(String societyId, String userId) =>
      _db.from('society_members').delete().eq('society_id', societyId).eq('user_id', userId);

  Future<void> upsertSociety(Society s) => _db.from('societies').upsert(societyToRow(s));

  Future<void> setSocietyStatus(String id, SocietyStatus status) =>
      _db.from('societies').update({'status': status.name}).eq('id', id);

  Future<void> deleteSociety(String id) => _db.from('societies').delete().eq('id', id);

  Future<void> insertRequest(SocietyRequest r) =>
      _db.from('society_requests').insert(requestToRow(r));

  Future<void> updateRequest(SocietyRequest r) =>
      _db.from('society_requests').update(requestToRow(r)).eq('id', r.id);

  Future<void> deleteRequest(String id) => _db.from('society_requests').delete().eq('id', id);

  Future<void> upsertLostItem(LostItem i) => _db.from('lost_items').upsert(lostToRow(i));

  Future<void> setLostStatus(String id, LostStatus s) =>
      _db.from('lost_items').update({'status': s.name}).eq('id', id);

  Future<void> deleteLostItem(String id) => _db.from('lost_items').delete().eq('id', id);

  Future<void> upsertAnnouncement(Announcement a) =>
      _db.from('announcements').upsert(announcementToRow(a));

  Future<void> deleteAnnouncement(String id) => _db.from('announcements').delete().eq('id', id);

  Future<void> insertNotification(AppNotification n) =>
      _db.from('notifications').insert(notificationToRow(n));

  Future<void> markNotificationRead(String id) =>
      _db.from('notifications').update({'read': true}).eq('id', id);

  Future<void> markAllNotificationsRead(String userId) =>
      _db.from('notifications').update({'read': true}).eq('user_id', userId);

  Future<void> deleteNotification(String id) => _db.from('notifications').delete().eq('id', id);

  Future<void> clearNotifications(String userId) =>
      _db.from('notifications').delete().eq('user_id', userId);

  Future<void> insertAudit(AuditEntry entry) => _db.from('audit_entries').insert({
        'at': entry.at.toUtc().toIso8601String(),
        'actor_id': entry.actorId,
        'action': entry.action,
      });

  Future<Map<String, dynamic>> _invokeFn(String fn, Map<String, dynamic> body) async {
    try {
      final res = await _db.functions.invoke(fn, body: body);
      final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      if (res.status >= 400 || data['error'] != null) {
        throw Exception(data['error'] ?? 'Request failed (${res.status})');
      }
      return data;
    } on FunctionException catch (e) {
      final d = e.details;
      if (d is Map && d['error'] is String) throw Exception(d['error'] as String);
      throw Exception(e.reasonPhrase ?? 'Function call failed');
    }
  }

  Future<String> adminCreateUser(AppUser u, String password) async {
    final data = await _invokeFn('admin-users', {
      'action': 'create',
      'email': u.email,
      'password': password,
      'name': u.name,
      'role': u.role.name,
      'reg_no': u.regNo,
      'department': u.department,
      'society_id': u.societyId,
      'active': u.active,
    });
    return data['id'] as String;
  }

  Future<void> adminUpdateUser(AppUser u, {String? newPassword}) => _invokeFn('admin-users', {
        'action': 'update',
        'id': u.id,
        'email': u.email,
        if (newPassword != null && newPassword.isNotEmpty) 'password': newPassword,
        'name': u.name,
        'role': u.role.name,
        'reg_no': u.regNo,
        'department': u.department,
        'society_id': u.societyId,
        'active': u.active,
      });

  Future<void> adminDeleteUser(String id) => _invokeFn('admin-users', {
        'action': 'delete',
        'id': id,
      });

  Future<String?> deleteOwnAccount(String password) async {
    try {
      await _invokeFn('delete-own-account', {'password': password});
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  // ---------------------------------------------------------------- mappers
  static AppUser profileFromRow(Map<String, dynamic> r) => AppUser(
        id: r['id'] as String,
        name: r['name'] as String,
        email: r['email'] as String,
        passwordHash: '',
        role: UserRole.values.byName(r['role'] as String),
        regNo: r['reg_no'] as String?,
        department: (r['department'] ?? '') as String,
        societyId: r['society_id'] as String?,
        active: (r['active'] ?? true) as bool,
        createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
        savedEventIds: List<String>.from(r['saved_event_ids'] ?? const []),
      );

  static Society societyFromRow(
    Map<String, dynamic> r,
    List<String>? members,
    List<String>? pending,
  ) =>
      Society(
        id: r['id'] as String,
        name: r['name'] as String,
        shortName: r['short_name'] as String,
        category: r['category'] as String,
        description: r['description'] as String,
        logoAsset: r['logo_asset'] as String?,
        colorValue: (r['color_value'] as num).toInt(),
        focalFacultyId: r['focal_faculty_id'] as String?,
        accountUserId: r['account_user_id'] as String?,
        foundedYear: (r['founded_year'] as num).toInt(),
        contactEmail: r['contact_email'] as String,
        status: SocietyStatus.values.byName((r['status'] ?? 'active') as String),
        memberIds: members ?? [],
        pendingMemberIds: pending ?? [],
      );

  static Map<String, dynamic> societyToRow(Society s) => {
        'id': s.id,
        'name': s.name,
        'short_name': s.shortName,
        'category': s.category,
        'description': s.description,
        'logo_asset': s.logoAsset,
        'color_value': s.colorValue,
        'focal_faculty_id': s.focalFacultyId,
        'account_user_id': s.accountUserId,
        'founded_year': s.foundedYear,
        'contact_email': s.contactEmail,
        'status': s.status.name,
      };

  static CampusEvent eventFromRow(Map<String, dynamic> r, List<String>? registered) => CampusEvent(
        id: r['id'] as String,
        societyId: r['society_id'] as String,
        title: r['title'] as String,
        description: r['description'] as String,
        kind: EventKind.values.byName(r['kind'] as String),
        mode: AttendanceMode.values.byName(r['mode'] as String),
        venue: r['venue'] as String,
        lat: (r['lat'] as num).toDouble(),
        lng: (r['lng'] as num).toDouble(),
        radiusMeters: (r['radius_meters'] as num?)?.toInt() ?? 150,
        startAt: DateTime.parse(r['start_at'] as String).toLocal(),
        endAt: DateTime.parse(r['end_at'] as String).toLocal(),
        createdBy: (r['created_by'] ?? '') as String,
        checkInOpen: (r['check_in_open'] ?? false) as bool,
        secret: r['secret'] as String,
        capacity: (r['capacity'] as num?)?.toInt() ?? 0,
        status: EventStatus.values.byName((r['status'] ?? 'published') as String),
        registeredIds: registered ?? [],
        advisorName: r['advisor_name'] as String?,
      );

  static Map<String, dynamic> eventToRow(CampusEvent e) => {
        'id': e.id,
        'society_id': e.societyId,
        'title': e.title,
        'description': e.description,
        'kind': e.kind.name,
        'mode': e.mode.name,
        'venue': e.venue,
        'lat': e.lat,
        'lng': e.lng,
        'radius_meters': e.radiusMeters,
        'start_at': e.startAt.toUtc().toIso8601String(),
        'end_at': e.endAt.toUtc().toIso8601String(),
        'created_by': e.createdBy.isEmpty ? null : e.createdBy,
        'check_in_open': e.checkInOpen,
        'secret': e.secret,
        'capacity': e.capacity,
        'status': e.status.name,
        'advisor_name': e.advisorName,
      };

  static AttendanceRecord attendanceFromRow(Map<String, dynamic> r) => AttendanceRecord(
        id: r['id'] as String,
        eventId: r['event_id'] as String,
        userId: r['user_id'] as String,
        checkInAt: DateTime.parse(r['check_in_at'] as String).toLocal(),
        checkInLoc: GeoStamp.fromJson(
            r['check_in_loc'] == null ? null : Map<String, dynamic>.from(r['check_in_loc'] as Map)),
        checkInMethod: CheckMethod.values.byName(r['check_in_method'] as String),
        checkOutAt: r['check_out_at'] == null
            ? null
            : DateTime.parse(r['check_out_at'] as String).toLocal(),
        checkOutLoc: r['check_out_loc'] == null
            ? null
            : GeoStamp.fromJson(Map<String, dynamic>.from(r['check_out_loc'] as Map)),
        status: AttendanceStatus.values.byName(r['status'] as String),
        flags: List<String>.from(r['flags'] ?? const []),
        reviewedBy: r['reviewed_by'] as String?,
        reviewedAt: r['reviewed_at'] == null
            ? null
            : DateTime.parse(r['reviewed_at'] as String).toLocal(),
        note: r['note'] as String?,
      );

  static Map<String, dynamic> attendanceToRow(AttendanceRecord r) => {
        'id': r.id,
        'event_id': r.eventId,
        'user_id': r.userId,
        'check_in_at': r.checkInAt.toUtc().toIso8601String(),
        'check_in_loc': r.checkInLoc.toJson(),
        'check_in_method': r.checkInMethod.name,
        'check_out_at': r.checkOutAt?.toUtc().toIso8601String(),
        'check_out_loc': r.checkOutLoc?.toJson(),
        'status': r.status.name,
        'flags': r.flags,
        'reviewed_by': r.reviewedBy,
        'reviewed_at': r.reviewedAt?.toUtc().toIso8601String(),
        'note': r.note,
        'slip_code': r.slipCode,
      };

  static SocietyRequest requestFromRow(Map<String, dynamic> r) => SocietyRequest(
        id: r['id'] as String,
        name: r['name'] as String,
        shortName: r['short_name'] as String,
        category: r['category'] as String,
        mission: r['mission'] as String,
        activities: r['activities'] as String,
        presidentName: r['president_name'] as String,
        presidentRegNo: r['president_reg_no'] as String,
        proposedAdvisor: r['proposed_advisor'] as String,
        contactEmail: r['contact_email'] as String,
        foundingMembers: (r['founding_members'] as num).toInt(),
        submittedBy: r['submitted_by'] as String,
        submittedAt: DateTime.parse(r['submitted_at'] as String).toLocal(),
        status: RequestStatus.values.byName(r['status'] as String),
        adminNote: r['admin_note'] as String?,
        publishOnApproval: (r['publish_on_approval'] ?? true) as bool,
      );

  static Map<String, dynamic> requestToRow(SocietyRequest r) => {
        'id': r.id,
        'name': r.name,
        'short_name': r.shortName,
        'category': r.category,
        'mission': r.mission,
        'activities': r.activities,
        'president_name': r.presidentName,
        'president_reg_no': r.presidentRegNo,
        'proposed_advisor': r.proposedAdvisor,
        'contact_email': r.contactEmail,
        'founding_members': r.foundingMembers,
        'submitted_by': r.submittedBy,
        'submitted_at': r.submittedAt.toUtc().toIso8601String(),
        'status': r.status.name,
        'admin_note': r.adminNote,
        'publish_on_approval': r.publishOnApproval,
      };

  static LostItem lostFromRow(Map<String, dynamic> r) => LostItem(
        id: r['id'] as String,
        type: LostType.values.byName(r['type'] as String),
        title: r['title'] as String,
        description: r['description'] as String,
        category: r['category'] as String,
        location: r['location'] as String,
        date: DateTime.parse(r['date'] as String).toLocal(),
        postedBy: r['posted_by'] as String,
        contact: r['contact'] as String,
        status: LostStatus.values.byName(r['status'] as String),
        createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
      );

  static Map<String, dynamic> lostToRow(LostItem i) => {
        'id': i.id,
        'type': i.type.name,
        'title': i.title,
        'description': i.description,
        'category': i.category,
        'location': i.location,
        'date': i.date.toUtc().toIso8601String(),
        'posted_by': i.postedBy,
        'contact': i.contact,
        'status': i.status.name,
        'created_at': i.createdAt.toUtc().toIso8601String(),
      };

  static Announcement announcementFromRow(Map<String, dynamic> r) => Announcement(
        id: r['id'] as String,
        societyId: r['society_id'] as String?,
        title: r['title'] as String,
        body: r['body'] as String,
        authorId: (r['author_id'] ?? '') as String,
        createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
        pinned: (r['pinned'] ?? false) as bool,
      );

  static Map<String, dynamic> announcementToRow(Announcement a) => {
        'id': a.id,
        'society_id': a.societyId,
        'title': a.title,
        'body': a.body,
        'author_id': a.authorId.isEmpty ? null : a.authorId,
        'created_at': a.createdAt.toUtc().toIso8601String(),
        'pinned': a.pinned,
      };

  static EventFeedback feedbackFromRow(Map<String, dynamic> r) => EventFeedback(
        id: r['id'] as String,
        eventId: r['event_id'] as String,
        userId: r['user_id'] as String,
        rating: (r['rating'] as num).toInt(),
        comment: (r['comment'] ?? '') as String,
        createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
      );

  static Map<String, dynamic> feedbackToRow(EventFeedback f) => {
        'id': f.id,
        'event_id': f.eventId,
        'user_id': f.userId,
        'rating': f.rating,
        'comment': f.comment,
        'created_at': f.createdAt.toUtc().toIso8601String(),
      };

  static AppNotification notificationFromRow(Map<String, dynamic> r) => AppNotification(
        id: r['id'] as String,
        userId: r['user_id'] as String,
        kind: NoticeKind.values.byName(r['kind'] as String),
        title: r['title'] as String,
        body: r['body'] as String,
        createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
        read: (r['read'] ?? false) as bool,
        refId: r['ref_id'] as String?,
      );

  static Map<String, dynamic> notificationToRow(AppNotification n) => {
        'id': n.id,
        'user_id': n.userId,
        'kind': n.kind.name,
        'title': n.title,
        'body': n.body,
        'created_at': n.createdAt.toUtc().toIso8601String(),
        'read': n.read,
        'ref_id': n.refId,
      };

  static AuditEntry auditFromRow(Map<String, dynamic> r) => AuditEntry(
        at: DateTime.parse(r['at'] as String).toLocal(),
        actorId: r['actor_id'] as String,
        action: r['action'] as String,
      );
}
