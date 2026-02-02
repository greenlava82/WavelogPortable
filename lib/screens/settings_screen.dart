import 'package:flutter/material.dart';
import '../config/theme.dart';
import '../services/settings_service.dart';
import '../services/wavelog_service.dart';
import '../services/database_service.dart';
import '../services/offline_sync_service.dart';
import '../widgets/app_about_dialog.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _callsignCtrl = TextEditingController();
  final _gridCtrl = TextEditingController();
  final _wavelogUrlCtrl = TextEditingController();
  final _wavelogKeyCtrl = TextEditingController();
  final _hamqthUserCtrl = TextEditingController();
  final _hamqthPassCtrl = TextEditingController();

  List<String> _activeModes = [];
  
  String? _selectedStationId;
  List<Map<String, String>> _availableStations = [];
  bool _isLoadingStations = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    String call = await AppSettings.getString(AppSettings.keyMyCallsign);
    String grid = await AppSettings.getString(AppSettings.keyMyGrid);
    String url = await AppSettings.getString(AppSettings.keyWavelogUrl);

    // Migration: Remove legacy API path if present
    if (url.endsWith('/index.php/api')) {
      url = url.substring(0, url.length - 14);
      await AppSettings.saveString(AppSettings.keyWavelogUrl, url);
    }

    String key = await AppSettings.getString(AppSettings.keyWavelogKey);
    String stId = await AppSettings.getString(AppSettings.keyWavelogStationId);
    String hUser = await AppSettings.getString(AppSettings.keyHamQthUser);
    String hPass = await AppSettings.getString(AppSettings.keyHamQthPass);
    List<String> modes = await AppSettings.getModes();

    setState(() {
      _callsignCtrl.text = call;
      _gridCtrl.text = grid;
      _wavelogUrlCtrl.text = url;
      _wavelogKeyCtrl.text = key;
      _hamqthUserCtrl.text = hUser;
      _hamqthPassCtrl.text = hPass;
      _activeModes = modes;
      
      if (stId.isNotEmpty) {
        _selectedStationId = stId;
        _availableStations = [{'id': stId, 'name': 'Saved ID: $stId (Tap Refresh)'}];
      }
    });
  }

  Future<void> _fetchStationList() async {
    if (_wavelogUrlCtrl.text.isEmpty || _wavelogKeyCtrl.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Enter URL and Key first")));
      return;
    }

    setState(() => _isLoadingStations = true);

    List<Map<String, String>> stations = await WavelogService.fetchStations(
      _wavelogUrlCtrl.text, 
      _wavelogKeyCtrl.text
    );

    setState(() {
      _isLoadingStations = false;
      if (stations.isNotEmpty) {
        _availableStations = stations;
        
        bool found = stations.any((s) => s['id'] == _selectedStationId);
        if (!found) {
          _selectedStationId = stations.first['id'];
        }
        
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Found ${stations.length} profiles"), backgroundColor: Colors.green));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("No profiles found (Check URL/Key)"), backgroundColor: Colors.orange));
      }
    });
  }

  Future<void> _saveAll() async {
    await AppSettings.saveString(AppSettings.keyMyCallsign, _callsignCtrl.text.toUpperCase());
    await AppSettings.saveString(AppSettings.keyMyGrid, _gridCtrl.text.toUpperCase());
    await AppSettings.saveString(AppSettings.keyWavelogUrl, _wavelogUrlCtrl.text);
    await AppSettings.saveString(AppSettings.keyWavelogKey, _wavelogKeyCtrl.text);
    await AppSettings.saveString(AppSettings.keyWavelogStationId, _selectedStationId ?? "");
    await AppSettings.saveString(AppSettings.keyHamQthUser, _hamqthUserCtrl.text);
    await AppSettings.saveString(AppSettings.keyHamQthPass, _hamqthPassCtrl.text);
    await AppSettings.saveModes(_activeModes);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Settings Saved'), backgroundColor: Colors.green),
      );
    }
  }

  void _toggleMode(String mode, bool isActive) {
    setState(() {
      if (isActive) {
        _activeModes.add(mode);
      } else {
        _activeModes.remove(mode);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Settings"), backgroundColor: AppTheme.primaryColor, foregroundColor: Colors.white),
      floatingActionButton: FloatingActionButton(
        onPressed: _saveAll,
        backgroundColor: AppTheme.primaryColor,
        child: const Icon(Icons.save, color: Colors.white),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildHeader("My Station"),
          _buildTextField("My Callsign", _callsignCtrl, icon: Icons.face),
          _buildTextField("My Grid Square", _gridCtrl, icon: Icons.grid_4x4),

          _buildHeader("Active Modes"),
          Card(
            child: ExpansionTile(
              title: Text("${_activeModes.length} Modes Selected"),
              children: masterModeList.map((mode) {
                return CheckboxListTile(
                  title: Text(mode),
                  value: _activeModes.contains(mode),
                  onChanged: (val) => _toggleMode(mode, val!),
                  dense: true,
                );
              }).toList(),
            ),
          ),

          _buildHeader("Wavelog Integration"),
          _buildTextField("Wavelog URL", _wavelogUrlCtrl, hint: "https://log.mysite.com", icon: Icons.link),
          _buildTextField("API Key", _wavelogKeyCtrl, icon: Icons.vpn_key),
          
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: "Station Profile",
                border: OutlineInputBorder(),
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _selectedStationId,
                        isExpanded: true,
                        hint: const Text("Tap Refresh to Load"),
                        items: _availableStations.map((station) {
                          return DropdownMenuItem<String>(
                            value: station['id'],
                            child: Text(station['name']!, overflow: TextOverflow.ellipsis),
                          );
                        }).toList(),
                        onChanged: (val) => setState(() => _selectedStationId = val),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: _isLoadingStations 
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) 
                      : const Icon(Icons.refresh, color: Colors.blue),
                    onPressed: _fetchStationList,
                    tooltip: "Fetch Profiles from Wavelog",
                  ),
                ],
              ),
            ),
          ),

          _buildHeader("Lookup Credentials (QRZ)"),
          _buildTextField("Username", _hamqthUserCtrl, icon: Icons.person),
          _buildTextField("Password", _hamqthPassCtrl, obscure: true, icon: Icons.lock),
          

          _buildHeader("Databases"),
          ListTile(
            title: const Text("Download POTA/SOTA Databases"),
            subtitle: const Text("Required for offline search"),
            leading: const Icon(Icons.cloud_download),
            onTap: () async {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Starting Download... Check Debug Console"), duration: Duration(seconds: 2))
              );
              
              await DatabaseService().updateAllDatabases((status) {
                // Status updates are handled via SnackBar notifications
              });

              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Database Update Complete!"), backgroundColor: Colors.green)
                );
              }
            },
          ),
          
          _buildHeader("Offline & Sync"),
          FutureBuilder<int?>(
            future: DatabaseService().getLastSyncTimestamp('1'), // Station ID from settings
            builder: (context, snapshot) {
              String lastSyncText = "Never synced";
              if (snapshot.hasData && snapshot.data != null) {
                final lastSync = DateTime.fromMillisecondsSinceEpoch(snapshot.data!);
                final now = DateTime.now();
                final diff = now.difference(lastSync);
                if (diff.inMinutes < 1) {
                  lastSyncText = "Synced just now";
                } else if (diff.inHours < 1) {
                  lastSyncText = "Synced ${diff.inMinutes}m ago";
                } else if (diff.inDays < 1) {
                  lastSyncText = "Synced ${diff.inHours}h ago";
                } else {
                  lastSyncText = "Synced ${diff.inDays}d ago";
                }
              }
              return ListTile(
                title: const Text("Sync Wavelog Contacts"),
                subtitle: Text(lastSyncText),
                leading: const Icon(Icons.sync),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey),
                onTap: () => _showSyncDialog(),
              );
            },
          ),
          _buildHeader("About"),
          ListTile(
            leading: const Icon(Icons.info_outline, color: AppTheme.primaryColor),
            title: const Text("App Info & Version"),
            subtitle: const Text("Developer credits and links"),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey),
            onTap: () {
              showDialog(
                context: context,
                builder: (context) => const AppAboutDialog(),
              );
            },
          ),
          
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  void _showSyncDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return _SyncProgressDialog();
      },
    );
  }

  Widget _buildHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 24, 0, 8),
      child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.primaryColor)),
    );
  }

  Widget _buildTextField(String label, TextEditingController ctrl, {String? hint, bool obscure = false, IconData? icon}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: ctrl,
        obscureText: obscure,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: icon != null ? Icon(icon) : null,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }
}

