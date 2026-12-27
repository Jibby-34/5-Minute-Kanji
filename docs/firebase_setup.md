# Firebase setup

The app uses Firebase for three things: **Analytics** (custom events), **Crashlytics** (crash reports) and **Remote Config** (values for A/B tests, see `docs/ab-testing.md`). It does not use Auth, Firestore, Storage or Messaging, so there are no database rules or sign-in providers to set up.

## Where things stand

| Item | State |
| --- | --- |
| Firebase project | `fiveminutekanji` (number `986459493860`) |
| Android app `com.blinklabsapps.fiveminutekanji` | Registered. `android/app/google-services.json` is committed and matches |
| iOS app `com.5minutekanji.app` | Registered. `ios/Runner/GoogleService-Info.plist` is committed and matches |
| Android Gradle plugins | Wired (applied when the JSON file exists) |
| iOS plist in the Xcode project | Added to the Runner target. Not yet verified with a Mac build |
| iOS crash symbol upload script | Added as the last Runner build phase, `Crashlytics Upload Symbols`. Not yet verified with a Mac build |
| Privacy policy | Drafted in `docs/legal/privacy.html`. Needs your name and contact email, then GitHub Pages turned on |

`lib/services/analytics/firebase_startup.dart` calls `Firebase.initializeApp()` with no options, so it reads the native files above. `lib/firebase_options.dart` is not needed. If initialization fails, the app still launches, Crashlytics stays off and analytics calls do nothing. A broken setup is therefore silent: look for `Firebase did not start` in the debug log.

## 1. Firebase console

