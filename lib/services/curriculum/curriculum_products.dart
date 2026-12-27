/// Non-consumable product id shared by the app, App Store Connect, and Play Console.
const String fullCurriculumUnlock = 'full_curriculum_unlock';

/// The same lifetime unlock at a second price, for a price test. An App Store
/// product has one price for everyone, so a test needs two products. Unused
/// until it exists in the store and an experiment picks it.
const String fullCurriculumUnlockB = 'full_curriculum_unlock_b';

/// Owning any of these is owning the full curriculum.
const Set<String> lifetimeProductIds = {
  fullCurriculumUnlock,
  fullCurriculumUnlockB,
};

/// Auto-renewing monthly subscription. Same naming style as [fullCurriculumUnlock].
///
/// iOS: one subscription group containing this and [fullCurriculumYearly].
/// Android: one subscription with a single monthly base plan id [monthlyBasePlanId].
const String fullCurriculumMonthly = 'full_curriculum_monthly';

/// Play Console base plan id for [fullCurriculumMonthly]. No offer, no free trial.
const String monthlyBasePlanId = 'monthly';

/// Auto-renewing yearly subscription. Same access as the monthly one.
///
/// iOS: in the same subscription group, so the store swaps one for the other
/// instead of charging for both. Android: its own subscription, with a single
/// yearly base plan id [yearlyBasePlanId].
const String fullCurriculumYearly = 'full_curriculum_yearly';

/// Play Console base plan id for [fullCurriculumYearly]. No offer, no free trial.
const String yearlyBasePlanId = 'yearly';

const Set<String> subscriptionProductIds = {
  fullCurriculumMonthly,
  fullCurriculumYearly,
};

/// The ways to buy the full curriculum.
enum CurriculumPlan {
  yearly(fullCurriculumYearly),
  lifetime(fullCurriculumUnlock),
  monthly(fullCurriculumMonthly);

  const CurriculumPlan(this.productId);

  final String productId;

  bool get isSubscription => this != lifetime;
}

/// Must match `applicationId` in android/app/build.gradle.kts.
const String androidApplicationId = 'com.blinklabsapps.fiveminutekanji';

/// Unique kanji that can be learned before the full curriculum is purchased,
/// unless this install was given another number. See
/// `CurriculumAccess.adoptFreeLimit`.
const int freeKanjiLimit = 40;

/// How many kanji the full curriculum has, as shown on the paywall. A test
/// keeps it true to the deck.
const String curriculumKanjiCountLabel = '2,220';

const String appleSubscriptionManagementUrl =
    'https://apps.apple.com/account/subscriptions';

/// Every Play subscription. The app can sell two, so it does not name one.
const String androidSubscriptionManagementUrl =
    'https://play.google.com/store/account/subscriptions';
