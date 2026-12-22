import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wavelog_portable/models/log_entry.dart';
import 'package:wavelog_portable/services/confirmation_service.dart';
import 'package:wavelog_portable/services/wavelog_endpoint.dart';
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
                    (q['band'] == null || c['band'] == q['band']),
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
}
