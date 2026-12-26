import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/product.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../../utils/boarding_pass.dart';
import '../../utils/product_lookup.dart';
import '../luggage/ocr_name_sheet.dart';
import '../luggage/product_credit.dart';
import '../luggage/product_item.dart';
import '../luggage/qr_import_sheet.dart';
import '../luggage/qr_transfer.dart';
import '../snap_to_add/snap_sheet.dart';
import 'barcode_scanner.dart';
import 'scanner_overlay.dart';

/// Height of the session sheet; the viewfinder is centred in the space above it.
double scanSheetHeight(double screenHeight) => math.max(300, screenHeight * 0.4);

enum _ToastTone { success, error, info }

/// "1 product · 2 items".
String sessionCount(Luggage luggage) {
  final products = luggage.products.length;
  final items = luggage.itemCount;
  return '$products product${products != 1 ? 's' : ''} · $items item${items != 1 ? 's' : ''}';
}

/// The immersive scanner that packs a bag: the camera edge to edge, and a
/// sheet listing what is in the bag, the item just scanned on top.
///
/// A product's barcode adds it at once, as its barcode, and the product
/// databases fill its name in behind; scanning it again counts one more.
/// Another phone's bag code (in one part or several, in any order) opens
/// the import, and a boarding pass is turned away; any other code is added
/// by its text.
class ScanPage extends ConsumerStatefulWidget {
  const ScanPage({super.key, required this.tripId, required this.luggageId});

  final String tripId;
  final String luggageId;

