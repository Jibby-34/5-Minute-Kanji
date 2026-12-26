import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'services/analytics/handled_errors.dart';

/// Shows the app [build] returns, or a screen with a retry when it throws.
///
/// Saved progress is read before the first frame. Without this, a storage
/// failure there would leave the user on the splash screen.
Future<void> launchApp(
  Future<Widget> Function() build, {
  void Function(Widget app) show = runApp,
}) async {
  Widget app;
  try {
    app = await build();
  } catch (error, stack) {
    HandledErrors.report('startup', error, stack);
    app = StartupErrorApp(onRetry: () => launchApp(build, show: show));
  }
  show(app);
}

class StartupErrorApp extends StatefulWidget {
  const StartupErrorApp({super.key, required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  State<StartupErrorApp> createState() => _StartupErrorAppState();
}

class _StartupErrorAppState extends State<StartupErrorApp> {
  bool _retrying = false;

  Future<void> _retry() async {
    setState(() => _retrying = true);
    await widget.onRetry();
    // Still here when the retry failed too.
    if (mounted) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '5-Minute Kanji',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: Builder(
        builder: (context) {
          final theme = Theme.of(context);
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        "Your progress couldn't be opened",
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Nothing has been deleted. Check that your phone has '
                        'free storage, then try again.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _retrying ? null : _retry,
                        child: Text(_retrying ? 'Trying…' : 'Try again'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
