import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../ui/ui.dart';
import '../../utils/share_file.dart';
import 'qr_transfer.dart';

/// Opens the QR codes that carry the bag's items to another phone. Does
/// nothing when the bag no longer exists.
Future<void> showLuggageQRSheet(BuildContext context, {required String luggageId}) async {
  final luggage = ProviderScope.containerOf(context, listen: false).read(luggageProvider(luggageId));
  if (luggage == null) return;
  await showAppSheet<void>(context, (_) => LuggageQRSheet(luggage: luggage));
}

/// The code for [payload]: error correction M, which tolerates the bag in
/// the middle, unless the text only fits a code at L, the lowest. A code of
/// [qrMaxBytes] needs L, as M holds at most 2331 bytes. (The Capacitor app
/// asked for M whatever the size, so its largest codes failed to draw.)
QrCode qrCodeFor(String payload) {
  final medium = QrCode.fromData(data: payload, errorCorrectLevel: QrErrorCorrectLevel.M);
  try {
    // The code is laid out lazily; drawing it is what finds out whether it fits.
    QrImage(medium);
    return medium;
  } on InputTooLongException {
    return QrCode.fromData(data: payload, errorCorrectLevel: QrErrorCorrectLevel.L);
  }
}

/// `Big suitcase` → `Big_suitcase_qr.png`, or `Big_suitcase_qr_2of3.png` for one of several codes.
String qrImageFileName(String bagName, {int? part, int? total}) {
  final base = fileNameStem(bagName, 'bag');
  return total != null && total > 1 ? '${base}_qr_${part}of$total.png' : '${base}_qr.png';
}

