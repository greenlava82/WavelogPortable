import 'dart:convert';
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/log_entry.dart';
import 'wavelog_endpoint.dart';

/// Finds QSOs that became confirmed (LoTW, paper QSL, eQSL, QRZ or Clublog)
/// since the app last checked. API v2 only.
///
/// Wavelog's v2 API doesn't say when or how a QSO was confirmed, only which
/// QSOs are confirmed (qsl_filter). So the app keeps the ids of confirmed
/// QSOs it has already seen and reports the ones that are new. The first
/// check only records that list, so it reports nothing.
class ConfirmationService {
  static final Logger _logger = Logger('ConfirmationService');

  static const String keySeenIds = 'confirmed_qso_ids';
  static const String keySeenTotal = 'confirmed_qso_total';
  static const String keyScope = 'confirmed_qso_scope';

  static const String qslFilter = 'lotw,qsl,eqsl,qrz,clublog';
  static const int pageSize = 5000; // the API's maximum
  static const Duration timeout = Duration(seconds: 20);

  /// New confirmations, newest QSO first; empty when there are none or on
  /// the first check. Null when Wavelog couldn't be asked.
  static Future<List<LogEntry>?> checkNew(WavelogEndpoint ep) async {
    if (!ep.isConfigured || !ep.isV2) return null;
    final prefs = await SharedPreferences.getInstance();

    // A different logbook (URL) starts over with a fresh baseline.
    final scope = ep.baseUrl;
    final sameScope = prefs.getString(keyScope) == scope;
    final seenRaw = sameScope ? prefs.getString(keySeenIds) : null;

    try {
      // Cheap first: if the number of confirmed QSOs is unchanged, stop.
      final total = await _total(ep);
      if (total == null) return null;
      if (seenRaw != null && prefs.getInt(keySeenTotal) == total) return const [];

      final all = await _fetchAll(ep);
      if (all == null) return null;

      final List<LogEntry> fresh = [];
      if (seenRaw != null) {
        final seen = seenRaw.isEmpty ? <int>{} : seenRaw.split(',').map(int.parse).toSet();
        for (final e in all.entries) {
          if (!seen.contains(e.key)) fresh.add(e.value);
        }
        fresh.sort((a, b) => (b.timeUtc ?? DateTime(0)).compareTo(a.timeUtc ?? DateTime(0)));
      }

      await prefs.setString(keyScope, scope);
      await prefs.setString(keySeenIds, all.keys.join(','));
      await prefs.setInt(keySeenTotal, all.length);
      return fresh;
    } catch (e) {
      _logger.warning('Could not check confirmations: $e');
      return null;
    }
  }

  static Future<int?> _total(WavelogEndpoint ep) async {
    final response = await http
        .get(ep.uri('qso', {'qsl_filter': qslFilter, 'per_page': '1'}), headers: ep.headers)
        .timeout(timeout);
    if (response.statusCode != 200) return null;
    final total = jsonDecode(response.body)['meta']?['total'];
    return total is int ? total : null;
  }

  /// Every confirmed QSO, by id.
  static Future<Map<int, LogEntry>?> _fetchAll(WavelogEndpoint ep) async {
    final result = <int, LogEntry>{};
    for (var page = 1;; page++) {
      final response = await http
          .get(
            ep.uri('qso', {'qsl_filter': qslFilter, 'per_page': '$pageSize', 'page': '$page'}),
            headers: ep.headers,
          )
          .timeout(timeout);
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      final data = body['data'];
      if (data is! List) return null;
      for (final q in data) {
        final id = int.tryParse('${q['id']}');
        if (id != null) result[id] = LogEntry.fromWavelogV2(q as Map<String, dynamic>);
      }
      if (body['meta']?['has_more'] != true || data.isEmpty) return result;
    }
  }
}
