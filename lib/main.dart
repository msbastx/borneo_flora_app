import 'package:flutter/material.dart';

import 'core/storage/app_prefs.dart';
import 'app/app_shell.dart';
import 'core/theme/app_theme.dart';
import 'core/ui/app_messenger.dart';
import 'features/guide/capture_guide_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final bool seenGuide = await AppPrefs.hasSeenGuide();
  runApp(FloraApp(seenGuide: seenGuide));
}

class FloraApp extends StatelessWidget {
  const FloraApp({super.key, required this.seenGuide});

  final bool seenGuide;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Borneo Biodiversity Portal',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: AppMessenger.key,
      theme: buildAppTheme(),
      home: seenGuide ? const AppShell() : const _FirstLaunchGuide(),
    );
  }
}

/// Panduan yang tampil otomatis saat aplikasi dibuka.
///
/// Panduan terus tampil pada pembukaan berikutnya sampai pengguna mencentang
/// "Jangan tampilkan panduan ini lagi" (UC-02 A2).
class _FirstLaunchGuide extends StatefulWidget {
  const _FirstLaunchGuide();

  @override
  State<_FirstLaunchGuide> createState() => _FirstLaunchGuideState();
}

class _FirstLaunchGuideState extends State<_FirstLaunchGuide> {
  bool _dontShowAgain = false;

  Future<void> _complete(BuildContext context) async {
    await AppPrefs.setGuideSeen(_dontShowAgain);
    if (!context.mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const AppShell()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CaptureGuideScreen(
      onFinish: () => _complete(context),
      onSkip: () => _complete(context),
      onDontShowAgainChanged: (value) => _dontShowAgain = value,
    );
  }
}
