import 'package:flutter/material.dart';

import '../../../widgets/bottom_action_inset.dart';

/// Import screen frame: a back control, a scrolling body, and an optional
/// action pinned above the home indicator.
class ImportPage extends StatelessWidget {
  const ImportPage({
    super.key,
    required this.title,
    required this.onBack,
    required this.child,
    this.action,
  });

  final String title;
  final VoidCallback onBack;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottom = action;

    return Scaffold(
      body: SafeArea(
        bottom: bottom == null,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: onBack,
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
            ),
            Expanded(child: child),
            if (bottom != null) BottomActionInset(child: bottom),
          ],
        ),
      ),
    );
  }
}
