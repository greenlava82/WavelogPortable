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

  /// Sync Wavelog contacts from the API and store locally
  /// 
  /// Parameters:
  ///   - [stationId]: Wavelog station ID
  ///   - [apiKey]: Wavelog API key
  ///   - [baseUrl]: Wavelog base URL (e.g., https://log.example.com)
  ///   - [onProgress]: Callback for progress updates
  /// 
  /// Returns: Map with sync summary { 'totalContacts': int, 'timeTakenMs': int }
  Future<Map<String, dynamic>> syncWavelogContacts({
    required int stationId,
    required String apiKey,
    required String baseUrl,
    required Function(String) onProgress,
  }) async {
    developer.log('Starting Wavelog contacts sync for station $stationId');
    
    final stopwatch = Stopwatch()..start();
    int totalFetched = 0;
    final db = DatabaseService();
    
    try {
      // Step 1: Clear existing contacts
      onProgress('Clearing previous cache...');
      await db.clearWavelogContacts();

      // Step 2: Fetch all contacts in batches
      int fetchFromId = 0;
      List<Map<String, dynamic>> allQsos = [];
      const int batchSize = 500; // Reduced from 1000 for better performance on emulator

      while (true) {
        onProgress('Fetching batch starting at ID $fetchFromId...');
        
        final batchQsos = await _fetchBatch(
          stationId: stationId,
          apiKey: apiKey,
          baseUrl: baseUrl,
          fetchFromId: fetchFromId,
          limit: batchSize,
        );

        if (batchQsos.isEmpty) {
          developer.log('No more contacts to fetch');
          break;
        }

        allQsos.addAll(batchQsos);
        totalFetched += batchQsos.length;
        
        developer.log('Fetched ${batchQsos.length} contacts, total so far: $totalFetched');
        onProgress('Downloaded $totalFetched contacts...');

        // Prepare for next batch
        fetchFromId = totalFetched;
      }

      // Step 3: Store to database
      onProgress('Processing and storing $totalFetched contacts...');
      
      // Transform ADIF maps to match wavelog_contacts schema
      onProgress('Transforming $totalFetched records...');
      final transformedContacts = _transformAdifToContacts(allQsos, baseUrl);
      
      // Store in batches for performance
      const batchStoreSize = 250; // Smaller batches for emulator stability
      for (int i = 0; i < transformedContacts.length; i += batchStoreSize) {
        final end = (i + batchStoreSize > transformedContacts.length)
            ? transformedContacts.length
            : i + batchStoreSize;
        final batchNum = (i ~/ batchStoreSize) + 1;
        final totalBatches = (transformedContacts.length + batchStoreSize - 1) ~/ batchStoreSize;
        onProgress('Storing batch $batchNum of $totalBatches...');
        await db.insertWavelogContacts(transformedContacts.sublist(i, end));
      }

      // Step 4: Update sync metadata
      await db.updateSyncMetadata(
        stationId: stationId.toString(),
        contactCount: totalFetched,
        timestamp: DateTime.now().millisecondsSinceEpoch,
      );

      stopwatch.stop();
      developer.log('Sync completed in ${stopwatch.elapsedMilliseconds}ms');
      onProgress('Sync complete: $totalFetched contacts stored');

      return {
        'totalContacts': totalFetched,
        'timeTakenMs': stopwatch.elapsedMilliseconds,
      };
    } catch (e) {
      stopwatch.stop();
      developer.log('Error during sync: $e');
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
      // Normalize base URL
      String url = baseUrl;
      if (url.endsWith('/')) url = url.substring(0, url.length - 1);
      if (url.endsWith('/index.php/api')) url = url.substring(0, url.length - 14);

      final uri = Uri.parse('$url/index.php/api/get_contacts_adif');

      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'key': apiKey,
          'station_id': stationId,
          'fetchfromid': fetchFromId,
          'limit': limit,
        }),
      ).timeout(
        const Duration(seconds: 60), // Increased from 30s for emulator/slow networks
        onTimeout: () => throw TimeoutException('API request timeout after 60 seconds'),
      );

      if (response.statusCode == 200) {
        final jsonResponse = jsonDecode(response.body);
        
        if (jsonResponse['status'] == 'ok' && jsonResponse['adif'] != null) {
          final adifText = jsonResponse['adif'] as String;
          final qsos = AdifParser.parseAdif(adifText);
          return qsos;
        } else {
          developer.log('API error: ${jsonResponse['reason']}');
          return [];
        }
      } else {
        throw Exception('API error: ${response.statusCode}');
      }
    } catch (e) {
      developer.log('Error fetching batch: $e');
      rethrow;
    }
  }

  /// Transform ADIF parsed maps to wavelog_contacts schema
  /// Maps ADIF tags to table columns
  List<Map<String, dynamic>> _transformAdifToContacts(
    List<Map<String, dynamic>> adifQsos,
    String baseUrl,
  ) {
    return adifQsos.map((adif) {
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
