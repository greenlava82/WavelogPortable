import 'dart:developer' as developer;

/// Simple ADIF parser that extracts QSO records from ADIF text format.
/// 
/// ADIF format:
/// Header: `<TAG:length>value`
/// Records separated by `<EOR>`
/// End of file: `<EOF>`
class AdifParser {
  /// Parse ADIF string and return list of QSO records as Maps
  /// Each QSO is a Map<String, dynamic> with tags as keys
  static List<Map<String, dynamic>> parseAdif(String adifText) {
    final List<Map<String, dynamic>> qsos = [];
    
    if (adifText.isEmpty) {
      return qsos;
    }

    // Remove header (everything before `<EOH>`)
    int eohIndex = adifText.indexOf('<EOH>');
    String dataSection = eohIndex != -1 
        ? adifText.substring(eohIndex + 5) 
        : adifText;

    // Split by `<EOR>` to get individual records
    List<String> records = dataSection.split('<EOR>');

    for (String record in records) {
      record = record.trim();
      if (record.isEmpty) continue;

      final Map<String, dynamic> qso = _parseRecord(record);
      if (qso.isNotEmpty) {
        qsos.add(qso);
      }
    }

    developer.log('Parsed ${qsos.length} QSO records from ADIF');
    return qsos;
  }

  /// Parse a single ADIF record (between `<EOR>` markers)
  static Map<String, dynamic> _parseRecord(String record) {
    final Map<String, dynamic> qso = {};

    // Find all `<TAG:length>value` patterns
    final regex = RegExp(r'<([A-Z_0-9]+):(\d+)>([^<]*)');
    final matches = regex.allMatches(record);

    for (final match in matches) {
      final tag = match.group(1)?.toLowerCase() ?? '';
      final length = int.tryParse(match.group(2) ?? '0') ?? 0;
      final value = match.group(3) ?? '';

      // Trim to specified length (some ADIF files may have extra data)
      final trimmedValue = value.length > length 
          ? value.substring(0, length) 
          : value;

      if (tag.isNotEmpty) {
        qso[tag] = trimmedValue;
      }
    }

    return qso;
  }
}
