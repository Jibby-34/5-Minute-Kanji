import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Public legal pages on the app's website.
///
/// App Store Connect and Play Console need these same URLs. If the pages
/// move, change them here and in both store listings.
const String legalPagesBaseUrl = 'https://fiveminutekanji.com';
const String termsOfUseUrl = '$legalPagesBaseUrl/legal/terms.html';
const String privacyPolicyUrl = '$legalPagesBaseUrl/legal/privacy.html';

/// Help and contact page on the app's own site. App Store Connect's Support URL
/// should be this same address.
const String supportUrl = 'https://fiveminutekanji.com/support/';

Future<void> openTermsOfUse(BuildContext context) =>
    _openLegalPage(context, termsOfUseUrl, 'Terms of Use');

Future<void> openPrivacyPolicy(BuildContext context) =>
    _openLegalPage(context, privacyPolicyUrl, 'Privacy Policy');

Future<void> openSupport(BuildContext context) =>
    _openLegalPage(context, supportUrl, 'support page');

/// Opens [url] in an in-app browser view, falling back to the system browser.
/// Shows a snackbar with the address if neither works.
Future<void> _openLegalPage(
  BuildContext context,
  String url,
  String title,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final uri = Uri.parse(url);
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    if (!opened) {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  } catch (_) {
    opened = false;
  }
  if (!opened) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Couldn\'t open the $title. It\'s at $url')),
    );
  }
}
