import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../models/import_source.dart';
import '../widgets/import_page.dart';

/// Step 2 for every source. The body follows [source].
class ImportDetailsStep extends StatelessWidget {
  const ImportDetailsStep({
    super.key,
    required this.source,
    required this.tokenController,
    required this.obscureToken,
    required this.onToggleObscure,
    required this.onOpenTokenPage,
    required this.onSubmitToken,
    required this.onBrowse,
    required this.readingFile,
    this.fileName,
    this.error,
    this.enabled = true,
  });

  final ImportSource source;
  final TextEditingController tokenController;
  final bool obscureToken;
  final VoidCallback onToggleObscure;
  final VoidCallback onOpenTokenPage;
  final VoidCallback onSubmitToken;
  final VoidCallback onBrowse;
  final bool readingFile;
  final String? fileName;
  final String? error;
  final bool enabled;

  static const tokenFieldKey = Key('import-api-token');
  static const wanikaniTokenUrl =
      'https://www.wanikani.com/settings/personal_access_tokens';

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      children: [
        if (error != null) ...[_ErrorText(error!), const SizedBox(height: 12)],
        if (source == ImportSource.wanikani)
          _WaniKaniDetails(
            controller: tokenController,
            obscure: obscureToken,
            enabled: enabled,
            onToggleObscure: onToggleObscure,
            onOpenTokenPage: onOpenTokenPage,
            onSubmitToken: onSubmitToken,
          )
        else
          _AnkiDetails(
            fileName: fileName,
            reading: readingFile,
            enabled: enabled,
            onBrowse: onBrowse,
          ),
      ],
    );
  }
}

class _WaniKaniDetails extends StatelessWidget {
  const _WaniKaniDetails({
    required this.controller,
    required this.obscure,
    required this.enabled,
    required this.onToggleObscure,
    required this.onOpenTokenPage,
    required this.onSubmitToken,
  });

