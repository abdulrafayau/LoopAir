import 'package:http/http.dart' as http;

/// Campus time. Check-in codes rotate every 20 s, so a phone whose clock is a
/// minute off would never match the organiser's QR (and a student could fake
/// an arrival time by changing it). [sync] measures the gap to the server.
class Clock {
  Clock._();

  static Duration offset = Duration.zero;

  static DateTime now() => DateTime.now().add(offset);

  static Future<void> sync(String baseUrl, String apiKey, {http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final sent = DateTime.now();
      final res = await c.get(Uri.parse('$baseUrl/auth/v1/health'),
          headers: {'apikey': apiKey}).timeout(const Duration(seconds: 8));
      final got = DateTime.now();
      final server = parseHttpDate(res.headers['date']);
      if (server == null) return; // browsers hide this header
      final mid = sent.add(got.difference(sent) ~/ 2);
      // The header has 1 s resolution: centre it, and ignore tiny gaps.
      final gap = server.add(const Duration(milliseconds: 500)).difference(mid);
      offset = gap.abs() < const Duration(seconds: 2) ? Duration.zero : gap;
    } catch (_) {
      // Keep the last known offset.
    } finally {
      if (client == null) c.close();
    }
  }

  static DateTime? parseHttpDate(String? v) {
    if (v == null) return null;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final m = RegExp(r'(\d{2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2})').firstMatch(v);
    if (m == null) return null;
    final mon = months.indexOf(m[2]!) + 1;
    if (mon == 0) return null;
    return DateTime.utc(int.parse(m[3]!), mon, int.parse(m[1]!), int.parse(m[4]!), int.parse(m[5]!),
        int.parse(m[6]!));
  }
}
