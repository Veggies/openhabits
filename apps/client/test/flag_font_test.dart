import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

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

  /// How many different colours drawing [text] uses.
  Future<int> colours(String text) async {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontFamily: flagFontFamily, fontSize: 40),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), Offset.zero);
    final image = await recorder.endRecording().toImage(64, 64);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final rgba = data!.buffer.asUint8List();
    return {
      for (var i = 0; i < rgba.length; i += 4)
        if (rgba[i + 3] != 0) rgba[i] << 16 | rgba[i + 1] << 8 | rgba[i + 2],
    }.length;
  }

  testWidgets('a flag is drawn in colour, not left blank', (tester) async {
    // A character the font doesn't have takes up room but draws nothing,
    // so the width alone can't tell a flag from a blank.
    await tester.runAsync(() async {
      expect(await colours('🇯🇵'), greaterThan(10));
      expect(await colours('🇬🇧'), greaterThan(10));
      expect(await colours('A'), 0);
    });
  });

  test('pubspec.yaml bundles the font, and its license, under that name', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('family: $flagFontFamily'));
    expect(pubspec, contains('fonts/NotoColorEmoji-LICENSE.txt'));
  });
}
