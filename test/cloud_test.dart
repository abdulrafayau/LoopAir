import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:loopair/data/app_store.dart';
import 'package:loopair/data/cloud_sync.dart';
import 'package:loopair/data/models.dart';
import 'package:loopair/services/security.dart';
import 'package:loopair/services/location_service.dart';
import 'package:loopair/services/supabase_config.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A tiny in-memory Supabase, so the real cloud code path runs in tests.
class FakeServer {
  bool online = true;
  String password = 'Right-pass1';
  final log = <String>[];
  final noUpdate = <String>{};
  final tables = <String, List<Map<String, dynamic>>>{};

  /// Return a Postgres error for a write, or null to accept it.
  Map<String, String>? Function(String method, String table, Map<String, dynamic>? row)? refuse;

  static const student = '11111111-1111-1111-1111-111111111111';
  static const focal = '22222222-2222-2222-2222-222222222222';

  FakeServer({bool secretsTable = true}) {
    final now = DateTime.now().toUtc();
    Map<String, dynamic> person(String id, String name, String email, String role, String? soc) => {
          'id': id, 'name': name, 'email': email, 'role': role, 'society_id': soc,
          'active': true, 'created_at': now.toIso8601String(), 'saved_event_ids': <String>[],
        };
    for (final t in [
      'society_members', 'event_registrations', 'attendance_records', 'society_requests', 'lost_items',
      'announcements', 'event_feedback', 'notifications', 'audit_entries',
    ]) {
      tables[t] = [];
    }
    tables['profiles'] = [
      person(student, 'Ali', 'ali@au.edu.pk', 'student', null),
      person(focal, 'Dr Focal', 'focal@au.edu.pk', 'faculty', 's1'),
    ];
    tables['societies'] = [
      {
        'id': 's1', 'name': 'Society One', 'short_name': 'ONE', 'category': 'Tech', 'description': 'd',
        'color_value': 0xFF112233, 'founded_year': 2020, 'contact_email': 'one@au.edu.pk', 'status': 'active',
      }
    ];
    tables['events'] = [
      {
        'id': 'ev1', 'society_id': 's1', 'title': 'Talk', 'description': 'd', 'kind': 'seminar',
        'mode': 'checkInOut', 'venue': 'Hall', 'lat': 33.7, 'lng': 73.0, 'radius_meters': 150,
        'start_at': now.subtract(const Duration(minutes: 5)).toIso8601String(),
        'end_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'check_in_open': true, 'secret': secretsTable ? '' : 'plain', 'capacity': 0, 'status': 'published',
      }
    ];
    if (secretsTable) {
      tables['event_secrets'] = [
        {'event_id': 'ev1', 'secret': 'topsecret'}
      ];
    }
  }

  SupabaseClient client() => SupabaseClient('http://fake.test', 'key',
      httpClient: MockClient(_handle),
      authOptions: const AuthClientOptions(authFlowType: AuthFlowType.implicit, autoRefreshToken: false));

  http.Response _json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'}, request: _req);
  http.Request? _req;
  int adminCalls = 0, rpcCalls = 0;
  bool rpcAccounts = false;
  int? failAdminAt;

  /// How long every answer takes, to see what waits for what.
  Duration lag = Duration.zero;
  int reads = 0;

