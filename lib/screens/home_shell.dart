import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../updater.dart';
import '../widgets/mini_player.dart';
import 'songs_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  @override
  void initState() {
    super.initState();
    _autoCheckUpdate();
  }

  Future<void> _autoCheckUpdate() async {
    try {
      final result = await checkForUpdate();
      if (result.update != null && mounted) {
        await showUpdateDialog(context, result.update!);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        extendBody: true,
        body: const SongsPage(),
        bottomNavigationBar: const MiniPlayer(),
      ),
    );
  }
}
