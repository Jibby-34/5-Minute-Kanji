# Store review checklist

Everything outside the code that has to happen before 5-Minute Kanji is submitted to the App Store and Google Play. `docs/full-version-purchase.md` explains how the purchase code behaves; this file is the to-do list. Items marked *(check)* are my best reading of the store rules, not something confirmed against this app's store records.

## 1. Publish the legal pages

The app links to these URLs (set in `lib/core/legal/legal_links.dart`):

- Terms of Use: `https://fiveminutekanji.com/legal/terms.html`
- Privacy Policy: `https://fiveminutekanji.com/legal/privacy.html`

- [x] Name, contact email and governing law (Michigan) are filled in.
- [ ] Have someone qualified read both pages if you can. They are a plain-language draft, not legal advice.
- [x] Both pages are live on the website (source: the `5-Minute-Kanji-Site` repo).
- [ ] When the version with Settings → Privacy → Share usage data is released, and again before the version with the yearly plan and A/B tests, make the edits in `docs/website-policy-changes.md` in `5-Minute-Kanji-Site`.
- [ ] If you later move the pages, change `legalPagesBaseUrl` and both store listings together.

The older copies in `docs/legal/` stay up on GitHub Pages because earlier builds link to them.

## 2. App Store Connect

**Before products**
- [ ] Agreements, Tax, and Banking: Paid Applications agreement accepted, bank and tax forms complete.
- [ ] App record uses bundle id `com.5minutekanji.app`.
- [ ] Xcode: **In-App Purchase** capability enabled on the Runner target.

**Lifetime product**
- [ ] Monetization → In-App Purchases → **+** → type **Non-Consumable**.
- [ ] Reference name: `Full curriculum (lifetime)`. Product ID: `full_curriculum_unlock` (exact).
- [ ] Price: **$99.99** (USD base; let Apple fill other regions).
- [ ] Localization (English): display name `Full Curriculum`, description `Learn every kanji, one payment.` *(suggested copy)*
- [ ] Review screenshot of the paywall, and review notes: "Unlocks learning past the first 40 free kanji."
- [ ] Status reaches **Ready to Submit**.

**Monthly subscription**
- [ ] Monetization → Subscriptions → create group `Full Curriculum` with a localized group display name.
- [ ] Add subscription: reference name `Full curriculum (monthly)`, Product ID `full_curriculum_monthly` (exact), duration **1 month**.
- [ ] Price: **$6.99**. No introductory offer, no free trial, no promotional offers.
- [ ] Add a second subscription **in the same group and at the same level**: reference name `Full curriculum (yearly)`, Product ID `full_curriculum_yearly` (exact), duration **1 year**, price **$39.99**, no offers. Display name `Full Curriculum Yearly`, description `Learn every kanji while subscribed.` *(suggested copy)*
- [ ] Localization: display name `Full Curriculum Monthly`, description `Learn every kanji while subscribed.` *(suggested copy)*
- [ ] Review screenshot and review notes as above.
- [ ] Status reaches **Ready to Submit**.

**App listing and review** *(check)*
- [ ] App Information → **Privacy Policy URL**: the privacy URL above.
- [ ] Version page → **Support URL**: `https://fiveminutekanji.com/support/` (Settings → Contact support opens the same page).
- [ ] Terms link: either add the terms URL at the end of the App Description, or set a custom EULA under App Information → License Agreement. Apple rejects subscription apps without a working Terms link in both the app and the metadata (guideline 3.1.2).
- [ ] App Privacy questionnaire, "Data used to track you": **None**. Data collected, not linked to identity, used for Analytics / App Functionality:
  - Usage Data → Product Interaction (Firebase Analytics events)
  - Diagnostics → Crash Data, and Performance Data *(check)* (Crashlytics)
  - Identifiers → Device ID (Firebase app-instance id)
  - Location → Coarse Location *(check: Firebase derives country from IP)*
  - Purchases → Purchase History *(check: the purchase events in Analytics)*
- [ ] Attach **all three** in-app products to the version on the version page ("In-App Purchases and Subscriptions" section). First-time products are only reviewed with a binary.
- [ ] Review notes: no sign-in needed; 40 kanji are free; how to reach the paywall (the free-kanji count on Home, or Settings); Restore Purchases is on the paywall.
- [ ] Sandbox: buy each product with a Sandbox Apple ID, switch between monthly and yearly, then delete and reinstall and use Restore Purchases.
- [ ] First Mac Release build: confirm the `Crashlytics Upload Symbols` phase ran (see `docs/firebase_setup.md`).

## 3. Google Play Console

**Before products**
- [ ] Payments profile set up as a merchant.
- [ ] Upload a build of `com.blinklabsapps.fiveminutekanji` to a testing track (Play only lets you create products after a build with the billing permission is uploaded).

**Lifetime product**
- [ ] Monetize → Products → **In-app products** → Create. Product ID `full_curriculum_unlock` (exact).
- [ ] Name `Full Curriculum`, description `Learn every kanji, one payment.`
- [ ] Price **$99.99 USD**, apply to all countries via conversion.
- [ ] **Activate**.

**Monthly subscription**
- [ ] Monetize → Products → **Subscriptions** → Create. Product ID `full_curriculum_monthly` (exact), name `Full Curriculum Monthly`.
- [ ] Add benefits (up to four short lines shown in Play), for example `Every kanji in the curriculum` / `Keep all your progress`.
- [ ] Add base plan ID `monthly` (exact), **Auto-renewing**, billing period **1 month**, price **$6.99 USD**, grace period on (default) *(check)*.
- [ ] No offers, no free trial. **Activate** the base plan.
- [ ] Create a second subscription: Product ID `full_curriculum_yearly` (exact), name `Full Curriculum Yearly`, base plan ID `yearly` (exact), **Auto-renewing**, billing period **1 year**, price **$39.99 USD**, no offers. **Activate** it.

**App content and listing**
- [ ] App content → **Privacy policy**: the privacy URL above.
- [ ] App content → **Advertising ID**: **No** (the manifest now removes `AD_ID`).
- [ ] App content → **Ads**: No ads.
- [ ] App content → **Data safety** *(check)*: data is collected, encrypted in transit, users can't request deletion through an account (there is none), and users can choose whether it is collected (Settings → Privacy → Share usage data). Collected and not shared, for Analytics:
  - App activity → App interactions
  - App info and performance → Crash logs, Diagnostics
  - Device or other IDs → Device or other IDs (Firebase app-instance id)
  - Location → Approximate location *(check)*
  - Financial info → Purchase history *(check)*
- [ ] App content → Target audience: 13+ *(guess; the privacy policy says the app is not directed at under-13s)*.
- [ ] License testing: add tester accounts and buy each product on an internal track. Test cancel, then re-subscribe.

## 4. After both stores approve

- [ ] Check Crashlytics shows a symbolicated iOS crash from a test build.
- [ ] Check Analytics shows `purchase_completed` from a sandbox or license-test purchase.
