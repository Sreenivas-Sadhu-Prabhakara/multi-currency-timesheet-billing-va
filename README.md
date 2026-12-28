# Multi-currency timesheet & billing for VA teams

A Philippine VA agency tracks hours per client, bills them in the client's own currency,
records what actually landed from Wise, Payoneer or GCash, and ends up with a peso income
log where **every figure can be traced back to the receipt that produced it**.

Explainer site: **[docs/index.html](docs/index.html)** ·
part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/).

## What it does

- **Tracks hours per client**, with one clock at a time, so two clients can never be billed
  for the same minute. Time worked away from the app is added by hand.
- **Asks about idle time instead of assuming it.** The app sees the last tap or keystroke in
  *its own window* and whether the system put it in the background. It cannot see the rest of
  the computer, so it never deducts anything on its own — it asks, and the deduction stays on
  the record next to the hours.
- **Applies each client's own billing increment** — exact seconds, the minute, six minutes
  (a tenth of an hour), the quarter hour, the half hour or the hour — rounded nearest, up or
  down. Rounding is applied to the grouped line, not to each entry: eight nine-minute entries
  bill as 1.25 h, not as 2 h.
- **Raises multi-currency invoices** in the client's currency, with **the exchange rate used
  stored on every line**, so re-opening the invoice in two years reproduces the same pesos to
  the centavo.
- **Reconciles payouts.** Gross, the provider's fee, the rate off the receipt, and the pesos
  that actually landed. The app matches the payout to the open invoices oldest-first and
  separates the three reasons a figure differs: the fee, the exchange rate, and the spread the
  provider did not state.
- **Shows what each channel really costs** — stated fees plus unstated spread, as a
  percentage, per channel — which is the only honest way to compare Wise against Payoneer.
- **Builds a peso income log** by quarter: gross sales for percentage tax and VAT on the rule
  of each date (billed from 27 April 2024, received before it), beside the money received,
  with the foreign amount, the fee and the exact rate beside every peso figure, exportable
  as CSV.
- **Never fetches a rate, and makes no network calls at all.** A test enforces it.

## Who it's for

VA agency owners and offshore teams in the Philippines who bill international clients by the
hour and currently reconcile hours, FX and e-wallet payouts by hand, across a spreadsheet,
three statements and a calculator.

## Money, exactly

Currency arithmetic is the whole risk in a tool like this, so it is worth being explicit.

| Rule | Why, and where |
| --- | --- |
| Every amount is an **integer count of minor units** plus its currency (`Money`) | `double` cannot represent `0.01`, so a long column of it drifts. `lib/domain/money.dart` |
| **Each currency uses its own ISO 4217 exponent**, never a flat 2 | JPY and KRW have no minor unit; KWD, BHD and OMR have three digits. A hard-coded `* 100` reports a ¥50,000 invoice as ¥500. |
| **Two currencies cannot be added** — `USD 100 + PHP 100` throws | A tool that lets it compile will eventually print the answer on an invoice. |
| An **FX rate is stored as an integer and a scale**, e.g. `562345` / `4`, with its date and where it came from | `56.2345` is then the same number on every machine forever. `lib/domain/fx.dart` |
| A conversion is **one exact rational**, `amount × rate × 10^targetExp / 10^(sourceExp + scale)`, computed in `BigInt` and **rounded half-up exactly once at the end** | Both exponents appear because the minor units at the two ends are different sizes. `BigInt` because the intermediate product overflows the 53-bit integers Dart has on the web. |
| **The rate lives on the line it converted**, not in a lookup | Changing the rate book never changes a document already issued. A test pins this down. |
| An invoice total is **the sum of its rounded lines**, and its peso total is the sum of the per-line conversions | The column a client reads has to add up. Converting the total instead is off by a centavo or two against the lines. |
| A mixed-currency total **demands a rate for every foreign amount** and throws without one | A total that quietly drops a line is worse than no total. |
| Billing is `rate_minor × billable_seconds / 3600`, rounded once | Multiplying a decimal-hours figure by a rate rounds twice, and then the invoice does not equal the sum of its lines. |

## The named rules it works with

The app **records and totals**; it does not file, submit, or advise. Every rate and threshold
below is a field you set in Settings, labelled *check current rules*, because they change by
statute.

