import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/clock.dart';
import '../services/location_service.dart';
import '../services/security.dart';
import '../services/supabase_config.dart';
import 'cloud_sync.dart';
import 'models.dart';
import 'seed.dart';
import 'society_catalog.dart';

/// Outcome of an attendance action, for UI feedback.
class ActionResult {
  final bool ok;
  final String message;
  final AttendanceRecord? record;
  const ActionResult(this.ok, this.message, [this.record]);
}

/// A login made for someone else. The password exists only here.
typedef NewLogin = ({String society, String email, String password});

class Anomaly {
  final String title;
  final String detail;
  final AttendanceRecord? record;
  final String severity; // high | medium | low
  const Anomaly(this.title, this.detail, this.severity, [this.record]);
}

/// Single source of truth for the screens.
///
/// With Supabase connected, changes apply on the device at once and go through
/// a persistent outbox to Postgres; a cached snapshot keeps the app usable
/// offline. Without it (demo build, unit tests) everything stays on the device.
class AppStore extends ChangeNotifier {
  static const _key = 'loopair.state.v1';
  static const _sessionKey = 'loopair.session.v1';
  static const _onboardKey = 'loopair.onboarded';
  static const _throttleKey = 'loopair.throttle.v1';
  static const _keysKey = 'loopair.keys.v1'; // demo build only
  static const _pendingKeyKey = 'loopair.pending_key.v1';

  List<AppUser> users = [];
  List<Society> societies = [];
  List<CampusEvent> events = [];
  List<AttendanceRecord> attendance = [];
  List<SocietyRequest> requests = [];
  List<LostItem> lostItems = [];
  List<Announcement> announcements = [];
  List<EventFeedback> feedback = [];
  List<AuditEntry> audit = [];
  List<AppNotification> notifications = [];
  List<Ad> ads = [];
  final throttle = LoginThrottle();
  bool onboarded = false;

  AppUser? currentUser;
  bool ready = false;

  CloudSync? get _cloud => SupabaseConfig.isReady ? CloudSync(SupabaseConfig.client) : null;
  bool get isCloud => _cloud != null;

  // ------------------------------------------------------------ cloud sync
  static const _cacheKey = 'loopair.cloud.cache.v1';
  static const _outboxKey = 'loopair.cloud.outbox.v1';
  static const refreshEvery = Duration(seconds: 30);

  final List<CloudWrite> _outbox = [];
  Future<void>? _flushing;
  Future<bool>? _refreshing;
  Timer? _autoRefresh;
  Timer? _retry;
  Timer? _cacheTimer;
  int _writeSeq = 0;
  bool _disposed = false;

  /// The server could not be reached on the last attempt.
  bool offline = false;
  DateTime? lastSyncedAt;

  /// Changes made on this phone that the server has not confirmed yet.
  int get pendingWrites => _outbox.where((w) => !w.background).length;

  /// Last change the server refused. The shell shows it and clears it.
  final syncError = ValueNotifier<String?>(null);

