# apple-translation-mcp

A local MCP server, written in Swift, that exposes Apple's [Translation](https://developer.apple.com/documentation/translation) framework to Claude. It ships as a Claude extension.

Translation runs on the Mac. The server reads no file, opens no network connection of its own and changes nothing. Each of its 4 tools is a permission switch in Claude. Apple may collect the bundle identifier and the language pair of a translation, never the text.

Not affiliated with or endorsed by Apple Inc.

## Tools

| Tool | Apple interface | What it does |
|---|---|---|
| `translation_list_languages` | `LanguageAvailability(preferredStrategy:).supportedLanguages` | Lists the supported languages, 50 to a page, with their English names, identifiers, language code, script and region. |
| `translation_get_language_status` | `LanguageAvailability.status(from:to:)` | Says whether a pairing is installed, supported (downloadable) or unsupported. |
| `translation_get_language_status_for_text` | `LanguageAvailability.status(for:to:)` | Identifies the language of a sample text (20 characters or more advised) and gives the status of translating it. |
| `translation_translate` | `TranslationSession(installedSource:target:preferredStrategy:)`, `translate(batch:)`, `translate(_:)` | Translates a batch of plain or attributed texts in one installed source language. |

All four tools only read. Every result names a language beside its identifier, in English, and the object of a status or translation call is its language pair, of a listing the languages it shows.

`preferredStrategy` is `highFidelity` or `lowLatency`. Omitted, the framework's own default applies and the result reports it. `highFidelity` uses the Apple Intelligence models when the Mac has them and otherwise falls back to `lowLatency`; no response property says which ran.

A batch holds up to 20 items, 2,000 characters an item, 6,000 characters and 150 attributed runs in all. Each item has a unique `clientIdentifier` and either `sourceText` or `attributedSourceText`, an array of runs with `text`, `skipsTranslation`, `link` and `audioTimeRange` (`start` and `duration` in seconds, as Speech reports them, so a transcript's runs can become translated captions). Results come back in request order. After 120 seconds a batch returns the items that finished and names the `clientIdentifier`s that did not.

## Known limits

- **No language download.** Translation asks the person for a download only through a SwiftUI `translationTask` session, which a server without a window cannot have. A session made here has `canRequestDownloads` false and throws `notInstalled`. Languages are installed in System Settings > General > Language & Region > Translation Languages.
- **Attributed text goes one item at a time.** `translate(batch:)` returns `attributedTargetText` as nil, whatever the request held (measured on macOS 27.3), so attributed items use `translate(_:)`. With `lowLatency` the result is one run of text without any attribute (link, `skipsTranslation` or `audioTimeRange`), as measured on macOS 27.3; `highFidelity` keeps them.
- **The source language is always named.** The initializer without a window requires it, and `status(for:to:)` detects a language without returning it.
- **A language is never paired with itself**, a regional variant included.
- **The texts of a batch are not checked against the source language.** Translation returned a translation of German text declared as Spanish; check the language first with `translation_get_language_status_for_text`.
- **Run against the packed server, signed with a Developer ID and sandboxed, with invented sentences:** `initialize`, `tools/list`, a refused argument, `translation_get_language_status` for English to Spanish and one `translation_translate` of Spanish to English in a single plain item, which succeeded and left a log line with the pair and no text.
- **Not run on the packed server:** `translation_list_languages`, `translation_get_language_status_for_text`, attributed items, `lowLatency`, a batch of several items, a batch that runs the full 120 seconds, and results larger than the result limit; the last two were tested only against doubles.

## Install

Requires macOS 27.3 or later and Swift 6. Releases carry the source only. Run `./scripts/pack.sh`, which builds for Apple silicon, signs with `MCPB_SIGN_IDENTITY` (ad hoc when unset), checks the sandbox and the tools, copies the drawing in `Resources/icon.png` into the package and writes `dist/apple-translation-mcp.mcpb`; open it with Claude. With an ad-hoc signature macOS ties any permission to the binary's hash, so sign with your own certificate to keep them across rebuilds. The icon in `Resources/icon.icon` is drawn for this server with Icon Composer, and `Resources/icon.png` is its render.

## What it can reach

The server runs in the App Sandbox with the entitlement `com.apple.security.app-sandbox` and one read-write exception, `~/Library/Logs/codes.eneko.mcp/`, for its log. It reads no file, has no network entitlement and asks macOS for no permission.

## Log

Every call is logged to `~/Library/Logs/codes.eneko.mcp/apple-translation-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the server and its version, the tool, its effect, the kind of object, the language pair of the call (source and target with their English names) or the languages a listing showed, how many there were, the outcome, the kind of error and the duration. It never holds a text to translate, a translation or the text of an error.

## Development

```bash
swift build
swift test
```

Tests run against an in-memory double of the store, with invented sentences.

## Licence

MIT.
