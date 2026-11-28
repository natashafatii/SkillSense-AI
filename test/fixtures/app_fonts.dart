import 'package:flutter/services.dart';

// Match the font families and bundled files in pubspec.yaml, without CDN or aliases.
Future<void> loadAppTestFonts() async {
  for (final (family, asset) in [
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
  }
}
