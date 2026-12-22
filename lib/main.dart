import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'providers/music_provider.dart';
import 'providers/skin_provider.dart';
import 'screens/home_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final skinProvider = SkinProvider();
  await skinProvider.init();

  final musicProvider = MusicProvider();
  musicProvider.attachSkinProvider(skinProvider);
  await musicProvider.init();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SkinProvider>.value(value: skinProvider),
        ChangeNotifierProvider<MusicProvider>.value(value: musicProvider),
      ],
      child: const SonicFlowApp(),
    ),
  );

  // Request notification permission & scan library if cache is empty
  unawaited(musicProvider.postLaunchInit());
}

class SonicFlowApp extends StatelessWidget {
  const SonicFlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    final skin = context.watch<SkinProvider>();
    return MaterialApp(
      title: 'Voxen MusicPlayer-Hires',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildTheme(skin),
      home: const HomeScreen(),
    );
  }
}
