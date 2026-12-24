// Light and dark mode: every piece of text and every icon on every main
// screen must stand out from what is behind it.
//
// Two checks:
//  1. The palette: each background token with the text tokens meant for it.
//  2. The screens: each screen is opened as each kind of account, in both
//     modes. For every text and icon on screen the test finds the colour
//     actually painted behind it (walking up through cards, chips, buttons,
//     pills and pages, blending see-through layers) and measures the WCAG
//     contrast ratio. Body text needs 4.5:1; large text and icons need 3:1.
//
// A failure names the screen, the mode, the text, both colours and the
// widgets around it, so the clash can be found in the code.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:loopair/core/appearance.dart';
import 'package:loopair/core/theme.dart';
import 'package:loopair/data/app_store.dart';
import 'package:loopair/data/models.dart';
import 'package:loopair/features/admin/admin_attendance_screen.dart';
import 'package:loopair/features/admin/admin_dashboard.dart';
import 'package:loopair/features/admin/admin_events_screen.dart';
import 'package:loopair/features/admin/admin_manage_screen.dart';
import 'package:loopair/features/admin/admin_requests_screen.dart';
import 'package:loopair/features/admin/admin_societies_screen.dart';
import 'package:loopair/features/admin/admin_users_screen.dart';
import 'package:loopair/features/admin/audit_log_screen.dart';
import 'package:loopair/features/ads/ad_card.dart';
import 'package:loopair/features/ads/admin_ads_screen.dart';
import 'package:loopair/features/announcements/announcements_screen.dart';
import 'package:loopair/features/attendance/live_session_screen.dart';
import 'package:loopair/features/attendance/my_attendance_screen.dart';
import 'package:loopair/features/attendance/slip_screen.dart';
import 'package:loopair/features/auth/login_screen.dart';
import 'package:loopair/features/auth/register_screen.dart';
import 'package:loopair/features/events/attendees_screen.dart';
import 'package:loopair/features/events/event_detail_screen.dart';
import 'package:loopair/features/events/event_form_screen.dart';
import 'package:loopair/features/events/events_screen.dart';
import 'package:loopair/features/faculty/faculty_home.dart';
import 'package:loopair/features/faculty/verify_queue_screen.dart';
import 'package:loopair/features/lost_found/lost_found_screen.dart';
import 'package:loopair/features/notifications/notifications_screen.dart';
import 'package:loopair/features/onboarding/onboarding_screen.dart';
import 'package:loopair/features/profile/about_screen.dart';
import 'package:loopair/features/profile/appearance_sheet.dart';
import 'package:loopair/features/profile/edit_profile_screen.dart';
import 'package:loopair/features/profile/profile_screen.dart';
import 'package:loopair/features/search/search_screen.dart';
import 'package:loopair/features/shell/home_shell.dart';
import 'package:loopair/features/societies/societies_screen.dart';
import 'package:loopair/features/societies/society_detail_screen.dart';
import 'package:loopair/features/societies/society_request_screen.dart';
import 'package:loopair/features/society/members_screen.dart';
import 'package:loopair/features/society/society_home.dart';
import 'package:loopair/features/student/achievements_screen.dart';
import 'package:loopair/features/student/student_home.dart';
import 'package:loopair/features/verify/verify_slip_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const student = ('student@au.edu.pk', 'student123');
const focal = ('faculty@au.edu.pk', 'faculty123');
const society = ('aucis@au.edu.pk', 'society123');
const admin = ('dev@loopair.app', 'admin123');

