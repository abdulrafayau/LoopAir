import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';

enum WriteOp { insert, upsert, update, delete }

/// One pending change to the cloud database. Plain data, so the outbox can be
/// saved on the device and replayed after a restart or a dead connection.
class CloudWrite {
  final WriteOp op;
  final String table;
  final Map<String, dynamic>? values;
  final Map<String, Object>? match;
  final String? onConflict;

  /// Bookkeeping (audit log, notifications). A refusal is logged, not shown.
  final bool background;

  const CloudWrite._(this.op, this.table,
      {this.values, this.match, this.onConflict, this.background = false});
  const CloudWrite.insert(String table, Map<String, dynamic> values, {bool background = false})
      : this._(WriteOp.insert, table, values: values, background: background);
  const CloudWrite.upsert(String table, Map<String, dynamic> values, {String? onConflict})
      : this._(WriteOp.upsert, table, values: values, onConflict: onConflict);
  const CloudWrite.update(String table, Map<String, dynamic> values, Map<String, Object> match,
      {bool background = false})
      : this._(WriteOp.update, table, values: values, match: match, background: background);
  const CloudWrite.delete(String table, Map<String, Object> match)
      : this._(WriteOp.delete, table, match: match);

  Map<String, dynamic> toJson() => {
        'op': op.name,
        'table': table,
        'values': values,
        'match': match,
        'onConflict': onConflict,
        'background': background,
      };

