# Contributing to Krites

Thanks for your interest. Bug reports, fixes and focused improvements are welcome. For larger
changes, please open an issue first so we can agree on the approach.

## Setup

Requirements: macOS 26, Xcode (for `swiftc` and `actool`), Node.js 24.

```bash
git clone https://github.com/krites-mac/Krites.git
cd Krites
npm ci
```

- `npm start` — runs the engine alone on `http://localhost:4848`, data in the project folder,
  keys from `.env` (copy `.env.example`). Development only: no token is required in this mode.
- `npm run app` — builds `dist/Krites.app`; `npm run app:install` also copies it to
  `/Applications`.

macOS asks again for Keychain access after each rebuild (there is no Apple Developer Team ID).
This is expected.

## Checks before a pull request

```bash
npm run typecheck    # must report 0 errors
npm run test:chaos   # required if you touched src/ (takes about 2 minutes, all scenarios must pass)
npm run app          # required if you touched macos/; no new compiler warnings
```

CI runs the same checks on every pull request, plus a secret scan.

For interface changes, include before/after screenshots in light and dark mode.

## Testing without real keys

- **Never use real API keys or your Claude subscription in tests**, and never commit them.
  `.env`, `selection.json`, `health.json`, databases and logs are ignored by git.
- The chaos suite (`tests/chaos/`) runs against a mock OpenAI-compatible provider
  (`tests/chaos/mock-provider.mjs`). Point the app or the engine at it with `COUNCIL_MODELS=<config>`
  and use a temporary `COUNCIL_DATA` folder so your own data is never touched.
- Every engine fix or feature should come with a chaos scenario that would have caught the problem.
  Try actively to break what you changed: slow, failing, empty or malformed provider responses,
  cancellation, hostile input.

## Conventions

- **Commits**: small, one topic each, [Conventional Commits](https://www.conventionalcommits.org/)
  in English (`feat(app): …`, `fix(engine): …`, `ci: …`).
- **Interface text** is written in Italian in the code and translated in the String Catalog
  `macos/l10n/Localizable.xcstrings` (source language Italian: the key is the Italian text).
  Every new user-facing string needs a translation in every language of the catalog; see
  [Adding a language](#adding-a-language) for the workflow.
- **Swift UI** stays fully native (AppKit/SwiftUI, no web views). Use the color tokens in
  `Brand.swift`, never hard-coded colors.
- **Engine** (`src/`): TypeScript run directly by Node 24, no runtime npm dependencies. Keep the
  HTTP/SSE fields used by the app stable (`CouncilStore.swift` depends on them).
- Do not log or display secrets; route new error messages through the existing redaction.

## Adding a language

All languages ship inside the app. The String Catalog `macos/l10n/Localizable.xcstrings` is the only
source of translations: its source language is Italian (`"sourceLanguage" : "it"`), the keys are the
Italian text, and English is a translation like the others. `scripts/build-app.sh` compiles it with
`xcrun xcstringstool compile` (Xcode 15 or later) into one `.lproj` per language and lists them in
`CFBundleLocalizations`.

One pull request per language:

1. Create `macos/l10n/<lang>.lproj/Localizable.strings` (`<lang>` is an Apple language ID such as
   `it`, `pt-BR`, `zh-Hans`) with the same keys as the catalog, translating each value. You can start
   from the English values, e.g. `xcrun xcstringstool compile macos/l10n/Localizable.xcstrings -o /tmp/l10n -l en`
   writes `/tmp/l10n/en.lproj/Localizable.strings` to copy. Use the terms in `scripts/l10n/glossary.json`
   (add a column for your language), keep every placeholder (`%@`, `%d`, `%1$@`…), Markdown and `\n`,
   and use Apple's own macOS terminology for your language.
2. Merge it into the catalog: `node scripts/l10n/strings-to-xcstrings.mjs`. The script is re-runnable,
   keeps existing translations and deletes the merged `.strings` (`--keep` leaves it; `--check` only
   reports what is missing). Editing the catalog in Xcode works too.
3. Add the language to `AppLanguage` in `macos/Preferences.swift` (its own name, e.g. `"Deutsch"`), so it
   appears in Settings ▸ General.
4. Check short labels: `node scripts/l10n/check-lengths.mjs <lang>` lists buttons, pills and menu items
   more than 40% longer than English; shorten them.
5. Run `tests/swift/run.sh`: it fails if a language misses a key or a placeholder differs from the
   Italian source. Then `npm run app` and include screenshots of the composer and Settings in your language.

New strings added in Swift code go into the catalog the same way: add them to
`macos/l10n/en.lproj/Localizable.strings` (or any language) and run the script, then translate them for
every language before `tests/swift/run.sh` passes.

## Reporting security issues

See [SECURITY.md](SECURITY.md). Please do not open public issues for vulnerabilities.

## License

By contributing, you agree that your contributions are licensed under the project's [license](LICENSE) (FSL-1.1-ALv2),
and you grant the maintainer a perpetual, irrevocable, worldwide right to use, modify, sublicense and relicense them,
including in commercial versions of Krites. You confirm that you wrote the contribution or have the right to submit it.
