import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/primary_button.dart';
import '../models/import_result.dart';
import '../models/import_source.dart';
import '../services/import_service.dart';
import '../widgets/import_page.dart';
import 'import_preview_screen.dart';

/// Asks for a source API token, downloads progress, then opens the preview.
///
/// The token stays in the field only until a download succeeds or the screen
/// closes. It is not written to the preview or to app storage.
class ApiTokenScreen extends StatefulWidget {
  const ApiTokenScreen({super.key, required this.source});

  final ImportSource source;

  static const tokenFieldKey = Key('import-api-token');
  static const wanikaniTokenUrl =
      'https://www.wanikani.com/settings/personal_access_tokens';

  @override
  State<ApiTokenScreen> createState() => _ApiTokenScreenState();
}

class _ApiTokenScreenState extends State<ApiTokenScreen> {
  final _controller = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _controller.clear();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openTokenPage() async {
    try {
      final opened = await launchUrl(
        Uri.parse(ApiTokenScreen.wanikaniTokenUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) {
        setState(() => _error = "Couldn't open WaniKani.");
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = "Couldn't open WaniKani.");
    }
  }

  Future<void> _fetch() async {
    if (_busy) return;
    final token = _controller.text;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preview = await context.read<ImportService>().previewApi(
        source: widget.source,
        token: token,
      );
      if (!mounted) return;
      _controller.clear();
      setState(() => _busy = false);
      final confirmed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => ImportPreviewScreen(preview: preview),
        ),
      );
      if (!mounted) return;
      if (confirmed == true) Navigator.of(context).pop(true);
    } on ImportException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            "Couldn't reach WaniKani. Check your connection and try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final importer = context.read<ImportService>().importerFor(widget.source);
    final title = importer?.title ?? widget.source.label;
    final details = importer?.details ?? '';
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: theme.hairline),
    );
    final dark = theme.brightness == Brightness.dark;

    return ImportPage(
      title: title,
      onBack: () => Navigator.of(context).maybePop(),
      action: PrimaryButton(
        label: _busy ? 'Fetching your kanji…' : 'Fetch progress',
        onPressed: _busy ? null : _fetch,
      ),
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        children: [
          Text(
            details,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _busy ? null : _openTokenPage,
              child: const Text('Open WaniKani API tokens'),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: ApiTokenScreen.tokenFieldKey,
            controller: _controller,
            enabled: !_busy,
            obscureText: _obscure,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled,
            autofillHints: const [],
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _fetch(),
            style: theme.textTheme.bodyLarge,
            cursorColor: theme.colorScheme.primary,
            decoration: InputDecoration(
              hintText: 'API token',
              hintStyle: theme.textTheme.bodyLarge?.copyWith(
                color: theme.mutedText,
              ),
              filled: true,
              fillColor: dark ? AppColors.darkSurface : AppColors.paperDeep,
              contentPadding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
              border: border,
              enabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: BorderSide(color: theme.colorScheme.primary),
              ),
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Show token' : 'Hide token',
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: theme.mutedText,
                ),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
