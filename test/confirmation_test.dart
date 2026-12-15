import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wavelog_portable/services/confirmation_service.dart';
import 'package:wavelog_portable/services/wavelog_endpoint.dart';

const v2Key = 'wl2_abcdef0123456789';

Map<String, dynamic> qso(int id, String call, String date) =>
    {'id': id, 'call': call, 'band': '20m', 'mode': 'FT8', 'submode': null, 'qso_date': date};

void main() {
  final ep = WavelogEndpoint('https://log.example.com', v2Key);
  late List<Map<String, dynamic>> confirmed;
  late List<Uri> requests;

  MockClient client() => MockClient((req) async {
        requests.add(req.url);
        expect(req.url.queryParameters['qsl_filter'], 'lotw,qsl,eqsl,qrz,clublog');
        final perPage = int.parse(req.url.queryParameters['per_page']!);
        final data = confirmed.take(perPage).toList();
        return http.Response(
            jsonEncode({'data': data, 'meta': {'total': confirmed.length, 'has_more': false}}), 200);
      });

  Future<List<dynamic>?> check() => http.runWithClient(() => ConfirmationService.checkNew(ep), client);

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
    expect(fresh!.map((e) => e.callsign), ['IS0KNG', 'K1ABC']);

    requests.clear();
    expect(await check(), isEmpty);
    expect(requests, hasLength(1), reason: 'unchanged total skips the full fetch');
  });

  test('v1 key is not checked', () async {
    expect(await ConfirmationService.checkNew(WavelogEndpoint('https://log.example.com', 'cl123')), isNull);
  });
}
