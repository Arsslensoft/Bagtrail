import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/trips_repository.dart';
import '../../ui/ui.dart';
import 'packing.dart';
import 'store.dart';
import 'templates.dart';
import 'types.dart';

/// Opens [TemplateSheet] for the trip. Resolves to the template picked, or
/// null when the sheet was closed.
Future<PackingTemplate?> showTemplateSheet(BuildContext context, {required String tripId}) =>
    showAppSheet<PackingTemplate>(context, (_) => TemplateSheet(tripId: tripId));

/// Icons for the ready-made templates, by id.
const _builtInIcons = {
  'built-in:essentials': Icons.verified_outlined,
  'built-in:toiletries': Icons.soap_outlined,
  'built-in:beach': Icons.beach_access_outlined,
  'built-in:cold': Icons.ac_unit_rounded,
  'built-in:city': Icons.location_city_rounded,
  'built-in:business': Icons.work_outline_rounded,
  'built-in:hiking': Icons.hiking_rounded,
  'built-in:ski': Icons.downhill_skiing_rounded,
  'built-in:baby': Icons.child_friendly_outlined,
  'built-in:flight': Icons.flight_rounded,
};

/// Adds a template's items to the list: the traveller's own, a past trip's,
/// or a ready-made one (`TemplateSheet.tsx`). Deleting one of the
/// traveller's own happens here, with an undo.
class TemplateSheet extends ConsumerWidget {
  const TemplateSheet({super.key, required this.tripId});

  final String tripId;

  void _delete(BuildContext context, WidgetRef ref, PackingTemplate template) {
    final store = ref.read(packingStoreProvider);
    removeWithUndo(
      context,
      message: 'Deleted ${template.name}',
      remove: () => store.deleteTemplate(template.id),
      undo: () => store.saveTemplate(template.name, template.items),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedTemplatesProvider);
    final trips = ref.watch(tripsProvider);
    final fromTrips = tripTemplates(trips, ref.watch(luggagesProvider), tripId);
    Color? tripColor(PackingTemplate template) {
      for (final trip in trips) {
        if ('trip:${trip.id}' == template.id) return hexColor(trip.color);
      }
      return null;
    }

    void use(PackingTemplate template) => Navigator.pop(context, template);

    return AppSheet(
      title: 'Add from a template',
      subtitle: "Items already on the list aren't added twice.",
      icon: Icons.bookmarks_outlined,
      children: [
        if (saved.isNotEmpty)
          _Group(
            title: 'Your templates',
            children: [
              for (final template in saved)
                _TemplateRow(
                  key: ValueKey(template.id),
                  template: template,
                  icon: Icons.bookmark_outline_rounded,
                  onApply: () => use(template),
                  onDelete: () => _delete(context, ref, template),
                ),
            ],
          ),
        if (fromTrips.isNotEmpty)
          _Group(
            title: 'Pack like a past trip',
            children: [
              for (final template in fromTrips)
                _TemplateRow(
                  key: ValueKey(template.id),
                  template: template,
                  icon: Icons.luggage_outlined,
                  tint: tripColor(template),
                  onApply: () => use(template),
                ),
            ],
          ),
        _Group(
          title: 'Ready-made',
          children: [
            for (final template in builtInTemplates)
              _TemplateRow(
                key: ValueKey(template.id),
                template: template,
                icon: _builtInIcons[template.id] ?? Icons.inventory_2_outlined,
                onApply: () => use(template),
              ),
          ],
        ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: title,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 10),
            child: Semantics(header: true, child: Text(title.toUpperCase(), style: context.t.eyebrow())),
          ),
          for (final (i, child) in children.indexed) ...[if (i > 0) const SizedBox(height: 8), child],
        ],
      ),
    ),
  );
}

class _TemplateRow extends StatelessWidget {
  const _TemplateRow({super.key, required this.template, required this.icon, required this.onApply, this.onDelete, this.tint});

  final PackingTemplate template;
  final IconData icon;
  final VoidCallback onApply;
  final VoidCallback? onDelete;

  /// The trip's colour, for a past trip's list.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final count = template.items.length;
    final hue = tint == null ? null : c.hueInk(tint!);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              button: true,
              label: 'Use ${template.name}',
              onTap: onApply,
              excludeSemantics: true,
              child: Pressable(
                onTap: onApply,
                scale: 0.98,
                borderRadius: BorderRadius.circular(18),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                  child: Row(
                    children: [
                      IconTile(icon: icon, size: 40, color: hue),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: template.name, style: t.bodyStrong.copyWith(fontSize: 15)),
                                  TextSpan(
                                    text: '  $count item${count == 1 ? '' : 's'}',
                                    style: t.caption.copyWith(color: c.text3),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              template.items.map((i) => i.name).join(', '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.caption.copyWith(color: c.text3),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onDelete != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: CircleButton(
                icon: Icons.delete_outline_rounded,
                label: 'Delete template ${template.name}',
                flat: true,
                color: c.text3,
                onPressed: onDelete,
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Icon(Icons.add_rounded, size: 20, color: c.text3),
            ),
        ],
      ),
    );
  }
}
