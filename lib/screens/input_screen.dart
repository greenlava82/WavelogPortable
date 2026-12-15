import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'details_screen.dart';
import 'settings_screen.dart';
import 'logbook_screen.dart';
import '../config/theme.dart';
import '../services/settings_service.dart';
import '../services/session_service.dart';
import '../widgets/keypad.dart';
import '../widgets/session_drawer.dart';
import '../widgets/status_banner.dart';
import '../widgets/streak_banner.dart';
import '../services/streak_service.dart';
import '../services/streak_reminder.dart';
import '../services/confirmation_service.dart';
import '../widgets/new_confirmations_dialog.dart';


class CallsignInputScreen extends StatefulWidget {
  const CallsignInputScreen({super.key});
  @override
  State<CallsignInputScreen> createState() => _CallsignInputScreenState();
}

class _CallsignInputScreenState extends State<CallsignInputScreen> with WidgetsBindingObserver {
  final TextEditingController _callsignController = TextEditingController();
  StreakStatus? _streak;
  Timer? _streakTimer;
  bool _checkingConfirmations = false;

  @override
  void initState() {
    super.initState();
    SessionService().init(); // Init Service
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkSettings());
    _refreshStreak();
    _checkConfirmations();
    // Keeps "ends in 3h 10m" current, and rolls over at 00:00Z.
    _streakTimer = Timer.periodic(const Duration(minutes: 1), (_) => _tickStreak());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _streakTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStreak();
      _checkConfirmations();
    }
  }

  /// Every minute: keep "ends in 3h 10m" current, roll over at 00:00Z, and
  /// hide the banner if the key is no longer a v2 key.
  Future<void> _tickStreak() async {
    if (!mounted) return;
    if (await StreakService.v2Endpoint() == null) {
      if (mounted && _streak != null) setState(() => _streak = null);
      return;
    }
    final s = _streak;
    final now = DateTime.now().toUtc();
    if (s == null || now.day != s.nowUtc.day) {
      await _refreshStreak();
    } else if (mounted) {
      setState(() => _streak = s.at(now));
    }
  }

  Future<void> _refreshStreak() async {
    final status = await StreakService.current(offline: SessionService().isOfflineMode);
    if (mounted) setState(() => _streak = status);
    await StreakReminder.schedule(status: status);
  }

  /// On open: show QSOs confirmed since the last check (API v2 keys only).
  Future<void> _checkConfirmations() async {
    if (_checkingConfirmations || SessionService().isOfflineMode) return;
    final ep = await StreakService.v2Endpoint();
    if (ep == null) return;
    _checkingConfirmations = true;
    try {
      final fresh = await ConfirmationService.checkNew(ep);
      if (!mounted || fresh == null || fresh.isEmpty) return;
      await showDialog(context: context, builder: (_) => NewConfirmationsDialog(entries: fresh));
    } finally {
      _checkingConfirmations = false;
    }
  }

  Future<void> _checkSettings() async {
    String call = await AppSettings.getString(AppSettings.keyMyCallsign);
    String grid = await AppSettings.getString(AppSettings.keyMyGrid);

    if (call.isEmpty || grid.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Please configure your Station first"), duration: Duration(seconds: 3)),
        );
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const SettingsScreen()),
        );
      }
    }
  }

  void _handleKeyTap(String value) {
    setState(() {
      if (value == 'DEL') {
        if (_callsignController.text.isNotEmpty) {
          _callsignController.text = _callsignController.text.substring(0, _callsignController.text.length - 1);
        }
      } else if (value == 'ENT') {
        if (_callsignController.text.isEmpty) return;
        
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => QsoDetailsScreen(callsign: _callsignController.text)),
        ).then((result) {
          // Clear only if contact was logged successfully
          if (result == true) {
            setState(() {
              _callsignController.clear();
            });
            _refreshStreak();
          }
        });
        
      } else {
        _callsignController.text += value;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    bool showClear = _callsignController.text.isNotEmpty;

    return ListenableBuilder(
      listenable: SessionService(),
      builder: (context, child) {
        final sessionService = SessionService();
        bool isOffline = sessionService.isOfflineMode;
        String? sessionName = sessionService.currentSession?.name;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Wavelog Portable'), 
            backgroundColor: isOffline ? Colors.grey[800] : AppTheme.primaryColor, 
            foregroundColor: Colors.white,
            actions: [
              IconButton(
                tooltip: 'Logbook',
                icon: const Icon(Icons.menu_book),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const LogbookScreen()),
                ),
              ),
            ],
          ),
          drawer: const SessionDrawer(),
          body: Column(
            children: [
              StatusBanner(isOffline: isOffline, sessionName: sessionName),
              if (_streak != null) StreakBanner(status: _streak!),

              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 40.0),
                    child: TextField(
                      controller: _callsignController,
                      readOnly: true, 
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 48, fontWeight: FontWeight.bold, letterSpacing: 2),
                      decoration: InputDecoration(
                        hintText: "CALLSIGN",
                        hintStyle: TextStyle(color: Colors.grey[300]),
                        border: InputBorder.none,
                        suffixIcon: showClear 
                          ? IconButton(
                              icon: const Icon(Icons.cancel, color: Colors.grey, size: 30),
                              onPressed: () {
                                setState(() {
                                  _callsignController.clear();
                                });
                              },
                            )
                          : null,
                      ),
                    ),
                  ),
                ),
              ),
              
              SafeArea(
                top: false, bottom: true,
                child: KeypadWidget(onKeyTap: _handleKeyTap),
              ),
            ],
          ),
        );
      }
    );
  }
}