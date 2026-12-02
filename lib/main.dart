import 'package:material_ui/material_ui.dart';
import 'config/theme.dart';
import 'screens/input_screen.dart';
import 'locator.dart';
import 'services/streak_reminder.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  setupLocator();
  await StreakReminder.initialize();
  runApp(const WavelogPortable());
}

class WavelogPortable extends StatelessWidget {
  const WavelogPortable({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wavelog Portable',
      theme: ThemeData(
        useMaterial3: true,
        primaryColor: AppTheme.primaryColor,
        scaffoldBackgroundColor: AppTheme.backgroundColor,
        colorScheme: ColorScheme.fromSeed(seedColor: AppTheme.primaryColor),
      ),
      home: const CallsignInputScreen(),
    );
  }
}