import 'package:flutter/material.dart';

import '../../design/design.dart';

/// Opens a sheet to pick one of [items]. Null when nothing was picked.
Future<T?> pickOne<T>(
  BuildContext context, {
  required String title,
  required List<T> items,
  required String Function(T) name,
  String Function(T)? sub,
  T? selected,
}) => showF1Sheet<T>(
  Navigator.of(context, rootNavigator: true).context,
  title: title,
  builder: (sheet) => Material(
    color: F1Colors.surface,
    child: Column(
      children: [
        for (final item in items)
          F1Row(
            title: name(item),
            sub: sub?.call(item),
            trailing: item == selected
                ? const F1Icon(F1Icons.check, color: F1Colors.navy)
                : const SizedBox.shrink(),
            onTap: () => Navigator.pop(sheet, item),
          ),
      ],
    ),
  ),
);

/// Looks like a field, opens a list.
class PickField extends StatelessWidget {
  final String label, placeholder;
  final TextEditingController controller;
  final VoidCallback onTap;
  const PickField({
    super.key,
    required this.label,
    required this.placeholder,
    required this.controller,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => F1Field(
    label: label,
    placeholder: placeholder,
    controller: controller,
    readOnly: true,
    onTap: onTap,
    trailing: const IgnorePointer(
      child: Padding(
        padding: EdgeInsets.only(right: 16),
        child: F1Icon(F1Icons.chevron, size: 18, color: F1Colors.ink3),
      ),
    ),
  );
}
