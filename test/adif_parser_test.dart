import 'package:flutter_test/flutter_test.dart';
import 'package:wavelog_portable/utils/adif_parser.dart';

void main() {
  group('AdifParser Tests', () {
    test('Parse single QSO from ADIF', () {
      // Sample ADIF with one QSO (from the curl response we got earlier)
      const adifText = '''Wavelog ADIF export
<ADIF_VER:5>3.1.6
<PROGRAMID:7>Wavelog
<PROGRAMVERSION:5>2.2.2
<EOH>

<BAND:3>20m
<CALL:5>AF4PS
<COUNTRY:24>United States Of America
<MODE:3>SSB
<NAME:18>Henry M Steinmeyer
<GRIDSQUARE:6>EL88SB
<QSO_DATE:8>20250820
<TIME_ON:6>131919
<FREQ:6>14.332
<RST_RCVD:2>57
<RST_SENT:2>59
<EOR>

<BAND:3>20m
<CALL:6>MI0YBH
<COUNTRY:16>Northern Ireland
<MODE:3>SSB
<NAME:24>James F (Seamus) McCourt
<GRIDSQUARE:6>IO64no
<QSO_DATE:8>20250821
<TIME_ON:6>230857
<FREQ:6>14.275
<RST_RCVD:2>57
<RST_SENT:2>57
<EOR>
''';

      final qsos = AdifParser.parseAdif(adifText);

      expect(qsos.length, 2);
      
      // Check first QSO
      expect(qsos[0]['call'], 'AF4PS');
      expect(qsos[0]['name'], 'Henry M Steinmeyer');
      expect(qsos[0]['gridsquare'], 'EL88SB');
      expect(qsos[0]['mode'], 'SSB');
      expect(qsos[0]['qso_date'], '20250820');
      expect(qsos[0]['time_on'], '131919');
      
      // Check second QSO
      expect(qsos[1]['call'], 'MI0YBH');
      expect(qsos[1]['name'], 'James F (Seamus) McCourt');
      expect(qsos[1]['gridsquare'], 'IO64no');
      expect(qsos[1]['qso_date'], '20250821');
    });

    test('Parse empty ADIF', () {
      const adifText = '';
      final qsos = AdifParser.parseAdif(adifText);
      expect(qsos.isEmpty, true);
    });

    test('Parse ADIF with header only', () {
      const adifText = '''<ADIF_VER:5>3.1.6
<EOH>
''';
      final qsos = AdifParser.parseAdif(adifText);
      expect(qsos.isEmpty, true);
    });
  });
}
