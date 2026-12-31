import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/config_service.dart';
import 'services/player_window_service.dart';
import 'state/app_state.dart';
import 'state/playback_store.dart';
import 'theme/app_theme.dart';
import 'ui/main_shell.dart';
import 'ui/player/player_page.dart';
import 'ui/widgets/esc_back.dart';

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (args.contains('--window=player')) {
    runApp(const PlayerWindowApp());
    return;
  }
  runApp(const TvBoxApp());
}

/// 主浏览窗口应用（V8TV）。
class TvBoxApp extends StatelessWidget {
  const TvBoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _init(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return MaterialApp(
            title: 'V8TV',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.dark(),
            home: const Scaffold(
              backgroundColor: TVBoxColors.background,
              body: Center(
                child: CircularProgressIndicator(color: TVBoxColors.accent),
              ),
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
            title: 'V8TV',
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

/// 独立原生播放窗口应用（由 `PlayerWindowManager.swift` 以 `--window=player` 唤起）。
class PlayerWindowApp extends StatefulWidget {
  const PlayerWindowApp({super.key});

  @override
  State<PlayerWindowApp> createState() => _PlayerWindowAppState();
}

class _PlayerWindowAppState extends State<PlayerWindowApp> {
  PlaybackStore? _store;
  PlayerLaunchPayload? _payload;
  int _loadRevision = 0;
  final GlobalKey<PlayerPageState> _playerKey = GlobalKey<PlayerPageState>();

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    final store = PlaybackStore(ConfigService(prefs));
    if (!mounted) return;
    setState(() => _store = store);

    PlayerWindowService.controlChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'loadMedia':
          final raw = call.arguments as String?;
          if (raw == null || raw.isEmpty) return null;
          final payload = PlayerLaunchPayload.decode(raw);
          if (!mounted) return null;
          setState(() {
            _payload = payload;
            _loadRevision++;
          });
          await PlayerWindowService.setTitle(
            '${payload.detail.title} · ${payload.currentEpisode.name}',
          );
          return null;
        case 'willClose':
          await _playerKey.currentState?.shutdownAndClose(
            notifyNativeClose: true,
          );
          return null;
        case 'fullscreenChanged':
          final fs = (call.arguments as bool?) ?? false;
          _playerKey.currentState?.onNativeFullscreenChanged(fs);
          return null;
      }
      return null;
    });

    await PlayerWindowService.notifyReady();
  }

  @override
  void dispose() {
    PlayerWindowService.controlChannel.setMethodCallHandler(null);
    _store?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    final payload = _payload;

    if (store == null || payload == null) {
      return MaterialApp(
        title: 'V8TV 播放器',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: const Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: CircularProgressIndicator(color: TVBoxColors.accent),
          ),
        ),
      );
    }

    return ChangeNotifierProvider.value(
      value: store,
      child: MaterialApp(
        title: '${payload.detail.title} - V8TV',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: PlayerPage(
          key: _playerKey,
          standaloneWindow: true,
          loadRevision: _loadRevision,
          detail: payload.detail,
          source: payload.currentSource,
          episode: payload.currentEpisode,
          allSources: payload.allSources,
          initialSourceIndex: payload.sourceIndex,
          localPaths: payload.localPaths,
        ),
      ),
    );
  }
}
