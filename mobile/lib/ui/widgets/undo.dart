import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/trips_repository.dart';
import '../theme/app_theme.dart';

/// How long the Undo stays on offer.
const undoWindow = Duration(seconds: 5);

/// Shows [message] floating above the dock with a filled Undo button, on
/// offer for [duration]. [onUndo] runs if it is pressed, and [onExpire]
/// once the snackbar has closed without it, as when it times out or the
/// next one replaces it: for what can only go for good once Undo can no
/// longer bring it back, like a photo's file.
///
/// Nothing in it animates while it waits, so `pumpAndSettle` in a test
/// stops with the snackbar still up.
void showUndoSnack(
  BuildContext context,
  String message, {
  required VoidCallback onUndo,
  VoidCallback? onExpire,
  Duration duration = undoWindow,
}) {
  final c = context.c;
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  final snack = messenger.showSnackBar(
    SnackBar(
      content: Text(message, maxLines: 2, overflow: TextOverflow.ellipsis),
      duration: duration,
      // A snackbar with an action stays until tapped unless told otherwise; Undo is offered for [duration] only.
      persist: false,
      dismissDirection: DismissDirection.horizontal,
      action: SnackBarAction(
        label: 'Undo',
        textColor: c.text,
        backgroundColor: c.onText,
        onPressed: () {
          HapticFeedback.selectionClick();
          onUndo();
        },
      ),
    ),
  );
  if (onExpire != null) {
    unawaited(
      snack.closed.then((reason) {
        if (reason != SnackBarClosedReason.action) onExpire();
      }),
    );
  }
}

/// Removes something now and offers to put it back, instead of asking
/// first: [remove] runs at once, [undo] if Undo is pressed, and [expire]
/// once it no longer can be.
void removeWithUndo(
  BuildContext context, {
  required String message,
  required VoidCallback remove,
  required VoidCallback undo,
  VoidCallback? expire,
}) {
  HapticFeedback.lightImpact();
  remove();
  showUndoSnack(context, message, onUndo: undo, onExpire: expire);
}

/// Takes an item out of a bag at once and offers "Undo", which puts it
/// back where it was. The Capacitor app's `useRemoveWithUndo`.
void removeProductWithUndo(BuildContext context, WidgetRef ref, {required String luggageId, required String productId}) {
  final repository = ref.read(tripsRepositoryProvider);
  final products = repository.luggageById(luggageId)?.products ?? const [];
  final index = products.indexWhere((p) => p.id == productId);
  if (index == -1) return;
  final product = products[index];
  removeWithUndo(
    context,
    message: 'Removed ${product.name}',
    remove: () => repository.removeProduct(luggageId, productId),
    undo: () => repository.restoreProduct(luggageId, product, index: index),
  );
}
