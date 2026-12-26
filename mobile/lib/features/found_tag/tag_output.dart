/// Getting the "if found" tag onto paper: printed at its real size, or saved
/// as an image.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../utils/share_file.dart';
import 'tag_art.dart';

/// Printed under the tag.
const tagCutHint = "Cut along the dashed line and put the tag in the bag's luggage tag holder or inside the lid.";

const _pageMargin = 12 * PdfPageFormat.mm;

/// The tag at its real size, alone at the top of a page of [format] (the
/// paper the printer has), with how to cut it out under it. The page is the
/// paper's size, so the print dialog has nothing to scale.
pw.Page tagPrintPage(TagArtPdf art, PdfPageFormat format, {required pw.Font captionFont}) => pw.Page(
  pageFormat: format,
  // At least 12 mm, and never less than the printer can reach.
  margin: pw.EdgeInsets.fromLTRB(
    math.max(_pageMargin, format.marginLeft),
    math.max(_pageMargin, format.marginTop),
    math.max(_pageMargin, format.marginRight),
    math.max(_pageMargin, format.marginBottom),
  ),
  build: (context) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    mainAxisSize: pw.MainAxisSize.min,
    children: [
      art,
      pw.SizedBox(height: 4 * PdfPageFormat.mm),
      pw.Text(
        tagCutHint,
        style: pw.TextStyle(font: captionFont, fontSize: 10, color: PdfColors.black),
      ),
    ],
  ),
);

/// The PDF the print dialog prints, for paper of [format].
Future<Uint8List> buildTagPrintPdf(String code, PdfPageFormat format, TagArtFonts fonts, {bool compress = true}) {
  final doc = pw.Document(title: 'If found tag', compress: compress, version: PdfVersion.pdf_1_4)
    ..addPage(
      tagPrintPage(
        TagArtPdf(code: code, fonts: fonts),
        format,
        captionFont: fonts.regular,
      ),
    );
  return doc.save();
}

/// Prints tags. Tests replace it to see what would be printed.
class TagPrinter {
  const TagPrinter();

  /// Opens the system print dialog with the tag at its real size, on
  /// whatever paper the traveller picks. Resolves to false when they cancel.
  Future<bool> printTag(String code) async {
    final fonts = await TagArtFonts.load();
    return Printing.layoutPdf(name: 'If found tag', onLayout: (format) => buildTagPrintPdf(code, format, fonts));
  }
}

final tagPrinterProvider = Provider<TagPrinter>((ref) => const TagPrinter());

/// Draws the tag as a PNG, [scale] pixels per unit of the art (4 gives 1200 × 1760).
Future<Uint8List> tagPng(String code, {double scale = 4}) async {
  final size = Size(tagWidth * scale, tagHeight * scale);
  final recorder = ui.PictureRecorder();
  TagArtPainter(code).paint(Canvas(recorder), size);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(size.width.round(), size.height.round());
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError("Couldn't draw the tag.");
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// `Big suitcase` → `If_found_Big_suitcase.png`.
String tagImageFileName(String bagName) {
  final safe = bagName.replaceAll(RegExp('[^a-z0-9]+', caseSensitive: false), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  return 'If_found_${safe.isEmpty ? 'bag' : safe}.png';
}

/// Draws the tag as a PNG and hands it to the share sheet, from the
/// `found-tags` cache folder, so the traveller can print it from elsewhere.
Future<ShareResult> shareTagImage(FileSharer sharer, String code, String bagName, {Rect? origin}) async => sharer.shareFile(
  ShareableFile(fileName: tagImageFileName(bagName), mimeType: 'image/png', bytes: await tagPng(code), folder: 'found-tags'),
  ShareCopy(title: 'If found tag', text: 'Print this and put it on $bagName.'),
  origin: origin,
);
