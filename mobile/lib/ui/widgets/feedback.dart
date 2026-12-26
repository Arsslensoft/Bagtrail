import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shows a short message floating above the dock, with an optional action
/// such as "Undo".
void showAppSnack(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction, Duration? duration}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: duration ?? (actionLabel != null ? const Duration(seconds: 5) : const Duration(seconds: 4)),
      action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      // With an action, a snackbar stays until tapped unless told otherwise; this one goes after [duration].
      persist: false,
      dismissDirection: DismissDirection.horizontal,
    ),
  );
}

/// Copies [text] and says so.
Future<void> copyWithSnack(BuildContext context, String text, {String message = 'Copied'}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showAppSnack(context, message);
}