  final TextEditingController controller;
  final bool obscure;
  final bool enabled;
  final VoidCallback onToggleObscure;
  final VoidCallback onOpenTokenPage;
  final VoidCallback onSubmitToken;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyLarge?.copyWith(height: 1.45);
    final strong = body?.copyWith(fontWeight: FontWeight.w700);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Get your API token',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              _Numbered(
                number: 1,
                child: _TokenLink(enabled: enabled, onOpen: onOpenTokenPage),
              ),
              const SizedBox(height: 8),
              _Numbered(
                number: 2,
                child: Text.rich(
                  TextSpan(
                    style: body,
                    children: [
                      const TextSpan(text: 'Select '),
                      TextSpan(text: 'Generate a new token', style: strong),
                      const TextSpan(text: ' and give it a name.'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _Numbered(
                number: 3,
                child: Text.rich(
                  TextSpan(
                    style: body,
                    children: [
                      const TextSpan(text: 'Under permissions, enable '),
                      TextSpan(text: 'Read', style: strong),
                      const TextSpan(text: ' for:'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Padding(
                padding: EdgeInsets.only(left: 22),
                child: Column(
                  children: [
                    _PermissionRow('Subjects'),
                    SizedBox(height: 6),
                    _PermissionRow('Assignments'),
                    SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _QuietLine('Leave write permissions off.'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text(
          'Paste your token',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        _TokenField(
          controller: controller,
          obscure: obscure,
          enabled: enabled,
          onToggleObscure: onToggleObscure,
          onSubmitted: onSubmitToken,
        ),
        const SizedBox(height: 8),
        Text(
          'Your token is used to read your WaniKani data.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.mutedText,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class _TokenLink extends StatelessWidget {
  const _TokenLink({required this.enabled, required this.onOpen});

  final bool enabled;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyLarge?.copyWith(height: 1.45);
    final link = body?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w600,
    );

    return Semantics(
      link: true,
      button: true,
      enabled: enabled,
      label: 'Open WaniKani API token settings',
      child: InkWell(
        onTap: enabled ? onOpen : null,
        child: Text.rich(
          TextSpan(
            style: body,
            children: [
              const TextSpan(text: 'Open '),
              TextSpan(text: 'Settings → API Tokens', style: link),
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(
                    Icons.open_in_new,
                    size: 15,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TokenField extends StatelessWidget {
  const _TokenField({
    required this.controller,
    required this.obscure,
    required this.enabled,
    required this.onToggleObscure,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final bool obscure;
  final bool enabled;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: theme.hairline),
    );

    return TextField(
      key: ImportDetailsStep.tokenFieldKey,
      controller: controller,
      enabled: enabled,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      autofillHints: const [],
      keyboardType: TextInputType.visiblePassword,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => onSubmitted(),
      style: theme.textTheme.bodyLarge,
      cursorColor: theme.colorScheme.primary,
      decoration: InputDecoration(
        hintText: 'Paste your API token',
        hintStyle: theme.textTheme.bodyLarge?.copyWith(color: theme.mutedText),
        filled: true,
        fillColor: dark ? theme.cardWash : Colors.white,
        contentPadding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        border: border,
        enabledBorder: border,
        disabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: theme.colorScheme.primary),
        ),
        suffixIcon: TextButton(
          onPressed: onToggleObscure,
          style: TextButton.styleFrom(
            foregroundColor: theme.colorScheme.primary,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            minimumSize: const Size(64, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            obscure ? 'SHOW' : 'HIDE',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              fontSize: 13,
            ),
          ),
        ),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 72,
          minHeight: 48,
        ),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.3),
          ),
        ),
        Text(
          'Read only',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.sageInk,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _AnkiDetails extends StatelessWidget {
  const _AnkiDetails({
    required this.fileName,
    required this.reading,
    required this.enabled,
    required this.onBrowse,
  });

  final String? fileName;
  final bool reading;
  final bool enabled;
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyLarge?.copyWith(height: 1.45);
    final strong = body?.copyWith(fontWeight: FontWeight.w700);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Export from Anki',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              _Numbered(
                number: 1,
                child: Text.rich(
                  TextSpan(
                    style: body,
                    children: [
                      const TextSpan(text: 'In Anki, choose '),
                      TextSpan(text: 'File → Export', style: strong),
                      const TextSpan(text: '.'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _Numbered(
                number: 2,
                child: Text.rich(
                  TextSpan(
                    style: body,
                    children: [
                      const TextSpan(text: 'Select '),
                      TextSpan(
                        text: 'Anki Deck Package (.apkg)',
                        style: strong,
                      ),
                      const TextSpan(text: ' and choose your deck.'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _Numbered(
                number: 3,
                child: Text.rich(
                  TextSpan(
                    style: body,
                    children: [
                      const TextSpan(text: 'Enable '),
                      TextSpan(
                        text: 'Include scheduling information',
                        style: strong,
                      ),
                      const TextSpan(text: '.'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _FileDrop(
          fileName: fileName,
          reading: reading,
          enabled: enabled && !reading,
          onBrowse: onBrowse,
        ),
      ],
    );
  }
}

class _FileDrop extends StatelessWidget {
  const _FileDrop({
    required this.fileName,
    required this.reading,
    required this.enabled,
    required this.onBrowse,
  });

  final String? fileName;
  final bool reading;
  final bool enabled;
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chosen = fileName != null && fileName!.isNotEmpty;

    return CustomPaint(
      painter: _DashedRRectPainter(color: theme.hairline, radius: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
        child: Column(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: importCardFill(theme),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.hairline),
              ),
              child: Icon(
                Icons.arrow_upward,
                color: theme.colorScheme.primary,
                size: 20,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              chosen ? fileName! : 'Choose an export file',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '.apkg or .colpkg',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.mutedText,
              ),
            ),
            const SizedBox(height: 14),
            if (reading)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Reading decks…',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.mutedText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              )
            else
              FilledButton(
                onPressed: enabled ? onBrowse : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('Browse files'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Numbered extends StatelessWidget {
  const _Numbered({required this.number, required this.child});

  final int number;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 22,
          child: Text(
            '$number.',
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _QuietLine extends StatelessWidget {
  const _QuietLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.mutedText,
        height: 1.4,
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 16, 16, 16),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: importCardFill(theme),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.hairline),
      ),
      child: child,
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      message,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.error,
        height: 1.4,
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0.8, 0.8, size.width - 1.6, size.height - 1.6),
          Radius.circular(radius),
        ),
      );
    final dashed = Path();
    for (final metric in outline.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + 6).clamp(0, metric.length).toDouble();
        dashed.addPath(metric.extractPath(distance, end), Offset.zero);
        distance = end + 5;
      }
    }
    canvas.drawPath(dashed, paint);
  }

  @override
  bool shouldRepaint(_DashedRRectPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  }
}
