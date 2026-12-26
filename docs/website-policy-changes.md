# Website policy changes to publish

The app now has a **Settings → Privacy → Share usage data** switch, on by default, that turns off Firebase Analytics and Crashlytics together. The website needs the matching edits below. `docs/legal/privacy.html` in this repo already has them. The Terms of Use do not change.

Publish these when the version with the switch goes live, not before: the text describes a setting older versions do not have. Don't copy the whole file across, because the website's copy also covers the waitlist, Google Fonts and a different contact email.

## `legal/privacy.html` in `5-Minute-Kanji-Site`

### 1. Date under the title. Use the day you publish it.

Find:

```html
Effective December 22, 2026
```

Replace with:

```html
Effective December 26, 2026
```

### 2. Introduction, "The short version"

Find:

```html
We use Google's Firebase Analytics and Firebase Crashlytics to understand how the app is used and to fix crashes. Purchases
```

Replace with:

```html
We use Google's Firebase Analytics and Firebase Crashlytics to understand how the app is used and to fix crashes, and you can turn both off in the app's Settings. Purchases
```

### 3. Section 2, new paragraph at the end

Find:

```html
The app does not use advertising identifiers.</p>
```

Replace with:

```html
The app does not use advertising identifiers.</p>
<p>You can turn this off at any time in the app under Settings → Privacy → Share usage data. The app then stops sending usage events, and the app-instance identifier on your device is reset.</p>
```

### 4. Section 3, first sentence

Find:

```html
<p>If the app crashes or hits a serious error, Firebase Crashlytics sends a report so we can fix it.
```

Replace with:

```html
<p>If the app crashes or hits an error, including one it recovers from, Firebase Crashlytics sends a report so we can fix it.
```

### 5. Section 3, new paragraph at the end

Find:

```html
and a Crashlytics installation identifier.</p>
```

Replace with:

```html
and a Crashlytics installation identifier.</p>
<p>The same Share usage data setting turns crash reports off. Reports that have not been sent yet are deleted.</p>
```

### 6. Section 10

Find:

```html
to perform our contract with you. Google may
```

Replace with:

```html
to perform our contract with you. You can object to analytics and crash reporting at any time by turning off Share usage data in the app's Settings. Google may
```

### 7. Section 11, first bullet

Find:

```html
<li>You can stop all collection by deleting the app.</li>
```

Replace with:

```html
<li>You can stop analytics and crash reports by turning off Share usage data in the app's Settings, or by deleting the app. Turning it off does not delete data already sent, which is removed on the schedule in section 9.</li>
```

## `support/index.html` in `5-Minute-Kanji-Site` (optional)

Find:

```html
Never your name, email or what you study.
```

Replace with:

```html
Never your name, email or what you study. You can turn this off in Settings, under Privacy.
```

## Store forms

- **Google Play → Data safety:** for app interactions, crash logs, diagnostics, device IDs, approximate location and purchase history, answer that users **can choose** whether this data is collected.
- **App Store → App Privacy:** no change. Data a user can opt out of still has to be listed.

## Consent in the EU and UK

The switch is an opt-out, and section 10 of the policy relies on legitimate interest. EU and UK rules on reading identifiers from a device may require asking first (opt-in). Get advice on that before relying on this wording there.
