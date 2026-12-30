import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';

import 'state/app_state.dart';
import 'state/playback_store.dart';
import 'theme/app_theme.dart';
import 'ui/main_shell.dart';
import 'ui/widgets/esc_back.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 初始化 media_kit 播放内核
  MediaKit.ensureInitialized();
  runApp(const TvBoxApp());
}

class TvBoxApp extends StatelessWidget {
  const TvBoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _init(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return MaterialApp(
            home: const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        final (appState, playbackStore) = snapshot.data!;
        return MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: appState),
            ChangeNotifierProvider.value(value: playbackStore),
          ],
          child: MaterialApp(
            title: '冬瓜TV',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.dark(),
            navigatorKey: navigatorKey,
            builder: (context, child) => EscBackScope(
              navigatorKey: navigatorKey,
              child: child ?? const SizedBox.shrink(),
            ),
            home: const MainShell(),
          ),
        );
      },
    );
  }

  Future<(AppState, PlaybackStore)> _init() async {
    final appState = AppState();
    await appState.init();
    final playbackStore = PlaybackStore(appState.config);
    return (appState, playbackStore);
  }
}
