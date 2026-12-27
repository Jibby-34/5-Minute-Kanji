import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:fiveminutekanji/core/legal/legal_links.dart';
import 'package:fiveminutekanji/core/licenses/third_party_licenses.dart';
import 'package:fiveminutekanji/core/theme/app_theme.dart';
import 'package:fiveminutekanji/core/theme/app_typography.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_access.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_billing.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_products.dart';
import 'package:fiveminutekanji/services/curriculum/curriculum_repository.dart';

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('paywall renewal text', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    String disclosureOn(TargetPlatform platform) {
      debugDefaultTargetPlatformOverride = platform;
      return CurriculumAccess(
        progressRepository: MemoryProgressRepository(),
        repository: MemoryCurriculumRepository(),
        billing: const UnavailableCurriculumBilling(),
      ).subscriptionDisclosure(const [CurriculumPlan.monthly]);
    }

    test('names only the App Store on iOS', () {
      final text = disclosureOn(TargetPlatform.iOS);
      expect(text, contains('your App Store account settings'));
      expect(text, isNot(contains('Google')));
    });

    test('names only Google Play on Android', () {
      final text = disclosureOn(TargetPlatform.android);
      expect(text, contains('your Google Play account settings'));
      expect(text, isNot(contains('App Store')));
    });
  });

  test('every font the app uses is bundled', () async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // Building the styles starts the loads. A missing file throws below.
    AppTheme.light;
    AppTheme.dark;
    AppTypography.display(color: Colors.black);
    AppTypography.keyword(color: Colors.black);
    AppTypography.kanji(color: Colors.black);
    await GoogleFonts.pendingFonts();
  });

  test('font licenses are listed', () async {
    registerThirdPartyLicenses();
    final packages = await LicenseRegistry.licenses
        .expand((entry) => entry.packages)
        .toSet();
    expect(packages, containsAll(fontLicenseAssets.keys));
  });

  test('support and legal pages open on the app site', () {
    for (final url in [supportUrl, termsOfUseUrl, privacyPolicyUrl]) {
      expect(url, startsWith('https://fiveminutekanji.com/'));
    }
  });
}
