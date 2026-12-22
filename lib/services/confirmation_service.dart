import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/log_entry.dart';
import 'callsign_lookup.dart';
import 'wavelog_endpoint.dart';

/// A confirmed QSO and what it confirms for the first time.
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

  bool get isNew => newCall || newGrid || newDxcc || newDxccOnBand;
}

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

  // Every confirmed QSO as last fetched, reused while the total is unchanged.
  static ({String scope, int total, Map<int, LogEntry> qsos})? _confirmed;

  // DXCC by "url|call|date". Only successful lookups are kept.
  static final Map<String, (String?, int?)> _dxccCache = {};

  @visibleForTesting
  static void clearCache() {
    _confirmed = null;
    _dxccCache.clear();
  }

  /// The confirmed QSOs among [recent], by QSO id. [recent] must be the
  /// newest contacts in the logbook with none left out. A QSO is marked new
  /// when no older confirmed QSO has that call, grid, DXCC or DXCC on that
  /// band. Null when Wavelog couldn't be asked.
  static Future<Map<int, NewConfirmation>?> forRecent(
    WavelogEndpoint ep,
    List<LogEntry> recent,
  ) async {
    if (!ep.isConfigured || !ep.isV2) return null;
    try {
      final total = await _total(ep);
      if (total == null) return null;
      final all = await _allConfirmed(ep, total);
      if (all == null) return null;

      final ids = {for (final e in recent) e.id};
      final mine = <LogEntry>[];
      final older = <LogEntry>[];
      for (final e in all.entries) {
        (ids.contains(e.key) ? mine : older).add(e.value);
      }
      final withDxcc = await _addDxcc(ep, mine);
      final known = await _knownDxcc(ep, withDxcc, olderOnly: true);
      final result = classify(
        older,
        withDxcc,
        knownDxcc: known.dxcc,
        knownDxccBands: known.dxccBands,
      );
      return {for (final c in result) c.entry.id!: c};
    } catch (e) {
      _logger.warning('Could not load confirmations: $e');
      return null;
    }
  }

  static Future<Map<int, LogEntry>?> _allConfirmed(
    WavelogEndpoint ep,
    int total,
  ) async {
    final scope = '${ep.baseUrl}|${ep.apiKey}';
    final cached = _confirmed;
    if (cached != null && cached.scope == scope && cached.total == total) {
      return cached.qsos;
    }
    final qsos = await _fetchAll(ep);
    if (qsos != null) _confirmed = (scope: scope, total: total, qsos: qsos);
    return qsos;
  }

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

      final all = await _allConfirmed(ep, total);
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
    String key(LogEntry e) => '${ep.baseUrl}|${e.callsign}|${_date(e.timeUtc)}';
    final missing = {
      for (final e in entries)
        if (!_dxccCache.containsKey(key(e))) key(e): e,
    };
    await _each(missing.entries, (m) async {
      final hit = await _lookupDxcc(ep, m.value.callsign, _date(m.value.timeUtc));
      if (hit.$2 != null) _dxccCache[m.key] = hit;
    });
    return [
      for (final e in entries)
        e.withDxcc(_dxccCache[key(e)]?.$1, _dxccCache[key(e)]?.$2),
    ];
  }

  /// "2026-11-18", the form the API's date parameters take.
  static String? _date(DateTime? t) => t?.toIso8601String().substring(0, 10);

  /// Runs [action] on every item, a few at a time.
  static Future<void> _each<T>(
    Iterable<T> items,
    Future<void> Function(T) action,
  ) async {
    final list = items.toList();
    for (var i = 0; i < list.length; i += 6) {
      await Future.wait(list.skip(i).take(6).map(action));
    }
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

  /// DXCC entities (and entity/band pairs) of [fresh] that other QSOs also
  /// confirm: Wavelog's confirmed count is higher than the number of [fresh]
  /// QSOs. Counts as known on error, so no icon.
  ///
  /// With [olderOnly], only QSOs up to the day of the oldest [fresh] QSO for
  /// that entity (or entity/band) are counted.
  static Future<({Set<String> dxcc, Set<String> dxccBands})> _knownDxcc(
    WavelogEndpoint ep,
    List<LogEntry> fresh, {
    bool olderOnly = false,
  }) async {
    final perDxcc = <int, List<LogEntry>>{};
    final perBand = <(int, String), List<LogEntry>>{};
    for (final e in fresh) {
      final id = e.dxcc;
      if (id == null) continue;
      perDxcc.putIfAbsent(id, () => []).add(e);
      perBand.putIfAbsent((id, e.band.toLowerCase()), () => []).add(e);
    }

    Future<bool> known(List<LogEntry> group, Map<String, String> filter) async {
      var count = group.length;
      if (olderOnly) {
        if (group.any((e) => e.timeUtc == null)) return true;
        final days = group.map((e) => _date(e.timeUtc)!).toList()..sort();
        filter = {...filter, 'qso_until': days.first};
        count = days.where((d) => d == days.first).length;
      }
      final total = await _total(ep, filter);
      return total == null || total > count;
    }

    final dxcc = <String>{}, dxccBands = <String>{};
    await _each(perDxcc.entries, (e) async {
      if (await known(e.value, {'dxcc_id': '${e.key}'})) dxcc.add('#${e.key}');
    });
    await _each(perBand.entries, (e) async {
      final (id, band) = e.key;
      if (await known(e.value, {'dxcc_id': '$id', 'band': band})) {
        dxccBands.add(_dxccBandKey('#$id', band));
      }
    });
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