| Rule | How this app treats it |
| --- | --- |
| **Gross sales basis from 27 April 2024** — the Ease of Paying Taxes Act (RA 11976, ss. 17, 18 and 24, applied by RR 3-2024) states percentage tax and VAT on *gross sales*: a service counts when billed, not when collected. Sources: [RA 11976 on lawphil.net](https://lawphil.net/statutes/repacts/ra2024/ra_11976_2024.html); [Grant Thornton Philippines on RR 3-2024](https://www.grantthornton.com.ph/alerts-and-publications/technical-alerts/tax-alert/2024/implementation-of-the-amendments-introduced-by-eopt-act-on-vat-and-percentage-tax/); [Forvis Mazars on the transitory rules, 19 June 2024](https://www.forvismazars.com/ph/en/insights/tax-alerts/ease-of-paying-taxes-act/transitory-provisions-of-eopt-act-issuances) — read 22 Dec 2026 | A sent invoice dated from 27 April 2024 counts in **the quarter it is issued**, at its own peso total, paid or not. The date is `grossSalesRuleFrom` in `lib/domain/bir_log.dart`. Money received from that day that no sent invoice explains (an advance, or work not billed yet) is **not counted** and is flagged for you to decide. Money received from that day for an invoice issued before it counts when collected — the VAT changeover; no source read says the same for percentage tax, and the app says so. |
| **Gross receipts basis before 27 April 2024** — the rule until then | Money received before 27 April 2024 counts **when it landed**, as it always did here, whichever invoice it pays, so quarters before the change keep the figures they had. An invoice issued from 27 April 2024 that was partly paid ahead before that day counts only for the part not yet paid. The payout log itself (the cash view) is unchanged. |
| **Section 108(B)(2), NIRC of 1997 (as amended)** — VAT zero-rating of services rendered to a person doing business outside the Philippines, paid in acceptable foreign currency and accounted for under Bangko Sentral ng Pilipinas rules | A per-client switch, **set by the owner, not by the app**. Sales and receipts marked zero-rated are totalled separately per quarter (an invoice keeps the flag it was raised with). The payout channel (including whether it was a BSP-supervised e-wallet such as GCash) is kept on every row. |
| **Section 116, NIRC** — percentage tax on gross sales (gross receipts before 27 April 2024) | Default rate 3.00%, **editable**. The CREATE Act (RA 11534) set it at 1% from 1 July 2020 to 30 June 2023 ([RA 11534 on lawphil.net](https://lawphil.net/statutes/repacts/ra2021/ra_11534_2021.html), read 29 Dec 2026). The app applies the one rate you set to every quarter, and a quarter in that period carries a warning when your rate is not 1%. |
| **RA 10963 (TRAIN)** — the ₱3,000,000 VAT registration threshold (Tax Code s. 109(CC), gross annual sales since RA 11976) and the optional 8% flat rate on gross receipts above ₱250,000 | Threshold, rate and allowance are all **editable fields**. The app shows rolling 12-month gross sales as a percentage of the threshold you entered, and warns inside 20% of it. Reaching the threshold exactly is not passing it (s. 109(CC) exempts sales that do not exceed it). Money received in the window with no sent invoice behind it is shown beside the figure, with the percentage it would make. The 8% figure is still worked on money received; whether that matches your income-tax method is for your accountant. |
| **BIR Forms 1701Q, 1701A, 2551Q, 2550Q** | Named in the app so the owner knows which return the figures feed. The app **does not fill in or submit any of them**, and does not state their deadlines — check the BIR's current filing calendar. |
| **Invoice numbering** — set by the BIR when it approves a taxpayer's own invoices | The app suggests `<year>-<serial>` and lets you type your own series over it. A cancelled invoice keeps its number, marked cancelled, so there is no hole in the series. |

No section number, form number, rate or deadline is asserted anywhere that this README does
not name above.

## Install and run

Flutter 3.44 or newer with Dart 3.12. One runtime dependency.

```sh
git clone https://github.com/Sreenivas-Sadhu-Prabhakara/multi-currency-timesheet-billing-va.git
cd multi-currency-timesheet-billing-va

flutter pub get
flutter run -d chrome            # or any connected device

flutter test                     # 191 tests: money, FX, rounding, reconciliation, UI
flutter analyze
dart format --output=none --set-exit-if-changed .
```

Only the `web` platform folder is in the repository. To build for a phone or a desktop, run
`flutter create --platforms=android,ios,macos,windows,linux .` first — nothing in the app is
platform-specific.

## Where the data is stored

One JSON document on the device, under the key `vatimesheet.workspace.v1`, written through
`shared_preferences`. Nothing else, and nowhere else.

There is no account, no server, no sync and no analytics, and the app makes no network calls
at all. Deleting the app deletes the book. A damaged or truncated document opens as an empty
book rather than stopping the app from starting.

## How the code is laid out

```
lib/
  domain/   pure Dart: every rule, no Flutter imports, unit-tested
  data/     local persistence and the running clock
  ui/       screens and widgets
test/       table-driven unit tests per rule + widget tests of the real screens
docs/       the explainer site published with GitHub Pages
fonts/      the bundled Roboto, so no font is ever downloaded
```

`lib/domain/` holds all the business logic and imports no Flutter, no storage and no plugins,
so it runs and is tested without a device — a test enforces this, and another enforces that
the word `double` never appears in it.

| File | What it owns |
| --- | --- |
| `domain/money.dart` | `Money`, per-currency ISO 4217 exponents, parsing and formatting, exact half-up integer division |
| `domain/fx.dart` | `FxRate` (integer + scale + date + source), exact conversion, the rate book, mixed-currency totals |
| `domain/timesheet.dart` | Billing increments and rounding, durations, the running session, the idle rule |
| `domain/client.dart` | A client's terms: currency, rate, increment, rounding, channel; `chargeFor` |
| `domain/invoice.dart` | Lines derived from stored inputs, totals, per-line peso amounts, numbering, grouping hours into lines |
| `domain/payout.dart` | Gross/fee/rate/landed, variance, allocation oldest-first, settlement and exchange difference, channel cost |
| `domain/bir_log.dart` | Calendar quarters, the owner's tax parameters, the peso income log and its quarterly summaries |
| `domain/export.dart` | CSV (RFC 4180 quoting), the plain-text invoice, the backup JSON |
| `domain/workspace.dart` | The whole immutable document and its storage format |

## Dependencies, and why each one is here

| Dependency | Why |
| --- | --- |
| `flutter` | The SDK. |
| `shared_preferences` | The smallest well-known local store that works on every platform this builds for. The book is a few hundred kilobytes of JSON; a database engine would be more moving parts for no gain. |
| `flutter_lints` | Lint rules, development only. |

**The font is bundled, not downloaded.** Flutter's web engine quietly fetches a fallback font
from `fonts.gstatic.com` for any glyph it cannot draw, which would break the promise that this
app makes no network calls. `fonts/` holds the SDK's own Roboto (with its licence), registered
in `pubspec.yaml`, and a test pins the set of non-ASCII characters the UI is allowed to use —
measured in a real browser, because the em dash, the middle dot and the curly apostrophe each
triggered a download even though the font file declares them.

No state-management, HTTP, date, i18n, PDF, analytics or crash-reporting package. State is one
`ChangeNotifier` behind an `InheritedNotifier`; dates and money formatting are tested functions
in `lib/domain/`; exports go to the clipboard through the SDK's own `Clipboard`. The
`cupertino_icons` package a new Flutter project ships with was removed, because nothing uses it.

## Scope and accuracy — what it does NOT do

- **It is not an activity monitor.** Idle detection watches this app's own window only: the
  last tap or keystroke it saw, and whether the system backgrounded it. **No screenshots, no
  keylogging, no watching other programs.** It therefore cannot tell that forty minutes in a
  client's Google Doc was work — which is why it asks instead of deducting, and why hours
  worked elsewhere are added by hand.
- **It never fetches an exchange rate.** Every rate is one you typed off a receipt or
  statement. That is the point: a rate you can show someone is a rate you can defend. It also
  means a rate is only as current as your last entry.
- **No cloud sync and no backend.** The book lives on one device. Two people cannot keep it at
  once, and there is **no automatic backup** — if the device is lost, wiped or reset, the book
  goes with it. The manual CSV and JSON export is the only backup, and you have to remember to
  take it.
- **It does not send invoices, chase clients, move money, or import statements.** It writes the
  figures as plain text and you send them. There is no Wise, Payoneer or GCash integration, and
  no statement parser: payouts are entered from the receipt.
- **One currency per invoice**, and a payout can only settle an invoice raised in the same
  currency it arrived in. A dollar invoice paid in pesos is two transactions, not one, and
  recording it as one would hide the conversion.
- **It is not an accounting package, a tax filing tool or tax advice.** It does not track
  expenses, withholding tax certificates (BIR Form 2307), payroll, or your own staff's share.
  It is not a BIR-registered invoicing system, fills in no return and submits nothing. Every rate and
  threshold is yours to set and to keep current.
- **The peso figures are only as good as what you enter.** A payout without the landed figure
  typed in is marked `computed` everywhere it appears, including in the export.
- **English-only interface.**

MIT licensed.
