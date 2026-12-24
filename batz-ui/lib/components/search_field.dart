import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

/// The search of a list: words typed, and a button that clears them.
class SearchField extends StatelessWidget {
  const SearchField({super.key, required this.controller, required this.onChanged, this.fieldKey});

  final TextEditingController controller;
  final VoidCallback onChanged;

  /// Key of the text field itself.
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return TextField(
      key: fieldKey,
      controller: controller,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        hintText: l.search,
        isDense: true,
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: l.searchClear,
                icon: const Icon(Icons.clear),
                onPressed: () {
                  controller.clear();
                  onChanged();
                },
              ),
      ),
      onChanged: (_) => onChanged(),
    );
  }
}
