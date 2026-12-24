import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart' show BuildContext, RenderBox, Rect, Offset, Size;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/format.dart';
import '../data/app_store.dart';
import '../data/models.dart';

/// Files and links that leave the app: PDFs, CSV, calendar and maps.
class Exports {
  Exports._();

  static const _navy = PdfColor.fromInt(0xFF02224E);
  static const _muted = PdfColor.fromInt(0xFF6E7585);
  static const _tint = PdfColor.fromInt(0xFFF0F1F4);

  /// The built-in PDF fonts only cover Latin-1. Map the punctuation we use
  /// and replace anything else, so a name in Urdu cannot break the export.
  static String latin(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      b.write(switch (r) {
        0x2013 || 0x2014 => '-',
        0x2018 || 0x2019 => "'",
        0x201C || 0x201D => '"',
        0x2026 => '...',
        _ => r <= 0xFF ? String.fromCharCode(r) : '?',
      });
    }
    return b.toString();
  }

  static pw.Widget _text(String s, {double size = 9, bool bold = false, PdfColor? color}) =>
      pw.Text(latin(s),
          style: pw.TextStyle(
              fontSize: size, color: color, fontWeight: bold ? pw.FontWeight.bold : null));

  static Future<pw.MemoryImage?> _crest() async {
    try {
      final d = await rootBundle.load('assets/logos/air_university.jpeg');
      return pw.MemoryImage(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
    } catch (_) {
      return null;
    }
  }

  static pw.Widget _header(pw.MemoryImage? crest, String title, String subtitle) => pw.Container(
        padding: const pw.EdgeInsets.all(16),
        decoration: const pw.BoxDecoration(
            color: _navy, borderRadius: pw.BorderRadius.all(pw.Radius.circular(10))),
        child: pw.Row(children: [
          if (crest != null)
            pw.Container(
                width: 44,
                height: 44,
                padding: const pw.EdgeInsets.all(4),
                decoration: const pw.BoxDecoration(
                    color: PdfColors.white,
                    borderRadius: pw.BorderRadius.all(pw.Radius.circular(8))),
                child: pw.Image(crest)),
          pw.SizedBox(width: 14),
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              _text(title, size: 17, bold: true, color: PdfColors.white),
              pw.SizedBox(height: 3),
              _text(subtitle, size: 9.5, color: PdfColors.grey300),
            ]),
          ),
        ]),
      );

  static pw.Widget _footer(pw.Context c) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 10),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          _text('Check any slip code in LoopAir under "Verify a slip".', size: 8, color: _muted),
          _text('Page ${c.pageNumber} of ${c.pagesCount}', size: 8, color: _muted),
        ]),
      );

  static pw.Widget _table(List<String> head, List<List<String>> rows, Map<int, double> flex) =>
      pw.TableHelper.fromTextArray(
        headers: head,
        data: [
          for (final r in rows) [for (final c in r) latin(c)]
        ],
        columnWidths: {for (final e in flex.entries) e.key: pw.FlexColumnWidth(e.value)},
        border: null,
        headerStyle:
            pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
        headerDecoration: const pw.BoxDecoration(color: _navy),
        cellStyle: const pw.TextStyle(fontSize: 8.5),
        oddRowDecoration: const pw.BoxDecoration(color: _tint),
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        headerAlignment: pw.Alignment.centerLeft,
        cellAlignment: pw.Alignment.centerLeft,
      );

  /// The student's activity transcript: every accepted session with its slip
  /// code. Rejected records are left out and pending ones are marked.
  static Future<Uint8List> transcript(AppStore store, AppUser u) async {
    final recs =
        store.recordsForUser(u.id).where((r) => r.status != AttendanceStatus.rejected).toList();
    final hours = store.activityHours(u.id);
    final crest = await _crest();
    final doc = pw.Document(title: 'LoopAir activity transcript', author: latin(u.name));

    pw.Widget stat(String v, String l) => pw.Expanded(
          child: pw.Column(children: [
            _text(v, size: 16, bold: true),
            _text(l, size: 8.5, color: _muted),
          ]),
        );

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      footer: _footer,
      build: (_) => [
        _header(crest, 'Co-curricular activity transcript',
            'Air University, Islamabad · issued ${Fmt.date(DateTime.now())}'),
        pw.SizedBox(height: 18),
        _text(u.name, size: 15, bold: true),
        pw.SizedBox(height: 2),
        _text('Reg. no. ${u.regNo ?? '-'} · ${u.department}', size: 10, color: _muted),
        pw.SizedBox(height: 16),
        pw.Row(children: [
          stat('${recs.length}', 'Sessions'),
          stat('${recs.where((r) => r.status == AttendanceStatus.verified).length}', 'Verified'),
          stat('${hours.inHours} h ${hours.inMinutes % 60} m', 'Activity time'),
          stat('${store.societies.where((s) => s.memberIds.contains(u.id)).length}', 'Societies'),
        ]),
        pw.SizedBox(height: 18),
        if (recs.isEmpty)
          _text('No attendance recorded yet.', size: 10, color: _muted)
        else
          _table(
            ['Date', 'Event', 'Society', 'Time present', 'Status', 'Slip code'],
            [
              for (final r in recs)
                [
                  Fmt.date(r.checkInAt),
                  store.eventById(r.eventId)?.title ?? 'Event removed',
                  store.societyById(store.eventById(r.eventId)?.societyId)?.shortName ?? '-',
                  r.duration == null ? '-' : Fmt.duration(r.duration!),
                  r.status.label,
                  r.slipCode,
                ]
            ],
            const {0: 1.3, 1: 2.8, 2: 1.2, 3: 1.2, 4: 1.4, 5: 1.5},
          ),
      ],
    ));
    return doc.save();
  }

  /// The organiser's attendance sheet for one event.
  static Future<Uint8List> attendanceSheet(AppStore store, CampusEvent e) async {
    final recs = store.recordsForEvent(e.id)
      ..sort((a, b) => (store.userById(a.userId)?.name ?? '')
          .toLowerCase()
          .compareTo((store.userById(b.userId)?.name ?? '').toLowerCase()));
    final crest = await _crest();
    final doc = pw.Document(title: latin('Attendance - ${e.title}'));
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      footer: _footer,
      build: (_) => [
        _header(crest, e.title,
            '${store.societyById(e.societyId)?.name ?? ''} · ${Fmt.range(e.startAt, e.endAt)} · ${e.venue}'),
        pw.SizedBox(height: 14),
        _text(
            '${recs.length} present · '
            '${recs.where((r) => r.toDecide(e)).length} awaiting verification · '
            '${e.registeredIds.length} registered',
            size: 10,
            color: _muted),
        pw.SizedBox(height: 12),
        _table(
          ['#', 'Name', 'Reg. no.', 'In', 'Out', 'Status', 'Slip code'],
          [
            for (final (i, r) in recs.indexed)
              [
                '${i + 1}',
                store.userById(r.userId)?.name ?? 'Unknown',
                store.userById(r.userId)?.regNo ?? '-',
                Fmt.time(r.checkInAt),
                r.checkOutAt == null ? '-' : Fmt.time(r.checkOutAt!),
                r.status.label,
                r.slipCode,
              ]
          ],
          const {0: 0.5, 1: 2.4, 2: 1.2, 3: 1.1, 4: 1.1, 5: 1.6, 6: 1.6},
        ),
      ],
    ));
    return doc.save();
  }

  /// Quotes every cell, and defuses text a spreadsheet would run as a formula
  /// (a student could register under a name like `=HYPERLINK(...)`).
  static String csvCell(Object? v) {
    var s = '${v ?? ''}';
    if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  static String attendanceCsv(AppStore store, List<AttendanceRecord> recs) {
    final b = StringBuffer('Name,Reg No,Department,Check in,Check-in location,Method,Check out,'
        'Check-out location,Minutes,Status,Flags,Slip code\r\n');
    for (final r in recs) {
      final u = store.userById(r.userId);
      b.write([
        u?.name,
        u?.regNo,
        u?.department,
        Fmt.stamp(r.checkInAt),
        Fmt.coord(r.checkInLoc.lat, r.checkInLoc.lng),
        r.checkInMethod.label,
        r.checkOutAt == null ? '' : Fmt.stamp(r.checkOutAt!),
        Fmt.coord(r.checkOutLoc?.lat, r.checkOutLoc?.lng),
        r.duration?.inMinutes,
        r.status.label,
        r.flags.join('; '),
        r.slipCode,
      ].map(csvCell).join(','));
      b.write('\r\n');
    }
    return b.toString();
  }

  static String fileName(String title, String ext) {
    final clean = title.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-');
    final short = clean.length > 40 ? clean.substring(0, 40) : clean;
    return 'loopair-${short.replaceAll(RegExp(r'^-+|-+$'), '')}.$ext';
  }

  /// iPads anchor the share sheet to the control that opened it.
  static Rect _origin(BuildContext c) {
    final box = c.findRenderObject();
    if (box is RenderBox && box.hasSize && !box.size.isEmpty) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    return Offset.zero & const Size(1, 1);
  }

  static Future<void> sharePdf(BuildContext context, Future<Uint8List> bytes, String name) async {
    final origin = _origin(context);
    final data = await bytes;
    await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(data, mimeType: 'application/pdf', name: name)],
        fileNameOverrides: [name],
        sharePositionOrigin: origin));
  }

  static Future<void> shareCsv(BuildContext context, String csv, String name) async {
    // The BOM makes Excel read the file as UTF-8.
    final data = Uint8List.fromList(utf8.encode('﻿$csv'));
    await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(data, mimeType: 'text/csv', name: name)],
        fileNameOverrides: [name],
        sharePositionOrigin: _origin(context)));
  }

  static Future<void> shareText(BuildContext context, String text) =>
      SharePlus.instance.share(ShareParams(text: text, sharePositionOrigin: _origin(context)));

  static Uri calendarUri(CampusEvent e, String? society) {
    String z(DateTime t) =>
        '${t.toUtc().toIso8601String().split('.').first.replaceAll(RegExp('[-:]'), '')}Z';
    return Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': e.title,
      'dates': '${z(e.startAt)}/${z(e.endAt)}',
      'location': '${e.venue}, Air University, Islamabad',
      'details': '${e.description}\n\n${society ?? ''} (from LoopAir)',
    });
  }

  static Uri mapsUri(CampusEvent e) =>
      Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': '${e.lat},${e.lng}'});

  static Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
