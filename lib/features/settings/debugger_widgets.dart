import 'package:flutter/material.dart';

/// Back button and title of a developer screen.
class DebuggerHeader extends StatelessWidget {
  const DebuggerHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back),
          ),
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One tunable value. [error] shows while the text cannot be used.
class DebuggerNumberField extends StatelessWidget {
  const DebuggerNumberField({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.error,
    this.decimal = true,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String label;
  final String? error;
  final bool decimal;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        key: fieldKey,
        controller: controller,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        decoration: InputDecoration(labelText: label, errorText: error),
        onChanged: onChanged,
      ),
    );
  }
}

/// One line of a developer readout.
class DebuggerMetric extends StatelessWidget {
  const DebuggerMetric(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text),
    );
  }
}