Open the [Firebase console](https://console.firebase.google.com/) and select `fiveminutekanji`.

1. **Project settings → Integrations → Google Analytics**: confirm an Analytics account is linked. Without it, no events appear.
2. **Project settings → General**: confirm both apps above are listed. You do not need to download the config files again unless you change something.
3. **Crashlytics**: open the page once for each app. It shows a waiting state until the first report arrives.
4. **Analytics → Custom definitions**: register the event parameters you want to see in reports. Unregistered parameters show in DebugView but not in standard reports, and registration is not retroactive, so do this before release.
   - Dimensions (event scope): `session_type`, `result`, `is_new`, `review_category`, `goal_completed`, `starting_level`, `starting_method`, `placement`, `product_id`, `purchase_type`, `error_category`, `day_type`, `trigger_category`, `enabled`, `reminder_hour`, `reminder_minute`, `second_ask`, `accepted`, `permission_granted`, `step`, `reason`, `obstacle`, `variant`
   - Metrics: `duration_seconds`, `cards_reviewed`, `new_cards_learned`, `available_cards`, `questions_answered`, `estimated_level`, `daily_goal_minutes`
   - Do not register `currency` or `value`. Analytics reserves `currency` and already has an "Event value" metric.
5. **Analytics → Events**: mark `purchase_completed` and `onboarding_completed` as key events.
6. **Analytics → Data retention**: change event data retention from 2 months to 14 months.

## 2. Android

No code or config changes are needed. To check it, run a debug build and turn on DebugView:

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" shell setprop debug.firebase.analytics.app com.blinklabsapps.fiveminutekanji
```

```powershell
flutter run
```

In the console open **Analytics → DebugView**. Tap Get Started to see `onboarding_started`, or start a review to see `study_session_started`. To turn debug mode off:

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" shell setprop debug.firebase.analytics.app .none.
```

### Advertising ID

Firebase Analytics adds the `AD_ID` permission to the Android build. The app has no ads, so `android/app/src/main/AndroidManifest.xml` removes it (`tools:node="remove"`) and sets `google_analytics_adid_collection_enabled` to `false`. In Play Console, answer **No** to the advertising ID declaration. The privacy policy says the app does not use advertising identifiers, so keep the two in step if this changes.

## 3. iOS (needs a Mac)

### Check the plist is in the Runner target

`project.pbxproj` already lists `GoogleService-Info.plist` under the Runner target.

1. Run `flutter pub get`, then `flutter build ios --config-only`.
2. Open `ios/Runner.xcworkspace` in Xcode.
3. Select `Runner/GoogleService-Info.plist` and confirm **Runner** is ticked under Target Membership in the File inspector. Do not add the file a second time.
4. Run the app and confirm `Firebase did not start` does not appear in the log.

### Symbol upload script

Without it, iOS crash reports are unreadable. The Runner target already has a last build phase named **Crashlytics Upload Symbols** with the input files Firebase asks for. It skips Debug builds, then runs `${PODS_ROOT}/FirebaseCrashlytics/run` if Flutter installed the iOS packages with CocoaPods, or `${BUILD_DIR%/Build/*}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/run` with Swift Package Manager. If it finds neither it prints a build warning and does not fail the build.

On the first Mac build:

1. Build a Release archive (`flutter build ipa`, or Product → Archive in Xcode).
2. Check the build log for the `Crashlytics Upload Symbols` phase. A `Crashlytics run script not found` warning means neither path existed: look under `ios/Pods/FirebaseCrashlytics/` or Xcode's package checkouts and fix the path in the phase.
3. Do not run `flutterfire configure` with symbol upload turned on, or it adds a second phase. If it does, delete one.

Release and Profile already produce dSYM files (`dwarf-with-dsym`).

### DebugView on iOS

In Xcode: **Product → Scheme → Edit Scheme → Run → Arguments Passed On Launch**, add `-FIRDebugEnabled`, and run from Xcode. Use `-FIRDebugDisabled` once when you are done.

## 4. Verify Crashlytics

1. Temporarily add `FirebaseCrashlytics.instance.crash();` behind a button or startup delay.
2. Run a release build: `flutter run --release`. On iOS, launch the app from the home screen rather than under the Xcode debugger, which intercepts the crash.
3. Reopen the app so the report uploads. It can take several minutes to appear.
4. Delete the test code. Do not commit it.

If you build with `--obfuscate --split-debug-info=<dir>`, upload the Android Dart symbols after each release build. `<ANDROID_APP_ID>` is `mobilesdk_app_id` in `google-services.json`:

```powershell
firebase crashlytics:symbols:upload --app=<ANDROID_APP_ID> <dir>
```

iOS symbols go up through the Xcode script instead. Without those two flags, you can skip this.

## 5. Before release

- **Privacy policy.** `docs/legal/privacy.html` names Firebase Analytics and Crashlytics. The app links to it from the paywall and Settings through `lib/core/legal/legal_links.dart`. If you add data collection, update the page.
- **Store forms.** Declare usage data, crash data and device identifiers in App Store privacy labels and Play Data safety.
- **Consent.** The app has no consent prompt. Collection starts on first launch and can be turned off in Settings → Privacy. If you distribute in the EU or UK, decide whether you need one.
- **Test traffic.** Debug and release builds send to the same project, so your own testing shows up in the data.
- **API keys.** The keys in the two config files identify the app and are not passwords. You can still restrict them in Google Cloud Console → Credentials. If you restrict the Android key by SHA-1, include the Play App Signing certificate, not only your upload key.

## 6. Custom events

Names and parameters stay within Analytics limits (40-character names, 100-character strings). Booleans are sent as `1` or `0`. The app does not send the kanji character, meaning, mnemonic, database id, email, or name.

| Event | Parameters |
| --- | --- |
| `onboarding_started` | none |
| `onboarding_step_viewed` | `step` (`welcome`, `reason`, `obstacle`, `answer`, `level`, `daily_goal`, `plan`) |
| `onboarding_reason_selected` | `reason` (`travel`, `jlpt`, `reading`, `living`, `curious`) |
| `onboarding_obstacle_selected` | `obstacle` (`pileUp`, `forgetting`, `writing`, `time`, `starting`) |
| `exp_…` | `variant`. One event per A/B test, see `docs/ab-testing.md` |
| `onboarding_level_selected` | `starting_level` (`new_user`, `beginner`, `intermediate`, `expert`) |
| `onboarding_import_completed` | none |
| `onboarding_goal_selected` | `daily_goal_minutes` |
| `first_lesson_started` | `available_cards` |
| `first_lesson_completed` | none |
| `reminder_prompt_shown` | `second_ask` |
| `reminder_prompt_answered` | `second_ask`, `accepted`, `permission_granted` (only when accepted) |
| `extra_kanji_started` | `available_cards` |
| `onboarding_completed` | `daily_goal_minutes`, `starting_level`, `starting_method` (`placement_test` or `manual_selection`) |
| `placement_test_started` | none |
| `placement_test_completed` | `questions_answered`, `estimated_level` (rounded difficulty 1–100) |
| `study_session_started` | `session_type` (`normal`, `study_anyway`, `reinforcement`), `available_cards` |
| `kanji_reviewed` | `result` (`again` or `good`), `is_new`, `review_category` (`new`, `due`, or `early`) |
| `study_session_completed` | `duration_seconds`, `cards_reviewed`, `new_cards_learned`, `goal_completed`, `session_type` |
| `study_session_abandoned` | `duration_seconds`, `cards_reviewed`, `session_type` |
| `reinforcement_day_started` | `day_type` (`reinforcement`), `trigger_category` (`average_recall` or `low_recall_fraction`) |
| `free_limit_reached` | none. The last free kanji was learned (the 40th, unless a test gave another number) |
| `paywall_viewed` | `placement` (`settings`, `home`, `free_limit`, `day_one`) |
| `paywall_dismissed` | `placement`. Closed without buying |
| `purchase_started` | `product_id`, `purchase_type` (`lifetime` or `subscription`), `value`, `currency`, `placement` |
| `purchase_completed` | `product_id`, `purchase_type`, `value`, `currency`, `placement` |
| `purchase_cancelled` | `product_id`, `purchase_type`, `placement` |
| `purchase_failed` | `product_id`, `purchase_type`, `error_category` |
| `purchase_restored` | `product_id`, `purchase_type` |
| `daily_goal_changed` | `daily_goal_minutes` |
| `reminder_settings_changed` | `enabled`, `reminder_hour`, `reminder_minute` |

`purchase_type` matches the existing products: `full_curriculum_unlock` and `full_curriculum_unlock_b` are `lifetime`, `full_curriculum_monthly` and `full_curriculum_yearly` are `subscription`.

`error_category` is one of `store_unavailable`, `product_unavailable`, `checkout_failed`, `verification_failed`, `network`, `billing_unavailable`, `store_error`. Raw store messages are not sent.

`starting_level` on `onboarding_completed` is the numeric estimate when the placement test just finished in this process. Otherwise it is `new_user`, `beginner`, `intermediate`, or `expert`.

## 7. Behavior that is easy to misread

- `onboarding_step_viewed` is sent once per step and launch, so someone who closes the app and returns counts again. Count users in a funnel.
- After an import, `starting_method` on `onboarding_completed` is not a separate value. Use `onboarding_import_completed` to find those people.
- `first_lesson_started` is sent each time the first lesson opens by itself, so closing the app and returning counts again. Count users, not events, in a funnel. A first lesson finished from Home's own button sends neither `first_lesson_completed` nor a second start.
- `reminder_prompt_shown` is missing for people whose phone already allows notifications, such as Android 12 and older. Leaving the prompt with the back gesture sends no answer.
- `kanji_reviewed` is sent when the answer can no longer be undone (the sitting ends, the continue prompt opens, or the user leaves). Undo removes that pending event, so the reversed answer is not counted. A later answer is a new event. One card can produce several events if it is answered more than once (Again, then Good).
- `cards_reviewed` on the session events is the unique-card count from the session summary. It can be lower than the number of `kanji_reviewed` events.
- `new_cards_learned` increments when the learn step introduces a new card (`newCard` → `learning`). Mark as Known and the placement test do not increment it.
- `duration_seconds` is this sitting's active time from `DailyReviewClock`, not the day total shown on the summary. Background time is already excluded by that clock.
- Closing the review screen, or system back during an open sitting, sends `study_session_abandoned`. Backgrounding only pauses the clock.
- Declining the continue prompt, or leaving while that prompt is up, sends `study_session_completed`. Choosing to continue does not.
- Killing the process mid-sitting sends nothing for that sitting. Pending reviews that had not been flushed are dropped. A kill while the continue prompt is up can leave `kanji_reviewed` events (the undo window already closed) without `study_session_completed`.
- `review_category` `early` is implemented for a card that is neither new nor due today. Today's queues only contain new and due cards, so production sessions should not emit `early`.
- `reinforcement_day_started` fires when a new daily plan is saved as a reinforcement day, not when an existing plan is read again. Home and the reminder share storage, so they do not double-count.
- `purchase_completed` fires only after a verified `purchased` update newly grants lifetime or subscription access. Opening the paywall, tapping buy, a pending purchase, and a user cancel do not complete a purchase. Cancel is `purchase_cancelled`, not `purchase_failed`.
- `value` is the store's local price in `currency`, before the store's cut and any refund. It is left out when the store has not sent a price yet. `placement` is left out when a purchase finishes later than the checkout that started it, such as after a pending payment.
- Store revenue comes from Firebase's own `in_app_purchase` event, not from `purchase_completed`. Android sends it by itself once the app is linked to Google Play. On iOS the app hands each verified new purchase to `logTransaction`, because Firebase does not see StoreKit 2 purchases. Use `in_app_purchase` for revenue and `purchase_completed` for which paywall sold it. Do not add the two together.
- `paywall_viewed` is sent once per paywall opened. `free_limit` and `day_one` are each shown at most once per install.
- The same store transaction id is stored in SharedPreferences (`analytics_reported_transactions_v1`, last 40 ids) and is not sent again. A `purchased` update followed by a `restored` replay of that id does not also emit `purchase_restored`.
- `purchase_restored` fires when a verified restore newly grants access. Restoring an entitlement the app already has does not emit. Tapping Restore with nothing to restore does not emit.
- A silent store query on launch does not emit purchase events.
- Practice mode (used in tests, not the production study button) emits no study events.
