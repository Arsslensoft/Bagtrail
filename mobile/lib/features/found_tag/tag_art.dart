/// The "if found" tag's art, drawn twice from one description: as a Flutter
/// widget for the preview and the saved image, and as a `pdf` widget for the
/// printout, so the three are the same drawing. The owner's details are in
/// the QR code alone, not in words anyone near the bag could read.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';

import '../../ui/theme/app_theme.dart';

/// The printed tag is 60 × 88 mm; the art is drawn in these units.
const tagWidth = 300.0;
const tagHeight = 440.0;
const tagWidthMm = 60.0;

/// The printed size in points (1/72 inch), as the PDF measures it.
const tagWidthPoints = tagWidthMm * PdfPageFormat.mm;
const tagHeightPoints = tagWidthPoints * tagHeight / tagWidth;

const _qrSize = 216.0;
const _qrLeft = (tagWidth - _qrSize) / 2;
const _qrTop = 106.0;

/// The most squares a side that print at half a millimetre each.
const _mostModules = 85;

const _ink = 0xFF140F2A;
const _grey = 0xFF565366;
const _paper = 0xFFFFFFFF;

/// The card: inset by half its stroke, with round corners and a dashed edge to cut along.
const _cardInset = 2.0;
const _cardRadius = 22.0;
const _cardStroke = 2.0;
const _dash = [7.0, 6.0];

enum _Face { heavy, semiBold, regular }

/// A line of text on the tag, centred, with its baseline at [y].
class _TagText {
  const _TagText(this.text, this.y, this.size, this.face, this.color, {this.letterSpacing = 0});

  final String text;
  final double y;
  final double size;
  final _Face face;
  final int color;
  final double letterSpacing;
}

const _texts = [
  _TagText('IF FOUND', 56, 30, _Face.heavy, _ink, letterSpacing: 1),
  _TagText('Scan to reach the owner', 86, 16, _Face.semiBold, _ink),
  _TagText('Your camera shows how to call or write.', 360, 13, _Face.regular, _grey),
  _TagText('No app or connection needed.', 379, 13, _Face.regular, _grey),
  _TagText('Thank you!', 412, 15, _Face.semiBold, _ink),
];

/// Text wider than this is made smaller to fit inside the card.
const _maxTextWidth = tagWidth - 2 * 12;

/// The QR code's dark modules as runs along each row: (row, first column, length).
/// Level M, or L for a long code, whose squares would print too small. No
/// quiet zone: the card is the margin.
({int count, List<(int, int, int)> runs}) tagQrModules(String code) {
  var qr = QrCode.fromData(data: code, errorCorrectLevel: QrErrorCorrectLevel.M);
  if (qr.moduleCount > _mostModules) qr = QrCode.fromData(data: code, errorCorrectLevel: QrErrorCorrectLevel.L);
  final image = QrImage(qr);
  final runs = <(int, int, int)>[];
  for (var row = 0; row < image.moduleCount; row++) {
    var col = 0;
    while (col < image.moduleCount) {
      if (!image.isDark(row, col)) {
        col++;
        continue;
      }
      final start = col;
      while (col < image.moduleCount && image.isDark(row, col)) {
        col++;
      }
      runs.add((row, start, col - start));
    }
  }
  return (count: image.moduleCount, runs: runs);
}

// ---------------------------------------------------------------------------
// Flutter
// ---------------------------------------------------------------------------

/// The tag on screen, [width] wide (as wide as it may be when null), at the
/// printed tag's proportions.
class TagArt extends StatelessWidget {
  const TagArt({super.key, required this.code, this.width});

  final String code;
  final double? width;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'If found tag with your contact details',
    child: SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: tagWidth / tagHeight,
        child: CustomPaint(painter: TagArtPainter(code)),
      ),
    ),
  );
}

/// Paints the tag to fill the size it is given, which should have the tag's proportions.
class TagArtPainter extends CustomPainter {
  TagArtPainter(this.code) : _qr = tagQrModules(code);

  final String code;
  final ({int count, List<(int, int, int)> runs}) _qr;

