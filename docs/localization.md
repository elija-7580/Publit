# Localization

English is the source language. The app, departures widget and Live Activity
share `Sources/Shared/Localizable.xcstrings`. Supported languages: English,
German, French, Italian, Spanish, European Portuguese (`pt-PT`), Dutch, Polish,
Ukrainian, Romanian, Czech, Swedish, Greek, Hungarian, Turkish, Croatian (`hr`),
Slovenian (`sl`), Bulgarian (`bg`), Simplified Chinese (`zh-Hans`), Traditional Chinese
(`zh-Hant`), Japanese (`ja`), Korean (`ko`), Arabic (`ar`) and Thai (`th`). Croatian, Slovenian and Bulgarian came in Build 165
(Dec 2026, for the campaign in Slovenia, Croatia and Bulgaria): every string, including Siri
phrases, permission texts and the Android-only strings, is a machine draft (`needs_review`).
The App Store has no Bulgarian storefront language; the app itself shows Bulgarian on
devices set to it. Siri does not support these three languages, so their Siri phrases are
only there to keep the catalogs complete.

Chinese, Japanese, Korean, Arabic and Thai came in Build 182 (Dec 2026, for travellers from
Asia and the Arab world visiting Europe), also as machine drafts (`needs_review`) in every
catalog, the Android-only strings, the Android widget and Wallet resources
(`values-b+zh+Hans`, `values-b+zh+Hant`, `values-ja`, `values-ko`, `values-ar`, `values-th`)
and the Wear OS app. Arabic is right to left: SwiftUI and Compose mirror the layout on their
own (`supportsRtl` is on), so new screens must use leading/trailing, not left/right. Android
picks the Chinese file through `L10n.languageTags` (script Hant or Taiwan, Hong Kong, Macau →
`zh-Hant`, otherwise `zh-Hans`). Siri supports all six, so their phrases are real ones.

On 22 Dec 2026 every text in these six languages was reviewed a second time, one language at a
time, against the Microsoft localization style guides (learn.microsoft.com/globalization/reference/microsoft-style-guides)
and the usage in the code: about 2,250 corrections. It was a machine review, so the state stays
`needs_review`. The agreed terms are in `tools/l10n/glossary.json`; use them for new strings.
English words with several senses need a look at the code first: "Change" (edit button, not a
transfer), "Steps" (route steps, not stairs), "Second"/"Third" (order, not travel class),
"Connection" (route, not network), "Muted" (map style, not sound), "Live" (real time).

Siri invocation phrases are in `Sources/App/AppShortcuts.xcstrings`.
Privacy permission descriptions are in `Sources/App/InfoPlist.xcstrings`.
Preserve `${applicationName}` and `${stop}` exactly in invocation phrases.

Translations marked `needs_review` are machine-translated drafts. German UI
copy and essential transport terminology across the languages were edited.
Native-speaker review is still required before a public release. Do not mark
all drafts as reviewed merely because they compile.

Integer plurals for changes, stops and spoken delay descriptions are explicit,
including one/few/many/other in Polish, Ukrainian and Czech, and one/few/other
in Romanian and Croatian, one/two/few/other in Slovenian and one/other in
Bulgarian, zero/one/two/few/many/other in Arabic and a single form in Chinese, Japanese,
Korean and Thai. Romanian and Croatian have no CLDR `many` category.

`LocalizationTests` checks language coverage, placeholder preservation and
plural variants. UI test F08 captures German Plan, Settings, Nearby and Saved
screens. These tests do not replace native-speaker review or on-device checks
with accessibility text sizes.

English keys in model code go through `L10n`; SwiftUI literals are localized
by the shared catalog. Dynamic route/stop names must stay verbatim.

New strings: put the English text and the 23 translations in a JSON file and add them with
`python3 tools/l10n/add_strings.py Sources/Shared/Localizable.xcstrings strings.json`. The script checks the
languages and the placeholders and stores translations as `needs_review` (drafts, see above).
