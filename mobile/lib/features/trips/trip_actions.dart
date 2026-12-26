import 'package:flutter/material.dart';

import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../ui/ui.dart';

/// The options every trip offers, wherever it is shown: as swipe actions on
/// its card and as buttons in its page's top bar. [deleteNote] says what
/// deleting does to the people the trip is shared with.
List<AppAction> tripActions(
  Trip trip, {
  required void Function(String id) onDelete,
  required void Function(Trip trip) onEdit,
  required void Function(Trip trip) onExport,
  String? deleteNote,
}) => [
  AppAction(label: 'Export JSON', icon: Icons.file_download_outlined, onSelect: () => onExport(trip)),
  AppAction(label: 'Edit', icon: Icons.edit_outlined, onSelect: () => onEdit(trip)),
  AppAction(
    label: 'Delete',
    icon: Icons.delete_outline_rounded,
    onSelect: () => onDelete(trip.id),
    confirm: ActionConfirm(
      title: 'Delete trip?',
      message: 'Delete ${trip.name} and all its bags and products? This cannot be undone.${deleteNote == null ? '' : ' $deleteNote'}',
      confirmLabel: 'Delete',
    ),
  ),
];

/// The options every bag offers, wherever it is shown. Saving it as a file
/// is offered only where [onExport] is given.
List<AppAction> luggageActions(
  Luggage luggage, {
  required void Function(String id) onDelete,
  required void Function(Luggage luggage) onEdit,
  void Function(Luggage luggage)? onExport,
}) => [
  if (onExport != null) AppAction(label: 'Save as JSON', icon: Icons.file_download_outlined, onSelect: () => onExport(luggage)),
  AppAction(label: 'Edit', icon: Icons.edit_outlined, onSelect: () => onEdit(luggage)),
  AppAction(
    label: 'Delete',
    icon: Icons.delete_outline_rounded,
    onSelect: () => onDelete(luggage.id),
    confirm: ActionConfirm(
      title: 'Delete luggage?',
      message: 'Delete ${luggage.name} and all its products? This cannot be undone.',
      confirmLabel: 'Delete',
    ),
  ),
];