  Future<http.Response> _handle(http.Request req) async {
    if (req.method == 'GET') reads++;
    if (lag > Duration.zero) await Future<void>.delayed(lag);
    _req = req;
    if (!online) throw http.ClientException('No internet', req.url);
    final path = req.url.path;
    if (path.startsWith('/auth/v1/token')) {
      final b = jsonDecode(req.body) as Map;
      final p = tables['profiles']!.where((p) => p['email'] == b['email']).firstOrNull;
      if (p == null || b['password'] != password) {
        return _json({'code': 400, 'error_code': 'invalid_credentials', 'msg': 'Invalid login credentials'}, 400);
      }
      String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
      final exp = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
      return _json({
        'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': p['id'], 'exp': exp})}.c2ln',
        'token_type': 'bearer', 'expires_in': 3600, 'expires_at': exp, 'refresh_token': 'r',
        'user': {
          'id': p['id'], 'aud': 'authenticated', 'role': 'authenticated', 'email': p['email'],
          'app_metadata': <String, dynamic>{}, 'user_metadata': <String, dynamic>{},
          'created_at': p['created_at'],
        },
      });
    }
    if (path.contains('/rest/v1/rpc/')) {
      final name = path.split('/').last;
      if (!rpcAccounts || !name.startsWith('admin_')) {
        return _json({'code': 'PGRST202', 'message': 'Could not find the function public.$name'}, 404);
      }
      final p = Map<String, dynamic>.from(jsonDecode(req.body) as Map);
      rpcCalls++;
      return _admin({
        'action': name.replaceFirst('admin_', '').replaceFirst('_account', ''),
        for (final e in p.entries) (e.key == 'p_society' ? 'society_id' : e.key.substring(2)): e.value,
      }, req, rpc: true);
    }
    if (path.startsWith('/functions/v1/admin-users')) {
      return _admin(Map<String, dynamic>.from(jsonDecode(req.body) as Map), req);
    }
    if (path.startsWith('/auth/v1/logout')) return http.Response('', 204, request: req);
    return _rest(req, path);
  }

  Future<http.Response> _admin(Map<String, dynamic> b, http.Request req, {bool rpc = false}) async {
    {
      adminCalls++;
      if (failAdminAt == adminCalls) throw http.ClientException('No internet', req.url);
      final rows = tables['profiles']!;
      if (b['action'] == 'create') {
        if (rows.any((r) => r['email'] == b['email'])) {
          const msg = 'A user with this email address has already been registered';
        return rpc ? _json({'code': '23505', 'message': msg}, 409) : _json({'error': msg}, 400);
        }
        if (!tables['societies']!.any((r) => r['id'] == b['society_id'])) {
          return rpc
              ? _json({'code': 'P0001', 'message': 'That society does not exist'}, 400)
              : _json({'error': 'society does not exist'}, 400);
        }
        final id = 'made-$adminCalls';
        rows.add({...b, 'id': id, 'created_at': '2026-01-01T00:00:00Z'}..remove('action'));
        return _json({'id': id});
      }
      rows.where((r) => r['id'] == b['id']).forEach((r) => r['society_id'] = b['society_id']);
      return _json({'ok': true});
    }
  }

  Future<http.Response> _rest(http.Request req, String path) async {
    final table = path.split('/').last;
    final rows = tables[table];
    if (rows == null) return _json({'code': 'PGRST205', 'message': 'Could not find the table'}, 404);
    bool hit(Map<String, dynamic> r) => req.url.queryParameters.entries
        .where((q) => q.value.startsWith('eq.'))
        .every((q) => '${r[q.key]}' == q.value.substring(3));
    if (req.method == 'GET') {
      final found = rows.where(hit).toList();
      final from = int.parse(req.url.queryParameters['offset'] ?? '0');
      final n = int.parse(req.url.queryParameters['limit'] ?? '1000').clamp(0, 1000);
      final page = found.skip(from).take(n).toList();
      if ((req.headers['accept'] ?? '').contains('vnd.pgrst.object')) {
        return page.isEmpty ? _json({'code': 'PGRST116', 'message': 'no rows', 'details': '0 rows'}, 406) : _json(page.first);
      }
      return _json(page);
    }
    final row = req.body.isEmpty ? null : Map<String, dynamic>.from(jsonDecode(req.body) as Map);
    // Postgres wants the UPDATE right for "insert or update", even on a new row
    if (noUpdate.contains(table) && (req.headers['prefer'] ?? '').contains('merge-duplicates')) {
      return _json({'code': '42501', 'message': 'permission denied for table $table'}, 403);
    }
    final no = refuse?.call(req.method, table, row);
    if (no != null) return _json(no, 400);
    log.add('${req.method} $table');
    switch (req.method) {
      case 'POST':
        if (row!['id'] != null) rows.removeWhere((r) => r['id'] == row['id']);
        rows.add(row..remove('check_in_token'));
      case 'PATCH':
        rows.where(hit).forEach((r) => r.addAll(row!));
      case 'DELETE':
        rows.removeWhere(hit);
    }
    return http.Response('', 204, request: req);
  }
}

const here = GeoStamp(lat: 33.7, lng: 73.0, accuracy: 5);