  /// Set when the account was signed out remotely (deactivated, expired).
  String? signedOutReason;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopSync();
    syncError.dispose();
    super.dispose();
  }

  void _syncCloud(CloudWrite Function(CloudSync c) op) {
    final c = _cloud;
    if (c == null) return;
    _outbox.add(op(c));
    _writeSeq++;
    _saveOutbox();
    unawaited(_flush());
  }

  Future<void> _saveOutbox() async {
    final json = jsonEncode([for (final w in _outbox) w.toJson()]);
    final p = await SharedPreferences.getInstance();
    await p.setString(_outboxKey, json);
  }

  /// Sends queued changes in order. Stops at the first network failure and
  /// tries again later; a change the server refuses is dropped and reported.
  Future<void> _flush() => _flushing ??= _doFlush().whenComplete(() => _flushing = null);

  Future<void> _doFlush() async {
    final c = _cloud;
    if (c == null || _outbox.isEmpty) return;
    var refused = false;
    while (_outbox.isNotEmpty && currentUser != null) {
      final w = _outbox.first;
      try {
        await c.execute(w).timeout(const Duration(seconds: 15));
        offline = false;
        _failures = 0;
      } on PostgrestException catch (e) {
        if (_isTransient(e)) {
          _scheduleRetry();
          break;
        }
        // A replayed insert that already reached the server is not an error.
        final link = w.table == 'event_registrations' || w.table == 'society_members';
        final replay = e.code == '23505' && w.op == WriteOp.insert && (link || e.message.contains('pkey'));
        if (!replay) {
          debugPrint('Refused ${w.op.name} on ${w.table}: ${e.code} ${e.message}');
          if (!w.background && !_disposed) {
            refused = true;
            syncError.value = _friendly(e);
          }
        }
      } catch (e) {
        debugPrint('Sync paused: $e');
        offline = true;
        _scheduleRetry();
        break;
      }
      if (_outbox.isNotEmpty && identical(_outbox.first, w)) _outbox.removeAt(0);
    }
    await _saveOutbox();
    notifyListeners();
    // The screen still shows the refused change, so fetch the real state.
    if (refused) unawaited(Future(refresh));
  }

  /// Expired tokens, overload and server faults are worth another try.
  static bool _isTransient(PostgrestException e) {
    final c = e.code ?? '';
    return c == 'PGRST301' ||
        c == 'PGRST303' ||
        c == '401' ||
        c == '429' ||
        c.startsWith('08') ||
        c.startsWith('53') ||
        c.startsWith('57') ||
        RegExp(r'^5\d\d$').hasMatch(c);
  }

  static String _friendly(PostgrestException e) => switch (e.code) {
        'P0001' => e.message, // raised by our own database checks
        // our own checks explain themselves; Postgres' wording means nothing to a user
        '42501' when !e.message.contains('permission denied') && !e.message.contains('row-level security') =>
          e.message,
        '42501' => 'The server did not allow that change',
        '23505' => 'That already exists on the server',
        '23503' => 'That item was removed by someone else',
        '23514' || '23502' => 'The server rejected some of the details',
        // say what the server said, so the cause can be found and fixed
        _ => 'The server did not save this: ${e.message}',
      };

  int _failures = 0;
  bool _background = false;

  static Duration retryDelay(int failures) =>
      Duration(seconds: min(60, 3 * (1 << min(failures, 5))));

  void _scheduleRetry() {
    _retry?.cancel();
    if (_disposed || (_background && _outbox.isEmpty)) return;
    // Quick at first (a lift, a dead spot), then slower so a long outage does
    // not drain the battery: 3, 6, 12, 24, 48, 60, 60 ... seconds.
    _retry = Timer(retryDelay(_failures++), () => unawaited(refresh()));
  }

  /// Waits until the server has answered for everything changed so far.
  /// Returns the refusal message, or null when saved (or still queued offline).
  Future<String?> confirmSaved({Duration timeout = const Duration(seconds: 10)}) async {
    if (_cloud == null) return null;
    await _flush().timeout(timeout, onTimeout: () {});
    final err = syncError.value;
    if (err != null) syncError.value = null;
    return err;
  }

  /// Sends pending changes, then loads the latest data. False when offline.
  Future<bool> refresh() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<bool> _doRefresh() async {
    final uid = currentUser?.id;
    if (_cloud == null || uid == null) return true;
    await _flush();
    if (_outbox.isNotEmpty || currentUser?.id != uid) return false;
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        final seq = _writeSeq;
        final snap = await _fetch(uid);
        if (currentUser?.id != uid) return false; // signed out meanwhile
        if (snap == null) {
          await _forceSignOut('This account has been deactivated. Contact the administrator.');
          return false;
        }
        // Something changed here while loading: this snapshot is already old.
        if (seq != _writeSeq) {
          await _flush();
          continue;
        }
        _apply(snap, uid);
        break;
      }
      offline = false;
      _failures = 0;
      lastSyncedAt = DateTime.now();
      _saveCache();
      notifyListeners();
      return true;
    } on AuthRetryableFetchException {
      offline = true;
      _scheduleRetry();
      notifyListeners();
      return false;
    } on AuthException {
      await _forceSignOut('Your session has expired. Please sign in again.');
      return false;
    } catch (e) {
      debugPrint('Refresh failed: $e');
      offline = e is! PostgrestException;
      if (offline) _scheduleRetry();
      notifyListeners();
      return false;
    }
  }

  Future<void> _forceSignOut(String reason) async {
    signedOutReason = reason;
    await logout();
  }

  void _startSync() {
    _autoRefresh?.cancel();
    if (_cloud == null || _disposed) return;
    unawaited(Clock.sync(SupabaseConfig.url, SupabaseConfig.publishableKey));
    _autoRefresh = Timer.periodic(refreshEvery, (_) => unawaited(refresh()));
  }

  /// The app went to the background: stop asking for news nobody is looking at.
  /// Changes still waiting to be sent keep their retry.
  void pauseSync() {
    _background = true;
    _autoRefresh?.cancel();
    if (_outbox.isEmpty) _retry?.cancel();
  }

  /// Back on screen: catch up now and keep going.
  Future<void> resumeSync() async {
    _background = false;
    if (_cloud == null || currentUser == null) return;
    _failures = 0;
    _startSync();
    await refresh();
  }

  void _stopSync() {
    _autoRefresh?.cancel();
    _retry?.cancel();
    _cacheTimer?.cancel();
  }

  void _saveCache() {
    _cacheTimer?.cancel();
    if (_disposed) return;
    _cacheTimer = Timer(const Duration(milliseconds: 400), () async {
      final uid = currentUser?.id;
      if (uid == null) return;
      final json = jsonEncode({'uid': uid, 'state': _toJson()});
      final p = await SharedPreferences.getInstance();
      if (currentUser?.id == uid) await p.setString(_cacheKey, json);
    });
  }

  Future<void> _wipeCloudState() async {
    _stopSync();
    _outbox.clear();
    _clearCloudLists();
    offline = false;
    final p = await SharedPreferences.getInstance();
    await p.remove(_cacheKey);
    await p.remove(_outboxKey);
  }

  /// Null when the profile is missing or deactivated.
  Future<CloudSnapshot?> _fetch(String uid) async {
    final c = _cloud!;
    const limit = Duration(seconds: 25);
    Future<CloudSnapshot> all(UserRole role) => c
        .fetchAll(isAdmin: role == UserRole.admin, isStudent: role == UserRole.student)
        .timeout(limit);
    // The role is almost always the one already known, so ask for everything in
    // the same trip and only ask again if an admin changed the role meanwhile.
    final known = currentUser?.id == uid ? currentUser!.role : null;
    AppUser? profile;
    CloudSnapshot? snap;
    if (known == null) {
      profile = await c.fetchProfile(uid).timeout(limit);
    } else {
      await Future.wait<void>([
        c.fetchProfile(uid).timeout(limit).then((p) => profile = p),
        all(known).then((x) => snap = x),
      ]);
    }
    final me = profile;
    if (me == null || !me.active) return null;
    if (snap == null || me.role != known) snap = await all(me.role);
    return _withMe(snap!, me);
  }

  static CloudSnapshot _withMe(CloudSnapshot snap, AppUser profile) {
    final uid = profile.id;
    if (!snap.users.any((u) => u.id == uid)) snap.users.add(profile);
    return snap;
  }

  void _apply(CloudSnapshot snap, String uid) {
    users = snap.users;
    societies = snap.societies;
    events = snap.events;
    attendance = snap.attendance;
    requests = snap.requests;
    lostItems = snap.lostItems;
    announcements = snap.announcements;
    feedback = snap.feedback;
    audit = snap.audit;
    notifications = snap.notifications;
    ads = snap.ads;
    currentUser = userById(uid);
  }

  /// Loads everything for [uid]; false when the account is not usable.
  Future<bool> _loadCloudData(String uid) async {
    final snap = await _fetch(uid);
    if (snap == null) return false;
    _apply(snap, uid);
    lastSyncedAt = DateTime.now();
    offline = false;
    _saveCache();
    _startSync();
    return true;
  }

  bool _restoreCache(SharedPreferences prefs, String uid) {
    try {
      final raw = prefs.getString(_cacheKey);
      if (raw == null) return false;
      final j = Map<String, dynamic>.from(jsonDecode(raw));
      if (j['uid'] != uid) return false;
      _fromJson(Map<String, dynamic>.from(j['state']));
      currentUser = userById(uid);
      if (currentUser == null) return false;
      final out = prefs.getString(_outboxKey);
      if (out != null) {
        _outbox
          ..clear()
          ..addAll((jsonDecode(out) as List)
              .map((e) => CloudWrite.fromJson(Map<String, dynamic>.from(e))));
      }
      return true;
    } catch (e) {
      debugPrint('Cache unreadable: $e');
      _clearCloudLists();
      currentUser = null;
      return false;
    }
  }

  void _clearCloudLists() {
    users = [];
    societies = [];
    events = [];
    attendance = [];
    requests = [];
    lostItems = [];
    announcements = [];
    feedback = [];
    audit = [];
    notifications = [];
    ads = [];
  }

  final _rand = Random();
  String newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rand.nextInt(1 << 20).toRadixString(36)}';

  /// Unguessable key behind an event's rotating check-in code.
  static String newSecret() {
    final r = Random.secure();
    return List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  // ------------------------------------------------------------ persistence
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    onboarded = prefs.getBool(_onboardKey) ?? false;
    _hiddenAds = (prefs.getStringList(_hiddenAdsKey) ?? const []).toSet();
    final t = prefs.getString(_throttleKey);
    if (t != null) {
      try {
        throttle.restore(jsonDecode(t));
      } catch (_) {}
    }

    if (isCloud) {
      final uid = SupabaseConfig.client.auth.currentSession?.user.id;
      if (uid != null) {
        if (_restoreCache(prefs, uid)) {
          // Open instantly on the saved copy, then catch up in the background.
          _startSync();
          unawaited(refresh());
        } else {
          try {
            if (!await _loadCloudData(uid)) {
              await SupabaseConfig.client.auth.signOut();
              signedOutReason = 'This account has been deactivated. Contact the administrator.';
            } else {
              await _claimPending((SupabaseConfig.client.auth.currentUser?.email ?? '').toLowerCase());
            }
          } catch (err) {
            debugPrint('Cloud load failed: $err');
            signedOutReason = 'Could not reach the server. Check your connection and sign in again.';
          }
        }
      }
      ready = true;
      notifyListeners();
      return;
    }

    final raw = prefs.getString(_key);
    if (raw == null) {
      _applySeed();
    } else {
      try {
        _fromJson(jsonDecode(raw));
        _officialSocieties();
      } catch (_) {
        _applySeed();
      }
    }
    final sid = prefs.getString(_sessionKey);
    if (sid != null) {
      final u = userById(sid);
      currentUser = (u != null && u.active) ? u : null;
    }
    ready = true;
    await _save();
    notifyListeners();
  }

  /// The demo's sample societies stand for these official ones, so their
  /// events and members stay while every name comes from the official list.
  static const _seedAs = {
    's_aucis': 'AUCIS',
    's_gdgoc': 'GDSC',
    's_seerah': 'Islamic Main',
    's_debate': 'Literary',
    's_media': 'Media Main',
    's_sports': 'Sports',
    's_ent': 'Entrepreneurs',
    's_blood': 'CSR',
  };

  /// Demo build: the registered societies are exactly the official list.
  /// Also brings data saved by an older demo up to date.
  void _officialSocieties() {
    final dropped = societies.where((x) => x.id.startsWith('s_') && !_seedAs.containsKey(x.id)).map((x) => x.id).toSet();
    societies.removeWhere((x) => dropped.contains(x.id));
    events.removeWhere((e) => dropped.contains(e.societyId));
    for (final soc in societies) {
      final short = _seedAs[soc.id];
      if (short == null) continue;
      final c = societyCatalog.firstWhere((c) => c.shortName == short);
      soc
        ..name = c.name
        ..shortName = c.shortName
        ..category = c.category;
      for (final u in users.where((u) => u.role == UserRole.society && u.societyId == soc.id)) {
        u.name = c.name;
      }
    }
    for (final (i, c) in missingCatalogSocieties.indexed) {
      societies.add(_fromCatalog(c, i));
    }
    societies.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  void _applySeed() {
    final s = SeedData.build();
    users = s.users;
    societies = s.societies;

    events = s.events;
    attendance = s.attendance;
    requests = s.requests;
    lostItems = s.lostItems;
    announcements = s.announcements;
    feedback = s.feedback;
    audit = [AuditEntry(at: DateTime.now(), actorId: 'system', action: 'Demo data initialised')];
    final now = DateTime.now();
    notifications = [
      AppNotification(
          id: 'nt1',
          userId: 'u_s1',
          kind: NoticeKind.attendance,
          title: 'Attendance verified',
          body: 'Dr. Saima Iqbal verified your attendance for AUCIS Committee Heads Meeting.',
          createdAt: now.subtract(const Duration(days: 2))),
      AppNotification(
          id: 'nt2',
          userId: 'u_s1',
          kind: NoticeKind.event,
          title: 'Check-in is open',
          body: 'Seerah-un-Nabi Seminar 2026 is live in the Main Auditorium.',
          createdAt: now.subtract(const Duration(minutes: 20))),
    ];
    _officialSocieties();
    ads = [
      Ad(
        id: 'ad_demo',
        title: 'AU Job Fair 2026',
        body: '40+ companies hiring interns and graduates. Bring your CV to the Main Auditorium.',
        link: 'https://au.edu.pk',
        cta: 'See details',
        startAt: now.subtract(const Duration(days: 1)),
        endAt: now.add(const Duration(days: 6)),
        createdBy: 'u_admin',
        createdAt: now.subtract(const Duration(days: 1)),
      ),
    ];
  }

  void _fromJson(Map<String, dynamic> j) {
    List<T> list<T>(String k, T Function(Map<String, dynamic>) f) =>
        (j[k] as List? ?? const []).map((e) => f(Map<String, dynamic>.from(e))).toList();
    users = list('users', AppUser.fromJson);
    societies = list('societies', Society.fromJson);
    events = list('events', CampusEvent.fromJson);
    attendance = list('attendance', AttendanceRecord.fromJson);
    requests = list('requests', SocietyRequest.fromJson);
    lostItems = list('lostItems', LostItem.fromJson);
    announcements = list('announcements', Announcement.fromJson);
    feedback = list('feedback', EventFeedback.fromJson);
    audit = list('audit', AuditEntry.fromJson);
    notifications = list('notifications', AppNotification.fromJson);
    ads = list('ads', Ad.fromJson);
  }

  Map<String, dynamic> _toJson() => {
        'users': users.map((e) => e.toJson()).toList(),
        'societies': societies.map((e) => e.toJson()).toList(),
        'events': events.map((e) => e.toJson()).toList(),
        'attendance': attendance.map((e) => e.toJson()).toList(),
        'requests': requests.map((e) => e.toJson()).toList(),
        'lostItems': lostItems.map((e) => e.toJson()).toList(),
        'announcements': announcements.map((e) => e.toJson()).toList(),
        'feedback': feedback.map((e) => e.toJson()).toList(),
        'audit': audit.take(400).map((e) => e.toJson()).toList(),
        'notifications': notifications.take(300).map((e) => e.toJson()).toList(),
        'ads': ads.map((e) => e.toJson()).toList(),
      };

  Future<void> _save() async {
    if (isCloud) {
      _saveCache();
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_toJson()));
  }

  void _commit(String? auditAction) {
    if (auditAction != null) {
      final entry =
          AuditEntry(at: DateTime.now(), actorId: currentUser?.id ?? 'system', action: auditAction);
      audit.insert(0, entry);
      _syncCloud((c) => c.insertAudit(entry));
    }
    notifyListeners();
    _save();
  }

  Future<void> resetDemoData() async {
    _guard(Perm.isAdmin(currentUser));
    if (isCloud) {
      throw PermissionDenied('Demo reset is disabled while connected to the cloud database');
    }
    _applySeed();
    final keep = currentUser?.id;
    currentUser = keep == null ? null : userById(keep);
    _commit('Reset all data to demo seed');
  }

  // ------------------------------------------------------------------ auth
  Future<void> completeOnboarding() async {
    onboarded = true;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_onboardKey, true);
  }

  void _startSession(AppUser u) {
    currentUser = u;
    SharedPreferences.getInstance().then((p) => p.setString(_sessionKey, u.id));
    notifyListeners();
  }

  void _saveThrottle() => SharedPreferences.getInstance()
      .then((p) => p.setString(_throttleKey, jsonEncode(throttle.toJson())));

  static const _dummyHash =
      r'pbkdf2$2500$AAAAAAAAAAAAAAAAAAAAAA==$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';

  /// Returns an error message, or null on success. Same message for unknown
  /// email and wrong password so accounts cannot be enumerated.
  Future<String?> login(String email, String password) async {
    signingIn = true;
    try {
      return await _login(email, password);
    } finally {
      signingIn = false;
    }
  }

  /// True while [login] or [register] is talking to the server.
  bool signingIn = false;

  /// The activation link signed this phone in: open the account it belongs to.
  /// False when it cannot be used (deactivated, or no connection).
  Future<bool> adoptSession() async {
    if (!isCloud || signingIn || currentUser != null) return false;
    final u = SupabaseConfig.client.auth.currentUser;
    if (u == null) return false;
    try {
      if (!await _loadCloudData(u.id)) {
        await SupabaseConfig.client.auth.signOut();
        return false;
      }
    } catch (e) {
      debugPrint('Could not open the confirmed account: $e');
      return false;
    }
    signedOutReason = null;
    await _claimPending((u.email ?? '').toLowerCase());
    notifyListeners();
    return true;
  }

  Future<String?> _login(String email, String password) async {
    final key = email.trim().toLowerCase();
    final lock = throttle.lockRemaining(key);
    if (lock != null) {
      final m = lock.inMinutes, sec = lock.inSeconds % 60;
      return 'Too many attempts. Try again in ${m > 0 ? '$m min ' : ''}${sec}s.';
    }
    if (isCloud) {
      try {
        final res = await SupabaseConfig.client.auth.signInWithPassword(
          email: key,
          password: password,
        );
        final uid = res.user?.id;
        if (uid == null) return 'Email or password is incorrect';
        if (!await _loadCloudData(uid)) {
          await SupabaseConfig.client.auth.signOut();
          return 'This account has been deactivated. Contact the administrator.';
        }
        throttle.success(key);
        _saveThrottle();
        signedOutReason = null;
        await _claimPending(key);
        notifyListeners();
        return null;
      } on AuthRetryableFetchException {
        // No connection. Must not count towards the lockout.
        return _noConnection;
      } on AuthException catch (e) {
        final msg = e.message.toLowerCase();
        if (e.code == 'email_not_confirmed' || msg.contains('email not confirmed')) {
          return 'Please confirm your email address before signing in.';
        }
        if (e.statusCode == '429') return 'Too many requests. Please wait a minute and try again.';
        if (e.code != 'invalid_credentials' && !msg.contains('invalid login')) return e.message;
        throttle.fail(key);
        _saveThrottle();
        final left = throttle.attemptsLeft(key);
        final lockNow = throttle.lockRemaining(key);
        if (lockNow != null) return 'Too many attempts. Account locked for ${lockNow.inMinutes + 1} min.';
        return left <= 2
            ? 'Email or password is incorrect. $left attempt${left == 1 ? '' : 's'} left.'
            : 'Email or password is incorrect';
      } catch (e) {
        return _noConnection;
      }
    }
    final u = users.where((u) => u.email.toLowerCase() == key).firstOrNull;
    // Hash even for unknown emails so response time doesn't reveal them.
    final ok = await PasswordHasher.verifyAsync(password, u?.passwordHash ?? _dummyHash);
    if (u == null || !ok) {
      throttle.fail(key);
      _saveThrottle();
      final left = throttle.attemptsLeft(key);
      final lockNow = throttle.lockRemaining(key);
      if (lockNow != null) return 'Too many attempts. Account locked for ${lockNow.inMinutes + 1} min.';
      return left <= 2
          ? 'Email or password is incorrect. $left attempt${left == 1 ? '' : 's'} left.'
          : 'Email or password is incorrect';
    }
    if (!u.active) return 'This account has been deactivated. Contact the administrator.';
    throttle.success(key);
    _saveThrottle();
    _startSession(u);
    return null;
  }

  static const _noConnection = 'Could not reach the server. Check your internet connection.';

  /// Emails a reset link and code. Never says whether the account exists.
  Future<String?> requestPasswordReset(String email) async {
    final e = email.trim().toLowerCase();
    if (!EmailRules.valid(e)) return 'Enter a valid email address';
    if (!isCloud) return 'Password reset needs the online version of LoopAir';
    try {
      await SupabaseConfig.client.auth
          .resetPasswordForEmail(e, redirectTo: SupabaseConfig.resetRedirect);
      return null;
    } on AuthRetryableFetchException {
      return _noConnection;
    } on AuthException catch (err) {
      return err.statusCode == '429'
          ? 'An email was sent recently. Please wait a minute before asking again.'
          : err.message;
    } catch (_) {
      return _noConnection;
    }
  }

  /// Finishes a reset. [code] comes from the email; null when the user opened
  /// the link, which already signed them in for this step.
  Future<String?> completePasswordReset({String? email, String? code, required String password}) async {
    if (!PasswordPolicy.ok(password)) return 'Password does not meet the requirements';
    final auth = SupabaseConfig.client.auth;
    try {
      if (code != null) {
        await auth.verifyOTP(
            type: OtpType.recovery, email: email!.trim().toLowerCase(), token: code.trim());
      }
      await auth.updateUser(UserAttributes(password: password));
      await auth.signOut();
      if (email != null) {
        throttle.success(email.trim().toLowerCase());
        _saveThrottle();
      }
      return null;
    } on AuthRetryableFetchException {
      return _noConnection;
    } on AuthException catch (err) {
      final m = err.message.toLowerCase();
      if (m.contains('expired') || m.contains('invalid')) {
        return 'That code is wrong or has expired. Ask for a new email.';
      }
      return err.message;
    } catch (_) {
      return _noConnection;
    }
  }

  Future<String?> resendConfirmation(String email) async {
    if (!isCloud) return null;
    try {
      await SupabaseConfig.client.auth
          .resend(
              type: OtpType.signup,
              email: email.trim().toLowerCase(),
              emailRedirectTo: SupabaseConfig.confirmRedirect);
      return null;
    } on AuthRetryableFetchException {
      return _noConnection;
    } on AuthException catch (e) {
      return e.statusCode == '429' ? 'Please wait a minute before asking again.' : e.message;
    } catch (_) {
      return _noConnection;
    }
  }

  /// Self-registration. Without a [guardianKey] this is always a student;
  /// with one the account takes the post in the society the key belongs to.
  Future<String?> register({
    required String name,
    required String email,
    String regNo = '',
    required String department,
    required String password,
    String? guardianKey,
  }) async {
    signingIn = true;
    try {
      return await _register(
          name: name,
          email: email,
          regNo: regNo,
          department: department,
          password: password,
          guardianKey: guardianKey);
    } finally {
      signingIn = false;
    }
  }

  Future<String?> _register({
    required String name,
    required String email,
    String regNo = '',
    required String department,
    required String password,
    String? guardianKey,
  }) async {
    final e = email.trim().toLowerCase();
    if (!EmailRules.valid(e)) return 'Enter a valid email address';
    // the server's sign-up rule allows only university addresses, keys or not
    if (!EmailRules.isUniversity(e)) return 'Use your Air University email (@au.edu.pk)';
    if (guardianKey == null && !RegNo.valid(regNo)) return RegNo.validate(regNo);
    if (!PasswordPolicy.ok(password)) return 'Password does not meet the requirements';
    if (guardianKey != null) {
      try {
        if (await checkGuardianKey(guardianKey) == null) return _badKey;
      } on PermissionDenied catch (err) {
        return err.message;
      }
    }

    if (isCloud) {
      try {
        final res = await SupabaseConfig.client.auth.signUp(
          email: e,
          password: password,
          emailRedirectTo: SupabaseConfig.confirmRedirect,
          data: {
            'name': name.trim(),
            if (guardianKey == null) 'reg_no': regNo.trim(),
            'department': department,
          },
        );
        final uid = res.user?.id;
        if (uid == null) return 'Could not create account. Please try again.';
        if (guardianKey != null) {
          // used on the first sign-in, which may come after confirming the email
          final p = await SharedPreferences.getInstance();
          await p.setString(_pendingKeyKey, jsonEncode({'email': e, 'code': guardianKey}));
        }
        if (res.session == null && guardianKey != null) {
          return 'CONFIRM_EMAIL:We sent a confirmation link to $e. Open it, then sign in on this phone '
              'before your guardian key expires.';
        }
        if (res.session == null) {
          return 'CONFIRM_EMAIL:We sent a confirmation link to $e. Open it to activate your account, then sign in.';
        }
        if (!await _loadCloudData(uid)) return 'Account created. Please sign in.';
        await _claimPending(e);
        _notify(uid, NoticeKind.system, 'Welcome to LoopAir',
            'Browse societies, check in to events and keep your attendance slips in one place.');
        final entry = AuditEntry(at: DateTime.now(), actorId: uid, action: '${guardianKey == null ? 'Student' : 'Key holder'} registered: $e');
        audit.insert(0, entry);
        _syncCloud((c) => c.insertAudit(entry));
        notifyListeners();
        return null;
      } on AuthRetryableFetchException {
        return _noConnection;
      } on AuthException catch (err) {
        final m = err.message.toLowerCase();
        if (m.contains('already registered') || m.contains('already exists')) {
          return 'An account with this email already exists';
        }
        if (m.contains('reg_no') || m.contains('duplicate')) {
          return 'This registration number is already linked to an account';
        }
        return err.message;
      } catch (err) {
        return 'Could not create account. Please try again.';
      }
    }

    if (emailTaken(e)) return 'An account with this email already exists';
    if (guardianKey == null && users.any((u) => u.regNo == regNo.trim())) {
      return 'This registration number is already linked to an account';
    }
    final u = AppUser(
      id: newId('u'),
      name: name.trim(),
      email: e,
      passwordHash: await PasswordHasher.hashAsync(password),
      role: UserRole.student,
      regNo: guardianKey == null ? regNo.trim() : null,
      department: department,
    );
    users.add(u);
    _notify(u.id, NoticeKind.system, 'Welcome to LoopAir',
        'Browse societies, check in to events and keep your attendance slips in one place.');
    audit.insert(0, AuditEntry(at: DateTime.now(), actorId: u.id, action: 'Student registered: ${u.email}'));
    _save();
    _startSession(u);
    if (guardianKey != null) await claimGuardianKey(guardianKey);
    return null;
  }

  // ------------------------------------------------------- guardian keys
  static const _badKey = 'This key is wrong, used or expired. Ask for a new one.';

  /// The key that lets someone take a free post in [s]. The society account
  /// sees the one for its focal person; the administrator sees both.
  Future<GuardianKey> guardianKey(Society s, UserRole kind) async {
    _guard(Perm.isAdmin(currentUser) ||
        (kind == UserRole.faculty &&
            currentUser?.role == UserRole.society &&
            currentUser?.societyId == s.id));
    if (isCloud) {
      await _flush(); // the society itself may still be on its way
      return _keyCall(() => _cloud!.guardianKey(s.id, kind));
    }
    final holder = userById(kind == UserRole.faculty ? s.focalFacultyId : s.accountUserId);
    final keys = await _localKeys();
    final slot = '${s.id}|${kind.name}';
    if (holder != null) {
      if (keys.remove(slot) != null) await _saveLocalKeys(keys);
      return GuardianKey(holder: holder.name);
    }
    var k = keys[slot];
    if (k == null || !k.expiresAt!.isAfter(DateTime.now())) {
      const chars = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
      final r = Random.secure();
      k = GuardianKey(
          code: [for (var i = 0; i < 8; i++) chars[r.nextInt(chars.length)]].join(),
          expiresAt: DateTime.now().add(GuardianKey.life));
      keys[slot] = k;
      await _saveLocalKeys(keys);
    }
    return k;
  }

  /// What a key is for, or null when it is wrong, used or expired.
  Future<KeyInfo?> checkGuardianKey(String code) async {
    final c = GuardianKey.clean(code);
    if (c.length != 8) return null;
    if (isCloud) return _keyCall(() => _cloud!.checkGuardianKey(c));
    final hit = await _localKey(c);
    return hit == null ? null : (society: hit.$1.name, role: hit.$2);
  }

  /// Turns the signed-in, unused account into the holder of the key's post.
  Future<void> claimGuardianKey(String code) async {
    final u = currentUser;
    if (u == null) throw PermissionDenied('Sign in first');
    final c = GuardianKey.clean(code);
    if (isCloud) {
      await _keyCall(() => _cloud!.claimGuardianKey(c));
      await _keyCall(() => _loadCloudData(u.id));
      notifyListeners();
      return;
    }
    final fresh = u.role == UserRole.student
        ? !attendance.any((r) => r.userId == u.id)
        : (u.role == UserRole.faculty || u.role == UserRole.society) && societyById(u.societyId) == null;
    if (!fresh) {
      throw PermissionDenied('This account is already in use. Create a new account for the key.');
    }
    final hit = await _localKey(c);
    if (hit == null) throw PermissionDenied(_badKey);
    final (s, role) = hit;
    if (u.role != UserRole.student && u.role != role) {
      throw PermissionDenied(
          'This key is for a ${role == UserRole.faculty ? 'focal person' : 'society'} account, not this one.');
    }
    final keys = await _localKeys()
      ..remove('${s.id}|${role.name}');
    await _saveLocalKeys(keys);
    u
      ..role = role
      ..societyId = s.id;
    await _syncPosts(u);
    audit.insert(
        0,
        AuditEntry(
            at: DateTime.now(),
            actorId: u.id,
            action: '${u.name} became the ${role == UserRole.faculty ? 'focal person' : 'society account'} '
                'of ${s.name} with a guardian key'));
    _save();
    notifyListeners();
  }

  /// A key entered at sign-up, used once the account can sign in.
  Future<void> _claimPending(String email) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_pendingKeyKey);
    if (raw == null) return;
    final j = jsonDecode(raw) as Map<String, dynamic>;
    if (j['email'] != email) return;
    try {
      await claimGuardianKey(j['code'] as String);
      await p.remove(_pendingKeyKey);
    } on PermissionDenied catch (e) {
      // keep it for the next sign-in if only the connection failed
      if (e.message != _noConnection) await p.remove(_pendingKeyKey);
      syncError.value = '${e.message} You can enter a key again under Profile.';
    }
  }

  /// Runs a key request and turns failures into something people can act on.
  Future<T> _keyCall<T>(Future<T> Function() call) async {
    try {
      return await call().timeout(const Duration(seconds: 15));
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw PermissionDenied('Guardian keys are not set up on the server yet. '
            'The administrator has to run 04_guardian_keys.sql.');
      }
      throw PermissionDenied(_friendly(e));
    } catch (e) {
      debugPrint('Guardian key call failed: $e');
      throw PermissionDenied(_noConnection);
    }
  }

  Future<(Society, UserRole)?> _localKey(String code) async {
    for (final e in (await _localKeys()).entries) {
      if (e.value.code != code || !e.value.expiresAt!.isAfter(DateTime.now())) continue;
      final [id, kind] = e.key.split('|');
      final s = societyById(id);
      final role = UserRole.values.byName(kind);
      if (s == null || (role == UserRole.faculty ? s.focalFacultyId : s.accountUserId) != null) return null;
      return (s, role);
    }
    return null;
  }

  Future<Map<String, GuardianKey>> _localKeys() async {
    final raw = (await SharedPreferences.getInstance()).getString(_keysKey);
    if (raw == null) return {};
    return (jsonDecode(raw) as Map<String, dynamic>).map((k, v) =>
        MapEntry(k, GuardianKey(code: v['code'] as String, expiresAt: DateTime.parse(v['until'] as String))));
  }

  Future<void> _saveLocalKeys(Map<String, GuardianKey> keys) async {
    await (await SharedPreferences.getInstance()).setString(
        _keysKey,
        jsonEncode({
          for (final e in keys.entries)
            e.key: {'code': e.value.code, 'until': e.value.expiresAt!.toIso8601String()},
        }));
  }

  /// Your own name and department. Role, email and roll number stay with the admin.
  Future<String?> updateMyProfile({required String name, required String department}) async {
    final u = currentUser;
    if (u == null) return 'Sign in first';
    name = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    department = department.trim();
    if (name.length < 3) return 'Enter your full name';
    if (name == u.name && department == u.department) return null;
    final before = (u.name, u.department);
    u.name = name;
    u.department = department;
    final c = _cloud;
    if (c != null) {
      try {
        await c.updateOwnProfile(u.id, name: name, department: department);
      } catch (e) {
        u.name = before.$1;
        u.department = before.$2;
        notifyListeners();
        return offline ? 'You are offline. Try again when connected.' : 'Could not save your profile. Try again.';
      }
    }
    _commit(null);
    return null;
  }

  Future<String?> changePassword(String current, String next) async {
    final u = currentUser;
    if (u == null) return 'Not signed in';
    if (!PasswordPolicy.ok(next)) return 'New password does not meet the requirements';
    if (current == next) return 'New password must be different';
    if (isCloud) {
      try {
        await SupabaseConfig.client.auth.signInWithPassword(email: u.email, password: current);
      } on AuthRetryableFetchException {
        return _noConnection;
      } on AuthException {
        return 'Current password is incorrect';
      } catch (_) {
        return _noConnection;
      }
      try {
        await SupabaseConfig.client.auth.updateUser(UserAttributes(password: next));
        _commit('Changed own password');
        return null;
      } on AuthException catch (e) {
        return e.message;
      }
    }
    if (!await PasswordHasher.verifyAsync(current, u.passwordHash)) {
      return 'Current password is incorrect';
    }
    u.passwordHash = await PasswordHasher.hashAsync(next);
    _commit('Changed own password');
    return null;
  }

  /// Required by Play Store policy: users can delete their own account.
  Future<String?> deleteOwnAccount(String password) async {
    final u = currentUser;
    if (u == null) return 'Not signed in';
    if (u.role == UserRole.admin) return 'Administrator accounts cannot be self-deleted';
    if (isCloud) {
      final err = await _cloud!.deleteOwnAccount(password);
      if (err != null) return err;
      _outbox.clear(); // nothing left to send for this account
      await logout();
      return null;
    }
    if (!await PasswordHasher.verifyAsync(password, u.passwordHash)) return 'Password is incorrect';
    currentUser = null;
    _deleteUserData(u);
    audit.insert(0, AuditEntry(at: DateTime.now(), actorId: u.id, action: 'Account self-deleted: ${u.email}'));
    SharedPreferences.getInstance().then((p) => p.remove(_sessionKey));
    notifyListeners();
    _save();
    return null;
  }

  Future<void> logout() async {
    if (isCloud) {
      if (_outbox.isNotEmpty) {
        await _flush().timeout(const Duration(seconds: 6), onTimeout: () {});
      }
      currentUser = null;
      await _wipeCloudState();
      notifyListeners();
      try {
        await SupabaseConfig.client.auth.signOut(scope: SignOutScope.local);
      } catch (e) {
        debugPrint('Sign-out call failed: $e');
      }
      return;
    }
    currentUser = null;
    final p = await SharedPreferences.getInstance();
    await p.remove(_sessionKey);
    notifyListeners();
  }

  void _guard(bool allowed) {
    if (!allowed) throw PermissionDenied();
  }

  // ---------------------------------------------------------- notifications
  void _notify(String userId, NoticeKind kind, String title, String body, [String? refId]) {
    final n = AppNotification(
        id: newId('nt'),
        userId: userId,
        kind: kind,
        title: title,
        body: body,
        createdAt: DateTime.now(),
        refId: refId);
    notifications.insert(0, n);
    _syncCloud((c) => c.insertNotification(n));
  }

  List<AppNotification> myNotifications() =>
      notifications.where((n) => n.userId == currentUser?.id).toList();

  int get unreadCount => myNotifications().where((n) => !n.read).length;

  void markAllRead() {
    for (final n in myNotifications()) {
      n.read = true;
    }
    final uid = currentUser?.id;
    if (uid != null) _syncCloud((c) => c.markAllNotificationsRead(uid));
    _commit(null);
  }

  void markRead(AppNotification n) {
    if (n.userId != currentUser?.id || n.read) return;
    n.read = true;
    _syncCloud((c) => c.markNotificationRead(n.id));
    _commit(null);
  }

  void deleteNotification(AppNotification n) {
    if (n.userId != currentUser?.id) return;
    notifications.removeWhere((x) => x.id == n.id);
    _syncCloud((c) => c.deleteNotification(n.id));
    _commit(null);
  }

  void clearNotifications() {
    final uid = currentUser?.id;
    notifications.removeWhere((n) => n.userId == uid);
    if (uid != null) _syncCloud((c) => c.clearNotifications(uid));
    _commit(null);
  }

  // ------------------------------------------------------------- bookmarks
  bool isSaved(CampusEvent e) => currentUser?.savedEventIds.contains(e.id) ?? false;

  /// Toggles a bookmark; returns true when the event is now saved.
  bool toggleSaved(CampusEvent e) {
    final u = currentUser;
    if (u == null) return false;
    final saved = !u.savedEventIds.remove(e.id);
    if (saved) u.savedEventIds.add(e.id);
    _syncCloud((c) => c.updateSavedEvents(u.id, u.savedEventIds));
    _commit(null);
    return saved;
  }

  List<CampusEvent> get myRegistrations {
    final uid = currentUser?.id;
    final now = DateTime.now();
    return events
        .where((e) => e.registeredIds.contains(uid) && e.status == EventStatus.published && !e.isPast(now))
        .toList()
      ..sort((a, b) => a.startAt.compareTo(b.startAt));
  }

  // --------------------------------------------------------------- lookups
  final _users = _Index<AppUser>((u) => u.id);
  final _societies = _Index<Society>((s) => s.id);
  final _events = _Index<CampusEvent>((e) => e.id);

  AppUser? userById(String? id) => _users.find(users, id);
  Society? societyById(String? id) => _societies.find(societies, id);
  CampusEvent? eventById(String? id) => _events.find(events, id);
  AttendanceRecord? recordById(String id) => attendance.where((r) => r.id == id).firstOrNull;

  List<Society> get activeSocieties =>
      societies.where((s) => s.status == SocietyStatus.active).toList()
        ..sort((a, b) => a.shortName.compareTo(b.shortName));

  /// Published events this user may see. A society's meetings are for its
  /// members, so other students do not see them.
  List<CampusEvent> get visibleEvents {
    final u = currentUser;
    return events.where((e) => e.status == EventStatus.published && canSeeEvent(e, u)).toList()
      ..sort((a, b) => a.startAt.compareTo(b.startAt));
  }

  bool canSeeEvent(CampusEvent e, AppUser? u) {
    if (!e.isMeeting || u == null || u.role != UserRole.student) return true;
    return isMember(e.societyId, u.id) || e.registeredIds.contains(u.id) || recordFor(e.id, u.id) != null;
  }

  bool isMember(String societyId, String uid) => societyById(societyId)?.memberIds.contains(uid) ?? false;

  List<CampusEvent> eventsForSociety(String sid) =>
      events.where((e) => e.societyId == sid).toList()..sort((a, b) => b.startAt.compareTo(a.startAt));

  List<AttendanceRecord> recordsForEvent(String eid) =>
      attendance.where((r) => r.eventId == eid).toList()..sort((a, b) => b.checkInAt.compareTo(a.checkInAt));

  List<AttendanceRecord> recordsForUser(String uid) =>
      attendance.where((r) => r.userId == uid).toList()..sort((a, b) => b.checkInAt.compareTo(a.checkInAt));

  AttendanceRecord? recordFor(String eventId, String userId) =>
      attendance.where((r) => r.eventId == eventId && r.userId == userId).firstOrNull;

  /// The student's currently-open check-in, if any (drives the "Leave" banner).
  AttendanceRecord? openRecordFor(String uid) {
    final now = DateTime.now();
    return attendance.where((r) {
      if (r.userId != uid || !r.isOpen) return false;
      final e = eventById(r.eventId);
      return e != null && e.mode == AttendanceMode.checkInOut && !e.isPast(now);
    }).firstOrNull;
  }

  List<Announcement> announcementsFor(AppUser u) {
    final mine = societies.where((s) => s.memberIds.contains(u.id)).map((s) => s.id).toSet();
    if (u.societyId != null) mine.add(u.societyId!);
    bool sees(Announcement a) {
      if (u.role == UserRole.admin || a.societyId == null || mine.contains(a.societyId)) return true;
      final e = eventById(a.eventId);
      if (e == null) return false;
      // news about a public seminar is for the whole campus; a meeting's
      // updates only for the people going
      return (!e.isMeeting && e.status == EventStatus.published) || e.registeredIds.contains(u.id);
    }
    final list = announcements.where(sees).toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return b.createdAt.compareTo(a.createdAt);
      });
    return list;
  }

  double? averageRating(String eventId) {
    final f = feedback.where((x) => x.eventId == eventId).toList();
    if (f.isEmpty) return null;
    return f.map((e) => e.rating).reduce((a, b) => a + b) / f.length;
  }

  /// Co-curricular hours: sum of verified/recorded attendance durations.
  Duration activityHours(String uid) {
    var total = Duration.zero;
    for (final r in recordsForUser(uid)) {
      if (r.status == AttendanceStatus.rejected) continue;
      if (r.duration != null) {
        total += r.duration!;
      } else if (r.status == AttendanceStatus.verified) {
        final e = eventById(r.eventId);
        if (e != null) total += e.endAt.difference(e.startAt);
      }
    }
    return total;
  }

  // ------------------------------------------------------------ attendance
  List<String> _locationFlags(CampusEvent e, GeoStamp loc, String? locError) {
    if (!loc.known) return ['No location'];
    if (loc.mocked) return ['Fake GPS app detected'];
    final d = LocationService.distance(loc.lat!, loc.lng!, e.lat, e.lng);
    if (d > e.radiusMeters) {
      final txt = d >= 1000 ? '${(d / 1000).toStringAsFixed(1)} km' : '${d.round()} m';
      return ['Outside venue ($txt away)'];
    }
    return [];
  }

  ActionResult checkIn(CampusEvent e, CheckMethod method, GeoStamp loc,
      {String? locError, String? token, DateTime? at}) {
    final u = currentUser!;
    e = eventById(e.id) ?? e; // a refresh may have replaced it meanwhile
    if (!Perm.checkIn(u)) return const ActionResult(false, 'Only student accounts can check in');
    // The moment of the tap or scan: finding the location can outlast the code.
    final now = at ?? Clock.now();
    if (e.status != EventStatus.published) return const ActionResult(false, 'This event was cancelled');
    if (!e.checkInOpen) return const ActionResult(false, 'Check-in has not been opened by the organiser yet');
    if (!e.isLive(now)) return const ActionResult(false, 'Check-in is only available during the event window');
    final needsToken = method == CheckMethod.qr || method == CheckMethod.code;
    // No secret on this phone: the database checks the code when it is saved.
    final serverChecks = isCloud && e.secret.isEmpty;
    if (needsToken && (token == null || (!serverChecks && !CheckInToken.valid(e, token, now)))) {
      return const ActionResult(false, 'This code has expired. Scan the current QR on the screen.');
    }
    if (e.isMeeting && !isMember(e.societyId, u.id)) {
      return const ActionResult(false, 'Only members of this society can mark this meeting. Join the society first.');
    }
    if (method == CheckMethod.marked && !e.isMeeting) {
      return const ActionResult(false, 'Use the QR or Check in button for this event');
    }
    final elsewhere = openRecordFor(u.id);
    if (elsewhere != null && elsewhere.eventId != e.id) {
      return ActionResult(false,
          'You are still checked in to ${eventById(elsewhere.eventId)?.title}. Tap Leave there first.');
    }
    final existing = recordFor(e.id, u.id);
    if (existing != null) {
      if (existing.isOpen) return ActionResult(false, 'You are already checked in', existing);
      return ActionResult(false, 'You have already checked in and left this event', existing);
    }
    final flags = _locationFlags(e, loc, locError);
    // A rotating-code check-in proves presence at the gate. An in-app tap
    // without a good location fix does not, so it waits for a human.
    final trusted = needsToken || flags.isEmpty;
    final r = AttendanceRecord(
      id: newId('a'),
      eventId: e.id,
      userId: u.id,
      checkInAt: now,
      checkInLoc: loc,
      checkInMethod: method,
      status: e.isMeeting || !trusted ? AttendanceStatus.pending : AttendanceStatus.recorded,
      flags: flags,
    );
    attendance.add(r);
    _syncCloud((c) => c.insertAttendance(r, token: needsToken && serverChecks ? token : null));
    if (!e.registeredIds.contains(u.id)) {
      e.registeredIds.add(u.id);
      _syncCloud((c) => c.addRegistration(e.id, u.id));
    }
    _commit(null);
    return ActionResult(
        true,
        e.isMeeting
            ? 'Marked present. Waiting for faculty verification.'
            : trusted
                ? 'Checked in at ${_hm(now)}. Remember to tap Leave when you go.'
                : 'Checked in at ${_hm(now)}. Your location could not confirm you are at the venue, '
                    'so the organiser will verify it. Scanning the gate QR avoids this.',
        r);
  }

  ActionResult checkOut(AttendanceRecord r, GeoStamp loc, {String? locError}) {
    r = recordById(r.id) ?? r;
    if (r.userId != currentUser?.id) return const ActionResult(false, 'This is not your record');
    if (!r.isOpen) return const ActionResult(false, 'Already checked out');
    final e = eventById(r.eventId);
    if (e == null) return const ActionResult(false, 'This event was removed by the organiser');
    final now = Clock.now();
    r.checkOutAt = now;
    r.checkOutLoc = loc;
    final outFlags = _locationFlags(e, loc, locError).map((f) => '$f at leave');
    r.flags.addAll(outFlags);
    final stayed = now.difference(r.checkInAt);
    final planned = e.endAt.difference(e.startAt);
    if (stayed < planned * 0.5 && now.isBefore(e.endAt)) {
      r.flags.add('Left early (${stayed.inMinutes < 1 ? '< 1' : stayed.inMinutes} min)');
    }
    _syncCloud((c) => c.updateAttendance(r));
    _commit(null);
    return ActionResult(true, 'Left at ${_hm(now)} · stayed ${stayed.inMinutes < 1 ? 'under a minute' : _dur(stayed)}', r);
  }

  void review(AttendanceRecord r, bool approve, {String? note}) {
    r = recordById(r.id) ?? r;
    final event = eventById(r.eventId);
    if (event == null) throw PermissionDenied('This event was removed');
    _guard(Perm.verifyAttendance(currentUser, event));
    r.status = approve ? AttendanceStatus.verified : AttendanceStatus.rejected;
    r.reviewedBy = currentUser?.id;
    r.reviewedAt = DateTime.now();
    r.note = note;
    _syncCloud((c) => c.updateAttendance(r));
    final u = userById(r.userId);
    _notify(
        r.userId,
        NoticeKind.attendance,
        approve ? 'Attendance verified' : 'Attendance not accepted',
        '${currentUser?.name} ${approve ? 'verified' : 'rejected'} your attendance for '
            '${eventById(r.eventId)?.title}${note != null && note.isNotEmpty ? ': $note' : '.'}',
        r.id);
    _commit('${approve ? 'Verified' : 'Rejected'} attendance of ${u?.name ?? r.userId} '
        'for ${eventById(r.eventId)?.title ?? r.eventId}');
  }

  void addManualAttendance(CampusEvent e, AppUser student) {
    _guard(Perm.verifyAttendance(currentUser, e));
    if (recordFor(e.id, student.id) != null) return;
    final r = AttendanceRecord(
      id: newId('a'),
      eventId: e.id,
      userId: student.id,
      checkInAt: e.startAt,
      checkInLoc: const GeoStamp(),
      checkInMethod: CheckMethod.manual,
      checkOutAt: e.endAt,
      checkOutLoc: const GeoStamp(),
      status: AttendanceStatus.verified,
      reviewedBy: currentUser?.id,
      reviewedAt: DateTime.now(),
      note: 'Added manually',
    );
    attendance.add(r);
    _syncCloud((c) => c.insertAttendance(r));
    _commit('Manually added ${student.name} to ${e.title}');
  }

  void updateRecord(AttendanceRecord r) {
    _guard(Perm.isAdmin(currentUser));
    if (r.checkOutAt != null && r.checkOutAt!.isBefore(r.checkInAt)) {
      throw PermissionDenied('Leaving time cannot be before arrival');
    }
    final i = attendance.indexWhere((x) => x.id == r.id);
    if (i != -1) attendance[i] = r;
    _syncCloud((c) => c.updateAttendance(r));
    _commit('Edited attendance record ${r.id}');
  }

  void deleteRecord(AttendanceRecord r) {
    _guard(Perm.isAdmin(currentUser));
    attendance.removeWhere((x) => x.id == r.id);
    _syncCloud((c) => c.deleteAttendance(r.id));
    _commit('Deleted attendance record of ${userById(r.userId)?.name} for ${eventById(r.eventId)?.title}');
  }

  void clearFlags(AttendanceRecord r) {
    r = recordById(r.id) ?? r;
    _guard(Perm.isAdmin(currentUser));
    r.flags.clear();
    _syncCloud((c) => c.updateAttendance(r));
    _commit('Cleared flags on record ${r.id}');
  }

  /// Instructor-facing lookup: is this slip code genuine?
  AttendanceRecord? findBySlip(String code) {
    final c = code.trim().toUpperCase().replaceAll(' ', '');
    return attendance.where((r) => r.slipCode == c).firstOrNull;
  }

  /// Async slip verification that checks cloud Postgres RPC when connected.
  Future<SlipVerification?> lookupSlip(String code) async {
    final local = findBySlip(code);
    if (local != null) {
      final e = eventById(local.eventId);
      final u = userById(local.userId);
      if (e != null && u != null) {
        return SlipVerification(
          record: local,
          studentName: u.name,
          studentRegNo: u.regNo,
          eventTitle: e.title,
          eventStartAt: e.startAt,
          eventEndAt: e.endAt,
        );
      }
    }
    if (isCloud) {
      // Errors reach the caller: "could not check" must not look like "fake".
      return _cloud!.verifySlip(code).timeout(const Duration(seconds: 15));
    }
    return null;
  }

  /// Integrity issues the admin should look at.
  List<Anomaly> get anomalies {
    final now = DateTime.now();
    final out = <Anomaly>[];
    for (final r in attendance) {
      final e = eventById(r.eventId);
      final u = userById(r.userId);
      if (e == null || u == null) {
        out.add(Anomaly('Orphaned record', 'Record ${r.id} points to a deleted user or event', 'high', r));
        continue;
      }
      // the focal person already looked at it and decided
      if (r.status == AttendanceStatus.verified || r.status == AttendanceStatus.rejected) continue;
      for (final f in r.flags) {
        final sev = f.contains('Outside') ? 'high' : 'medium';
        out.add(Anomaly(f, '${u.name} · ${e.title}', sev, r));
      }
      if (r.isOpen && e.mode == AttendanceMode.checkInOut && e.isPast(now) && !r.flags.any((f) => f.contains('No check-out'))) {
        out.add(Anomaly('No check-out recorded', '${u.name} · ${e.title}', 'medium', r));
      }
      if (r.status == AttendanceStatus.pending && e.isPast(now)) {
        out.add(Anomaly('Unverified after event ended', '${u.name} · ${e.title}', 'low', r));
      }
    }
    // Same student checked in to two overlapping events
    final byUser = <String, List<AttendanceRecord>>{};
    for (final r in attendance.where((r) => r.status != AttendanceStatus.rejected)) {
      byUser.putIfAbsent(r.userId, () => []).add(r);
    }
    byUser.forEach((uid, list) {
      for (var i = 0; i < list.length; i++) {
        for (var j = i + 1; j < list.length; j++) {
          final a = eventById(list[i].eventId), b = eventById(list[j].eventId);
          if (a == null || b == null) continue;
          if (a.startAt.isBefore(b.endAt) && b.startAt.isBefore(a.endAt)) {
            out.add(Anomaly('Present at two events at once',
                '${userById(uid)?.name}: ${a.title} and ${b.title}', 'high', list[j]));
          }
        }
      }
    });
    for (final s in societies) {
      if (s.status == SocietyStatus.active && s.focalFacultyId == null) {
        out.add(Anomaly('Society without a faculty focal person',
            '${s.shortName} cannot have meetings verified', 'low'));
      }
    }
    const rank = {'high': 0, 'medium': 1, 'low': 2};
    out.sort((a, b) => rank[a.severity]!.compareTo(rank[b.severity]!));
    return out;
  }

  // --------------------------------------------------------------- events
  /// Other published events sharing the venue and overlapping in time.
  List<CampusEvent> clashesFor(String venue, DateTime start, DateTime end, {String? ignoreId}) =>
      events
          .where((e) =>
              e.id != ignoreId &&
              e.status == EventStatus.published &&
              e.venue == venue &&
              e.startAt.isBefore(end) &&
              start.isBefore(e.endAt))
          .toList();

  void saveEvent(CampusEvent e) {
    _guard(Perm.manageSociety(currentUser, e.societyId));
    if (!e.endAt.isAfter(e.startAt)) throw PermissionDenied('The event must end after it starts');
    final i = events.indexWhere((x) => x.id == e.id);
    if (i == -1 && e.endAt.isBefore(DateTime.now())) {
      throw PermissionDenied('This time has already passed. Pick a time that is still to come.');
    }
    final seats = i == -1 ? 0 : events[i].registeredIds.length;
    if (e.capacity > 0 && e.capacity < seats) {
      throw PermissionDenied('$seats students are already registered, so the capacity cannot be below $seats');
    }
    if (i == -1) {
      events.add(e);
      _syncCloud((c) => c.upsertEvent(e));
      final s = societyById(e.societyId);
      for (final m in s?.memberIds ?? const <String>[]) {
        _notify(m, NoticeKind.event, 'New from ${s!.shortName}',
            '${e.title} · ${e.venue}', e.id);
      }
      _commit('Created event "${e.title}"');
    } else {
      final old = events[i];
      final moved = old.startAt != e.startAt || old.endAt != e.endAt || old.venue != e.venue;
      events[i] = e;
      _syncCloud((c) => c.upsertEvent(e));
      if (moved && e.status == EventStatus.published) {
        final when = DateFormat('EEE d MMM, h:mm a').format(e.startAt);
        for (final uid in e.registeredIds) {
          _notify(uid, NoticeKind.event, 'Event changed', '${e.title} is now $when at ${e.venue}.', e.id);
        }
      }
      _commit('Updated event "${e.title}"');
    }
  }

  void setCheckInOpen(CampusEvent e, bool open) {
    e = eventById(e.id) ?? e;
    _guard(Perm.manageSociety(currentUser, e.societyId));
    e.checkInOpen = open;
    _syncCloud((c) => c.setCheckInOpen(e.id, open));
    _commit('${open ? 'Opened' : 'Closed'} check-in for "${e.title}"');
  }

  void cancelEvent(CampusEvent e) {
    e = eventById(e.id) ?? e;
    _guard(Perm.manageSociety(currentUser, e.societyId));
    for (final uid in e.registeredIds) {
      _notify(uid, NoticeKind.event, 'Event cancelled', '${e.title} has been cancelled.', e.id);
    }
    e.status = EventStatus.cancelled;
    e.checkInOpen = false;
    _syncCloud((c) => c.cancelEvent(e.id));
    _commit('Cancelled event "${e.title}"');
  }

  void deleteEvent(CampusEvent e) {
    _guard(Perm.isAdmin(currentUser) || Perm.manageSociety(currentUser, e.societyId));
    events.removeWhere((x) => x.id == e.id);
    attendance.removeWhere((r) => r.eventId == e.id);
    feedback.removeWhere((f) => f.eventId == e.id);
    _syncCloud((c) => c.deleteEvent(e.id));
    _commit('Deleted event "${e.title}" and its records');
  }

  /// Returns an error message, or null on success.
  String? toggleRegistration(CampusEvent e) {
    e = eventById(e.id) ?? e;
    final uid = currentUser!.id;
    if (e.registeredIds.contains(uid)) {
      e.registeredIds.remove(uid);
      _syncCloud((c) => c.removeRegistration(e.id, uid));
    } else {
      if (e.status == EventStatus.cancelled) return 'This event was cancelled';
      if (e.isPast(DateTime.now())) return 'This event has already ended';
      if (e.isMeeting && !isMember(e.societyId, uid)) return 'This meeting is for members of the society. Join it first.';
      if (e.capacity > 0 && e.registeredIds.length >= e.capacity) {
        return 'This event is full (${e.capacity} seats)';
      }
      e.registeredIds.add(uid);
      _syncCloud((c) => c.addRegistration(e.id, uid));
    }
    _commit(null);
    return null;
  }

  void submitFeedback(CampusEvent e, int rating, String comment) {
    final uid = currentUser!.id;
    if (recordFor(e.id, uid) == null) {
      throw PermissionDenied('Only people who attended can rate this event');
    }
    feedback.removeWhere((f) => f.eventId == e.id && f.userId == uid);
    final fb = EventFeedback(
        id: newId('fb'),
        eventId: e.id,
        userId: uid,
        rating: rating,
        comment: comment,
        createdAt: DateTime.now());
    feedback.add(fb);
    _syncCloud((c) => c.upsertFeedback(fb));
    _commit(null);
  }

  EventFeedback? myFeedback(String eventId) =>
      feedback.where((f) => f.eventId == eventId && f.userId == currentUser?.id).firstOrNull;

  // ------------------------------------------------------------ societies
  /// Asks to join. The student is not a member until the society account accepts.
  void requestJoin(Society s) {
    s = societyById(s.id) ?? s;
    final u = currentUser!;
    if (u.role != UserRole.student) throw PermissionDenied('Only students can join a society');
    if (s.status != SocietyStatus.active) throw PermissionDenied('${s.shortName} is not taking members right now');
    if (s.memberIds.contains(u.id) || s.pendingMemberIds.contains(u.id)) return;
    s.pendingMemberIds.add(u.id);
    _syncCloud((c) => c.requestJoinSociety(s.id, u.id));
    // Tell whoever can accept: the society account, else the admins. On the
    // server a trigger sends this (students may not notify others).
    final List<String> deciders;
    if (isCloud) {
      deciders = const [];
    } else if (s.accountUserId != null && userById(s.accountUserId)?.active == true) {
      deciders = [s.accountUserId!];
    } else {
      deciders = users.where((x) => x.role == UserRole.admin && x.active).map((x) => x.id).toList();
    }
    for (final id in deciders) {
      _notify(id, NoticeKind.membership, 'New join request', '${u.name} wants to join ${s.shortName}.', s.id);
    }
    _commit(null);
  }

  void leaveSociety(Society s) {
    s = societyById(s.id) ?? s;
    final uid = currentUser!.id;
    s.memberIds.remove(uid);
    s.pendingMemberIds.remove(uid);
    _syncCloud((c) => c.removeSocietyMember(s.id, uid));
    _commit(null);
  }

  void decideMember(Society s, String uid, bool accept) {
    s = societyById(s.id) ?? s;
    _guard(Perm.decideMembers(currentUser, s.id));
    if (!s.pendingMemberIds.contains(uid) && !s.memberIds.contains(uid)) {
      throw PermissionDenied('This request was withdrawn');
    }
    _notify(uid, NoticeKind.membership, accept ? 'Welcome to ${s.shortName}' : 'Membership request declined',
        accept
            ? 'Your request to join ${s.name} was accepted.'
            : '${s.shortName} could not accept your request right now.',
        s.id);
    s.pendingMemberIds.remove(uid);
    if (accept && !s.memberIds.contains(uid)) {
      s.memberIds.add(uid);
      _syncCloud((c) => c.approveSocietyMember(s.id, uid));
    } else if (!accept) {
      _syncCloud((c) => c.removeSocietyMember(s.id, uid));
    }
    _commit('${accept ? 'Accepted' : 'Declined'} ${userById(uid)?.name} for ${s.shortName}');
  }

  void removeMember(Society s, String uid) {
    s = societyById(s.id) ?? s;
    _guard(Perm.manageSociety(currentUser, s.id));
    s.memberIds.remove(uid);
    _syncCloud((c) => c.removeSocietyMember(s.id, uid));
    _commit('Removed ${userById(uid)?.name} from ${s.shortName}');
  }

  void saveSociety(Society s) {
    _guard(Perm.isAdmin(currentUser) || Perm.manageSociety(currentUser, s.id));
    final i = societies.indexWhere((x) => x.id == s.id);
    if (i == -1) {
      societies.add(s);
      _syncCloud((c) => c.upsertSociety(s));
      _commit('Created society ${s.shortName}');
    } else {
      societies[i] = s;
      _syncCloud((c) => c.upsertSociety(s));
      _commit('Updated society ${s.shortName}');
    }
  }

  /// Saves a society and gives its focal person and society account the rights
  /// that go with it. Whoever held the post before loses them.
  Future<void> saveSocietyWithPeople(Society s) async {
    _guard(Perm.isAdmin(currentUser));
    final old = societyById(s.id);
    final before = {old?.focalFacultyId, old?.accountUserId};
    final now = {s.focalFacultyId, s.accountUserId};
    for (final other in societies.toList()) {
      if (other.id != s.id) _clearPosts(other, now);
    }
    saveSociety(s);
    // The account is linked by id, so the server has to know the society first.
    if (isCloud) await _flush();
    for (final id in now) {
      final u = userById(id);
      if (u != null) await _linkUser(u, s.id);
    }
    for (final id in before.difference(now)) {
      final u = userById(id);
      if (u != null && u.societyId == s.id) await _linkUser(u, null);
    }
    _commit(null);
  }

  /// Takes these people off the posts they hold in [s].
  void _clearPosts(Society s, Set<String?> ids) {
    var changed = false;
    if (s.focalFacultyId != null && ids.contains(s.focalFacultyId)) {
      s.focalFacultyId = null;
      changed = true;
    }
    if (s.accountUserId != null && ids.contains(s.accountUserId)) {
      s.accountUserId = null;
      changed = true;
    }
    if (changed) _syncCloud((c) => c.upsertSociety(s));
  }

  Future<void> _linkUser(AppUser u, String? societyId) async {
    if (u.societyId == societyId) return;
    if (isCloud) {
      await _cloud!.adminUpdateUser(AppUser(
        id: u.id,
        name: u.name,
        email: u.email,
        passwordHash: u.passwordHash,
        role: u.role,
        regNo: u.regNo,
        department: u.department,
        societyId: societyId,
        active: u.active,
        createdAt: u.createdAt,
        savedEventIds: u.savedEventIds,
      ));
    }
    (userById(u.id) ?? u).societyId = societyId;
  }

  /// After an account changed: its society points back at it, no other does.
  Future<void> _syncPosts(AppUser u) async {
    final holds = u.role == UserRole.faculty || u.role == UserRole.society;
    for (final s in societies.toList()) {
      final here = holds && u.societyId == s.id;
      if (!here) {
        _clearPosts(s, {u.id});
        continue;
      }
      final faculty = u.role == UserRole.faculty;
      final previous = faculty ? s.focalFacultyId : s.accountUserId;
      if (previous == u.id) continue;
      _clearPosts(s, {u.id});
      faculty ? s.focalFacultyId = u.id : s.accountUserId = u.id;
      _syncCloud((c) => c.upsertSociety(s));
      final p = userById(previous);
      if (p != null && p.societyId == s.id) await _linkUser(p, null);
    }
    _commit(null);
  }

  void setSocietyStatus(Society s, SocietyStatus st) {
    s = societyById(s.id) ?? s;
    _guard(Perm.isAdmin(currentUser));
    s.status = st;
    _syncCloud((c) => c.setSocietyStatus(s.id, st));
    _commit('${st == SocietyStatus.active ? 'Reactivated' : 'Suspended'} ${s.shortName}');
  }

  void deleteSociety(Society s) {
    _guard(Perm.isAdmin(currentUser));
    final evIds = events.where((e) => e.societyId == s.id).map((e) => e.id).toSet();
    events.removeWhere((e) => evIds.contains(e.id));
    attendance.removeWhere((r) => evIds.contains(r.eventId));
    announcements.removeWhere((a) => a.societyId == s.id);
    for (final u in users) {
      if (u.societyId == s.id) u.societyId = null;
    }
    societies.removeWhere((x) => x.id == s.id);
    _syncCloud((c) => c.deleteSociety(s.id));
    _commit('Deleted society ${s.shortName} with ${evIds.length} events');
  }

  // ------------------------------------------------------------- requests
  void submitRequest(SocietyRequest r) {
    requests.add(r);
    _syncCloud((c) => c.insertRequest(r));
    _commit(null);
  }

  void decideRequest(SocietyRequest r, bool approve, {String? note, bool publish = true}) {
    _guard(Perm.isAdmin(currentUser));
    r = requests.where((x) => x.id == r.id).firstOrNull ?? r;
    if (r.status != RequestStatus.pending) {
      throw PermissionDenied('This request was already decided');
    }
    _notify(
        r.submittedBy,
        NoticeKind.society,
        approve ? 'Society approved' : 'Society request not approved',
        approve
            ? '${r.name} was approved${publish ? ' and is now listed' : ''}.'
            : '${r.name}: ${note?.isNotEmpty == true ? note : 'see the Office of Student Affairs for details.'}',
        r.id);
    r.status = approve ? RequestStatus.approved : RequestStatus.rejected;
    r.adminNote = note;
    r.publishOnApproval = publish;
    _syncCloud((c) => c.updateRequest(r));
    if (approve) {
      const palette = [0xFF35577D, 0xFF5B4A8B, 0xFF2F6B4F, 0xFF8A4B2A, 0xFF4A5568, 0xFF6B3A5B];
      final s = Society(
        id: newId('s'),
        name: r.name,
        shortName: r.shortName,
        category: r.category,
        description: '${r.mission}\n\n${r.activities}',
        colorValue: palette[societies.length % palette.length],
        foundedYear: DateTime.now().year,
        contactEmail: r.contactEmail,
        status: publish ? SocietyStatus.active : SocietyStatus.suspended,
        memberIds: [r.submittedBy],
      );
      societies.add(s);
      _syncCloud((c) => c.upsertSociety(s));
      _syncCloud((c) => c.addSocietyMember(s.id, r.submittedBy));
    }
    _commit('${approve ? 'Approved' : 'Rejected'} society request "${r.name}"'
        '${approve ? (publish ? ' and published it' : ' (kept unpublished)') : ''}');
  }

  void deleteRequest(SocietyRequest r) {
    _guard(Perm.isAdmin(currentUser));
    requests.removeWhere((x) => x.id == r.id);
    _syncCloud((c) => c.deleteRequest(r.id));
    _commit('Deleted society request "${r.name}"');
  }

  // ---------------------------------------------------------------- users
  /// Admin create/update. [newPassword] is hashed; null keeps the current hash.
  Future<void> saveUser(AppUser u, {String? newPassword}) async {
    _guard(Perm.isAdmin(currentUser));
    // a society created a moment ago has to exist before an account points at it
    if (isCloud) await _flush();
    final i = users.indexWhere((x) => x.id == u.id);
    if (isCloud) {
      if (i == -1) {
        final newId = await _cloud!.adminCreateUser(u, newPassword ?? '');
        u.id = newId;
        users.add(u);
        _commit('Created ${u.role.label.toLowerCase()} ${u.name}');
      } else {
        await _cloud!.adminUpdateUser(u, newPassword: newPassword);
        // the list may have been refreshed while we waited
        final at = users.indexWhere((x) => x.id == u.id);
        at == -1 ? users.add(u) : users[at] = u;
        _commit('Updated user ${u.name}${newPassword != null && newPassword.isNotEmpty ? ' (password reset)' : ''}');
      }
      await _syncPosts(u);
      return;
    }
    if (newPassword != null && newPassword.isNotEmpty) {
      u.passwordHash = PasswordHasher.hash(newPassword);
    }
    if (i == -1) {
      users.add(u);
      _commit('Created ${u.role.label.toLowerCase()} ${u.name}');
    } else {
      users[i] = u;
      _commit('Updated user ${u.name}${newPassword != null && newPassword.isNotEmpty ? ' (password reset)' : ''}');
    }
    await _syncPosts(u);
  }

  Future<void> setUserActive(AppUser u, bool active) async {
    _guard(Perm.isAdmin(currentUser));
    if (u.id == currentUser?.id) throw PermissionDenied('You cannot deactivate your own account');
    if (isCloud) {
      final updated = AppUser(
        id: u.id,
        name: u.name,
        email: u.email,
        passwordHash: u.passwordHash,
        role: u.role,
        regNo: u.regNo,
        department: u.department,
        societyId: u.societyId,
        active: active,
        createdAt: u.createdAt,
        savedEventIds: u.savedEventIds,
      );
      await _cloud!.adminUpdateUser(updated);
    }
    u.active = active;
    _commit('${active ? 'Activated' : 'Deactivated'} ${u.name}');
  }

  Future<void> deleteUser(AppUser u) {
    _guard(Perm.isAdmin(currentUser));
    if (u.id == currentUser?.id) throw PermissionDenied('You cannot delete your own account here');
    return _deleteUserImpl(u);
  }

  Future<void> _deleteUserImpl(AppUser u) async {
    if (isCloud) {
      await _cloud!.adminDeleteUser(u.id);
    }
    _deleteUserData(u);
    _commit('Deleted user ${u.name}');
  }

  void _deleteUserData(AppUser u) {
    users.removeWhere((x) => x.id == u.id);
    attendance.removeWhere((r) => r.userId == u.id);
    feedback.removeWhere((f) => f.userId == u.id);
    notifications.removeWhere((n) => n.userId == u.id);
    lostItems.removeWhere((l) => l.postedBy == u.id);
    for (final s in societies) {
      s.memberIds.remove(u.id);
      s.pendingMemberIds.remove(u.id);
      if (s.focalFacultyId == u.id) s.focalFacultyId = null;
      if (s.accountUserId == u.id) s.accountUserId = null;
    }
    for (final e in events) {
      e.registeredIds.remove(u.id);
    }
  }

  // ------------------------------------------------- official societies
  List<CatalogSociety> get missingCatalogSocieties => societyCatalog
      .where((c) => !societies.any((s) => c.matches(s.name, s.shortName)))
      .toList();

  List<Society> get societiesWithoutAccount => societies
      .where((s) =>
          s.accountUserId == null && !users.any((u) => u.role == UserRole.society && u.societyId == s.id))
      .toList()
    ..sort((a, b) => a.name.compareTo(b.name));

  /// A free login name for a society's account, like robotics.society@au.edu.pk.
  /// [from] skips numbers that turned out to be taken on the server.
  String suggestSocietyEmail(Society s, {int from = 1}) {
    var slug = s.shortName.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp('[^a-z0-9]'), '');
    if (slug.isEmpty) slug = 'au';
    for (var n = from;; n++) {
      final e = '$slug${n == 1 ? '' : n}.society@au.edu.pk';
      if (!emailTaken(e)) return e;
    }
  }

  /// Adds every official society that is not there yet. Returns how many.
  static const _catalogColors = [
    0xFF1B6FB5, 0xFF1E8E3E, 0xFF0F6B5C, 0xFF7A2E2E, 0xFF3F3D56, 0xFFB45309, 0xFF4C5B8C, 0xFF9F1239,
  ];

  Society _fromCatalog(CatalogSociety c, int i, [String? id]) {
    final s = Society(
      id: id ?? newId('s'),
      name: c.name,
      shortName: c.shortName,
      category: c.category,
      description: c.description,
      colorValue: _catalogColors[i % _catalogColors.length],
      foundedYear: DateTime.now().year,
      contactEmail: '',
    );
    s.contactEmail = suggestSocietyEmail(s);
    return s;
  }

  Future<int> addCatalogSocieties() async {
    _guard(Perm.isAdmin(currentUser));
    final missing = missingCatalogSocieties;
    syncError.value = null;
    for (final (i, c) in missing.indexed) {
      final s = _fromCatalog(c, i);
      societies.add(s);
      _syncCloud((cloud) => cloud.upsertSociety(s));
    }
    _commit('Added ${missing.length} official societies');
    await _confirmSent();
    return missing.length;
  }

  /// Makes an account for each society that has none, one after another, so a
  /// lost connection only stops the rest.
  Future<void> createSocietyLogins(
      {required void Function(NewLogin login, int done, int total) onEach}) async {
    _guard(Perm.isAdmin(currentUser));
    await _confirmSent(); // accounts point at societies the server must know
    final todo = societiesWithoutAccount;
    for (final (i, s) in todo.indexed) {
      final password = PasswordPolicy.suggest();
      for (var attempt = 1;; attempt++) {
        final u = AppUser(
          id: newId('u'),
          name: s.name,
          email: suggestSocietyEmail(s, from: attempt),
          passwordHash: '',
          role: UserRole.society,
          department: '',
          societyId: s.id,
        );
        try {
          await saveUser(u, newPassword: password);
        } catch (e) {
          // Made earlier, but the reply never arrived: nobody knows that
          // password, so use the next free name.
          final taken = e.toString().toLowerCase().contains(RegExp('already|exists|duplicate'));
          if (taken && attempt < 4) continue;
          rethrow;
        }
        onEach((society: s.name, email: u.email, password: password), i + 1, todo.length);
        break;
      }
    }
    await _confirmSent();
  }

  /// Waits until the server has every change, or says why it does not.
  Future<void> _confirmSent() async {
    if (!isCloud) return;
    await _flush();
    final refused = syncError.value;
    if (refused != null) throw PermissionDenied(refused);
    if (pendingWrites > 0) throw PermissionDenied(_noConnection);
  }

  /// Active societies nobody can verify meetings for yet.
  List<Society> get societiesWithoutFocal =>
      societies.where((s) => s.status == SocietyStatus.active && s.focalFacultyId == null).toList();

  bool emailTaken(String email, {String? exceptId}) =>
      users.any((u) => u.email.toLowerCase() == email.toLowerCase() && u.id != exceptId);

  // ----------------------------------------------------------- lost/found
  void saveLostItem(LostItem i) {
    _guard(Perm.editLost(currentUser, i));
    final idx = lostItems.indexWhere((x) => x.id == i.id);
    if (idx == -1) {
      lostItems.add(i);
    } else {
      lostItems[idx] = i;
    }
    _syncCloud((c) => c.upsertLostItem(i));
    _commit(currentUser?.role == UserRole.admin ? 'Saved lost & found post "${i.title}"' : null);
  }

  void setLostStatus(LostItem i, LostStatus s) {
    _guard(Perm.editLost(currentUser, i));
    i = lostItems.where((x) => x.id == i.id).firstOrNull ?? i;
    i.status = s;
    _syncCloud((c) => c.setLostStatus(i.id, s));
    _commit(null);
  }

  void deleteLostItem(LostItem i) {
    _guard(Perm.editLost(currentUser, i));
    lostItems.removeWhere((x) => x.id == i.id);
    _syncCloud((c) => c.deleteLostItem(i.id));
    _commit('Deleted lost & found post "${i.title}"');
  }

  // --------------------------------------------------------- announcements
  /// Posts about one event, newest first.
  List<Announcement> updatesFor(String eventId) =>
      announcements.where((a) => a.eventId == eventId).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  // ------------------------------------------------------------------- ads
  static const _hiddenAdsKey = 'loopair_hidden_ads';
  Set<String> _hiddenAds = {};

  /// Ads this user should see now: running, for their role, not closed.
  List<Ad> adsFor(AppUser? u, [DateTime? now]) {
    if (u == null) return const [];
    final t = now ?? DateTime.now();
    return ads
        .where((a) => a.runningAt(t) && a.audience.includes(u.role) && !_hiddenAds.contains('${u.id}|${a.id}'))
        .toList()
      ..sort((a, b) => b.startAt.compareTo(a.startAt));
  }

  /// The cross: this user will not see that ad again on this phone.
  Future<void> hideAd(Ad a) async {
    final u = currentUser;
    if (u == null) return;
    _hiddenAds.add('${u.id}|${a.id}');
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    // forget closed ads that have ended, so the list stays small
    final live = ads.where((x) => !x.endAt.isBefore(DateTime.now())).map((x) => x.id).toSet();
    _hiddenAds.removeWhere((k) => !live.contains(k.split('|').last));
    await p.setStringList(_hiddenAdsKey, _hiddenAds.toList());
  }

  void saveAd(Ad a) {
    _guard(Perm.isAdmin(currentUser));
    if (a.title.trim().length < 3) throw PermissionDenied('Give the ad a title');
    if (!a.endAt.isAfter(a.startAt)) throw PermissionDenied('The ad must end after it starts');
    if (a.endAt.difference(a.startAt) > const Duration(days: 366)) {
      throw PermissionDenied('An ad can run for at most a year');
    }
    for (final url in [a.link, a.imageUrl]) {
      if (url.isNotEmpty && !(Uri.tryParse(url)?.isScheme('https') ?? false)) {
        throw PermissionDenied('Links must start with https://');
      }
    }
    final i = ads.indexWhere((x) => x.id == a.id);
    if (i == -1) {
      ads.add(a);
    } else {
      ads[i] = a;
    }
    _syncCloud((c) => c.upsertAd(a));
    _commit('${i == -1 ? 'Posted' : 'Updated'} ad "${a.title}"');
  }

  void deleteAd(Ad a) {
    _guard(Perm.isAdmin(currentUser));
    ads.removeWhere((x) => x.id == a.id);
    _syncCloud((c) => c.deleteAd(a.id));
    _commit('Deleted ad "${a.title}"');
  }

  void saveAnnouncement(Announcement a) {
    _guard(Perm.postAnnouncement(currentUser, a.societyId));
    final idx = announcements.indexWhere((x) => x.id == a.id);
    if (idx == -1) {
      announcements.add(a);
      final e = eventById(a.eventId);
      if (e != null) {
        for (final uid in e.registeredIds) {
          _notify(uid, NoticeKind.event, 'Update: ${e.title}', a.title, e.id);
        }
      }
    } else {
      announcements[idx] = a;
    }
    _syncCloud((c) => c.upsertAnnouncement(a));
    _commit('Posted announcement "${a.title}"');
  }

  void deleteAnnouncement(Announcement a) {
    _guard(Perm.postAnnouncement(currentUser, a.societyId));
    announcements.removeWhere((x) => x.id == a.id);
    _syncCloud((c) => c.deleteAnnouncement(a.id));
    _commit('Deleted announcement "${a.title}"');
  }

  static String _hm(DateTime t) =>
      '${t.hour % 12 == 0 ? 12 : t.hour % 12}:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  static String _dur(Duration d) =>
      d.inHours > 0 ? '${d.inHours} h ${d.inMinutes % 60} min' : '${d.inMinutes} min';
}

/// Finds an item by id without walking the whole list each time. Screens look
/// people and events up once per row, which was slow for a long list.
///
/// The lists are changed in place all over the store, so a remembered position
/// is only a hint: it is checked before use, and rebuilt when it is wrong.
class _Index<T> {
  final String Function(T) idOf;
  _Index(this.idOf);

  Map<String, int> _at = const {};
  List<T>? _list;
  int _length = -1;

  T? find(List<T> list, String? id) {
    if (id == null) return null;
    final i = identical(list, _list) ? _at[id] : null;
    if (i != null && i < list.length && idOf(list[i]) == id) return list[i];
    // Same list, same length, id unknown: it could only be here if an item was
    // swapped for another, so look before saying no.
    if (identical(list, _list) && list.length == _length && i == null) {
      return list.where((x) => idOf(x) == id).firstOrNull;
    }
    _list = list;
    _length = list.length;
    _at = {for (var n = list.length - 1; n >= 0; n--) idOf(list[n]): n};
    final n = _at[id];
    return n == null ? null : list[n];
  }
}