  @override
  ConsumerState<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends ConsumerState<ScanPage> {
  /// The item scanned or snapped last, and how many times something was, to replay its highlight.
  ({String id, int n})? _lastAdded;

  /// A bag code waiting for the traveller to import it; scans are ignored meanwhile.
  LuggageQRPayload? _pendingQR;
  QRPartSession? _parts;
  final Set<String> _resolving = {};
  bool _torch = false;
  bool _torchAvailable = false;
  bool _snapOpen = false;

  ({String message, _ToastTone tone, int n})? _toast;
  int _toasts = 0;
  Timer? _toastTimer;

  TripsRepository get _repository => ref.read(tripsRepositoryProvider);

  @override
  void didUpdateWidget(ScanPage old) {
    super.didUpdateWidget(old);
    // Another bag of the trip was picked: its own list, from the top.
    if (old.luggageId != widget.luggageId) _lastAdded = null;
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    super.dispose();
  }

  void _showToast(String message, _ToastTone tone) {
    _toastTimer?.cancel();
    setState(() => _toast = (message: message, tone: tone, n: ++_toasts));
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _markAdded(String productId) => setState(() => _lastAdded = (id: productId, n: (_lastAdded?.n ?? 0) + 1));

  String? _snapshotUrl(ScannedCode code) {
    final snapshot = code.snapshot;
    return snapshot == null ? null : 'data:image/jpeg;base64,${base64Encode(snapshot)}';
  }

  void _onScan(ScannedCode code) {
    if (_pendingQR != null || _snapOpen) return;
    final raw = code.value;
    final luggageId = widget.luggageId;

    // A bag's code, from another phone.
    final payload = decodeLuggagePayload(raw);
    if (payload != null) {
      if (payload.isMultiPart) {
        final session = QRPartSession.collect(_parts, payload);
        if (session.isComplete) {
          setState(() => _parts = null);
          unawaited(_import(session.assemble()));
        } else {
          setState(() => _parts = session);
        }
      } else {
        unawaited(_import(payload));
      }
      return;
    }

    // A boarding pass, on paper or in a phone's wallet, isn't packed, and its
    // text names the traveller, their booking and their flight: it is
    // neither added nor looked up. The bag's page keeps it, as its pass.
    if (parseBoardingPass(raw) != null) {
      _showToast("That's a boarding pass. Add it on the bag's page.", _ToastTone.info);
      return;
    }

    // QR and PDF417 codes that aren't bags, and any other code that isn't a
    // product's barcode, use their content as the product name directly.
    if (code.format == ScanFormat.qrCode || code.format == ScanFormat.pdf417 || !isProductBarcode(raw)) {
      final product = _repository.addProduct(
        luggageId,
        Product(id: '', addedAt: '', barcode: raw, name: raw, quantity: 1, imageUrl: _snapshotUrl(code), resolved: true),
      );
      _markAdded(product.id);
      _showToast('"$raw" added', _ToastTone.success);
      return;
    }

    // A product's barcode: added at once, its details filled in a moment
    // later. Scanned again it counts one more, and is looked up again only
    // while it wasn't found, so what the traveller changed on an item that
    // was stays.
    final product = _repository.addProduct(
      luggageId,
      Product(
        id: '',
        addedAt: '',
        barcode: raw,
        name: raw,
        description: 'Barcode: $raw',
        imageUrl: _snapshotUrl(code),
        quantity: 1,
        resolved: false,
      ),
    );
    _markAdded(product.id);
    if (product.resolved == false) unawaited(_resolve(luggageId, raw, product.id));
  }

  Future<void> _resolve(String luggageId, String barcode, String productId) async {
    if (_resolving.contains(barcode)) return;
    setState(() => _resolving.add(barcode));
    // Read now: the page may be closed by the time the list is read, and
    // the item is filled in all the same.
    final repository = _repository;
    try {
      final found = await ref.read(productLookupProvider).find(barcode);
      if (found == null) return;
      repository.updateProduct(
        luggageId,
        productId,
        (p) => p.copyWith(
          // A name the traveller gave it while it was unknown stays.
          name: p.name == p.barcode ? found.name : p.name,
          brand: found.brand,
          description: found.fromList ? null : p.description,
          netContent: found.netContent,
          resolved: found.fromList,
        ),
      );
    } on NotFoundError {
      // Taken out of the bag while it was looked up: nothing to fill in.
    } catch (err) {
      if (mounted) _showToast('Error: $err', _ToastTone.error);
    } finally {
      _resolving.remove(barcode);
      if (mounted) setState(() {});
    }
  }

  Future<void> _import(LuggageQRPayload payload) async {
    final luggage = ref.read(luggageProvider(widget.luggageId));
    if (luggage == null) return;
    setState(() => _pendingQR = payload);
    final products = await showQRImportSheet(context, payload: payload, targetLuggageName: luggage.name);
    if (!mounted) return;
    setState(() => _pendingQR = null);
    if (products == null) return;
    for (final product in products) {
      _repository.addProduct(luggage.id, product, addQuantity: true);
    }
    unawaited(HapticFeedback.mediumImpact());
    if (mounted) celebrate(context, pieces: 40);
    final count = products.length;
    _showToast('Imported $count product${count != 1 ? 's' : ''} from QR code', _ToastTone.success);
  }

  Future<void> _snap() async {
    setState(() => _snapOpen = true);
    await showSnapSheet(context, luggageId: widget.luggageId, onAdded: (product) => _markAdded(product.id));
    if (mounted) setState(() => _snapOpen = false);
  }

  Future<void> _name(Product product) async {
    final name = await showOcrNameSheet(context, barcode: product.barcode);
    if (name == null || !mounted) return;
    try {
      _repository.updateProduct(widget.luggageId, product.id, (p) => p.copyWith(name: name));
      ref.read(productNamesProvider).remember(product.barcode, name);
    } on NotFoundError {
      // Removed meanwhile.
    }
  }

  Future<void> _chooseBag(BuildContext anchor, List<Luggage> bags) async {
    final box = anchor.findRenderObject() as RenderBox?;
    final overlay = Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final topLeft = box.localToGlobal(Offset(0, box.size.height + 6), ancestor: overlay);
    final c = context.c;
    unawaited(HapticFeedback.selectionClick());
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(topLeft & Size(box.size.width, 0), Offset.zero & overlay.size),
      items: [
        for (final bag in bags)
          PopupMenuItem<String>(
            value: bag.id,
            height: 48,
            child: Row(
              children: [
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(color: hexColor(bag.color), borderRadius: BorderRadius.circular(6)),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(bag.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (bag.id == widget.luggageId) ...[const SizedBox(width: 8), Icon(Icons.check_rounded, size: 18, color: c.accent)],
              ],
            ),
          ),
      ],
    );
    if (picked == null || picked == widget.luggageId || !mounted) return;
    context.replace(Routes.scan(widget.tripId, picked));
  }

  @override
  Widget build(BuildContext context) {
    final luggage = ref.watch(luggageProvider(widget.luggageId));
    if (luggage == null) {
      return AppPage(
        onBack: () => context.go(Routes.trip(widget.tripId)),
        children: [
          const SizedBox(height: 24),
          Notice(
            message: 'Luggage not found.',
            tone: NoticeTone.error,
            actionLabel: 'Go back',
            onAction: () => context.go(Routes.trip(widget.tripId)),
          ),
        ],
      );
    }
    final bags = ref.watch(tripLuggagesProvider(widget.tripId));
    final media = MediaQuery.of(context);
    final padding = media.padding;
    final sheetHeight = scanSheetHeight(media.size.height);
    final lastAdded = _lastAdded;
    // Most recently touched first: the product just scanned, then newest additions.
    final ordered = luggage.products.reversed.toList();
    final last = lastAdded == null ? -1 : ordered.indexWhere((p) => p.id == lastAdded.id);
    if (last > 0) ordered.insert(0, ordered.removeAt(last));
    final parts = _parts;

    // The camera is dark in either scheme, so what floats over it is drawn in the dark one.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: Opacity(
                opacity: 0,
                alwaysIncludeSemantics: true,
                child: Semantics(header: true, namesRoute: true, container: true, child: Text('Scanning for ${luggage.name}')),
              ),
            ),
            BarcodeScanner(
              variant: ScannerVariant.immersive,
              onScan: _onScan,
              disabled: _pendingQR != null || _snapOpen,
              torch: _torch,
              snapshots: true,
              onTorchAvailable: (available) => setState(() => _torchAvailable = available),
              hint: "Point at a barcode or a bag's QR code",
              frameInsets: EdgeInsets.only(top: padding.top + 80, bottom: sheetHeight),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: padding.top + 170,
              child: const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xB3000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              top: padding.top + 16,
              child: _TopControls(
                luggage: luggage,
                bags: bags,
                torch: _torch,
                torchAvailable: _torchAvailable,
                onClose: () => context.go(Routes.luggage(widget.tripId, widget.luggageId)),
                onTorch: () => setState(() => _torch = !_torch),
                onChooseBag: (anchor) => _chooseBag(anchor, bags),
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              top: padding.top + 72,
              child: IgnorePointer(
                child: Center(
                  child: AnimatedSwitcher(
                    duration: Motion.medium,
                    switchInCurve: Motion.spring,
                    switchOutCurve: Motion.exit,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, -0.5), end: Offset.zero).animate(animation),
                        child: child,
                      ),
                    ),
                    child: _toast == null
                        ? const SizedBox.shrink()
                        : _Toast(key: ValueKey(_toast!.n), message: _toast!.message, tone: _toast!.tone),
                  ),
                ),
              ),
            ),
            // Live status above the sheet.
            Positioned(
              left: 20,
              right: 20,
              bottom: sheetHeight + 12,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: Motion.medium,
                    child: _resolving.isEmpty ? const SizedBox.shrink() : _Resolving(count: _resolving.length),
                  ),
                  if (_resolving.isNotEmpty && parts != null) const SizedBox(height: 8),
                  AnimatedSwitcher(
                    duration: Motion.medium,
                    switchInCurve: Motion.out,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(animation),
                        child: child,
                      ),
                    ),
                    child: parts == null || parts.isComplete
                        ? const SizedBox.shrink()
                        : _PartsCard(key: ValueKey(parts.sid), session: parts, onCancel: () => setState(() => _parts = null)),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: sheetHeight,
              child: Rise(
                delay: const Duration(milliseconds: 150),
                offset: 40,
                child: _SessionSheet(
                  luggage: luggage,
                  products: ordered,
                  lastAdded: lastAdded,
                  resolving: _resolving,
                  onSnap: _snap,
                  onDone: () => context.go(Routes.trip(widget.tripId)),
                  onName: _name,
                  onRemove: (product) {
                    if (_lastAdded?.id == product.id) setState(() => _lastAdded = null);
                    removeProductWithUndo(context, ref, luggageId: luggage.id, productId: product.id);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopControls extends StatelessWidget {
  const _TopControls({
    required this.luggage,
    required this.bags,
    required this.torch,
    required this.torchAvailable,
    required this.onClose,
    required this.onTorch,
    required this.onChooseBag,
  });

  final Luggage luggage;
  final List<Luggage> bags;
  final bool torch;
  final bool torchAvailable;
  final VoidCallback onClose;
  final VoidCallback onTorch;
  final ValueChanged<BuildContext> onChooseBag;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final several = bags.length > 1;
    return Row(
      children: [
        GlassButton(icon: Icons.close_rounded, label: 'Close scanner', onPressed: onClose),
        const SizedBox(width: 10),
        Expanded(
          child: Center(
            child: Builder(
              builder: (anchor) => Semantics(
                container: true,
                button: true,
                enabled: several,
                label: 'Scanning into ${luggage.name}. Change bag',
                onTap: several ? () => onChooseBag(anchor) : null,
                excludeSemantics: true,
                child: Pressable(
                  onTap: several ? () => onChooseBag(anchor) : null,
                  scale: 0.95,
                  borderRadius: BorderRadius.circular(22),
                  child: FrostedBox(
                    radius: 22,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                    child: Container(
                      height: 44,
                      padding: EdgeInsets.fromLTRB(10, 0, several ? 10 : 14, 0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedContainer(
                            duration: Motion.medium,
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(color: hexColor(luggage.color), borderRadius: BorderRadius.circular(7)),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              luggage.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.smallStrong.copyWith(color: Colors.white),
                            ),
                          ),
                          if (several) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: Colors.white),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox.square(
          dimension: 44,
          child: AnimatedSwitcher(
            duration: Motion.medium,
            child: torchAvailable
                ? GlassButton(
                    icon: torch ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                    label: 'Torch',
                    selected: torch,
                    onPressed: onTorch,
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

/// A message over the camera, under the top controls, gone after a few seconds.
class _Toast extends StatelessWidget {
  const _Toast({super.key, required this.message, required this.tone});

  final String message;
  final _ToastTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (IconData icon, Color color) = switch (tone) {
      _ToastTone.success => (Icons.check_circle_rounded, c.success),
      _ToastTone.error => (Icons.error_outline_rounded, c.danger),
      _ToastTone.info => (Icons.info_outline_rounded, c.info),
    };
    return Semantics(
      liveRegion: true,
      child: FrostedBox(
        radius: 18,
        color: c.sheet.withValues(alpha: 0.9),
        border: Border.all(color: color.withValues(alpha: 0.3)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.t.smallStrong.copyWith(color: c.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Resolving extends StatelessWidget {
  const _Resolving({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Rise(
      offset: 10,
      child: Semantics(
        liveRegion: true,
        child: FrostedBox(
          radius: 18,
          color: c.sheet.withValues(alpha: 0.86),
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2.2, color: c.accent)),
                const SizedBox(width: 8),
                Text(
                  'Looking up $count barcode${count != 1 ? 's' : ''}…',
                  style: TextStyle(fontFamily: uiFont, fontSize: 13, fontWeight: FontWeight.w600, color: c.accentText),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How many parts of a split bag code are in, and which are still needed.
class _PartsCard extends StatelessWidget {
  const _PartsCard({super.key, required this.session, required this.onCancel});

  final QRPartSession session;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final missing = [
      for (var part = 1; part <= session.total; part++)
        if (!session.parts.containsKey(part)) '#$part',
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: FrostedBox(
        radius: 18,
        color: c.sheet.withValues(alpha: 0.9),
        border: Border.all(color: c.accent.withValues(alpha: 0.3)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Multi-part QR: ${session.collected}/${session.total} scanned',
                            style: t.smallStrong.copyWith(color: c.accentText),
                          ),
                          Text('Still needed: ${missing.join(', ')}', style: t.caption.copyWith(color: c.text2)),
                        ],
                      ),
                    ),
                  ),
                  AppButton.quiet(label: 'Cancel', onPressed: onCancel),
                ],
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ProgressBar(value: session.collected / session.total, semanticLabel: 'Parts scanned'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sheet over the bottom of the camera: what is in the bag, the buttons
/// to snap an item or finish, and the items, the one just added on top.
class _SessionSheet extends StatelessWidget {
  const _SessionSheet({
    required this.luggage,
    required this.products,
    required this.lastAdded,
    required this.resolving,
    required this.onSnap,
    required this.onDone,
    required this.onName,
    required this.onRemove,
  });

  final Luggage luggage;
  final List<Product> products;
  final ({String id, int n})? lastAdded;
  final Set<String> resolving;
  final VoidCallback onSnap;
  final VoidCallback onDone;
  final ValueChanged<Product> onName;
  final ValueChanged<Product> onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final count = sessionCount(luggage);
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.sheet.withValues(alpha: 0.95),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(color: c.ink.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(3)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(header: true, container: true, child: Text('In this bag', style: t.headline)),
                          AnimatedSwitcher(
                            duration: Motion.medium,
                            transitionBuilder: (child, animation) => FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(animation),
                                child: child,
                              ),
                            ),
                            layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                            child: Semantics(
                              key: ValueKey(count),
                              liveRegion: true,
                              child: Text(count, style: t.small.copyWith(color: c.text2)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    AppButton.secondary(label: 'Snap', icon: Icons.photo_camera_rounded, onPressed: onSnap),
                    const SizedBox(width: 8),
                    AppButton(label: 'Done', onPressed: onDone),
                  ],
                ),
              ),
              Expanded(
                child: products.isEmpty
                    ? Padding(
                        padding: EdgeInsets.fromLTRB(20, 14, 20, bottom + 16),
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: DashedBox(
                            radius: 16,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                            child: Text(
                              'Scanned items appear here. Scanning the same barcode again counts one more.',
                              textAlign: TextAlign.center,
                              style: t.small.copyWith(color: c.text3),
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(20, 14, 20, bottom + 16),
                        // The credit goes last, once the product list has filled an item in.
                        itemCount: products.length + (products.any(fromProductDatabase) ? 1 : 0),
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          if (i == products.length) return const ProductCredit(textAlign: TextAlign.center);
                          final product = products[i];
                          final highlight = product.id == lastAdded?.id;
                          return _SessionRow(
                            key: ValueKey(highlight ? '${product.id}-${lastAdded!.n}' : product.id),
                            product: product,
                            resolving: resolving.contains(product.barcode),
                            highlight: highlight,
                            onName: () => onName(product),
                            onRemove: () => onRemove(product),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One item of the session: a placeholder while its barcode is looked up,
/// lit and sliding in when it was the one just added.
class _SessionRow extends StatelessWidget {
  const _SessionRow({
    super.key,
    required this.product,
    required this.resolving,
    required this.highlight,
    required this.onName,
    required this.onRemove,
  });

  final Product product;
  final bool resolving;
  final bool highlight;
  final VoidCallback onName;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final unresolved = product.resolved == false && !resolving;
    final brand = product.brand;
    final row = AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.only(left: 12, right: 4),
      decoration: BoxDecoration(
        color: highlight ? c.surface2 : c.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: highlight ? c.accent.withValues(alpha: 0.4) : c.ink.withValues(alpha: 0.06)),
      ),
      child: Row(
        children: [
          ProductThumb(product: product, size: 40, radius: 12, iconSize: 20, background: c.surface3),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: AnimatedSwitcher(
                duration: Motion.medium,
                layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                child: resolving
                    ? Column(
                        key: const ValueKey('resolving'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Shimmer(
                            semanticLabel: 'Looking up',
                            child: FractionallySizedBox(widthFactor: 0.62, child: SkeletonBox(height: 13, radius: 6)),
                          ),
                          const SizedBox(height: 6),
                          Text('Looking up ${product.barcode}…', style: t.caption.copyWith(color: c.text3)),
                        ],
                      )
                    : Column(
                        key: const ValueKey('done'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(product.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(fontSize: 15)),
                          if (unresolved)
                            Text('Not in the product list', style: t.caption.copyWith(color: c.warn))
                          else if (product.hasBarcode && product.name != product.barcode)
                            Text(
                              '${brand != null && brand.isNotEmpty ? '$brand · ' : ''}${product.barcode}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.mono(size: 11, weight: FontWeight.w500, color: c.text3),
                            ),
                        ],
                      ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text('×${product.quantity}', style: t.mono(size: 14, color: highlight ? c.accentText : c.text2)),
          if (unresolved)
            CircleButton(icon: Icons.edit_outlined, label: 'Name ${product.name}', flat: true, color: c.text3, size: 44, onPressed: onName),
          CircleButton(
            icon: Icons.delete_outline_rounded,
            label: 'Remove ${product.name}',
            flat: true,
            color: c.text3,
            size: 44,
            onPressed: onRemove,
          ),
        ],
      ),
    );
    if (!highlight || Motion.reduced(context)) return row;
    // Slides in from the left with a little overshoot (`lo-slide-in`).
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: const Cubic(.2, .9, .3, 1.15),
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.translate(offset: Offset(-24 * (1 - t), 0), child: child),
      ),
      child: row,
    );
  }
}
