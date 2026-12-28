import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dynamotivation_software_hub_ubuntu/app.dart';
import 'package:dynamotivation_software_hub_ubuntu/presentation/controllers/hub_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hub_core/hub_core.dart';
import 'package:hub_core/testing.dart';

import 'yaru_window_mock.dart';

/// The root folder of [package], read from the workspace's package config.
Directory? packageRoot(String package) {
  var dir = Directory.current;
  while (true) {
    final config = File.fromUri(
      dir.uri.resolve('.dart_tool/package_config.json'),
    );
    if (config.existsSync()) {
      final json = jsonDecode(config.readAsStringSync()) as Map;
      for (final entry in (json['packages'] as List).cast<Map>()) {
        if (entry['name'] == package) {
          return Directory.fromUri(config.uri.resolve('${entry['rootUri']}/'));
        }
      }
      return null;
    }
    if (dir.parent.path == dir.path) return null;
    dir = dir.parent;
  }
}

/// Registers the files [names] in [dir] under each of [families]. A missing
/// folder or file is skipped. Names are matched ignoring case because their
/// casing can differ and Linux file systems are case sensitive.
Future<void> loadFonts(
  List<String> families,
  Directory? dir,
  List<String> names,
) async {
  if (dir == null || !dir.existsSync()) return;
  final wanted = {for (final name in names) name.toLowerCase()};
  final files = dir.listSync().whereType<File>().where(
    (file) => wanted.contains(file.uri.pathSegments.last.toLowerCase()),
  );
  if (files.isEmpty) return;
  for (final family in families) {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
    await loader.load();
  }
}

Future<void> loadRealFonts() async {
  final yaru = packageRoot('yaru');
  Directory? inYaru(String path) =>
      yaru == null ? null : Directory.fromUri(yaru.uri.resolve(path));

  // `flutter test` sets FLUTTER_ROOT for the test process.
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  final materialFonts = flutterRoot == null
      ? null
      : Directory('$flutterRoot/bin/cache/artifacts/material_fonts');
  final windowsDir = Platform.environment['WINDIR'];

  await loadFonts(
    ['Ubuntu', 'packages/yaru/Ubuntu'],
    inYaru('assets/fonts/'),
    ['Ubuntu-R.ttf', 'Ubuntu-B.ttf', 'Ubuntu-M.ttf', 'Ubuntu-L.ttf'],
  );
  await loadFonts(
    ['YaruIcons', 'packages/yaru/YaruIcons'],
    inYaru('assets/'),
    ['yaru_icons.otf'],
  );
  await loadFonts(
    ['MaterialIcons'],
    materialFonts,
    ['MaterialIcons-Regular.otf'],
  );
  await loadFonts(
    ['Roboto'],
    materialFonts,
    ['Roboto-Regular.ttf', 'Roboto-Bold.ttf', 'Roboto-Medium.ttf'],
  );
  await loadFonts(
    ['Segoe UI'],
    windowsDir == null ? null : Directory('$windowsDir/Fonts'),
    ['segoeui.ttf'],
  );
}

void main() {
  // Tests run from the package root; the committed images are only rewritten
  // when UPDATE_SCREENSHOTS is set.
  const repoScreenshotsDir = 'screenshots';
  final updateScreenshots = Platform.environment['UPDATE_SCREENSHOTS'] != null;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadRealFonts();
  });

  Future<void> captureScreen({
    required WidgetTester tester,
    required String fileName,
    bool isDark = false,
    bool isSettings = false,
  }) async {
    tester.view.physicalSize = const ui.Size(1060, 780);
    tester.view.devicePixelRatio = 1.0;

    final controller = HubController(
      HubUseCases(
        InMemoryPackageRepository(testCatalog(), refreshDelay: Duration.zero),
        InMemorySettingsRepository(),
      ),
    );
    await controller.load(preferredId: 'geo-background-generator');

    if (isDark) {
      await controller.updateSettings(
        controller.settings.copyWith(themeMode: AppThemeMode.dark),
      );
    } else {
      await controller.updateSettings(
        controller.settings.copyWith(themeMode: AppThemeMode.light),
      );
    }

    final repaintKey = GlobalKey();

    mockYaruWindowChannel();

    await tester.pumpWidget(
      RepaintBoundary(
        key: repaintKey,
        child: DynamotivationUbuntuApp(
          controller: controller,
          initialSettingsOpen: isSettings,
        ),
      ),
    );

    // Give real async IO time to decode images
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    await tester.runAsync(() async {
      final boundary =
          repaintKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();

      if (updateScreenshots) {
        await File('$repoScreenshotsDir/$fileName').writeAsBytes(bytes);
      }

      print('Rendered: $fileName (${bytes.length} bytes)');
    });
  }

  testWidgets('Render Ubuntu Frontend Screenshots with Real Fonts and Icons', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);

    await captureScreen(
      tester: tester,
      fileName: 'ubuntu_frontend_main.png',
      isDark: false,
      isSettings: false,
    );

    await captureScreen(
      tester: tester,
      fileName: 'ubuntu_frontend_dark.png',
      isDark: true,
      isSettings: false,
    );

    await captureScreen(
      tester: tester,
      fileName: 'ubuntu_frontend_settings.png',
      isDark: false,
      isSettings: true,
    );
  });
}
