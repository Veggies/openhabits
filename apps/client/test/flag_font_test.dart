import 'dart:io';
import 'dart:typed_data';

import 'package:client/ui/common.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Windows' emoji font has no country flags, so the app bundles one. A flag
/// is two letters ("J" and "P" for Japan) that the font has to join into
/// one picture; if it doesn't, the flag shows as "JP".
void main() {
  setUpAll(() async {
    final bytes = File('fonts/NotoColorEmoji-flagsonly.ttf').readAsBytesSync();
    await (FontLoader(
      flagFontFamily,
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  });

  double width(String text) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontFamily: flagFontFamily, fontSize: 20),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return painter.width;
  }

  test('a flag is drawn as one picture, not two letters', () {
    final oneLetter = width('\u{1F1EF}'); // the "J" half of 🇯🇵
    expect(oneLetter, greaterThan(0));
    expect(width('🇯🇵'), closeTo(oneLetter, 0.5));
    expect(width('🇯🇵🇺🇸'), closeTo(oneLetter * 2, 1));
  });

  test("England's flag, made of tag characters, is drawn too", () {
    final england =
        '\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}';
    expect(width(england), closeTo(width('\u{1F3F4}'), 0.5));
  });

  test('pubspec.yaml bundles the font, and its license, under that name', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('family: $flagFontFamily'));
    expect(pubspec, contains('fonts/NotoColorEmoji-LICENSE.txt'));
  });
}
