import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'video_storyboard.dart';

/// A transparent lower half, rendered once per shot using the OS font
/// fallback chain. Only pixels go into FFmpeg; caption text never enters
/// a command line, subtitle file, or filter expression.
Future<Uint8List?> paintTitles(VideoSettings settings, VideoShot shot) async {
  final cinema = settings.captions == CaptionStyle.cinema;
  final closing = shot.title.isNotEmpty;
  final copy = shot.copy;
  final headline = closing ? shot.title : copy.caption;
  if (settings.captions == CaptionStyle.none ||
      (headline.isEmpty && (!cinema || copy.label.isEmpty))) {
    return null;
  }
  final width = settings.width.toDouble();
  final height = settings.height / 2;
  final unit = math.min(width, height * 2) / 1080;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final centered = closing || !cinema;
  final x = centered ? width / 2 : .085 * width;
  final y =
      height *
      (closing
          ? .36
          : cinema
          ? .55
          : .68);
  const ivory = Color(0xfffff9e9);
  const gold = Color(0xfff4d493);
  final gradient = Paint()
    ..shader = ui.Gradient.linear(
      Offset.zero,
      Offset(0, height),
      const [
        Color(0x00101920),
        Color(0x55101920),
        Color(0x99101920),
        Color(0x66101920),
      ],
      [0, .26, .78, 1],
    );
  canvas.drawRect(Rect.fromLTWH(0, 0, width, height), gradient);

  // All coordinates are in output pixels. Fit wide names and two lines of
  // CJK text without overflowing the safe area on a square or wide screen.
  void line(
    String value,
    double px,
    double cx,
    double cy, {
    bool small = false,
    double spacing = 2,
    double maxHeight = 140,
  }) {
    if (value.isEmpty) return;
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textAlign: centered ? TextAlign.center : TextAlign.left,
      maxLines: small ? 1 : 2,
      ellipsis: '…',
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontFamily: cinema && !small ? 'Songti SC' : 'PingFang SC',
          fontFamilyFallback: cinema && !small
              ? const ['STSong', 'SimSun', 'Noto Serif CJK SC', 'serif']
              : null,
          fontWeight: small ? FontWeight.w500 : FontWeight.w700,
          fontSize: px * unit,
          letterSpacing: spacing * unit,
          height: 1.2,
          color: small ? gold : ivory,
          shadows: [
            Shadow(
              color: const Color(0xb3000000),
              offset: Offset(0, 3 * unit),
              blurRadius: 10 * unit,
            ),
          ],
        ),
      ),
    );
    try {
      painter.layout(maxWidth: width * (small ? .72 : .82));
      final scale = math.min(1.0, maxHeight * unit / painter.height);
      canvas.save();
      canvas.translate(
        cx - (centered ? painter.width * scale / 2 : 0),
        cy - painter.height * scale / 2,
      );
      canvas.scale(scale);
      painter.paint(canvas, Offset.zero);
      canvas.restore();
    } finally {
      painter.dispose();
    }
  }

  if (cinema) {
    final eyebrowY = y - (closing ? 139 : 110) * unit;
    final rule = Paint()
      ..color = gold
      ..strokeWidth = 2 * unit;
    if (closing) {
      line(copy.label, 31, x, eyebrowY, small: true, spacing: 8);
      final ruleY = y + 110 * unit;
      canvas.drawLine(
        Offset(x - 57 * unit, ruleY),
        Offset(x + 57 * unit, ruleY),
        rule,
      );
    } else {
      canvas.drawLine(
        Offset(x, eyebrowY),
        Offset(x + 54 * unit, eyebrowY),
        rule,
      );
      line(copy.label, 33, x + 77 * unit, eyebrowY, small: true, spacing: 5);
    }
  }
  line(
    headline,
    cinema ? (closing ? 148 : 87) : 56,
    x,
    y,
    spacing: closing && cinema ? 9 : 3,
    maxHeight: closing ? 187 : 150,
  );
  if (closing) {
    line(
      copy.caption,
      cinema ? 51 : 40,
      x,
      y + (cinema ? 185 : 120) * unit,
      spacing: 5,
      maxHeight: 105,
    );
  }

  final picture = recorder.endRecording();
  try {
    final raster = await picture.toImage(settings.width, height.toInt());
    try {
      final bytes = (await raster.toByteData(format: ui.ImageByteFormat.png))!;
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      raster.dispose();
    }
  } finally {
    picture.dispose();
  }
}
