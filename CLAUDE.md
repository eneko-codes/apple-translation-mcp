# CLAUDE.md

## Data rule

The server handles only the text a caller sends it, on this Mac. Tests run against `FakeTranslationStore` with invented sentences. Never put a real document, message or note into a test or a probe.

## What this is

A local MCP server (Swift 6, stdio transport) that exposes Apple's Translation framework: `LanguageAvailability`, `TranslationSession` and `TranslationError`. No file access, no network entitlement, no third-party dependency.

## Native surface

- Used: `LanguageAvailability` (`supportedLanguages`, `preferredStrategy`, `status(from:to:)`, `status(for:to:)`), `TranslationSession` (`init(installedSource:target:)` and `init(installedSource:target:preferredStrategy:)`, `translate(batch:)`, `translate(_: AttributedString)`, `preferredStrategy`), `TranslationSession.Request` and `Response`, `AttributeScopes.TranslationAttributes.skipsTranslation`, `AttributedString.link` and Speech's `TimeRangeAttribute`, `TranslationError`.
- Not exposed: `prepareTranslation()`, `isReady` and `canRequestDownloads` (a session without a window cannot download; translating throws `notInstalled`), `cancel()`, `translations(from:)`, the SwiftUI `translationTask` modifiers, and `TranslationSession.Configuration`.
- There is no `translation_status`: the framework has no global status, only status per pairing and strategy.

## Findings that shape the code

- `translate(batch:)` returns `attributedTargetText` nil even for attributed requests; `translate(_ AttributedString)` returns it. `SystemTranslationStore.translate` therefore batches plain items and translates attributed ones singly.
- `lowLatency` returns attributed text as one run with no attribute at all (link, `skipsTranslation` and `audioTimeRange` are gone); `highFidelity` keeps them. Checked on macOS 27.3 with invented sentences.
- Omitting `preferredStrategy` uses the initializers without it; the default is `highFidelity` on the measured machine and the result reports what the session says.
- Language identifiers go through `Locale.Language(identifier:)`, which accepts almost anything; `Arguments.language` refuses what has no language code.

## Commands

```bash
swift build
swift test
./scripts/pack.sh
```

## Architecture

**Names.** `Format.languageName` gives a language's English name from the identifier as given (the minimal identifier in language rows). The object of a status or translation call is the language pair (`Format.pair`, `TranslationTools.declaredObjects`), never a text, and a failure keeps it; the objects of a listing are the languages it shows.

**Apple silicon only.** `scripts/pack.sh` builds arm64 alone and fails otherwise.

**Bounds** are constants in `Configuration`; schemas interpolate them. `translation_translate` has its own budget (`translationBudget`) inside the call limit (`timeout`): at the budget it returns what the `TranslationCollector` holds, with `Notice.partial` and the missing `clientIdentifier`s.

**Version.** `extension/manifest.json`, `TranslationMCPServer.version` in `Server.swift` and `CFBundleShortVersionString` in `Resources/Info.plist` agree; `CatalogueTests` checks them. The text the model reads is code: update descriptions, manifest `tools` and `long_description` and `README.md` with the behaviour.

## Diagnostics

Logs go to stderr through `Diagnostics`. stdout is the JSON-RPC stream: never `print`. Log a fixed event, the tool name, the error's kind and a duration; never an argument, a result or a description.
