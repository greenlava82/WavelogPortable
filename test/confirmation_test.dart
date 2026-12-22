import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wavelog_portable/models/log_entry.dart';
import 'package:wavelog_portable/services/confirmation_service.dart';
import 'package:wavelog_portable/screens/logbook_screen.dart';
import 'package:wavelog_portable/services/wavelog_endpoint.dart';
import 'package:wavelog_portable/locator.dart';
import 'package:wavelog_portable/services/database_service.dart';
import 'package:wavelog_portable/services/session_service.dart';
import 'package:wavelog_portable/widgets/new_confirmations_dialog.dart';

const v2Key = 'wl2_abcdef0123456789';

Map<String, dynamic> qso(int id, String call, String date) => {
  'id': id,
  'call': call,
  'band': '20m',
  'mode': 'FT8',
  'submode': null,
  'qso_date': date,
};

void main() {
  final ep = WavelogEndpoint('https://log.example.com', v2Key);
  late List<Map<String, dynamic>> confirmed;
  late List<Uri> requests;
  // What the callsign lookup answers: call -> (DXCC id, name).
  const dxccOf = {
    'W1AW': (291, 'UNITED STATES OF AMERICA'),
    'K1ABC': (291, 'UNITED STATES OF AMERICA'),
    'IS0KNG': (225, 'SARDINIA'),
  };

  MockClient client() => MockClient((req) async {
    requests.add(req.url);
    final q = req.url.queryParameters;
    if (req.url.path.endsWith('/lookup')) {
      final d = dxccOf[q['callsign']];
      return http.Response(
        jsonEncode({
          'data': {'dxcc': d?.$2 ?? false, 'dxcc_id': d?.$1 ?? -1},
        }),
        200,
      );
    }
    expect(q['qsl_filter'], 'lotw,qsl,eqsl,qrz,clublog');
    final perPage = int.parse(q['per_page']!);
    final matching = q['dxcc_id'] == null
        ? confirmed
        : confirmed
              .where(
                (c) =>
                    '${dxccOf[c['call']]?.$1}' == q['dxcc_id'] &&
                    (q['band'] == null || c['band'] == q['band']) &&
                    (q['qso_until'] == null ||
                        (c['qso_date'] as String).substring(0, 10).compareTo(q['qso_until']!) <= 0),
              )
              .toList();
    final data = matching.take(perPage).toList();
    return http.Response(
      jsonEncode({
        'data': data,
        'meta': {'total': matching.length, 'has_more': false},
      }),
      200,
    );
  });

  Future<List<dynamic>?> check() =>
      http.runWithClient(() => ConfirmationService.checkNew(ep), client);

  setUp(() {
    ConfirmationService.clearCache();
    SharedPreferences.setMockInitialValues({});
    requests = [];
    confirmed = [qso(1, 'W1AW', '2026-10-01 10:00:00')];
  });

  test('first check records a baseline and reports nothing', () async {
    expect(await check(), isEmpty);
  });

  test('reports newly confirmed QSOs, newest first, once', () async {
    await check();
    confirmed = [
      qso(1, 'W1AW', '2026-10-01 10:00:00'),
      qso(2, 'K1ABC', '2026-11-01 10:00:00'),
      qso(3, 'IS0KNG', '2026-12-01 10:00:00'),
    ];
    final fresh = await check();
    expect(fresh!.map((e) => e.entry.callsign), ['IS0KNG', 'K1ABC']);
    final sardinia = fresh.first, usa = fresh.last;
    expect(sardinia.entry.country, 'Sardinia');
    expect([sardinia.newDxcc, sardinia.newDxccOnBand], [true, true]);
    expect(usa.entry.country, 'United States of America');
    expect([usa.newDxcc, usa.newDxccOnBand], [false, false]);

    requests.clear();
    expect(await check(), isEmpty);
    expect(
      requests,
      hasLength(1),
      reason: 'unchanged total skips the full fetch',
    );
  });

  test('v1 key is not checked', () async {
    expect(
      await ConfirmationService.checkNew(
        WavelogEndpoint('https://log.example.com', 'cl123'),
      ),
      isNull,
    );
  });

  test('flags first call, grid, DXCC and DXCC on band', () {
    LogEntry e(String call, String band, int dxcc, String grid, int day) =>
        LogEntry(
          callsign: call,
          timeUtc: DateTime.utc(2026, 1, day),
          band: band,
          mode: 'FT8',
          dxcc: dxcc,
          grid: grid,
        );
    final old = [e('W1AW', '20m', 291, 'FN31pr', 1)];
    final r = ConfirmationService.classify(old, [
      e('W1AW', '40m', 291, 'FN31', 2), // DXCC on a new band only
      e('IS0KNG', '20m', 225, 'JM49', 3), // all new
      e('IS0ABC', '20m', 225, 'JM49', 4), // new call only: IS0KNG came first
    ]);
    final byCall = {for (final c in r) c.entry.callsign: c};
    expect(r.first.entry.callsign, 'IS0ABC');
    final w = byCall['W1AW']!, k = byCall['IS0KNG']!, a = byCall['IS0ABC']!;
    expect(
      [w.newCall, w.newGrid, w.newDxcc, w.newDxccOnBand],
      [false, false, false, true],
    );
    expect(
      [k.newCall, k.newGrid, k.newDxcc, k.newDxccOnBand],
      [true, true, true, true],
    );
    expect(
      [a.newCall, a.newGrid, a.newDxcc, a.newDxccOnBand],
      [true, false, false, false],
    );
  });

  group('forRecent', () {
    Future<Map<int, NewConfirmation>?> forRecent(List<Map<String, dynamic>> recent) => http.runWithClient(
        () => ConfirmationService.forRecent(ep, recent.map(LogEntry.fromWavelogV2).toList()), client);

    List<bool> flags(NewConfirmation c) => [c.newCall, c.newGrid, c.newDxcc, c.newDxccOnBand];

    test('marks confirmed contacts and firsts, against older confirmed QSOs', () async {
      final sameDayOlder = qso(2, 'W1AW', '2026-11-01 09:00:00')..['band'] = '40m';
      final usa = qso(3, 'K1ABC', '2026-11-01 10:00:00')..['band'] = '40m';
      final usa2 = qso(4, 'K1ABC', '2026-11-02 10:00:00')..['band'] = '15m';
      final sardinia = qso(5, 'IS0KNG', '2026-12-01 10:00:00')..['gridsquare'] = 'JM49';
      final sardinia2 = qso(6, 'IS0KNG', '2026-12-02 10:00:00')..['gridsquare'] = 'JM49';
      final unconfirmed = qso(7, 'W1AW', '2026-12-03 10:00:00');
      confirmed = [...confirmed, sameDayOlder, usa, usa2, sardinia, sardinia2];

      final r = (await forRecent([unconfirmed, sardinia2, sardinia, usa2, usa]))!;
      expect(r.keys, unorderedEquals([3, 4, 5, 6]));
      expect(flags(r[3]!), [true, false, false, false], reason: 'USA on 40m was confirmed earlier that day');
      expect(flags(r[4]!), [false, false, false, true]);
      expect(flags(r[5]!), [true, true, true, true]);
      expect(flags(r[6]!), [false, false, false, false]);
    });

    test('reuses the confirmed list and lookups while the total is unchanged', () async {
      await forRecent(confirmed);
      requests.clear();
      await forRecent(confirmed);
      expect(requests.where((u) => u.queryParameters['per_page'] == '5000'), isEmpty);
      expect(requests.where((u) => u.path.endsWith('/lookup')), isEmpty);
    });

    test('null when Wavelog fails', () async {
      final r = await http.runWithClient(() => ConfirmationService.forRecent(ep, const []),
          () => MockClient((_) async => http.Response('', 500)));
      expect(r, isNull);
    });
  });

  testWidgets('popup closes only from its Close button', (tester) async {
    const c = NewConfirmation(LogEntry(callsign: 'IS0KNG', timeUtc: null, band: '20m', mode: 'FT8'), newCall: true);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) =>
            TextButton(onPressed: () => NewConfirmationsDialog.show(context, [c]), child: const Text('open')),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('IS0KNG'), findsOneWidget);

    await tester.binding.handlePopRoute(); // Android back
    await tester.pumpAndSettle();
    expect(find.text('IS0KNG'), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('IS0KNG'), findsNothing);
  });

  testWidgets('logbook shows confirmations on a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'wavelog_url': 'https://log.example.com', 'wavelog_key': v2Key});
    await locator.reset();
    locator.registerSingleton<SessionService>(SessionService.create(databaseService: DatabaseService.create()));
    final sardinia = qso(5, 'IS0KNG', '2026-12-01 10:00:00')..['gridsquare'] = 'JM49';
    final recent = [qso(7, 'K1ABC', '2026-12-03 10:00:00'), sardinia];
    confirmed = [...confirmed, sardinia];
    final api = client();
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: LogbookScreen()));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          if (req.url.queryParameters['limit'] != null) {
            return http.Response(jsonEncode({'data': recent, 'meta': {}}), 200);
          }
          return http.Response.fromStream(await api.send(http.Request('GET', req.url)));
        }));
    expect(find.text('K1ABC'), findsOneWidget);
    expect(find.byTooltip('Confirmed'), findsOneWidget);
    expect(find.byTooltip('New call'), findsOneWidget);
    expect(find.byTooltip('New grid'), findsOneWidget);
    expect(find.byTooltip('New DXCC'), findsOneWidget);
    expect(find.text('DXCC on band'), findsOneWidget);
    expect(find.text('From your Wavelog logbook'), findsOneWidget);
  });
}