Future<AppStore> signedIn(FakeServer s, {String email = 'ali@au.edu.pk'}) async {
  SupabaseConfig.useClient(s.client());
  final store = AppStore();
  await store.load();
  expect(await store.login(email, s.password), isNull);
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => SupabaseConfig.useClient(null));

  test('signs in and loads the campus from the server', () async {
    final store = await signedIn(FakeServer());
    expect(store.currentUser!.name, 'Ali');
    expect(store.visibleEvents.single.title, 'Talk');
    expect(store.isCloud, isTrue);
    store.dispose();
  });

  test('no connection at sign-in is not counted as a wrong password', () async {
    final s = FakeServer()..online = false;
    SupabaseConfig.useClient(s.client());
    final store = AppStore();
    await store.load();
    for (var i = 0; i < 7; i++) {
      expect(await store.login('ali@au.edu.pk', s.password), isNot(contains('incorrect')));
    }
    expect(store.throttle.lockRemaining('ali@au.edu.pk'), isNull);
    s.online = true;
    expect(await store.login('ali@au.edu.pk', 'wrong'), contains('incorrect'));
    expect(await store.login('ali@au.edu.pk', s.password), isNull);
    store.dispose();
  });

  test('a check-in made offline is sent when the connection returns', () async {
    final s = FakeServer();
    final store = await signedIn(s);
    s.online = false;
    expect(store.checkIn(store.events.single, CheckMethod.app, here).ok, isTrue);
    expect(await store.confirmSaved(), isNull);
    expect(store.pendingWrites, greaterThan(0));
    expect(store.offline, isTrue);
    expect(s.tables['attendance_records'], isEmpty);
    s.online = true;
    expect(await store.refresh(), isTrue);
    expect(store.pendingWrites, 0);
    expect(store.offline, isFalse);
    expect(s.tables['attendance_records'], hasLength(1));
    expect(store.attendance, hasLength(1));
    store.dispose();
  });

  test('a refresh asks for everything in one trip', () async {
    final s = FakeServer();
    final store = await signedIn(s);
    s.lag = const Duration(milliseconds: 300);
    final t = Stopwatch()..start();
    expect(await store.refresh(), isTrue);
    // one after the other this took four trips (1200 ms)
    expect(t.elapsedMilliseconds, lessThan(600));
    store.dispose();
  });

  test('a role changed by the admin is picked up by the next refresh', () async {
    final s = FakeServer();
    final store = await signedIn(s);
    expect(store.events.single.secret, isEmpty);
    s.tables['profiles']!.first.addAll({'role': 'faculty', 'society_id': 's1'});
    expect(await store.refresh(), isTrue);
    expect(store.currentUser!.role, UserRole.faculty);
    expect(store.events.single.secret, 'topsecret');
    store.dispose();
  });

  test('a lost connection is retried on its own, quickly at first', () async {
    expect([for (var i = 0; i < 7; i++) AppStore.retryDelay(i).inSeconds], [3, 6, 12, 24, 48, 60, 60]);
    final s = FakeServer();
    final store = await signedIn(s);
    s.online = false;
    expect(await store.refresh(), isFalse);
    expect(store.offline, isTrue);
    s.online = true;
    await Future<void>.delayed(const Duration(milliseconds: 3600));
    expect(store.offline, isFalse);
    store.dispose();
  });

  test('nothing is fetched in the background, and coming back catches up', () async {
    final s = FakeServer();
    final store = await signedIn(s);
    store.pauseSync();
    s.online = false;
    await store.refresh();
    s.online = true;
    s.reads = 0;
    await Future<void>.delayed(const Duration(milliseconds: 3600));
    expect(s.reads, 0);
    s.tables['events']!.single['title'] = 'New talk';
    await store.resumeSync();
    expect(store.events.single.title, 'New talk');
    expect(store.offline, isFalse);
    store.dispose();
  });

  test('lookups by id follow every kind of change to the lists', () async {
    final s = FakeServer();
    final store = await signedIn(s);
    final a = store.events.single;
    expect(store.eventById('ev1'), same(a));
    final b = CloudSync.eventFromRow({...s.tables['events']!.single, 'id': 'ev2'}, null);
    store.events.add(b);
    expect(store.eventById('ev2'), same(b));
    store.events.removeAt(0);
    expect(store.eventById('ev1'), isNull);
    expect(store.eventById('ev2'), same(b));
    store.events[0] = a;
    expect(store.eventById('ev1'), same(a));
    expect(store.eventById('ev2'), isNull);
    expect(store.eventById(null), isNull);
    store.dispose();
  });

  test('a change the server refuses is undone and explained', () async {
    final s = FakeServer();
    final store = await signedIn(s);
    s.refuse = (m, t, r) =>
        t == 'attendance_records' ? {'code': 'P0001', 'message': 'This code has expired.'} : null;
    store.checkIn(store.events.single, CheckMethod.app, here);
    expect(await store.confirmSaved(), 'This code has expired.');
    await store.refresh();
    expect(store.attendance, isEmpty);
    expect(store.pendingWrites, 0);
    store.dispose();
  });

  test('a student registers, joins and cancels without the right to update those tables', () async {
    final s = FakeServer()..noUpdate.addAll(['event_registrations', 'society_members']);
    final store = await signedIn(s);
    expect(store.toggleRegistration(store.events.single), isNull);
    expect(await store.confirmSaved(), isNull);
    expect(s.tables['event_registrations'], hasLength(1));
    store.requestJoin(store.societies.single);
    expect(await store.confirmSaved(), isNull);
    expect(s.tables['society_members']!.single['status'], 'pending');
    expect(store.toggleRegistration(store.events.single), isNull);
    expect(await store.confirmSaved(), isNull);
    expect(s.tables['event_registrations'], isEmpty);
    store.dispose();
  });

  test('being registered already is fine, and our own refusals are shown in words', () async {
    final s = FakeServer();
    final store = await signedIn(s);
    s.refuse = (m, t, r) => {'code': '23505', 'message': 'duplicate key value violates "event_registrations_uq"'};
    store.toggleRegistration(store.events.single);
    expect(await store.confirmSaved(), isNull);
    await store.refresh();
    s.refuse = (m, t, r) => {'code': '42501', 'message': 'Only members of this society can take part.'};
    store.toggleRegistration(store.events.single);
    expect(await store.confirmSaved(), 'Only members of this society can take part.');
    await store.refresh();
    s.refuse = (m, t, r) => {'code': '42501', 'message': 'permission denied for table event_registrations'};
    store.toggleRegistration(store.events.single);
    expect(await store.confirmSaved(), 'The server did not allow that change');
    store.dispose();
  });

  test('students get no secret and the server receives the scanned code', () async {
    final s = FakeServer();
    final store = await signedIn(s);
    expect(store.events.single.secret, '');
    Map<String, dynamic>? sent;
    s.refuse = (m, t, r) {
      if (t == 'attendance_records') sent = {...?r};
      return null;
    };
    expect(store.checkIn(store.events.single, CheckMethod.qr, here, token: '123456').ok, isTrue);
    await store.confirmSaved();
    expect(sent!['check_in_token'], '123456');
    store.dispose();
  });

  test('organisers do get the secret', () async {
    final store = await signedIn(FakeServer(), email: 'focal@au.edu.pk');
    expect(store.events.single.secret, 'topsecret');
    store.dispose();
  });

  test('a database without the hardening script still works', () async {
    final s = FakeServer(secretsTable: false);
    final staff = await signedIn(s, email: 'focal@au.edu.pk');
    final code = CheckInToken.current(staff.events.single);
    staff.dispose();
    final store = await signedIn(s);
    final wrong = code == '000000' ? '111111' : '000000';
    expect(store.checkIn(store.events.single, CheckMethod.qr, here, token: wrong).ok, isFalse);
    var columns = <String>[];
    s.refuse = (m, t, r) {
      if (t == 'attendance_records') columns = r!.keys.toList();
      return null;
    };
    expect(store.checkIn(store.events.single, CheckMethod.qr, here, token: code).ok, isTrue);
    await store.confirmSaved();
    expect(columns, isNot(contains('check_in_token')));
    store.dispose();
  });

  test('more than 1000 rows are all loaded', () async {
    final s = FakeServer();
    s.tables['event_registrations'] = [
      for (var i = 0; i < 2300; i++) {'event_id': 'ev1', 'user_id': 'u$i'}
    ];
    final store = await signedIn(s);
    expect(store.events.single.registeredIds, hasLength(2300));
    store.dispose();
  });

  test('a deactivated account is signed out on the next refresh', () async {
    final s = FakeServer();
    final store = await signedIn(s);
    s.tables['profiles']!.first['active'] = false;
    expect(await store.refresh(), isFalse);
    expect(store.currentUser, isNull);
    expect(store.signedOutReason, contains('deactivated'));
    store.dispose();
  });

  test('saved changes survive an app restart', () async {
    final s = FakeServer();
    final client = s.client();
    SupabaseConfig.useClient(client);
    final store = AppStore();
    await store.load();
    await store.login('ali@au.edu.pk', s.password);
    await Future<void>.delayed(const Duration(milliseconds: 600)); // cache is written
    s.online = false;
    store.checkIn(store.events.single, CheckMethod.app, here);
    await store.confirmSaved();
    store.dispose();

    final again = AppStore();
    await again.load();
    expect(again.currentUser?.name, 'Ali');
    expect(again.pendingWrites, greaterThan(0));
    s.online = true;
    await again.refresh();
    expect(s.tables['attendance_records'], hasLength(1));
    again.dispose();
  });

  group('official societies on the server', () {
    Future<(FakeServer, AppStore)> asAdmin() async {
      final s = FakeServer();
      s.tables['profiles']!.add({
        ...s.tables['profiles']!.first,
        'id': '33333333-3333-3333-3333-333333333333',
        'name': 'Boss', 'email': 'boss@au.edu.pk', 'role': 'admin',
      });
      return (s, await signedIn(s, email: 'boss@au.edu.pk'));
    }

    test('all 45 arrive, each with a working login of its own', () async {
      final (s, store) = await asAdmin();
      expect(await store.addCatalogSocieties(), 45);
      expect(s.tables['societies'], hasLength(46));
      final made = <NewLogin>[];
      await store.createSocietyLogins(onEach: (l, _, _) => made.add(l));
      expect(made, hasLength(46)); // the one that was there had no account either
      expect(made.map((l) => l.email).toSet(), hasLength(46));
      expect(made.every((l) => PasswordPolicy.ok(l.password) && EmailRules.valid(l.email)), isTrue);
      for (final soc in s.tables['societies']!) {
        final owner = s.tables['profiles']!.singleWhere((p) => p['id'] == soc['account_user_id']);
        expect(owner['society_id'], soc['id']);
        expect(owner['name'], soc['name']);
        expect(owner['role'], 'society');
      }
      // a second run has nothing left to do
      expect(await store.addCatalogSocieties(), 0);
      expect(store.societiesWithoutAccount, isEmpty);
      store.dispose();
    });

    test('with 05_accounts.sql the database functions make the accounts', () async {
      final (s, store) = await asAdmin();
      s.rpcAccounts = true;
      await store.addCatalogSocieties();
      final made = <NewLogin>[];
      await store.createSocietyLogins(onEach: (l, _, _) => made.add(l));
      expect(made, hasLength(46));
      expect(s.rpcCalls, greaterThanOrEqualTo(46));
      expect(s.tables['profiles']!.where((p) => p['role'] == 'society'), hasLength(46));
      store.dispose();
    });

    test('a lost connection keeps what is done and the next try finishes', () async {
      final (s, store) = await asAdmin();
      await store.addCatalogSocieties();
      final made = <NewLogin>[];
      s.failAdminAt = 10;
      await expectLater(store.createSocietyLogins(onEach: (l, _, _) => made.add(l)), throwsA(anything));
      expect(made, hasLength(9));
      await store.createSocietyLogins(onEach: (l, _, _) => made.add(l));
      expect(made.map((l) => l.society).toSet(), hasLength(46));
      store.dispose();
    });

    test('an email that is already taken on the server is skipped', () async {
      final (s, store) = await asAdmin();
      s.tables['profiles']!.add({...s.tables['profiles']!.first, 'id': 'x', 'email': 'one.society@au.edu.pk'});
      final made = <NewLogin>[];
      await store.createSocietyLogins(onEach: (l, _, _) => made.add(l));
      expect(made.single.email, 'one2.society@au.edu.pk');
      store.dispose();
    });
  });

  test('the activation link opens the account it confirmed', () async {
    final s = FakeServer();
    final client = s.client();
    SupabaseConfig.useClient(client);
    final store = AppStore();
    await store.load();
    expect(store.currentUser, isNull);
    // what the link does: the phone now holds a session for this account
    await client.auth.signInWithPassword(email: 'ali@au.edu.pk', password: s.password);
    expect(await store.adoptSession(), isTrue);
    expect(store.currentUser?.name, 'Ali');
    expect(store.events, isNotEmpty);
    // a second event changes nothing
    expect(await store.adoptSession(), isFalse);
    store.dispose();
  });

  test('a normal sign-in is not taken over by the link handler', () async {
    final s = FakeServer();
    SupabaseConfig.useClient(s.client());
    final store = AppStore();
    await store.load();
    store.signingIn = true;
    await SupabaseConfig.client.auth.signInWithPassword(email: 'ali@au.edu.pk', password: s.password);
    expect(await store.adoptSession(), isFalse);
    expect(store.currentUser, isNull);
    store.dispose();
  });
}
