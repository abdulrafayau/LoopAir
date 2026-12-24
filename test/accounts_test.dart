import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:loopair/core/theme.dart';
import 'package:loopair/data/app_store.dart';
import 'package:loopair/data/cloud_sync.dart';
import 'package:loopair/data/models.dart';
import 'package:loopair/data/society_catalog.dart';
import 'package:loopair/features/admin/admin_users_screen.dart';
import 'package:loopair/features/shell/home_shell.dart';
import 'package:loopair/services/security.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final admin = ('dev@loopair.app', 'admin123');

Future<AppStore> fresh([(String, String)? who]) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppStore();
  await s.load();
  if (who != null) expect(await s.login(who.$1, who.$2), isNull);
  return s;
}

/// An active society whose focal person was just removed by the administrator.
Future<(AppStore, Society, AppUser)> freePost() async {
  final s = await fresh(admin);
  final soc = s.societies.firstWhere((x) => x.focalFacultyId != null && x.accountUserId != null);
  final old = s.userById(soc.focalFacultyId)!;
  final copy = Society.fromJson(soc.toJson())..focalFacultyId = null;
  await s.saveSocietyWithPeople(copy);
  return (s, s.societyById(soc.id)!, old);
}

Future<String?> joinWith(AppStore s, String code, String email) => s.register(
  name: 'Dr New Person',
  email: email,
  department: 'Computer Science',
  password: 'Secret123',
  guardianKey: code,
);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUpAll(() async {
    buildTheme();
    AppText.mono;
    await GoogleFonts.pendingFonts();
  });

  group('roll numbers', () {
    test('6 and 7 digits only', () {
      expect(RegNo.valid('221034'), isTrue);
      expect(RegNo.valid('2210345'), isTrue);
      for (final bad in ['22103', '22103456', '22103a', '']) {
        expect(RegNo.valid(bad), isFalse, reason: bad);
      }
    });

    test('a 7-digit student can sign up', () async {
      final s = await fresh();
      final err = await s.register(
        name: 'Sana Ali',
        email: 'sana@students.au.edu.pk',
        regNo: '2310456',
        department: 'BBA',
        password: 'Secret123',
      );
      expect(err, isNull);
      expect(s.currentUser!.regNo, '2310456');
      expect(s.currentUser!.role, UserRole.student);
    });
  });

  group('guardian keys', () {
    test('removing a focal person takes their rights away', () async {
      final (_, soc, old) = await freePost();
      expect(old.societyId, isNull);
      expect(Perm.manageSociety(old, soc.id), isFalse);
    });

    test('a key stays the same within its day and makes one focal person', () async {
      final (s, soc, _) = await freePost();
      final k = await s.guardianKey(soc, UserRole.faculty);
      expect((await s.guardianKey(soc, UserRole.faculty)).code, k.code);
      expect(k.expiresAt!.difference(DateTime.now()).inMinutes, closeTo(24 * 60, 1));
      expect((await s.checkGuardianKey(' ${GuardianKey.pretty(k.code!).toLowerCase()} '))!.society, soc.name);

      await s.logout();
      expect(await joinWith(s, k.code!, 'new.focal@au.edu.pk'), isNull);
      final u = s.currentUser!;
      expect(u.role, UserRole.faculty);
      expect(u.societyId, soc.id);
      expect(s.societyById(soc.id)!.focalFacultyId, u.id);

      await s.logout();
      expect(await joinWith(s, k.code!, 'second@au.edu.pk'), contains('used or expired'));
      expect(s.users.any((x) => x.email == 'second@au.edu.pk'), isFalse);
    });

    test('an expired key is refused and replaced', () async {
      final (s, soc, _) = await freePost();
      final k = await s.guardianKey(soc, UserRole.faculty);
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('loopair.keys.v1')!;
      final past = DateTime.now().subtract(Duration(minutes: 1)).toIso8601String();
      await p.setString('loopair.keys.v1', raw.replaceFirst(RegExp(r'"until":"[^"]+"'), '"until":"$past"'));
      expect(await s.checkGuardianKey(k.code!), isNull);
      expect((await s.guardianKey(soc, UserRole.faculty)).code, isNot(k.code));
    });

    test('a taken post shows its holder instead of a key', () async {
      final s = await fresh(admin);
      final soc = s.societies.firstWhere((x) => x.focalFacultyId != null);
      final k = await s.guardianKey(soc, UserRole.faculty);
      expect(k.code, isNull);
      expect(k.holder, s.userById(soc.focalFacultyId)!.name);
    });

    test('who may see which key', () async {
      final (s, soc, _) = await freePost();
      await s.logout();
      final account = s.userById(soc.accountUserId)!;
      expect(await s.login(account.email, 'society123'), isNull);
      expect((await s.guardianKey(soc, UserRole.faculty)).code, hasLength(8));
      expect(() => s.guardianKey(soc, UserRole.society), throwsA(isA<PermissionDenied>()));
      final other = s.societies.firstWhere((x) => x.id != soc.id);
      expect(() => s.guardianKey(other, UserRole.faculty), throwsA(isA<PermissionDenied>()));
      await s.logout();
      await s.login('student@au.edu.pk', 'student123');
      expect(() => s.guardianKey(soc, UserRole.faculty), throwsA(isA<PermissionDenied>()));
    });

    test('a student with attendance cannot turn into staff', () async {
      final (s, soc, _) = await freePost();
      final k = await s.guardianKey(soc, UserRole.faculty);
      await s.logout();
      await s.login('student@au.edu.pk', 'student123');
      await expectLater(s.claimGuardianKey(k.code!), throwsA(isA<PermissionDenied>()));
      expect(s.currentUser!.role, UserRole.student);
    });
  });

  test('admin: a new focal person replaces the old one everywhere', () async {
    final s = await fresh(admin);
    final soc = s.societies.firstWhere((x) => x.focalFacultyId != null);
    final old = s.userById(soc.focalFacultyId)!;
    final u = AppUser(
      id: s.newId('u'),
      name: 'Dr Replacement',
      email: 'repl@au.edu.pk',
      passwordHash: '',
      role: UserRole.faculty,
      department: 'CS',
      societyId: soc.id,
    );
    await s.saveUser(u, newPassword: 'Secret123');
    expect(s.societyById(soc.id)!.focalFacultyId, u.id);
    expect(old.societyId, isNull);
    expect(s.societies.where((x) => x.focalFacultyId == u.id), hasLength(1));
  });

  test('official societies: no doubles, and their logins work', () async {
    final s = await fresh(admin);
    // the demo already holds exactly the official list, and nothing else
    expect(s.societies, hasLength(societyCatalog.length));
    for (final c in societyCatalog) {
      expect(s.societies.where((x) => c.matches(x.name, x.shortName)), hasLength(1), reason: c.name);
    }
    expect(await s.addCatalogSocieties(), 0, reason: 'no doubles');
    final made = <NewLogin>[];
    await s.createSocietyLogins(onEach: (l, _, _) => made.add(l));
    await s.logout();
    final l = made.firstWhere((l) => l.society == 'AU Robotics And Automation Society');
    expect(l.email, 'robotics.society@au.edu.pk');
    expect(await s.login(l.email, l.password), isNull);
    expect(s.societyById(s.currentUser!.societyId)!.name, l.society);
  });

  group('back button', () {
    Future<List<String>> open(WidgetTester t, Widget home, {(String, String)? who}) async {
      late AppStore s;
      await t.runAsync(() async => s = await fresh(who));
      t.view.physicalSize = Size(430, 932);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final calls = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        calls.add(c.method);
        return null;
      });
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await t.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: MaterialApp(theme: buildTheme(), home: home),
        ),
      );
      await settle(t);
      return calls;
    }

    Future<void> back(WidgetTester t) async {
      await t.binding.handlePopRoute();
      await settle(t);
    }

    int tab(WidgetTester t) => t.widget<IndexedStack>(find.byType(IndexedStack).first).index!;

    testWidgets('retraces tabs, then closes on the second press', (t) async {
      final calls = await open(t, HomeShell(), who: ('student@au.edu.pk', 'student123'));
      HomeShell.goTo(t.element(find.byType(IndexedStack).first), 1);
      await settle(t);
      HomeShell.goTo(t.element(find.byType(IndexedStack).first), 3);
      await settle(t);
      await back(t);
      expect(tab(t), 1);
      await back(t);
      expect(tab(t), 0);
      await back(t);
      expect(find.textContaining('again to close'), findsOneWidget);
      expect(calls, isNot(contains('SystemNavigator.pop')));
      await t.binding.handlePopRoute();
      await t.pump();
      expect(calls, contains('SystemNavigator.pop'));
      await t.pump(Duration(seconds: 4));
    });

    testWidgets('closes the menu first', (t) async {
      await open(t, HomeShell(), who: ('student@au.edu.pk', 'student123'));
      HomeShell.openDrawer(t.element(find.byType(IndexedStack).first));
      await settle(t);
      expect(find.byType(Drawer), findsOneWidget);
      await back(t);
      expect(find.byType(Drawer), findsNothing);
      expect(find.textContaining('again to close'), findsNothing);
    });

    testWidgets('admin form suggests a password that passes every rule', (t) async {
      await open(t, UserFormScreen(role: UserRole.society), who: admin);
      await t.ensureVisible(find.text('Suggest a strong password'));
      await t.tap(find.text('Suggest a strong password'));
      await settle(t);
      final field = t.widgetList<TextField>(find.byType(TextField)).firstWhere((f) => f.obscureText == false &&
          (f.controller?.text.length ?? 0) == 12);
      expect(PasswordPolicy.ok(field.controller!.text), isTrue);
      expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
    });

    testWidgets('a half-filled form asks before it is lost', (t) async {
      await open(
        t,
        Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  Navigator.push(c, MaterialPageRoute<void>(builder: (_) => UserFormScreen())),
              child: const Text('open'),
            ),
          ),
        ),
        who: admin,
      );
      await t.tap(find.text('open'));
      await settle(t);
      await t.enterText(find.byType(TextFormField).first, 'Half a name');
      await settle(t);
      await back(t);
      expect(find.text('Leave without saving?'), findsOneWidget);
      await t.tap(find.text('Leave'));
      await settle(t);
      expect(find.byType(UserFormScreen), findsNothing);
    });
  });
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
