import 'dart:convert';

import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/log_entry.dart';
import 'callsign_lookup.dart';
import 'wavelog_endpoint.dart';

/// Finds QSOs that became confirmed (LoTW, paper QSL, eQSL, QRZ or Clublog)
/// since the app last checked. API v2 only.
///
/// Wavelog's v2 API doesn't say when or how a QSO was confirmed, only which
/// QSOs are confirmed (qsl_filter). So the app keeps the ids of confirmed
/// QSOs it has already seen and reports the ones that are new. The first
/// check only records that list, so it reports nothing.
/// A newly confirmed QSO and what it confirms for the first time.
class NewConfirmation {
  final LogEntry entry;
  final bool newCall;
  final bool newGrid;
  final bool newDxcc;
  final bool newDxccOnBand;

  const NewConfirmation(
    this.entry, {
    this.newCall = false,
    this.newGrid = false,
    this.newDxcc = false,
    this.newDxccOnBand = false,
  });
}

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
  static Future<List<NewConfirmation>?> checkNew(WavelogEndpoint ep) async {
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
      if (seenRaw != null && prefs.getInt(keySeenTotal) == total) {
        return const [];
      }

      final all = await _fetchAll(ep);
      if (all == null) return null;

      List<NewConfirmation> fresh = [];
      if (seenRaw != null) {
        final seen = seenRaw.isEmpty
            ? <int>{}
            : seenRaw.split(',').map(int.parse).toSet();
        final newEntries = <LogEntry>[];
        final old = <LogEntry>[];
        for (final e in all.entries) {
          (seen.contains(e.key) ? old : newEntries).add(e.value);
        }
        final withDxcc = await _addDxcc(ep, newEntries);
        final known = await _knownDxcc(ep, withDxcc);
        fresh = classify(
          old,
          withDxcc,
          knownDxcc: known.dxcc,
          knownDxccBands: known.dxccBands,
        );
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

  /// Marks which of [fresh] confirm a call, grid, DXCC or DXCC on a band
  /// that none of [old] did. Within [fresh], only the oldest QSO counts as
  /// the first. Returned newest first.
  ///
  /// [knownDxcc] and [knownDxccBands] seed what was confirmed before, as
  /// [LogEntry.dxccKey] and "key@band" (Wavelog's QSO list has no DXCC, so
  /// [old] can't tell).
  static List<NewConfirmation> classify(
    List<LogEntry> old,
    List<LogEntry> fresh, {
    Set<String> knownDxcc = const {},
    Set<String> knownDxccBands = const {},
  }) {
    final calls = <String>{}, grids = <String>{};
    final dxccs = {...knownDxcc}, dxccBands = {...knownDxccBands};
    bool add(Set<String> set, String? key) => key != null && set.add(key);
    void addAll(LogEntry e) {
      add(calls, e.callsign.toUpperCase());
      add(grids, e.grid4);
      add(dxccs, e.dxccKey);
      if (e.dxccKey != null) {
        add(dxccBands, '${e.dxccKey}@${e.band.toLowerCase()}');
      }
    }

    old.forEach(addAll);
    final sorted = [...fresh]
      ..sort(
        (a, b) =>
            (a.timeUtc ?? DateTime(0)).compareTo(b.timeUtc ?? DateTime(0)),
      );
    final result = [
      for (final e in sorted)
        NewConfirmation(
          e,
          newCall: add(calls, e.callsign.toUpperCase()),
          newGrid: add(grids, e.grid4),
          newDxcc: add(dxccs, e.dxccKey),
          newDxccOnBand:
              e.dxccKey != null &&
              add(dxccBands, '${e.dxccKey}@${e.band.toLowerCase()}'),
        ),
    ];
    return result.reversed.toList();
  }

  static String _dxccBandKey(String dxccKey, String band) =>
      '$dxccKey@${band.toLowerCase()}';

  /// Each entry with its DXCC, from the callsign lookup for its QSO date.
  /// Entries the lookup can't resolve keep no DXCC.
  static Future<List<LogEntry>> _addDxcc(
    WavelogEndpoint ep,
    List<LogEntry> entries,
  ) async {
    final cache = <String, (String?, int?)>{};
    final out = <LogEntry>[];
    for (final e in entries) {
      final t = e.timeUtc;
      final date = t == null
          ? null
          : '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
      final key = '${e.callsign}|$date';
      final hit = cache[key] ??= await _lookupDxcc(ep, e.callsign, date);
      out.add(e.withDxcc(hit.$1, hit.$2));
    }
    return out;
  }

  static Future<(String?, int?)> _lookupDxcc(
    WavelogEndpoint ep,
    String call,
    String? date,
  ) async {
    try {
      final response = await http
          .get(
            ep.uri('lookup', {
              'callsign': call,
              if (date != null) 'date': date,
            }),
            headers: ep.headers,
          )
          .timeout(timeout);
      if (response.statusCode != 200) return (null, null);
      final data = jsonDecode(response.body)['data'];
      if (data is! Map) return (null, null);
      final id = int.tryParse('${data['dxcc_id'] ?? ''}');
      final name = (data['dxcc'] is String)
          ? (data['dxcc'] as String).trim()
          : '';
      if (id == null || id <= 0) return (null, null);
      return (name.isEmpty ? null : HamProfile.titleCase(name), id);
    } catch (e) {
      _logger.fine('DXCC lookup failed for $call: $e');
      return (null, null);
    }
  }

  /// DXCC entities (and entity/band pairs) of [fresh] that were already
  /// confirmed before: Wavelog's confirmed count for the entity is higher
  /// than the number of [fresh] QSOs for it. Unknown on error, so no icon.
  static Future<({Set<String> dxcc, Set<String> dxccBands})> _knownDxcc(
    WavelogEndpoint ep,
    List<LogEntry> fresh,
  ) async {
    final perDxcc = <int, int>{};
    final perBand = <(int, String), int>{};
    for (final e in fresh) {
      final id = e.dxcc;
      if (id == null) continue;
      perDxcc[id] = (perDxcc[id] ?? 0) + 1;
      final b = (id, e.band.toLowerCase());
      perBand[b] = (perBand[b] ?? 0) + 1;
    }
    final dxcc = <String>{}, dxccBands = <String>{};
    for (final entry in perDxcc.entries) {
      final total = await _total(ep, {'dxcc_id': '${entry.key}'});
      if (total == null || total > entry.value) dxcc.add('#${entry.key}');
    }
    for (final entry in perBand.entries) {
      final (id, band) = entry.key;
      final total = await _total(ep, {'dxcc_id': '$id', 'band': band});
      if (total == null || total > entry.value) {
        dxccBands.add(_dxccBandKey('#$id', band));
      }
    }
    return (dxcc: dxcc, dxccBands: dxccBands);
  }

  static Future<int?> _total(
    WavelogEndpoint ep, [
    Map<String, String> filter = const {},
  ]) async {
    final response = await http
        .get(
          ep.uri('qso', {'qsl_filter': qslFilter, 'per_page': '1', ...filter}),
          headers: ep.headers,
        )
        .timeout(timeout);
    if (response.statusCode != 200) return null;
    final total = jsonDecode(response.body)['meta']?['total'];
    return total is int ? total : null;
  }

  /// Every confirmed QSO, by id.
  static Future<Map<int, LogEntry>?> _fetchAll(WavelogEndpoint ep) async {
    final result = <int, LogEntry>{};
    for (var page = 1; ; page++) {
      final response = await http
          .get(
            ep.uri('qso', {
              'qsl_filter': qslFilter,
              'per_page': '$pageSize',
              'page': '$page',
            }),
            headers: ep.headers,
          )
          .timeout(timeout);
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      final data = body['data'];
      if (data is! List) return null;
      for (final q in data) {
        final id = int.tryParse('${q['id']}');
        if (id != null) {
          result[id] = LogEntry.fromWavelogV2(q as Map<String, dynamic>);
        }
      }
      if (body['meta']?['has_more'] != true || data.isEmpty) return result;
    }
  }
}