/// Draws [payload]'s code as a PNG, black on white with a quiet zone around it.
Future<Uint8List> qrPng(String payload, {double size = 1024}) async {
  final margin = size * 0.08;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawRect(Rect.fromLTWH(0, 0, size, size), Paint()..color = Colors.white);
  canvas.translate(margin, margin);
  QrPainter.withQr(qr: qrCodeFor(payload), gapless: true).paint(canvas, Size.square(size - 2 * margin));
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(size.round(), size.round());
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError("Couldn't draw the code.");
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// Prints a bag's codes. Tests replace it to see what would be printed.
class QRPrinter {
  const QRPrinter();

  /// Every code of the bag on paper, named, so all of them can be scanned
  /// from one sheet. Resolves to false when the traveller cancels.
  Future<bool> printCodes(Luggage luggage, List<String> payloads) async {
    Future<pw.Font> font(String name) async => pw.Font.ttf(await rootBundle.load('assets/pdf_fonts/$name.ttf'));
    final theme = pw.ThemeData.withFont(
      base: await font('NotoSans-Regular'),
      bold: await font('NotoSans-Bold'),
      fontFallback: [await font('NotoSansArabic-Regular'), await font('NotoSansThai-Regular')],
    );
    return Printing.layoutPdf(name: 'QR Code — ${luggage.name}', onLayout: (format) => buildQRPrintPdf(luggage, payloads, format, theme));
  }
}

final qrPrinterProvider = Provider<QRPrinter>((ref) => const QRPrinter());

/// The page the print dialog prints: the bag's name, what the codes hold,
/// and each code in a box, numbered when there are several.
Future<Uint8List> buildQRPrintPdf(Luggage luggage, List<String> payloads, PdfPageFormat format, pw.ThemeData theme) {
  final multi = payloads.length > 1;
  final count = luggage.products.length;
  final doc = pw.Document(title: 'QR Code — ${luggage.name}', theme: theme)
    ..addPage(
      pw.MultiPage(
        pageFormat: format,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(luggage.name, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Text(
            multi ? '${payloads.length} QR codes — scan all to import completely' : '$count product${count != 1 ? 's' : ''}',
            style: const pw.TextStyle(fontSize: 13, color: PdfColor.fromInt(0xFF555555)),
          ),
          pw.SizedBox(height: 24),
          pw.Wrap(
            spacing: 24,
            runSpacing: 24,
            alignment: pw.WrapAlignment.center,
            children: [
              for (final (i, payload) in payloads.indexed)
                pw.Container(
                  padding: const pw.EdgeInsets.all(16),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: const PdfColor.fromInt(0xFFDDDDDD)),
                    borderRadius: pw.BorderRadius.circular(8),
                  ),
                  child: pw.Column(
                    mainAxisSize: pw.MainAxisSize.min,
                    children: [
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.qrCode(
                          errorCorrectLevel: qrCodeFor(payload).errorCorrectLevel == QrErrorCorrectLevel.M
                              ? pw.BarcodeQRCorrectionLevel.medium
                              : pw.BarcodeQRCorrectionLevel.low,
                        ),
                        data: payload,
                        width: 220,
                        height: 220,
                      ),
                      if (multi) ...[
                        pw.SizedBox(height: 10),
                        pw.Text(
                          'Code ${i + 1} of ${payloads.length}',
                          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: const PdfColor.fromInt(0xFF333333)),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  return doc.save();
}

/// The bag's items as QR codes, for another phone to scan into one of its
/// bags: one code when everything fits, else numbered codes to page
/// through (or swipe), all of which are needed. Each code can be copied as
/// text, saved as an image, or all of them printed.
class LuggageQRSheet extends ConsumerStatefulWidget {
  const LuggageQRSheet({super.key, required this.luggage});

  final Luggage luggage;

  @override
  ConsumerState<LuggageQRSheet> createState() => _LuggageQRSheetState();
}

class _LuggageQRSheetState extends ConsumerState<LuggageQRSheet> {
  // Made once, so paging doesn't make new session ids.
  late final List<String> _payloads = getQRPayloads(widget.luggage);
  late final List<QrCode> _codes = [for (final payload in _payloads) qrCodeFor(payload)];
  final _pages = PageController();
  int _index = 0;
  bool _copied = false;
  bool _busy = false;
  Timer? _copiedTimer;

  bool get _multi => _payloads.length > 1;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _show(int index) {
    if (index < 0 || index >= _payloads.length) return;
    HapticFeedback.selectionClick();
    if (Motion.reduced(context)) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(index, duration: Motion.slow, curve: Motion.out);
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _payloads[_index]));
    if (!mounted) return;
    unawaited(HapticFeedback.lightImpact());
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } catch (_) {
      if (mounted) showAppSnack(context, "Couldn't do that. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(BuildContext button) => _run(() async {
    final origin = shareOrigin(button);
    final bytes = await qrPng(_payloads[_index]);
    final name = widget.luggage.name;
    await ref
        .read(fileSharerProvider)
        .shareFile(
          ShareableFile(
            fileName: qrImageFileName(name, part: _index + 1, total: _payloads.length),
            mimeType: 'image/png',
            bytes: bytes,
            folder: 'exports',
          ),
          ShareCopy(
            title: 'QR Code — $name',
            text: _multi ? 'Code ${_index + 1} of ${_payloads.length} for $name' : 'Scan with another device to load $name',
          ),
          origin: origin,
        );
  });

  Future<void> _print() => _run(() async {
    await ref.read(qrPrinterProvider).printCodes(widget.luggage, _payloads);
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final luggage = widget.luggage;
    final count = luggage.products.length;
    final bag = hexColor(luggage.color);

    return AppSheet(
      title: 'QR Code — ${luggage.name}',
      icon: Icons.qr_code_2_rounded,
      subtitle: _multi
          ? 'Too much for one code — scan all ${_payloads.length} to import everything'
          : 'Scan with another device to load all $count product${count != 1 ? 's' : ''}',
      actions: [AppButton.secondary(label: 'Close', large: true, expand: true, onPressed: () => Navigator.of(context).maybePop())],
      children: [
        Center(
          child: Container(
            width: 268,
            height: 268,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: c.accent.withValues(alpha: c.isDark ? 0.45 : 0.35),
                  blurRadius: 60,
                  spreadRadius: -30,
                  offset: const Offset(0, 30),
                ),
              ],
            ),
            child: PageView.builder(
              controller: _pages,
              itemCount: _payloads.length,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, i) => _Code(
                code: _codes[i],
                label: _multi ? 'QR code ${i + 1} of ${_payloads.length} for ${luggage.name}' : 'QR code for ${luggage.name}',
                bag: bag,
              ),
            ),
          ),
        ),
        if (_multi) ...[
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _PageButton(icon: Icons.chevron_left_rounded, label: 'Previous code', onTap: _index == 0 ? null : () => _show(_index - 1)),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 120),
                child: Column(
                  children: [
                    Semantics(liveRegion: true, child: Text('Code ${_index + 1} of ${_payloads.length}', style: t.smallStrong)),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < _payloads.length; i++)
                          Semantics(
                            container: true,
                            button: true,
                            selected: i == _index,
                            label: 'Show code ${i + 1}',
                            onTap: () => _show(i),
                            excludeSemantics: true,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _show(i),
                              child: SizedBox(
                                width: 22,
                                height: 24,
                                child: Center(
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 260),
                                    curve: Motion.spring,
                                    width: i == _index ? 16 : 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: i == _index ? c.accent : c.surface3,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _PageButton(
                icon: Icons.chevron_right_rounded,
                label: 'Next code',
                onTap: _index == _payloads.length - 1 ? null : () => _show(_index + 1),
              ),
            ],
          ),
        ],
        const SizedBox(height: 22),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _ActionTile(
                  label: _copied ? 'Copied' : 'Copy',
                  icon: _copied ? Icons.check_rounded : Icons.content_copy_rounded,
                  highlight: _copied,
                  onTap: _copy,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Builder(
                  builder: (button) => _ActionTile(
                    label: _multi ? 'Save ${_index + 1}/${_payloads.length}' : 'Save',
                    icon: Icons.file_download_outlined,
                    onTap: _busy ? null : () => _save(button),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionTile(label: 'Print', icon: Icons.print_outlined, onTap: _busy ? null : _print),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One code, with the bag drawn in a white tile at its centre when the
/// error correction can spare the modules under it.
class _Code extends StatelessWidget {
  const _Code({required this.code, required this.label, required this.bag});

  final QrCode code;
  final String label;
  final Color bag;

  @override
  Widget build(BuildContext context) {
    final roomy = code.errorCorrectLevel == QrErrorCorrectLevel.M;
    return Semantics(
      container: true,
      image: true,
      label: label,
      excludeSemantics: true,
      child: Stack(
        alignment: Alignment.center,
        children: [
          QrImageView.withQr(
            qr: code,
            padding: EdgeInsets.zero,
            backgroundColor: Colors.white,
            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF0B0D10)),
            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Color(0xFF0B0D10)),
          ),
          if (roomy)
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
              child: Center(
                // Always drawn as on light paper, whatever the scheme.
                child: Theme(
                  data: buildAppTheme(Brightness.light, Accent.fallback),
                  child: BagGlyph(color: bag, size: 26),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PageButton extends StatelessWidget {
  const _PageButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.9,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: Motion.medium,
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: c.surface2, shape: BoxShape.circle),
          child: Icon(icon, color: onTap == null ? c.disabled : c.text),
        ),
      ),
    );
  }
}

/// One of the code's actions: an icon over its label, in an outlined tile,
/// lit in the accent while [highlight] (as "Copied" is for a moment).
class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.label, required this.icon, required this.onTap, this.highlight = false});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = onTap != null;
    final ink = highlight ? c.accentText : (enabled ? c.text : c.textMuted);
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.95,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: Motion.medium,
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            color: highlight ? c.tintOver(c.accent, 0.12) : c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: highlight ? c.accent.withValues(alpha: 0.5) : c.lineStrong),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: Motion.medium,
                transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                child: Icon(icon, key: ValueKey(icon), size: 22, color: ink),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: uiFont, fontSize: 14, fontWeight: FontWeight.w600, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