  static FontWeight _weight(_Face face) => switch (face) {
    _Face.heavy => FontWeight.w800,
    _Face.semiBold => FontWeight.w600,
    _Face.regular => FontWeight.w400,
  };

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / tagWidth);

    final card = RRect.fromRectAndRadius(
      const Rect.fromLTWH(_cardInset, _cardInset, tagWidth - 2 * _cardInset, tagHeight - 2 * _cardInset),
      const Radius.circular(_cardRadius),
    );
    canvas.drawRRect(card, Paint()..color = const Color(_paper));
    final edge = Paint()
      ..color = const Color(_ink)
      ..style = PaintingStyle.stroke
      ..strokeWidth = _cardStroke;
    for (final metric in (Path()..addRRect(card)).computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += _dash[0] + _dash[1]) {
        canvas.drawPath(metric.extractPath(at, at + _dash[0]), edge);
      }
    }

    // One path for the whole code, so neighbouring modules show no seams.
    final module = _qrSize / _qr.count;
    final qr = Path();
    for (final (row, col, length) in _qr.runs) {
      qr.addRect(Rect.fromLTWH(_qrLeft + col * module, _qrTop + row * module, length * module, module));
    }
    canvas.drawPath(qr, Paint()..color = const Color(_ink));

    for (final line in _texts) {
      _paintText(canvas, line);
    }
    canvas.restore();
  }

  void _paintText(Canvas canvas, _TagText line) {
    TextPainter layout(double size) => TextPainter(
      text: TextSpan(
        text: line.text,
        style: TextStyle(
          fontFamily: uiFont,
          fontWeight: _weight(line.face),
          fontSize: size,
          letterSpacing: line.letterSpacing,
          color: Color(line.color),
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    var painter = layout(line.size);
    if (painter.width > _maxTextWidth) {
      final fitted = line.size * _maxTextWidth / painter.width;
      painter.dispose();
      painter = layout(fitted);
    }
    final baseline = painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    painter
      ..paint(canvas, Offset(tagWidth / 2 - painter.width / 2, line.y - baseline))
      ..dispose();
  }

  @override
  bool shouldRepaint(TagArtPainter oldDelegate) => oldDelegate.code != code;
}

// ---------------------------------------------------------------------------
// PDF
// ---------------------------------------------------------------------------

/// The typefaces the printed tag uses: the app's own Geist.
class TagArtFonts {
  const TagArtFonts({required this.heavy, required this.semiBold, required this.regular});

  static const assets = (
    heavy: 'assets/fonts/Geist-Bold.ttf',
    semiBold: 'assets/fonts/Geist-SemiBold.ttf',
    regular: 'assets/fonts/Geist-Regular.ttf',
  );

  /// Reads the fonts from [bundle], the app's own by default.
  static Future<TagArtFonts> load({AssetBundle? bundle}) async {
    final from = bundle ?? rootBundle;
    return TagArtFonts(
      heavy: pw.Font.ttf(await from.load(assets.heavy)),
      semiBold: pw.Font.ttf(await from.load(assets.semiBold)),
      regular: pw.Font.ttf(await from.load(assets.regular)),
    );
  }

  final pw.Font heavy;
  final pw.Font semiBold;
  final pw.Font regular;

  pw.Font _of(_Face face) => switch (face) {
    _Face.heavy => heavy,
    _Face.semiBold => semiBold,
    _Face.regular => regular,
  };
}

/// The tag in a PDF, [width] points wide: by default its real printed size, 60 × 88 mm.
class TagArtPdf extends pw.Widget {
  TagArtPdf({required this.code, required this.fonts, this.width = tagWidthPoints}) : _qr = tagQrModules(code);

  final String code;
  final TagArtFonts fonts;
  final double width;
  final ({int count, List<(int, int, int)> runs}) _qr;

  @override
  void layout(pw.Context context, pw.BoxConstraints constraints, {bool parentUsesSize = false}) {
    box = PdfRect(0, 0, width, width * tagHeight / tagWidth);
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final box = this.box!;
    final g = context.canvas;
    final scale = box.width / tagWidth;
    // The art's y runs down from the top; the page's runs up from the bottom.
    double x(double art) => box.left + art * scale;
    double y(double art) => box.bottom + (tagHeight - art) * scale;

    g.saveContext();
    void card() => g.drawRRect(
      x(_cardInset),
      y(tagHeight - _cardInset),
      (tagWidth - 2 * _cardInset) * scale,
      (tagHeight - 2 * _cardInset) * scale,
      _cardRadius * scale,
      _cardRadius * scale,
    );
    g.setFillColor(const PdfColor.fromInt(_paper));
    card();
    g
      ..fillPath()
      ..setStrokeColor(const PdfColor.fromInt(_ink))
      ..setLineWidth(_cardStroke * scale)
      ..setLineDashPattern([for (final d in _dash) d * scale]);
    card();
    g
      ..strokePath()
      ..setLineDashPattern();

    final module = _qrSize / _qr.count;
    g.setFillColor(const PdfColor.fromInt(_ink));
    for (final (row, col, length) in _qr.runs) {
      g.drawRect(x(_qrLeft + col * module), y(_qrTop + (row + 1) * module), length * module * scale, module * scale);
    }
    g.fillPath();

    for (final line in _texts) {
      final font = fonts._of(line.face).getFont(context);
      final characters = line.text.runes.length;
      double widthAt(double size) => font.stringMetrics(line.text).advanceWidth * size + line.letterSpacing * characters;
      var size = line.size;
      if (widthAt(size) > _maxTextWidth) size = size * _maxTextWidth / widthAt(size);
      g
        ..setFillColor(PdfColor.fromInt(line.color))
        ..drawString(
          font,
          size * scale,
          line.text,
          x(tagWidth / 2 - widthAt(size) / 2),
          y(line.y),
          // Always set: the spacing would carry over to the next line otherwise.
          charSpace: line.letterSpacing * scale,
        );
    }
    g.restoreContext();
  }
}
