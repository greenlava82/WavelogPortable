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

  static const int _batchSize = 1000;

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
    
    try {
      // Step 1: Clear existing contacts
      onProgress('Clearing previous cache...');
      await DatabaseService().clearWavelogContacts();

      // Step 2: Fetch all contacts in batches
      int fetchFromId = 0;
      List<Map<String, dynamic>> allQsos = [];

      while (true) {
        onProgress('Fetching batch starting at ID $fetchFromId...');
        
        final batchQsos = await _fetchBatch(
          stationId: stationId,
          apiKey: apiKey,
          baseUrl: baseUrl,
          fetchFromId: fetchFromId,
          limit: _batchSize,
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

      // Step 3: Store to database (handled in next todo)
      onProgress('Processing and storing $totalFetched contacts...');

      stopwatch.stop();
      developer.log('Sync completed in ${stopwatch.elapsedMilliseconds}ms');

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
        const Duration(seconds: 30),
        onTimeout: () => throw TimeoutException('API request timeout'),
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
}
