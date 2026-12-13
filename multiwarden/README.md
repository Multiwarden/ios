# Multiwarden for iOS: maintainer notes

Multiwarden for iOS is a fork of [bitwarden/ios](https://github.com/bitwarden/ios) (the Password
Manager app; Bitwarden's Authenticator app in the same repository is not built). It is the iPhone
counterpart of [Multiwarden for Android](https://github.com/multiwarden/android) and follows the
same rules. This file records exactly where Multiwarden differs from upstream, so that upstream
syncs stay easy.

## Design rule: hooks, not rewrites

All new logic lives in Multiwarden-only files. Upstream files get small, commented hooks that
call into them. Every hook is marked with a `Multiwarden:` comment, so
`git grep -n "Multiwarden:"` lists them all.

CI checks that no hook goes missing (for example in a sync that merged badly):
`multiwarden/hooks.json` records how many `Multiwarden:` markers and references to Multiwarden
code each upstream file has, and `multiwarden/scripts/check-hooks.mjs` fails when a file has
fewer. After adding, moving or removing a hook on purpose, run
`node multiwarden/scripts/check-hooks.mjs --update` and commit `hooks.json`.

### Multiwarden-only files

| File | What it does |
| ---- | ------------ |
| `multiwarden/Multiwarden.xcconfig` | Bundle ID `com.multiwarden.ios`, app group, app name, no development team, and the version. |
| `multiwarden/ios/` | Multiwarden's icons and logos, at the same paths as the Bitwarden files they replace. |
| `multiwarden/branding/` | The Multiwarden artwork and `generate-ios-assets.mjs`, which draws `multiwarden/ios/`. |
| `multiwarden/scripts/apply-branding.py` | Copies `multiwarden/ios/` over Bitwarden's files and recolours the colour sets, Icon Composer icons and PDF illustrations (see [Branding](#branding-and-theme)). |
| `multiwarden/`                    | Version, sync bookkeeping, hook list and scripts. |
| `.github/workflows/multiwarden-*.yml`, `.github/actions/multiwarden-setup/` | The Multiwarden build/test/release and the nightly upstream sync. |
| `.github/README.md`               | The repository front page (GitHub shows it instead of upstream's README). |

### Upstream files with hooks

| File | Hook |
| ---- | ---- |
| `Configs/Common-bwpm.xcconfig` | Includes `multiwarden/Multiwarden.xcconfig` at the end, so every Password Manager target gets Multiwarden's bundle IDs, name and version. |
| `Bitwarden/Application/Support/Info.plist`, `BitwardenAutoFillExtension/Application/Support/Info.plist`, `BitwardenWatchApp/Info.plist` | The app name comes from `BMPW_BUNDLE_DISPLAY_NAME` instead of a fixed "Bitwarden". |
| `Bitwarden/Application/Services/ErrorReporter/ErrorReporterFactory.swift` | Release builds log errors on the device instead of sending them to Bitwarden's Crashlytics. |
| `BitwardenWatchApp/ExtensionDelegate.swift` | Firebase (Bitwarden's Crashlytics project) is not started. |

### Upstream files Multiwarden leaves out

`multiwarden/upstream-removed-paths` lists Bitwarden files that Multiwarden does not carry or
replaces with its own: Bitwarden's AI assistant and MobileBuildMCP configuration, repository
automation (all of its GitHub Actions workflows and their scripts, code owners, labels) and its
issue and pull request templates. The upstream sync excludes them, so removed files stay removed
and Multiwarden's own templates are kept. Bitwarden's composite actions in `.github/actions/`
are kept; the Multiwarden CI uses `macos-runner-tuneup`.

## Branding and theme

iOS cannot layer one asset catalog over another, so unlike Android the branding is written into
Bitwarden's own files. `multiwarden/scripts/apply-branding.py` is the only source of those
edits, and it always writes the same result:

1. It copies every file under `multiwarden/ios/` over the file at the same path: the app icons
   (`AppIcon*.appiconset`, the Icon Composer glyphs in `AppIcon*.icon/Assets/`), the action
   extension's and watch app's icons, and the "multiwarden" logo on the launch, landing and
   registration screens.
2. It recolours every colour set, light and dark: Bitwarden's slate greys become the zinc scale
   and its blues the Multiwarden indigo, the same palette as Android's `ColorScheme.kt`, the
   browser extension and the desktop app. The Icon Composer icons' colours change the same way.
3. It recolours the blues in Bitwarden's PDF illustrations and icons (needs
   `pip install pikepdf`), with the same table the other apps use for their illustrations.

The upstream sync runs it after every merge, and CI runs it with `--check`. After resolving a
conflicted sync by hand, run `python3 multiwarden/scripts/apply-branding.py` and commit.

To change the artwork, edit `multiwarden/branding/generate-ios-assets.mjs` (or
`wordmark-source.svg`, the same logo as the browser extension), run it, then run
`apply-branding.py`.

## Builds and versions

- **Bundle ID** `com.multiwarden.ios` (extensions `com.multiwarden.ios.*`), app group
  `group.com.multiwarden.ios`, so Multiwarden installs next to the official app and never shares
  its data. Sign in again in Multiwarden.
- **Version.** `multiwarden/version.json` holds Bitwarden's version (`bitwarden`) and the
  Multiwarden release number (`release`); Multiwarden's version is `<bitwarden>.<release>`, for
  example `2026.12.0.1`. In the app, `MARKETING_VERSION` (`CFBundleShortVersionString`) is
  **Bitwarden's** version and `CURRENT_PROJECT_VERSION` (the build number) is the release
  number, both set in `multiwarden/Multiwarden.xcconfig`. The app sends
  `CFBundleShortVersionString` to the server as `Bitwarden-Client-Version` and in the
  `User-Agent`, and Bitwarden's servers change behaviour by client version: on Android, sending
  Multiwarden's four-part version broke bitwarden.com logins. CI checks that the two files agree
  and that the built app has Bitwarden's version.
- **No signing yet.** There is no Apple developer account, so `DEVELOPMENT_TEAM` is empty. CI
  builds a simulator app (signed to run locally) and an unsigned device build
  (`multiwarden-<version>-unsigned.ipa`) that sideloading tools such as SideStore and AltStore
  sign themselves. Bitwarden's entitlements (autofill credential provider, associated domains,
  push notifications, iCloud, NFC) need an Apple developer team to work on a device.
- **No Crashlytics.** Firebase stays linked (it is part of upstream's project), but Multiwarden
  never starts it or sends anything to it.

### Building locally

On a Mac with the Xcode version in `.xcode-version`:

```sh
brew install mint
./Scripts/bootstrap.sh            # installs the Mintfile tools and generates the Xcode projects
open Bitwarden.xcworkspace        # scheme Bitwarden
```

To run it on your own iPhone, create `Configs/Local-bwpm.xcconfig` with your team (it is
ignored by git), as described at the end of `Configs/Common-bwpm.xcconfig`:

```
DEVELOPMENT_TEAM = <your team ID>
```

### Releases

Run **Multiwarden CI** on `main` from the Actions tab with "release" ticked. It publishes a
pre-release `v<version>` with `multiwarden-<version>-simulator.zip` and
`multiwarden-<version>-unsigned.ipa`. Bump `release` in `multiwarden/version.json` and
`CURRENT_PROJECT_VERSION` in `multiwarden/Multiwarden.xcconfig` first when Bitwarden's version
has not changed.

## Feature parity

Every Multiwarden feature has a spec page in
[multiwarden/multiwarden](https://github.com/multiwarden/multiwarden/tree/main/spec), shared with
the other apps, and a feature issue there with one sub-issue per platform. Pull requests for a
feature keep the `Feature: <id>` line from the PR template; the release job turns those lines
into a "Multiwarden features" section in the release notes.

## Staying in sync with upstream

Multiwarden follows Bitwarden's **released** Password Manager app (tags `v<version>-bwpm`), not
their `main` branch.

- `multiwarden/upstream-commit` holds the last upstream commit Multiwarden includes, and
  `multiwarden/version.json` its version.
- `.github/workflows/multiwarden-upstream-sync.yml` runs nightly (or on demand from the Actions
  tab, optionally with a specific version). When Bitwarden has released a newer version, it
  merges upstream's changes from that commit to the release tag with
  `multiwarden/scripts/upstream-merge.sh` (a 3-way `git merge-tree`, so a single file that does
  not apply can never drop the whole update), sets the new version, applies the branding, and
  opens a PR on `sync/bitwarden-<version>`. If opening the PR fails, the run fails with the
  reason and the next run merges again and retries; a sync is only skipped while its PR is open.
    - Clean: CI builds and tests the branch. When everything passes, the **Merge sync** job merges
      the PR and starts a release. Nothing to do.
    - `[conflicts]` PR: conflict markers are committed on the branch. Fix them with the hook table
      above as a guide, run `apply-branding.py`, push, and merge. Then start a release by hand.
    - CI fails on a clean PR (a test, the build, the hook or branding check): fix it on the
      branch, then run Multiwarden CI on that branch from the Actions tab to merge it.
- Manual sync, if you prefer:

    ```bash
    git remote add upstream https://github.com/bitwarden/ios.git   # once
    git fetch upstream main tag v2026.12.0-bwpm
    multiwarden/scripts/upstream-merge.sh "$(cat multiwarden/upstream-commit)" v2026.12.0-bwpm
    # resolve the files it lists, then:
    git rev-parse "v2026.12.0-bwpm^{commit}" > multiwarden/upstream-commit
    python3 multiwarden/scripts/apply-branding.py
    ```

### Repository settings the automation needs

- **Settings → Actions → General → Workflow permissions**: "Read and write permissions", and tick
  "Allow GitHub Actions to create and approve pull requests" (the sync opens PRs, Merge sync
  merges them).
- **Settings → Branches**: a rule for `main` that requires the Multiwarden CI checks before
  merging.

## What is next

| Area | Status |
| ---- | ------ |
| Branding, theme, own bundle ID | Done. |
| Autofill (credential provider extension, QuickType bar) | Next: logins from every unlocked account, labelled with the account. |
| Vault screen | Next: "Combined" shows every unlocked vault, labelled. |
| Signed builds | Later, when there is an Apple developer account (probably AltStore PAL in the EU). |
