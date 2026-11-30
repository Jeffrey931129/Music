import 'package:material_ui/material_ui.dart';

import 'media_handler.dart';
import 'screens/home_shell.dart';
import 'screens/sign_in_page.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = AppStore();
  await store.load();
  try {
    await MediaHandler.start(store.player, durationOf: store.durationOf);
  } catch (e) {
    debugPrint('MediaHandler start error: $e');
  }
  runApp(MusicApp(store: store));
}

const _cjk = TextStyle(
  locale: Locale.fromSubtags(
    languageCode: 'zh',
    scriptCode: 'Hant',
    countryCode: 'TW',
  ),
);
const _cjkTextTheme = TextTheme(
  displayLarge: _cjk,
  displayMedium: _cjk,
  displaySmall: _cjk,
  headlineLarge: _cjk,
  headlineMedium: _cjk,
  headlineSmall: _cjk,
  titleLarge: _cjk,
  titleMedium: _cjk,
  titleSmall: _cjk,
  bodyLarge: _cjk,
  bodyMedium: _cjk,
  bodySmall: _cjk,
  labelLarge: _cjk,
  labelMedium: _cjk,
  labelSmall: _cjk,
);

ThemeData _theme(Brightness brightness) {
  final base = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.lightBlue,
      brightness: brightness,
    ),
    useMaterial3: true,
  );
  return base.copyWith(textTheme: base.textTheme.merge(_cjkTextTheme));
}

class MusicApp extends StatelessWidget {
  final AppStore store;
  const MusicApp({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      store: store,
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) => MaterialApp(
          title: 'Music',
          debugShowCheckedModeBanner: false,
          themeMode: store.themeMode,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          home: store.profile == null ? const SignInPage() : const HomeShell(),
        ),
      ),
    );
  }
}
