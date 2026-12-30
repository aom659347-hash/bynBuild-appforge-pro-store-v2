import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

class IconPreset {
  final String name;
  final Color startColor;
  final Color endColor;
  final Color textColor;

  const IconPreset({
    required this.name,
    required this.startColor,
    required this.endColor,
    required this.textColor,
  });
}

class IconStudioService {
  static const List<IconPreset> presets = [
    IconPreset(
      name: 'أسود وذهبي',
      startColor: Color(0xFF0A0A0D),
      endColor: Color(0xFF2B210B),
      textColor: Color(0xFFF3D27A),
    ),
    IconPreset(
      name: 'ذهبي ملكي',
      startColor: Color(0xFFD4AF37),
      endColor: Color(0xFF8C6B14),
      textColor: Color(0xFF0B0A08),
    ),
    IconPreset(
      name: 'زمردي داكن',
      startColor: Color(0xFF052E2B),
      endColor: Color(0xFF10B981),
      textColor: Colors.white,
    ),
    IconPreset(
      name: 'ياقوتي أزرق',
      startColor: Color(0xFF0F172A),
      endColor: Color(0xFF2563EB),
      textColor: Colors.white,
    ),
    IconPreset(
      name: 'بنفسجي ليلي',
      startColor: Color(0xFF1E1B4B),
      endColor: Color(0xFF7C3AED),
      textColor: Colors.white,
    ),
    IconPreset(
      name: 'أحمر قرمزي',
      startColor: Color(0xFF2A0810),
      endColor: Color(0xFFDC2626),
      textColor: Colors.white,
    ),
  ];

  static Future<Uint8List> renderIconPng({
    required IconPreset preset,
    required String symbol,
    bool showGoldFrame = true,
  }) async {
    const double size = 512;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, size, size));

    // Background gradient
    final bgPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(size, size),
        [preset.startColor, preset.endColor],
      );
    canvas.drawRect(const Rect.fromLTWH(0, 0, size, size), bgPaint);

    // Subtle luxury radial highlight
    final glowPaint = Paint()
      ..shader = ui.Gradient.radial(
        const Offset(size * 0.5, size * 0.35),
        size * 0.55,
        [preset.textColor.withOpacity(0.18), Colors.transparent],
      );
    canvas.drawRect(const Rect.fromLTWH(0, 0, size, size), glowPaint);

    // Optional rounded gold inner frame
    if (showGoldFrame) {
      final framePaint = Paint()
        ..color = preset.textColor.withOpacity(0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(34, 34, size - 68, size - 68),
          const Radius.circular(96),
        ),
        framePaint,
      );
    }

    // Center symbol / text
    final displayText = symbol.trim().isEmpty ? 'A' : symbol.trim();
    final fontSize = displayText.runes.length <= 1
        ? 230.0
        : displayText.runes.length == 2
            ? 175.0
            : 130.0;

    final tp = TextPainter(
      text: TextSpan(
        text: displayText,
        style: TextStyle(
          color: preset.textColor,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          shadows: [
            Shadow(
              color: Colors.black.withOpacity(0.45),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: size - 80);

    tp.paint(
      canvas,
      Offset((size - tp.width) / 2, (size - tp.height) / 2),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(size.toInt(), size.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      throw Exception('تعذر توليد صورة الأيقونة.');
    }
    return byteData.buffer.asUint8List();
  }
}
