@Tags(['manual'])
library;

// Renders the update popup to test/manual/goldens/update_popup.png for review.
// Run with: flutter test --update-goldens test/manual/update_popup_screenshot_test.dart
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/app_update.dart';
import 'package:projectnagarsathi/repo/update_service.dart';
import 'package:projectnagarsathi/widgets/update_dialog.dart';

class _FakeUpdateService extends UpdateService {
  @override
  Future<String?> downloadedApkFor(AppUpdate update) async => null;
}

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> assetPaths) async {
    final loader = FontLoader(family);
    for (final path in assetPaths) {
      final data = await rootBundle.load(path);
      loader.addFont(Future.value(data));
    }
    await loader.load();
  }

  await load('Geist', const [
    'assets/fonts/Geist-400.ttf',
    'assets/fonts/Geist-600.ttf',
    'assets/fonts/Geist-700.ttf',
    'assets/fonts/Geist-800.ttf',
    'assets/fonts/Geist-900.ttf',
  ]);

  const iconsPath =
      'C:/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  final icons = File(iconsPath);
  if (icons.existsSync()) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(ByteData.sublistView(icons.readAsBytesSync())),
      );
    await loader.load();
  }
}

const _notes = '''NagarSathi v1.7.2 (version code 15)

What's new
- New update popup with one swipeable card for each highlight. Swipe to read What's new.
- Page dots, dark mode and reduced-motion support in the update popup.
- The app now adds a notification to the bell when a new GitHub release is out.
- GitHub releases now send a push notification to all users.

Downloads
- app-release.apk - Android, release build (sideload).

Builds: Flutter 3.50.4, version 1.7.2+15 (Shorebird release 1110953).
''';

class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Scaffold(
      backgroundColor: tokens.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: tokens.mint,
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(width: 120, height: 14, color: tokens.ink),
                      const SizedBox(height: 8),
                      Container(width: 80, height: 10, color: tokens.muted),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Container(
                height: 140,
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: tokens.border),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                height: 90,
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: tokens.border),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                height: 90,
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: tokens.border),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('renders the update popup', (tester) async {
    await _loadFonts();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    const update = AppUpdate(
      version: AppVersion(major: 1, minor: 7, patch: 2, build: 15),
      tag: 'v1.7.2',
      notes: _notes,
      apkUrl: 'https://example.com/app-release.apk',
      apkSize: 120532035,
      isPriority: false,
      releaseUrl:
          'https://github.com/SohailDev7/Project-Nagarsathi/releases/tag/v1.7.2',
    );

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        home: Builder(
          builder: (context) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              showUpdateDialog(
                context: context,
                update: update,
                service: _FakeUpdateService(),
              );
            });
            return const _Backdrop();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage('assets/icon/icon.png'),
        tester.element(find.byType(UpdateDialog)),
      );
    });
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/update_popup.png'),
    );
  });
}
