import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

class TextRasterizer {
  /// 한글이 들어 있는 글꼴. 다른 글꼴에 없는 한글도 이 글꼴로 그려 화면과 저장본이 같다.
  static const korean = 'GothicA1';

  static const List<String> presetFonts = [
    korean,
    'Montserrat',
    'PlayfairDisplay',
    'AmaticSC',
    'Pacifico',
    'Oswald',
    'Raleway',
    'Dosis',
  ];

  /// 사진에 넣는 글자의 색과 그 이름.
  static const List<(Color, String)> presetColors = [
    (Color(0xFFFFFFFF), 'editor.white'),
    (Color(0xFF000000), 'editor.black'),
    (Color(0xFFFFEB3B), 'hsl.yellow'),
    (Color(0xFFF44336), 'hsl.red'),
    (Color(0xFF2196F3), 'hsl.blue'),
    (Color(0xFF4CAF50), 'hsl.green'),
  ];

  static Future<Uint8List> rasterize({
    required String text,
    required String fontFamily,
    required double textSize,
    required Color color,
    required double textX,
    required double textY,
    required double rotationDegrees,
    required int imageWidth,
    required int imageHeight,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder,
        Rect.fromLTWH(0, 0, imageWidth.toDouble(), imageHeight.toDouble()));

    // Clear background to fully transparent
    canvas.drawColor(Colors.transparent, BlendMode.clear);

    // Calculate scale factor relative to target image resolution.
    // Standard reference height is 1080.0.
    const baseResolutionHeight = 1080.0;
    final scaleFactor = imageHeight / baseResolutionHeight;
    final finalFontSize =
        (textSize * scaleFactor).clamp(4.0, imageHeight.toDouble());

    final textStyle = TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: const [korean],
      fontSize: finalFontSize,
      color: color,
    );

    final textSpan = TextSpan(text: text, style: textStyle);
    final textPainter = TextPainter(
      text: textSpan,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    );

    // Layout the text with a max width constraint of 80% of image width
    final maxWidth = imageWidth * 0.8;
    textPainter.layout(maxWidth: maxWidth);

    // Position the text centered at (textX, textY)
    final baseX = imageWidth * textX;
    final baseY = imageHeight * textY;
    // Paint around the text centre so the visual preview and saved/exported
    // image use the exact same position and rotation.
    canvas.save();
    canvas.translate(baseX, baseY);
    canvas.rotate(rotationDegrees * math.pi / 180);
    textPainter.paint(
      canvas,
      Offset(-textPainter.width / 2, -textPainter.height / 2),
    );
    canvas.restore();

    final picture = recorder.endRecording();
    final img = await picture.toImage(imageWidth, imageHeight);
    final pngBytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return pngBytes!.buffer.asUint8List();
  }
}
