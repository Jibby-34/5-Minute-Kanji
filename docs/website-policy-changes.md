# Website policy changes to publish

The app now has a **Settings → Privacy → Share usage data** switch, on by default, that turns off Firebase Analytics and Crashlytics together. The website needs the matching edits below. `docs/legal/privacy.html` in this repo already has them. A second round of edits, further down, also changes the Terms of Use.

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

## Second round: yearly plan, setup questions and A/B tests

Publish these **before or together with** the version that has the yearly plan, the setup questions and Remote Config. If the edits above are not published yet, make those first. Use the publishing day as the date on both pages.

The texts to find come from the copies in this repo. If the website words a line differently, keep its wording and add the new part.

**`legal/privacy.html`**

### 1. Section 1, second bullet

Find:

```html
  <li>Your settings: daily goal, reminder time, start of day, placement test results and similar preferences.</li>
```

Replace with:

```html
  <li>Your settings: daily goal, reminder time, start of day, placement test results and similar preferences.</li>
  <li>Your answers during setup: why you are learning kanji and what got in the way before. The option you pick is also sent as a usage event, as described in section 2.</li>
  <li>Which version of a screen or offer this install was given, if we are comparing two.</li>
```

### 2. Section 2, end of the first paragraph

Find:

```html
opening the purchase screen, and whether a purchase started, completed, failed or was restored.</p>
```

Replace with:

```html
which options you pick during setup, opening or closing the purchase screen, and whether a purchase started, completed, was cancelled, failed or was restored, with the product and its price.</p>
<p>We sometimes compare two versions of a screen, an offer or a price using Google Firebase Remote Config and Firebase A/B Testing. When the app starts it asks Google which version to show, using a Firebase installation identifier, and sends a usage event saying which version was used. Versions are assigned at random, not based on who you are.</p>
```

### 3. Section 2, last paragraph

Find:

```html
The app then stops sending usage events, and the app-instance identifier on your device is reset.</p>
```

Replace with:

```html
The app then stops sending usage events and stops asking which version to show, and the app-instance identifier on your device is reset.</p>
```

### 4. Section 8, new row under Firebase Analytics

Find:

```html
<td>Understand and improve the app</td></tr>
```

Replace with:

```html
<td>Understand and improve the app</td></tr>
  <tr><td>Google (Firebase Remote Config and A/B Testing)</td><td>A Firebase installation identifier and basic app and device details</td><td>Compare versions of a screen, offer or price</td></tr>
```

**`legal/terms.html`**

### 1. Section 2, first paragraph

Find:

```html
You can learn the first 40 kanji in the app's curriculum for free.
```

Replace with:

```html
You can learn a limited number of kanji in the app's curriculum for free. The app shows you the number when you start.
```

### 2. Section 2, second bullet

Find:

```html
  <li><strong>Monthly subscription:</strong> an auto-renewing subscription that unlocks the full curriculum while it is active.</li>
```

Replace with:

```html
  <li><strong>Monthly or yearly subscription:</strong> an auto-renewing subscription that unlocks the full curriculum while it is active.</li>
```

### 3. Section 3, first bullet

Find:

```html
The monthly subscription renews automatically each month at the then-current price unless
```

Replace with:

```html
The subscription renews automatically each month or year, depending on the plan you chose, at the then-current price unless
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
- **Purchase history** now includes the price and cancelled purchases. It is the same category in both forms.
- **App Store → App Privacy:** no change. Data a user can opt out of still has to be listed.

## Consent in the EU and UK

The switch is an opt-out, and section 10 of the policy relies on legitimate interest. EU and UK rules on reading identifiers from a device may require asking first (opt-in). Get advice on that before relying on this wording there.
