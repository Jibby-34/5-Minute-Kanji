import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Widest a screen's content gets. Phones are narrower than this.
const contentMaxWidth = 640.0;

/// Keeps every page in a centred column on tablets and other wide windows,
/// so buttons and cards do not stretch edge to edge.
///
/// Applied through the page transition so each route gets it, while dialogs
/// and sheets still cover the whole window.
class ContentColumnTransitions extends PageTransitionsTheme {
  const ContentColumnTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return super.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      _ContentColumn(child: child),
    );
  }
}

class _ContentColumn extends StatelessWidget {
  const _ContentColumn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.max(
          0.0,
          (constraints.maxWidth - contentMaxWidth) / 2,
        );
        // The same tree at every width, so resizing a window keeps state.
        return ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: child,
          ),
        );
      },
    );
  }
}
