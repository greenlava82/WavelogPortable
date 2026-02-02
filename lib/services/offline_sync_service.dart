import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'dart:developer' as developer;
import '../utils/adif_parser.dart';
import 'database_service.dart';

class OfflineSyncService {
  static final OfflineSyncService _instance = OfflineSyncService._internal();
  factory OfflineSyncService() => _instance;
  OfflineSyncService._internal();

  static void _log(String message) {
    developer.log('[OfflineSync] $message');
    print('[OfflineSync] $message');
  }

  /// Sync Wavelog contacts from the API and store locally
  Future<Map<String, dynamic>> syncWavelogContacts({
    required int stationId,
    required String apiKey,
    required String baseUrl,
    required Function(String) onProgress,
  }) async {
    _log('=== SYNC START: Station $stationId ===');
    _log('Base URL: $baseUrl');
    
    final stopwatch = Stopwatch()..start();
    int totalFetched = 0;
    final db = DatabaseService();
    
    try {
      // Step 1: Clear existing contacts
      _log('Step 1: Clearing previous cache...');
      onProgress('Clearing previous cache...');
      await db.clearWavelogContacts();
      _log('Cache cleared');

      // Step 2: Fetch all contacts in batches
      _log('Step 2: Starting fetch loop...');
      int fetchFromId = 0;
      List<Map<String, dynamic>> allQsos = [];
      const int batchSize = 1000;

      while (true) {
        _log('Fetching batch at offset $fetchFromId, batch size $batchSize...');
        onProgress('Fetching batch starting at ID $fetchFromId...');
        
        final batchQsos = await _fetchBatch(
          stationId: stationId,
          apiKey: apiKey,
          baseUrl: baseUrl,
          fetchFromId: fetchFromId,
          limit: batchSize,
        );

        if (batchQsos.isEmpty) {
          _log('Empty batch received, stopping fetch');
          break;
        }

        allQsos.addAll(batchQsos);
        totalFetched += batchQsos.length;
        
        _log('Batch fetch complete: ${batchQsos.length} records, total: $totalFetched');
        onProgress('Downloaded $totalFetched contacts...');

        fetchFromId = totalFetched;
      }
      
      _log('Step 2 complete: Total fetched = $totalFetched');

      // Step 3: Store to database
      _log('Step 3: Processing and storing $totalFetched contacts...');
      onProgress('Processing and storing $totalFetched contacts...');
      
      _log('Transforming ADIF records...');
      onProgress('Transforming $totalFetched records...');
      final transformedContacts = _transformAdifToContacts(allQsos, baseUrl);
      _log('Transformation complete: ${transformedContacts.length} records ready');
      
      // Store in batches for performance
      const batchStoreSize = 250;
      int batchNum = 0;
      final totalBatches = (transformedContacts.length + batchStoreSize - 1) ~/ batchStoreSize;
      
      for (int i = 0; i < transformedContacts.length; i += batchStoreSize) {
        batchNum++;
        final end = (i + batchStoreSize > transformedContacts.length)
            ? transformedContacts.length
            : i + batchStoreSize;
        
        _log('Storing batch $batchNum of $totalBatches (records $i to $end)...');
        onProgress('Storing batch $batchNum of $totalBatches...');
        
        await db.insertWavelogContacts(transformedContacts.sublist(i, end));
        _log('Batch $batchNum stored');
      }
      
      _log('Step 3 complete: All $totalFetched records stored');

      // Step 4: Update sync metadata
      _log('Step 4: Updating sync metadata...');
      await db.updateSyncMetadata(
        stationId: stationId.toString(),
        contactCount: totalFetched,
        timestamp: DateTime.now().millisecondsSinceEpoch,
      );
      _log('Sync metadata updated');

      stopwatch.stop();
      _log('=== SYNC COMPLETE ===');
      _log('Total contacts: $totalFetched');
      _log('Time elapsed: ${stopwatch.elapsedMilliseconds}ms');
      onProgress('Sync complete: $totalFetched contacts stored');

      return {
        'totalContacts': totalFetched,
        'timeTakenMs': stopwatch.elapsedMilliseconds,
      };
    } catch (e) {
      stopwatch.stop();
      _log('=== SYNC ERROR ===');
      _log('Error: $e');
      _log('Stack trace: ${StackTrace.current}');
      onProgress('Error: $e');
      rethrow;
    }
  }