  factory CloudWrite.fromJson(Map<String, dynamic> j) => CloudWrite._(
        WriteOp.values.byName(j['op'] as String),
        j['table'] as String,
        values: j['values'] == null ? null : Map<String, dynamic>.from(j['values'] as Map),
        match: j['match'] == null ? null : Map<String, Object>.from(j['match'] as Map),
        onConflict: j['onConflict'] as String?,
        background: (j['background'] ?? false) as bool,
      );
}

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
  final List<Ad> ads;

  const CloudSnapshot({
    this.ads = const [],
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

/// Today's key for one post of a society, or who already holds that post.
class GuardianKey {
  final String? code;
  final DateTime? expiresAt;
  final String? holder;
  const GuardianKey({this.code, this.expiresAt, this.holder});

  static const life = Duration(hours: 24);

  /// Keys are read out and typed in: spaces, dashes and case do not matter.
  static String clean(String s) => s.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  static String pretty(String c) => c.length == 8 ? '${c.substring(0, 4)}-${c.substring(4)}' : c;
}

/// What a key is good for.
typedef KeyInfo = ({String society, UserRole role});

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

  static const _page = 1000;

  /// Supabase returns at most 1000 rows per request, so read page by page.
  /// [tie] makes the order total, otherwise rows could repeat between pages.
  Future<List<Map<String, dynamic>>> _all(String table, String order, String tie,
      {bool ascending = true}) async {
    final out = <Map<String, dynamic>>[];
    while (true) {
      final rows = await _db
          .from(table)
          .select()
          .order(order, ascending: ascending)
          .order(tie, ascending: true)
          .range(out.length, out.length + _page - 1);
      out.addAll(rows);
      if (rows.length < _page) return out;
    }
  }

  /// Check-in secrets live in their own table that only organisers can read.
  /// A database without that table still keeps them on the event itself.
  Future<Map<String, String>> _eventSecrets() async {
    try {
      final rows = await _all('event_secrets', 'event_id', 'event_id');
      return {for (final r in rows) r['event_id'] as String: r['secret'] as String};
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST205' || e.code == '42P01') return const {};
      rethrow;
    }
  }

  Future<CloudSnapshot> fetchAll({required bool isAdmin, bool isStudent = false}) async {
    // Everything goes out at once: on campus Wi-Fi or mobile data the wait is
    // the round trips, not the size.
    final extras = Future.wait<Object>([
      isStudent ? Future.value(const <String, String>{}) : _eventSecrets(),
      _ads(),
    ]);
    final all = Future.wait<List<Map<String, dynamic>>>([
      _all('profiles', 'created_at', 'id'),
      _all('societies', 'short_name', 'id'),
      _all('society_members', 'society_id', 'user_id'),
      _all('events', 'start_at', 'id'),
      _all('event_registrations', 'event_id', 'user_id'),
      _all('attendance_records', 'check_in_at', 'id', ascending: false),
      _all('society_requests', 'submitted_at', 'id', ascending: false),
      _all('lost_items', 'created_at', 'id', ascending: false),
      _all('announcements', 'created_at', 'id', ascending: false),
      _all('event_feedback', 'created_at', 'id', ascending: false),
      _db.from('notifications').select().order('created_at', ascending: false).limit(300),
      if (isAdmin) _db.from('audit_entries').select().order('at', ascending: false).limit(400),
    ]);
    // waiting for both together, so a failure of either is never left unhandled
    final [results as List<List<Map<String, dynamic>>>, more as List<Object>] =
        await Future.wait<Object>([all, extras]);
    final secrets = more[0] as Map<String, String>;
    final ads = more[1] as List<Ad>;

    final profilesRaw = results[0];
    final societiesRaw = results[1];
    final membersRaw = results[2];
    final eventsRaw = results[3];
    final regsRaw = results[4];
    final attendanceRaw = results[5];
    final requestsRaw = results[6];
    final lostRaw = results[7];
    final announcementsRaw = results[8];
    final feedbackRaw = results[9];
    final notificationsRaw = results[10];
    final auditRaw = isAdmin ? results[11] : <Map<String, dynamic>>[];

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
      events: eventsRaw.map((row) {
        final e = eventFromRow(row, regsByEvent[row['id']]);
        e.secret = secrets[e.id] ?? e.secret;
        return e;
      }).toList(),
      attendance: attendanceRaw.map(attendanceFromRow).toList(),
      requests: requestsRaw.map(requestFromRow).toList(),
      lostItems: lostRaw.map(lostFromRow).toList(),
      announcements: announcementsRaw.map(announcementFromRow).toList(),
      feedback: feedbackRaw.map(feedbackFromRow).toList(),
      notifications: notificationsRaw.map(notificationFromRow).toList(),
      audit: auditRaw.map(auditFromRow).toList(),
      ads: ads,
    );
  }

  /// Ads live in their own table (06_ads_and_rules.sql). Until it exists the
  /// app simply shows none.
  Future<List<Ad>> _ads() async {
    try {
      final rows = await _all('ads', 'start_at', 'id', ascending: false);
      return rows.map(adFromRow).toList();
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST205' || e.code == '42P01') return const [];
      rethrow;
    }
  }

  CloudWrite upsertAd(Ad a) => CloudWrite.upsert('ads', adToRow(a));
  CloudWrite deleteAd(String id) => CloudWrite.delete('ads', {'id': id});

  static Ad adFromRow(Map<String, dynamic> r) => Ad(
        id: r['id'] as String,
        title: r['title'] as String,
        body: (r['body'] ?? '') as String,
        link: (r['link'] ?? '') as String,
        cta: (r['cta'] ?? 'Open') as String,
        imageUrl: (r['image_url'] ?? '') as String,
        audience: AdAudience.values.asNameMap()[r['audience']] ?? AdAudience.everyone,
        startAt: DateTime.parse(r['start_at'] as String).toLocal(),
        endAt: DateTime.parse(r['end_at'] as String).toLocal(),
        paused: (r['paused'] ?? false) as bool,
        createdBy: (r['created_by'] ?? '') as String,
        createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
      );

  static Map<String, dynamic> adToRow(Ad a) => {
        'id': a.id,
        'title': a.title,
        'body': a.body,
        'link': a.link,
        'cta': a.cta,
        'image_url': a.imageUrl,
        'audience': a.audience.name,
        'start_at': a.startAt.toUtc().toIso8601String(),
        'end_at': a.endAt.toUtc().toIso8601String(),
        'paused': a.paused,
        'created_by': a.createdBy.isEmpty ? null : a.createdBy,
        'created_at': a.createdAt.toUtc().toIso8601String(),
      };

  Future<AppUser?> fetchProfile(String uid) async {
    final row = await _db.from('profiles').select().eq('id', uid).maybeSingle();
    return row == null ? null : profileFromRow(row);
  }

  Future<GuardianKey> guardianKey(String societyId, UserRole kind) async {
    final r = Map<String, dynamic>.from(
        await _db.rpc('guardian_key', params: {'p_society': societyId, 'p_kind': kind.name}) as Map);
    return GuardianKey(
      code: r['code'] as String?,
      expiresAt: r['expires_at'] == null ? null : DateTime.parse(r['expires_at'] as String).toLocal(),
      holder: r['holder'] as String?,
    );
  }

  Future<KeyInfo?> checkGuardianKey(String code) async {
    final r = await _db.rpc('check_guardian_key', params: {'p_code': code});
    if (r == null) return null;
    return (society: r['society'] as String, role: UserRole.values.byName(r['kind'] as String));
  }

  Future<void> claimGuardianKey(String code) =>
      _db.rpc('claim_guardian_key', params: {'p_code': code});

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
  /// Sends one queued write. Throws PostgrestException when the server refuses.
  Future<void> execute(CloudWrite w) async {
    final t = _db.from(w.table);
    switch (w.op) {
      case WriteOp.insert:
        await t.insert(w.values!);
      case WriteOp.upsert:
        await t.upsert(w.values!, onConflict: w.onConflict);
      case WriteOp.update:
        await t.update(w.values!).match(w.match!);
      case WriteOp.delete:
        await t.delete().match(w.match!);
    }
  }

  Future<void> updateOwnProfile(String uid, {required String name, required String department}) =>
      _db.from('profiles').update({'name': name, 'department': department}).eq('id', uid);

  CloudWrite updateSavedEvents(String uid, List<String> savedIds) =>
      CloudWrite.update('profiles', {'saved_event_ids': [...savedIds]}, {'id': uid});

  CloudWrite upsertEvent(CampusEvent e) => CloudWrite.upsert('events', eventToRow(e));

  CloudWrite setCheckInOpen(String eventId, bool open) =>
      CloudWrite.update('events', {'check_in_open': open}, {'id': eventId});

  CloudWrite cancelEvent(String eventId) =>
      CloudWrite.update('events', {'status': 'cancelled', 'check_in_open': false}, {'id': eventId});

  CloudWrite deleteEvent(String eventId) => CloudWrite.delete('events', {'id': eventId});

  // A plain insert: an upsert also needs the right to update, which students
  // may not have on these tables. "Already there" is not treated as an error.
  CloudWrite addRegistration(String eventId, String userId) =>
      CloudWrite.insert('event_registrations', {'event_id': eventId, 'user_id': userId});

  CloudWrite removeRegistration(String eventId, String userId) =>
      CloudWrite.delete('event_registrations', {'event_id': eventId, 'user_id': userId});

  /// [token] is the scanned code. It is sent only when the database is the one
  /// checking it, which also means its `check_in_token` column exists.
  CloudWrite insertAttendance(AttendanceRecord r, {String? token}) => CloudWrite.insert(
      'attendance_records', {...attendanceToRow(r), 'check_in_token': ?token});

  CloudWrite updateAttendance(AttendanceRecord r) =>
      CloudWrite.update('attendance_records', attendanceToRow(r), {'id': r.id});

  CloudWrite deleteAttendance(String id) => CloudWrite.delete('attendance_records', {'id': id});

  CloudWrite upsertFeedback(EventFeedback f) =>
      CloudWrite.upsert('event_feedback', feedbackToRow(f), onConflict: 'event_id,user_id');

  CloudWrite requestJoinSociety(String societyId, String userId) => CloudWrite.insert(
      'society_members', {'society_id': societyId, 'user_id': userId, 'status': 'pending'});

  CloudWrite approveSocietyMember(String societyId, String userId) => CloudWrite.update(
      'society_members', {'status': 'member'}, {'society_id': societyId, 'user_id': userId});

  CloudWrite addSocietyMember(String societyId, String userId) => CloudWrite.upsert(
      'society_members', {'society_id': societyId, 'user_id': userId, 'status': 'member'},
      onConflict: 'society_id,user_id');

  CloudWrite removeSocietyMember(String societyId, String userId) =>
      CloudWrite.delete('society_members', {'society_id': societyId, 'user_id': userId});

  CloudWrite upsertSociety(Society s) => CloudWrite.upsert('societies', societyToRow(s));

  CloudWrite setSocietyStatus(String id, SocietyStatus status) =>
      CloudWrite.update('societies', {'status': status.name}, {'id': id});

  CloudWrite deleteSociety(String id) => CloudWrite.delete('societies', {'id': id});

  CloudWrite insertRequest(SocietyRequest r) =>
      CloudWrite.insert('society_requests', requestToRow(r));

  CloudWrite updateRequest(SocietyRequest r) =>
      CloudWrite.update('society_requests', requestToRow(r), {'id': r.id});

  CloudWrite deleteRequest(String id) => CloudWrite.delete('society_requests', {'id': id});

  CloudWrite upsertLostItem(LostItem i) => CloudWrite.upsert('lost_items', lostToRow(i));

  CloudWrite setLostStatus(String id, LostStatus s) =>
      CloudWrite.update('lost_items', {'status': s.name}, {'id': id});

  CloudWrite deleteLostItem(String id) => CloudWrite.delete('lost_items', {'id': id});

  CloudWrite upsertAnnouncement(Announcement a) =>
      CloudWrite.upsert('announcements', announcementToRow(a));

  CloudWrite deleteAnnouncement(String id) => CloudWrite.delete('announcements', {'id': id});

  CloudWrite insertNotification(AppNotification n) =>
      CloudWrite.insert('notifications', notificationToRow(n), background: true);

  CloudWrite markNotificationRead(String id) =>
      CloudWrite.update('notifications', {'read': true}, {'id': id}, background: true);

  CloudWrite markAllNotificationsRead(String userId) =>
      CloudWrite.update('notifications', {'read': true}, {'user_id': userId}, background: true);

  CloudWrite deleteNotification(String id) => CloudWrite.delete('notifications', {'id': id});

  CloudWrite clearNotifications(String userId) =>
      CloudWrite.delete('notifications', {'user_id': userId});

  CloudWrite insertAudit(AuditEntry entry) => CloudWrite.insert(
      'audit_entries',
      {
        'at': entry.at.toUtc().toIso8601String(),
        'actor_id': entry.actorId,
        'action': entry.action,
      },
      background: true);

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

  /// The database functions from 05_accounts.sql when the server has them,
  /// otherwise the `admin-users` edge function.
  Future<Map<String, dynamic>> _account(String rpc, Map<String, dynamic> params, Map<String, dynamic> fn) async {
    try {
      final r = await _db.rpc(rpc, params: params);
      return r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202' && e.code != '42883') {
        throw Exception(e.message); // the database said why: show that
      }
    }
    return _invokeFn('admin-users', fn);
  }

  Map<String, dynamic> _accountParams(AppUser u) => {
        'p_email': u.email,
        'p_name': u.name,
        'p_role': u.role.name,
        'p_reg_no': u.regNo,
        'p_department': u.department,
        'p_society': u.societyId,
        'p_active': u.active,
      };

  Future<String> adminCreateUser(AppUser u, String password) async {
    final data = await _account('admin_create_account', {..._accountParams(u), 'p_password': password}, {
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
    // edge functions answer in different shapes
    final id = data['id'] ?? (data['user'] is Map ? data['user']['id'] : null);
    if (id is! String) throw Exception('The server made the account but did not say its id. Pull to refresh.');
    return id;
  }

  Future<void> adminUpdateUser(AppUser u, {String? newPassword}) => _account('admin_update_account', {
        'p_id': u.id,
        ..._accountParams(u),
        if (newPassword != null && newPassword.isNotEmpty) 'p_password': newPassword,
      }, {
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

  Future<void> adminDeleteUser(String id) => _account('admin_delete_account', {'p_id': id}, {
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
        secret: (r['secret'] ?? '') as String,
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
        eventId: r['event_id'] as String?,
        title: r['title'] as String,
        body: r['body'] as String,
        authorId: (r['author_id'] ?? '') as String,
        createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
        pinned: (r['pinned'] ?? false) as bool,
      );

  static Map<String, dynamic> announcementToRow(Announcement a) => {
        'id': a.id,
        'society_id': a.societyId,
        // only sent when set, so plain posts work before 06_ads_and_rules.sql
        if (a.eventId != null) 'event_id': a.eventId,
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
