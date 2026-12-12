# Localization

Mochi's UI strings are being migrated into a Swift String Catalog,
`Sources/Mochi/Resources/Localizable.xcstrings`. English is the source
language, and each English string is its own catalog key.

## Pattern (how to localize a string)

Wrap the user-facing string at its definition site:

```swift
String(localized: "Screen Recording", bundle: .module)
```

`bundle: .module` matters: SwiftPM compiles the catalog into the
`Mochi_Mochi.bundle` resource bundle (in development builds and, via
`scripts/bundle.sh`, inside `Mochi.app/Contents/Resources`). With the default
bundle the catalog is not found outside the app.

Then add an entry for the string to the catalog. New keys normally appear
automatically when the catalog is opened/built in Xcode; if you edit the
`.xcstrings` JSON by hand, copy an existing entry and change the key and the
English `value`.

## Current coverage

- The Welcome Tour's permission titles and reasons
  (`OnboardingPermission.title` / `.reason` in
  `Sources/Mochi/Model/OnboardingModel.swift`).

Everything else is still hardcoded English and should be migrated the same
way, surface by surface (menu bar items are a natural next step).

## Translating

Open `Localizable.xcstrings` in Xcode and add a localization per language, or
edit the JSON: add the language under the entry's `localizations` with a
translated `value`. Keep keys (the English source strings) unchanged.

Notes:

- Interpolation/plurals are not used yet. Prefer keeping strings whole; when a
  string needs variables, use `String(localized:bundle:)` formatting with
  placeholders once the surface is migrated.
- Info.plist usage descriptions (`NSMicrophoneUsageDescription`, …) are
  localized separately by macOS and are not in this catalog.
- `scripts/bundle.sh` copies SwiftPM's compiled `Mochi_Mochi.bundle` into the
  app. If a build is produced another way, shipping that bundle (or compiling
  the catalog with `xcstringstool compile`) is required for translations to
  appear; without it users see the English keys, which is always safe.