  /// Fetch a single batch of contacts from Wavelog API
  Future<List<Map<String, dynamic>>> _fetchBatch({
    required int stationId,
    required String apiKey,
    required String baseUrl,
    required int fetchFromId,
    required int limit,
  }) async {
    try {
      _log('_fetchBatch: offset=$fetchFromId, limit=$limit');
      
      // Normalize base URL
      String url = baseUrl;
      if (url.endsWith('/')) url = url.substring(0, url.length - 1);
      if (url.endsWith('/index.php/api')) url = url.substring(0, url.length - 14);

      final uri = Uri.parse('$url/index.php/api/get_contacts_adif');
      _log('API URL: $uri');

      _log('Sending HTTP POST request...');
      final requestBody = {
        'key': apiKey,
        'station_id': stationId,
        'fetchfromid': fetchFromId,
        'limit': limit,
      };
      _log('Request body: $requestBody');
      
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(requestBody),
      ).timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          _log('ERROR: HTTP timeout after 60 seconds');
          throw TimeoutException('API request timeout after 60 seconds');
        },
      );

      _log('HTTP response received: status=${response.statusCode}, bodyLength=${response.body.length}');

      if (response.statusCode == 200) {
        _log('Parsing JSON response...');
        final jsonResponse = jsonDecode(response.body);
        
        _log('JSON decoded. Status: ${jsonResponse['status']}');

        // Check if ADIF data is present (API returns "successfull" or "ok" on success)
        final adifText = jsonResponse['adif'] as String?;
        if (adifText != null && adifText.isNotEmpty) {
          _log('ADIF text length: ${adifText.length} characters');
          
          _log('Parsing ADIF...');
          final qsos = AdifParser.parseAdif(adifText);
          _log('ADIF parsing complete: ${qsos.length} QSOs extracted');
          
          return qsos;
        } else {
          _log('API returned no ADIF data. Status: ${jsonResponse['status']}, Reason: ${jsonResponse['reason']}');
          return [];
        }
      } else {
        _log('ERROR: HTTP status ${response.statusCode}');
        throw Exception('API error: ${response.statusCode}');
      }
    } catch (e) {
      _log('_fetchBatch ERROR: $e');
      rethrow;
    }
  }

  /// Transform ADIF parsed maps to wavelog_contacts schema
  /// Maps ADIF tags to table columns
  List<Map<String, dynamic>> _transformAdifToContacts(
    List<Map<String, dynamic>> adifQsos,
    String baseUrl,
  ) {
    try {
      _log('_transformAdifToContacts: Processing ${adifQsos.length} QSOs');
      int processed = 0;
      
      final result = adifQsos.map((adif) {
        processed++;
        if (processed % 1000 == 0) {
          _log('Transform progress: $processed / ${adifQsos.length}');
        }
        
        return {
          'call': adif['call'] ?? '',
          'name': adif['name'] ?? '',
          'license_class': adif['license_class'] ?? '',
          'gridsquare': adif['gridsquare'] ?? '',
          'state': adif['state'] ?? '',
          'country': adif['country'] ?? '',
          'band': adif['band'] ?? '',
          'mode': adif['mode'] ?? '',
          'freq': _parseFreq(adif['freq']),
          'qso_date': adif['qso_date'] ?? '',
          'time_on': adif['time_on'] ?? '',
          'rst_sent': adif['rst_sent'] ?? '',
          'rst_rcvd': adif['rst_rcvd'] ?? '',
          'operator': adif['operator'] ?? '',
          'station_callsign': adif['station_callsign'] ?? '',
        };
      }).toList();
      
      _log('Transform complete: ${result.length} contacts created');
      return result;
    } catch (e) {
      _log('_transformAdifToContacts ERROR: $e');
      rethrow;
    }
  }

  /// Parse frequency string to double (handles various formats)
  double? _parseFreq(dynamic freq) {
    if (freq == null) return null;
    if (freq is double) return freq;
    if (freq is int) return freq.toDouble();
    if (freq is String) {
      return double.tryParse(freq);
    }
    return null;
  }
}