// ---------------------------------------------------------------- contrast
double _lum(Color c) {
  double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double ratio(Color a, Color b) {
  final x = _lum(a), y = _lum(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// [top] painted over the opaque [under].
Color over(Color top, Color under) => Color.alphaBlend(top, under);

String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

// ---------------------------------------------------------- what is behind
/// Marker for a background the test cannot know (a photo, a gradient).
final _unknown = Object();

/// The fill a widget paints behind its children, or null if it paints none.
Object? _fillOf(Widget w, ThemeData theme) {
  Object? deco(Decoration? d) {
    if (d is BoxDecoration) {
      if (d.image != null || d.gradient != null) return _unknown;
      return d.color;
    }
    if (d is ShapeDecoration) {
      if (d.image != null || d.gradient != null) return _unknown;
      return d.color;
    }
    return null;
  }

  return switch (w) {
    ColoredBox() => w.color,
    DecoratedBox() when w.position == DecorationPosition.background => deco(w.decoration),
    Ink() => deco(w.decoration),
    PhysicalModel() => w.color,
    PhysicalShape() => w.color,
    Material() when w.type == MaterialType.transparency => null,
    Material() => w.color ?? (w.type == MaterialType.card ? theme.cardColor : theme.canvasColor),
    Image() => _unknown,
    _ => null,
  };
}

/// A fill painted by an earlier child of a Stack under the point [at]
/// (the sliding pill behind the selected tab, a card's backdrop...).
Object? _underInStack(Element stack, Element from, Offset at, ThemeData theme) {
  Object? found;
  var before = true;
  stack.visitChildElements((c) {
    if (identical(c, from)) before = false;
    if (!before) return;
    void dig(Element x, int depth) {
      final f = _fillOf(x.widget, theme);
      final ro = x.renderObject;
      if (f != null && ro is RenderBox && ro.attached && ro.hasSize) {
        final r = ro.localToGlobal(Offset.zero) & ro.size;
        if (r.contains(at)) {
          found = f;
          return;
        }
      }
      if (depth < 8) x.visitChildElements((y) => dig(y, depth + 1));
    }

    dig(c, 0);
  });
  return found;
}

/// The colour actually painted behind [e], or null when it cannot be known.
Color? backgroundOf(Element e, ThemeData theme) {
  final layers = <Color>[];
  Color? base;
  var unknown = false;
  final box = e.renderObject as RenderBox;
  final at = box.localToGlobal(box.size.center(Offset.zero));
  var from = e;
  e.visitAncestorElements((a) {
    final child = from;
    from = a;
    var f = _fillOf(a.widget, theme);
    if (f == null && a.widget is Stack) f = _underInStack(a, child, at, theme);
    if (f == null) return true;
    if (identical(f, _unknown)) {
      unknown = true;
      return false;
    }
    final c = f as Color;
    if (c.a == 0) return true;
    if (c.a >= 0.999) {
      base = c;
      return false;
    }
    layers.add(c);
    return true;
  });
  if (unknown) return null;
  var out = base ?? AppColors.canvas;
  for (final l in layers.reversed) {
    out = over(l, out);
  }
  return out;
}

// --------------------------------------------------- naming a failing spot
final _ours = () {
  final names = <String>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    for (final m in RegExp(r'^class (\w+)', multiLine: true).allMatches(f.readAsStringSync())) {
      names.add(m.group(1)!);
    }
  }
  return names;
}();

String _where(Element e) {
  final path = <String>[];
  e.visitAncestorElements((a) {
    final n = a.widget.runtimeType.toString().split('<').first;
    if (_ours.contains(n) && (path.isEmpty || path.last != n)) path.add(n);
    return path.length < 3;
  });
  return path.join(' < ');
}

// ------------------------------------------------------------- the audit
class Clash {
  final String screen, text, where;
  final Color fg, bg;
  final double ratio, need;
  Clash(this.screen, this.text, this.where, this.fg, this.bg, this.ratio, this.need);
  @override
  String toString() =>
      '$screen: "$text" ${hex(fg)} on ${hex(bg)} = ${ratio.toStringAsFixed(2)} (needs $need)  [$where]';
}

/// How many texts and icons the last [audit] measured.
int checked = 0;

List<Clash> audit(WidgetTester t, String screen) {
  final out = <Clash>[];
  checked = 0;
  final seen = <String>{};
  for (final e in find.byType(RichText).evaluate()) {
    final rt = e.widget as RichText;
    final box = e.renderObject as RenderBox?;
    if (box == null || !box.attached || !box.hasSize || box.size.isEmpty) continue;
    // nothing on screen: scrolled far off or clipped to nothing
    final at = box.localToGlobal(Offset.zero);
    if (at.dy > 2000 || at.dy < -600) continue;
    final theme = Theme.of(e);
    final bg = backgroundOf(e, theme);
    if (bg == null) continue;
    final isIcon = rt.text.style?.fontFamily?.contains('Material') == true ||
        rt.text.style?.fontFamily == 'CupertinoIcons';
    rt.text.visitChildren((span) {
      if (span is! TextSpan) return true;
      final s = span.style ?? rt.text.style;
      final txt = span.text?.trim() ?? '';
      if (txt.isEmpty || s?.color == null) return true;
      final c = s!.color!;
      // faded on purpose: disabled controls and placeholders
      if (c.a < 0.6) return true;
      final fg = over(c, bg);
      final size = (s.fontSize ?? 14) * 1.0;
      final bold = (s.fontWeight ?? FontWeight.w400).index >= FontWeight.w700.index;
      final large = isIcon || size >= 18 || (bold && size >= 14);
      final need = large ? 3.0 : 4.5;
      final r = ratio(fg, bg);
      checked++;
      if (r + 0.005 < need) {
        final label = isIcon ? 'icon U+${txt.runes.first.toRadixString(16)}' : txt.split('\n').first;
        final key = '$label|${hex(fg)}|${hex(bg)}';
        if (seen.add(key)) {
          out.add(Clash(screen, label.length > 40 ? '${label.substring(0, 40)}…' : label, _where(e), fg, bg, r, need));
        }
      }
      return true;
    });
  }
  return out;
}

// -------------------------------------------------------------- screens
class Shot {
  final String name;
  final (String, String)? who;
  final Widget Function(AppStore s) build;

  /// Optional step after the screen settles (open a sheet, a drawer...).
  final Future<void> Function(WidgetTester t)? then;
  Shot(this.name, this.who, this.build, {this.then});
}

CampusEvent _event(AppStore s, {bool meeting = false}) =>
    s.events.firstWhere((e) => e.societyId == 's_aucis' && (e.kind == EventKind.meeting) == meeting,
        orElse: () => s.events.first);

final shots = <Shot>[
  // signed out
  Shot('Login', null, (s) => LoginScreen()),
  Shot('Register', null, (s) => RegisterScreen()),
  Shot('Onboarding', null, (s) => OnboardingScreen()),
  // student
  Shot('Student shell', student, (s) => HomeShell()),
  Shot('Student drawer', student, (s) => HomeShell(), then: (t) async {
    await t.tap(find.byTooltip('Menu').first);
  }),
  Shot('Student home', student, (s) => StudentHome()),
  Shot('Events', student, (s) => EventsScreen()),
  Shot('Event detail', student, (s) => EventDetailScreen(eventId: _event(s).id)),
  Shot('Societies', student, (s) => SocietiesScreen()),
  Shot('Society detail', student, (s) => SocietyDetailScreen(societyId: 's_aucis')),
  Shot('Society request', student, (s) => SocietyRequestScreen()),
  Shot('My attendance', student, (s) => MyAttendanceScreen()),
  Shot('Slip', student, (s) => SlipScreen(recordId: s.recordsForUser(s.currentUser!.id).first.id)),
  Shot('Achievements', student, (s) => AchievementsScreen()),
  Shot('Profile', student, (s) => ProfileScreen()),
  Shot('Edit profile', student, (s) => EditProfileScreen()),
  Shot('Appearance sheet', student, (s) => ProfileScreen(), then: (t) async {
    showAppearanceSheet(t.element(find.byType(ProfileScreen)));
  }),
  Shot('Notifications', student, (s) => NotificationsScreen()),
  Shot('Notice board', student, (s) => AnnouncementsScreen()),
  Shot('Search', student, (s) => SearchScreen()),
  Shot('About', student, (s) => AboutScreen()),
  Shot('Ad card', student, (s) => Scaffold(body: Center(child: AdCard(s.adsFor(s.currentUser!).first)))),
  // focal person
  Shot('Faculty home', focal, (s) => FacultyHome()),
  Shot('Verify queue', focal, (s) => VerifyQueueScreen()),
  Shot('Verify slip', focal, (s) => VerifySlipScreen()),
  Shot('Lost & found', focal, (s) => LostFoundScreen()),
  Shot('Attendees', focal, (s) => AttendeesScreen(eventId: _event(s).id)),
  Shot('Live session', focal, (s) => LiveSessionScreen(eventId: _event(s).id)),
  // society account
  Shot('Society home', society, (s) => SocietyHome()),
  Shot('Members', society, (s) => MembersScreen()),
  Shot('Event form', society, (s) => EventFormScreen(societyId: 's_aucis')),
  Shot('Post notice', society, (s) => AnnouncementFormScreen(societyId: 's_aucis')),
  // admin
  Shot('Admin shell', admin, (s) => HomeShell()),
  Shot('Admin drawer', admin, (s) => HomeShell(), then: (t) async {
    await t.tap(find.byTooltip('Menu').first);
  }),
  Shot('Admin dashboard', admin, (s) => AdminDashboard()),
  Shot('Admin manage', admin, (s) => AdminManageScreen()),
  Shot('Admin users', admin, (s) => AdminUsersScreen()),
  Shot('Admin societies', admin, (s) => AdminSocietiesScreen()),
  Shot('Admin events', admin, (s) => AdminEventsScreen()),
  Shot('Admin attendance', admin, (s) => AdminAttendanceScreen()),
  Shot('Admin requests', admin, (s) => AdminRequestsScreen()),
  Shot('Audit log', admin, (s) => AuditLogScreen()),
  Shot('Ads portal', admin, (s) => AdminAdsScreen()),
  Shot('Post an ad', admin, (s) => AdFormScreen()),
];

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 20; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<List<Clash>> run(WidgetTester t, Shot shot, bool dark) async {
  late AppStore s;
  await t.runAsync(() async {
    SharedPreferences.setMockInitialValues({});
    s = AppStore();
    await s.load();
    if (shot.who != null) expect(await s.login(shot.who!.$1, shot.who!.$2), isNull);
  });
  ThemeController.debugSet(dark);
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1;
  await t.pumpWidget(ChangeNotifierProvider.value(
    value: s,
    // tab screens live inside HomeShell's Scaffold in the app
    child: MaterialApp(theme: buildTheme(), home: Scaffold(body: shot.build(s))),
  ));
  await _settle(t);
  if (shot.then != null) {
    await shot.then!(t);
    await _settle(t);
  }
  final found = audit(t, '${shot.name} (${dark ? 'dark' : 'light'})');
  expect(checked, greaterThan(2), reason: '${shot.name}: the audit saw almost nothing on screen');
  // leave nothing running for the next screen
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
  return found;
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUpAll(() async {
    buildTheme();
    AppText.mono;
    await GoogleFonts.pendingFonts();
  });
  tearDown(() => ThemeController.debugSet(false));

  group('palette', () {
    for (final dark in [false, true]) {
      test(dark ? 'dark' : 'light', () {
        ThemeController.debugSet(dark);
        final c = AppColors;
        final pairs = <(String, Color, Color, double)>[
          for (final (n, bg) in [('canvas', AppColors.canvas), ('surface', AppColors.surface), ('sunken', AppColors.sunken)]) ...[
            ('ink on $n', AppColors.ink, bg, 4.5),
            ('body on $n', AppColors.body, bg, 4.5),
            ('muted on $n', AppColors.muted, bg, 4.5),
            ('subtle on $n', AppColors.subtle, bg, 3.0),
            ('brand on $n', AppColors.brand, bg, 4.5),
            ('success on $n', AppColors.success, bg, 3.0),
            ('warning on $n', AppColors.warning, bg, 3.0),
            ('danger on $n', AppColors.danger, bg, 3.0),
            ('live on $n', AppColors.live, bg, 3.0),
          ],
          ('onNavy on navy', AppColors.onNavy, AppColors.navy, 4.5),
          ('onNavyMuted on navy', AppColors.onNavyMuted, AppColors.navy, 4.5),
          ('onNavy on navySoft', AppColors.onNavy, AppColors.navySoft, 4.5),
          ('white on brand', Colors.white, AppColors.brand, 3.0),
          ('white on brandSolid', Colors.white, AppColors.brandSolid, 4.5),
          ('white on liveSolid', Colors.white, AppColors.liveSolid, 4.5),
          ('white on successSolid', Colors.white, AppColors.successSolid, 4.5),
          ('white on warningSolid', Colors.white, AppColors.warningSolid, 4.5),
          ('white on dangerSolid', Colors.white, AppColors.dangerSolid, 4.5),
          ('brand on brandTint', AppColors.brand, AppColors.brandTint, 4.5),
          ('lavenderInk on lavender', AppColors.lavenderInk, AppColors.lavender, 4.5),
          ('butterInk on butter', AppColors.butterInk, AppColors.butter, 4.5),
          ('sageInk on sage', AppColors.sageInk, AppColors.sage, 4.5),
          ('blushInk on blush', AppColors.blushInk, AppColors.blush, 4.5),
          ('skyInk on sky', AppColors.skyInk, AppColors.sky, 4.5),
          ('success on successTint', AppColors.success, AppColors.successTint, 4.5),
          ('warning on warningTint', AppColors.warning, AppColors.warningTint, 4.5),
          ('danger on dangerTint', AppColors.danger, AppColors.dangerTint, 4.5),
          ('info on infoTint', AppColors.info, AppColors.infoTint, 4.5),
          ('live on liveTint', AppColors.live, AppColors.liveTint, 4.5),
        ];
        expect(c, isNotNull);
        final bad = [
          for (final (n, fg, bg, need) in pairs)
            if (ratio(fg, bg) < need) '$n: ${ratio(fg, bg).toStringAsFixed(2)} (needs $need)',
        ];
        expect(bad, isEmpty, reason: bad.join('\n'));
      });
    }
  });

  testWidgets('switching recolours every widget at once, is remembered, and can follow the phone', (t) async {
    SharedPreferences.setMockInitialValues({});
    final c = ThemeController.instance;
    await t.runAsync(c.load);
    expect(c.mode, Appearance.system);
    Color shown() => t.widget<ColoredBox>(find.byKey(const ValueKey('probe'))).color;
    await t.pumpWidget(ListenableBuilder(
      listenable: c,
      builder: (_, _) => MaterialApp(theme: buildTheme(), themeAnimationDuration: Duration.zero, home: const _Probe()),
    ));
    expect(shown(), const Color(0xFFF4F4F6));

    await t.runAsync(() => c.set(Appearance.dark));
    await t.pump();
    expect(shown(), const Color(0xFF0C0F14), reason: 'a const widget must repaint too');
    expect(Theme.of(t.element(find.byType(_Probe))).brightness, Brightness.dark);
    final saved = await t.runAsync(() async => (await SharedPreferences.getInstance()).getString('loopair_appearance'));
    expect(saved, 'dark');

    // "Match phone" follows the phone's setting as it changes
    await t.runAsync(() => c.set(Appearance.system));
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await t.pump();
    expect(shown(), const Color(0xFF0C0F14));
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await t.pump();
    expect(shown(), const Color(0xFFF4F4F6));
    t.platformDispatcher.clearPlatformBrightnessTestValue();

    // a fixed choice ignores the phone
    await t.runAsync(() => c.set(Appearance.light));
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await t.pump();
    expect(shown(), const Color(0xFFF4F4F6));
    t.platformDispatcher.clearPlatformBrightnessTestValue();
  });

  testWidgets('the audit catches a clash, and sees fills behind a Stack', (t) async {
    ThemeController.debugSet(false);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Column(children: [
          // dark text on a dark fill: must be caught
          ColoredBox(color: const Color(0xFF02224E), child: Text('hidden', style: TextStyle(color: const Color(0xFF123463)))),
          // navy text on a white pill painted by a sibling under it: fine
          SizedBox(
            width: 200,
            height: 40,
            child: ColoredBox(
              color: const Color(0xFF02224E),
              child: Stack(children: [
                const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(color: Colors.white))),
                Center(child: Text('on the pill', style: TextStyle(color: const Color(0xFF02224E)))),
              ]),
            ),
          ),
        ]),
      ),
    ));
    final found = audit(t, 'control');
    expect(found.map((c) => c.text), ['hidden']);
    expect(checked, 2);
  });

  testWidgets('the selected "Run for" chip on the ad form is readable', (t) async {
    for (final dark in [false, true]) {
      final shot = Shot('Post an ad', admin, (s) => AdFormScreen());
      final clashes = await run(t, shot, dark);
      final chip = find.text('7 days');
      expect(chip, findsNothing); // screen closed after the audit
      expect(clashes.where((c) => c.text.contains('days')), isEmpty, reason: clashes.join('\n'));
    }
    t.view.reset();
  });

  testWidgets('every screen, light and dark: no text or icon clashes with its background', (t) async {
    final all = <Clash>[];
    for (final shot in shots) {
      for (final dark in [false, true]) {
        all.addAll(await run(t, shot, dark));
      }
    }
    t.view.reset();
    if (all.isNotEmpty) {
      // ignore: avoid_print
      print('${all.length} clashes:\n${all.join('\n')}');
    }
    expect(all, isEmpty, reason: '${all.length} clashes, listed above');
  }, timeout: const Timeout(Duration(minutes: 10)));
}

class _Probe extends StatelessWidget {
  const _Probe();
  @override
  Widget build(BuildContext context) =>
      ColoredBox(key: const ValueKey('probe'), color: AppColors.canvas, child: const SizedBox.expand());
}