/// Dialog showing sync progress and status
class _SyncProgressDialog extends StatefulWidget {
  @override
  State<_SyncProgressDialog> createState() => _SyncProgressDialogState();
}

class _SyncProgressDialogState extends State<_SyncProgressDialog> {
  late String _statusMessage;
  bool _isSyncing = true;
  bool _hasError = false;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();
    _statusMessage = 'Starting sync...';
    _startSync();
  }

  Future<void> _startSync() async {
    try {
      String stationId = await AppSettings.getString(AppSettings.keyWavelogStationId);
      String apiKey = await AppSettings.getString(AppSettings.keyWavelogKey);
      String baseUrl = await AppSettings.getString(AppSettings.keyWavelogUrl);

      if (stationId.isEmpty || apiKey.isEmpty || baseUrl.isEmpty) {
        setState(() {
          _isSyncing = false;
          _hasError = true;
          _errorMessage = 'Missing Wavelog credentials in settings';
        });
        return;
      }

      final sync = OfflineSyncService();
      final result = await sync.syncWavelogContacts(
        stationId: int.parse(stationId),
        apiKey: apiKey,
        baseUrl: baseUrl,
        onProgress: (message) {
          if (mounted) {
            setState(() {
              _statusMessage = message;
            });
          }
        },
      );

      if (mounted) {
        setState(() {
          _isSyncing = false;
          _statusMessage = 'Sync complete: ${result['totalContacts']} contacts downloaded in ${(result['timeTakenMs'] as int) ~/ 1000}s';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSyncing = false;
          _hasError = true;
          _errorMessage = 'Sync failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Syncing Wavelog Contacts'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_isSyncing)
            const Padding(
              padding: EdgeInsets.only(bottom: 16.0),
              child: CircularProgressIndicator(),
            ),
          Text(
            _statusMessage,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _hasError ? Colors.red : Colors.black,
              fontWeight: _hasError ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          if (_hasError && _errorMessage.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12.0),
              child: Text(
                _errorMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
        ],
      ),
      actions: [
        if (!_isSyncing)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
      ],
    );
  }
}