import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A search box with a magnifier, and a clear button that pops in once
/// something is typed. Holds its own text unless given a [controller].
class SearchField extends StatefulWidget {
  const SearchField({super.key, this.controller, this.onChanged, this.hint = 'Search', this.autofocus = false});

  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;

  /// The placeholder, like "Search bags...", which also names the field.
  final String hint;
  final bool autofocus;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  TextEditingController? _own;

  TextEditingController get _controller => widget.controller ?? (_own ??= TextEditingController());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged?.call('');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return TextField(
      controller: _controller,
      autofocus: widget.autofocus,
      onChanged: widget.onChanged,
      textInputAction: TextInputAction.search,
      style: context.t.body.copyWith(height: 1.3),
      decoration: InputDecoration(
        hintText: widget.hint,
        prefixIcon: Icon(Icons.search_rounded, color: c.text3),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) => AnimatedScale(
            scale: value.text.isEmpty ? 0 : 1,
            duration: Motion.medium,
            curve: value.text.isEmpty ? Motion.exit : Motion.pop,
            child: IconButton(
              tooltip: 'Clear search',
              onPressed: value.text.isEmpty ? null : _clear,
              icon: Icon(Icons.cancel_rounded, size: 20, color: c.text3),
            ),
          ),
        ),
      ),
    );
  }
}
