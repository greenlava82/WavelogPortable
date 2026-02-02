# Debug Logging for Wavelog Offline Sync

## Overview
The sync process now includes comprehensive debug logging at every step to help identify performance issues on the Android emulator.

## Logging Infrastructure

### What Gets Logged
1. **OfflineSyncService** (`lib/services/offline_sync_service.dart`)
   - Sync phase markers: START, COMPLETE, ERROR
   - Each step with timing
   - API requests and responses (status codes, data sizes)
   - Batch fetch details (offset, batch size, records received)
   - Transform progress every 1000 records
   - Database storage batch details
   - Total elapsed time

2. **ADIF Parser** (`lib/utils/adif_parser.dart`)
   - Data section size
   - Record split progress
   - Parsing time and record count

3. **Database Service** (`lib/services/database_service.dart`)
   - Insert operation timing
   - Batch commit progress
   - Total records and time for each insert

### Log Format
All logs use a consistent format:
```
[Component] Message
```

Where Component is one of:
- `[OfflineSync]` - Main sync service
- `[ADIF]` - ADIF parser
- `[DB]` - Database operations

## Viewing Logs

### On Android Emulator
1. Start Flutter logs in a separate terminal:
   ```bash
   flutter logs
   ```

2. Initiate sync in the app

3. Watch for `[OfflineSync]`, `[ADIF]`, and `[DB]` messages

### Example Output
```
[OfflineSync] === SYNC START: Station 1 ===
[OfflineSync] Base URL: https://log.example.com
[OfflineSync] Step 1: Clearing previous cache...
[OfflineSync] Fetching batch at offset 0, batch size 500...
[OfflineSync] _fetchBatch: offset=0, limit=500
[OfflineSync] API URL: https://log.example.com/index.php/api/get_contacts_adif
[OfflineSync] Sending HTTP POST request...
[OfflineSync] HTTP response received: status=200, bodyLength=123456
[ADIF] Removing header from 123456 bytes
[ADIF] Parsing ADIF...
[ADIF] Parsed 500 QSO records in 234ms
[OfflineSync] ADIF parsing complete: 500 QSOs extracted
[OfflineSync] Step 3: Processing and storing 500 contacts...
[OfflineSync] Transforming ADIF records...
[OfflineSync] Transform complete: 500 contacts created
[DB] Inserting 250 wavelog contacts
[DB] Inserted 250 wavelog contacts in 156ms
[OfflineSync] === SYNC COMPLETE ===
[OfflineSync] Time elapsed: 2150ms
```

## Identifying Bottlenecks

### What to Look For
1. **Large gaps in logging** - If there's a >2 second gap with no new logs, that operation is slow
2. **Long individual operation times** - Check ADIF parse time and DB insert times
3. **Missing END markers** - If a step doesn't show completion, it may have crashed

### Performance Baseline (on emulator)
- API fetch (500 records): ~500-1000ms
- ADIF parsing: ~200-400ms
- Transform: ~50-100ms
- Database insert (250 records): ~150-300ms
- Total for 1000 contacts: ~2-3 seconds

### Common Issues

**UI Stalling for >5 seconds**
- Look at logs to see which operation is taking >5s
- Likely candidates: API timeout, large database insert, ADIF parsing large batch

**"ERROR" in logs**
- Look for `[OfflineSync] ERROR:` or `[OfflineSync] === SYNC ERROR ===`
- Stack trace follows the error message

**No logs appearing**
- Ensure `flutter logs` is running before initiating sync
- Try `flutter logs --verbose` for more detail
- Check that stderr redirects are working

## Recent Optimizations

### Applied (Commit e43b427)
- API batch size: 1000 → 500 contacts
- Timeout: 30s → 60s
- Added progress updates: "Transforming" and "Storing batch X of Y"
- Database insert batch: 500 → 250 records

### Result
Still experiencing UI stall - now using debug logging to identify exact bottleneck.

## Next Steps

1. **Run sync with logging enabled**
   ```bash
   flutter logs > sync_log.txt &
   # Then trigger sync in app
   ```

2. **Analyze the log output**
   - Note timing for each phase
   - Identify which operation(s) take >2 seconds
   - Check for any ERROR messages

3. **Share logs**
   - Include the full log output showing the entire sync process
   - Include timing breakdown from COMPLETE marker

## Performance Tuning Levers

If bottleneck is identified:

**API calls are slow:**
- Reduce batch size further (500 → 250)
- Increase timeout more (60s → 90s)
- Check network connectivity

**ADIF parsing is slow:**
- Profile the regex matching
- Consider incremental parsing
- Switch to different ADIF parsing algorithm

**Database inserts are slow:**
- Reduce insert batch size (250 → 100)
- Use transaction differently
- Consider batching strategy change

**General:**
- Move operations to background isolate
- Add progress UI updates more frequently
- Reduce total data being processed

## Related Files
- [TESTING.md](TESTING.md) - Manual testing guide
- [lib/services/offline_sync_service.dart](lib/services/offline_sync_service.dart) - Main sync logic
- [lib/utils/adif_parser.dart](lib/utils/adif_parser.dart) - ADIF parsing
- [lib/services/database_service.dart](lib/services/database_service.dart) - Database operations
