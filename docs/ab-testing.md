# A/B testing

The app reads test values from Firebase Remote Config, which is what Firebase A/B Testing sets. Nothing changes until you create a parameter in the console: without one, or offline, every value has a default in `lib/services/experiments/experiments.dart`.

## What can be tested

| Parameter (string) | Values | Default in the app | Activation event |
| --- | --- | --- | --- |
| `paywall_layout` | `plan_picker` (all plans, one button), `lifetime_hero` (large lifetime card, subscriptions below) | `plan_picker` | `exp_paywall_layout` |
| `day_one_offer` | `true`, `false` | `true` | `exp_day_one_offer` |
| `free_kanji_limit` | a whole number from 10 to 100 | `40` | `exp_free_kanji_limit` |
| `lifetime_price` | `a` (`full_curriculum_unlock`), `b` (`full_curriculum_unlock_b`) | `a` | `exp_lifetime_price` |
| `experiment_round` | a whole number | `0` | not a test, see below |

A value the app does not recognise is ignored.

## Rules the app follows

- **One install keeps one version.** The first time a value is used it is stored on the device, even if the console changes later.
- **Free kanji are fixed when someone taps Get Started.** Everyone who already started keeps 40, so lowering the number never takes kanji away.
- **People who turned off Share usage data are left out.** Nothing is fetched for them and they get the defaults, or the version they already had.
- **The network never holds up the app.** The fetch starts at launch. Get Started waits at most 1.5 seconds for it.

## Running a test

1. Firebase console → **A/B Testing → Create experiment → Remote Config**.
2. Pick the app. Android and iOS are separate experiments.
3. Set the **activation event** from the table, so only people who reached the thing being tested are counted. The event has to exist first: send it once from a test build and it appears in the list.
4. Goal metric: revenue. Add a retention metric as a second one, so a version that earns more but drives people away is visible.
5. Add the parameter, and **type a value for the baseline too** (for example `plan_picker`). If the baseline is left on "in-app default", the app sees no value, sends no activation event, and the baseline group stays empty.
6. Run one test at a time on the same screen.

To check a build, add its Firebase installation ID as a test device in the experiment and look for the `exp_…` event in DebugView.

## Ending a test

Roll out the winner in the console, then raise `experiment_round` by one (start with `1`). Installs forget their stored version at the next launch that reaches the server and pick up the rolled-out one. Without this, people from the losing group keep the losing version. Free limits already given out stay as they are.

Raising the round affects every parameter, so don't do it while another test is running.

## How many people it takes

Rough numbers per version, for 80% power at 95% confidence:

| Change you hope to see | People per version |
| --- | --- |
| Onboarding step from 50% to 60% | 390 |
| Buyers from 2% to 4% | 1,150 |
| Buyers from 2% to 3% | 3,800 |

With fewer installs than that, change one thing, compare the weeks before and after, and treat the result as a hint. Test the big differences first: layout and the day-one offer before small wording changes.

## Testing prices

- **Android:** Play Console has its own price experiments for one-time products. Use those, and leave `lifetime_price` alone.
- **iPhone:** an App Store product has one price for everyone, so a test needs a second product. Create a non-consumable `full_curriculum_unlock_b` at the other price, submit it with a build, then test `lifetime_price`. Both products unlock the same thing and both restore. The app only counts someone in the test when the store returned both prices.
- Judge by revenue per person after refunds, not by the number of sales. A higher price can win with fewer buyers.
- Yearly and monthly prices have no second product, so change those over time instead.
