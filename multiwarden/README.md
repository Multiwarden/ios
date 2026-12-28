# Multiwarden for iOS: maintainer notes

Multiwarden for iOS is a fork of [bitwarden/ios](https://github.com/bitwarden/ios) (the Password
Manager app; Bitwarden's Authenticator app in the same repository is not built). It is the iPhone
counterpart of [Multiwarden for Android](https://github.com/multiwarden/android) and follows the
same rules. This file records exactly where Multiwarden differs from upstream, so that upstream
syncs stay easy.

## How multiple accounts work on iOS

Bitwarden's app already keeps several vaults unlocked: switching accounts does not lock the
account you leave until its own vault timeout passes. It only ever _reads_ the active account's
vault, though. Multiwarden reads the other unlocked vaults too: their encrypted items come from
the local database and are decrypted with that account's own SDK client. Nothing is sent to a
server and no keys are copied between accounts.

iOS runs autofill in a separate process, the AutoFill extension, in which every account starts
locked. An account can take part in it when the extension can unlock it:

- With the vault timeout **Never**, with its never-lock key, the way Bitwarden unlocks the active
  account.
- With **Face ID or Touch ID** turned on, with the same prompt that unlocks the active account
  (`MultiwardenBiometricPrompt`), so the user is asked once. An account the user locked by hand, or
  whose timeout has passed and logs it out, stays locked.
- An account with only a PIN or master password doesn't take part, because every account would
  have to be asked for its own. The active account can still be unlocked that way; the others then
  only take part if they never lock.

What the user sees:

- **AutoFill list** (the Multiwarden sheet with the matching items) and its search: the active
  account's items, then those of the other unlocked accounts, in sections named with the account.
  This holds for passwords, passkeys and verification codes. A new login or passkey has "Save to
  account"; "insert text" uses the active account.
- **QuickType bar** (suggestions above the keyboard): the app registers the logins, passkeys and
  verification codes of every account the extension can unlock. Picking one fills it with the
  account that owns it. If that account never locks, this also works while the active account is
  locked. Otherwise the active account is unlocked first, and Face ID is asked for the item's
  account only if that didn't unlock it too. iOS decides what a suggestion looks like, so it can't name the account.
- **Leave an account out.** Settings → Multiwarden can leave an account out of AutoFill. Its items are
  not in the list or the QuickType bar then, but searching the list still finds them.
- **Last used account first.** On each website, the list starts with the account last used there, to
  fill in or to save (`MultiwardenSaveAccounts`). iOS chooses the order in the QuickType bar.
- The QuickType bar follows another account when it is unlocked, and when the active account's items
  change. A locked account keeps its suggestions, as the active account does in Bitwarden.

Code in the extension acts for the item's own account with `MultiwardenAccountScope` (below), so
the master password prompt, Premium, copying the verification code and organization events are all
that account's. Bitwarden's SDK asks for passkeys from its own code; `MultiwardenPasskeys` answers
in the right account.

Other accounts' vaults are as fresh as their last sync. Bitwarden syncs the active account; while
Combined is on, Multiwarden syncs the others along with it.

### Combined, and acting for another account

**Combined** in the vault's account switcher shows every unlocked account's items, folders,
collections and Sends as one list. Bitwarden's own code makes each account's list;
`MultiwardenCombinedVault` runs it once per account and `MultiwardenListMerger` merges the results.
An organization's item that two accounts can see is listed once, but counts for both in the
numbers behind the item types.

Bitwarden's code asks `StateService` for the active account all over the place.
`MultiwardenAccountScope` answers that question with another account, for the code that runs inside
it: `StateService` returns that account, `EnvironmentService` its servers, and
`AccountTokenProvider` keeps its token refreshes apart. It is a task-local value, so it follows
`async` calls and tasks; screens (`Store`), alert buttons, dismiss actions and `asyncMap`
publishers keep the scope they were made in. Pressing an item in Combined runs Bitwarden's code in
the item's scope, and everything that follows from it (viewing, editing, moving, deleting) stays in
that account. No account is switched.

### Copying and moving items between accounts

"Copy or move to account" in the menu of an item's screen (`MultiwardenTransferFlow`,
`MultiwardenTransfer`) decrypts the item and encrypts it again with the other account's key, so it also
works between servers. Passkeys, attachments and earlier passwords go along; the folder doesn't. The
copy is read back from the server and compared with the original, files included, and removed again
when something differs. A move puts the original in the trash after that, unless it was changed in the
meantime. An organization's item can only be copied, by someone who manages its collection, and an
account whose organization doesn't allow personal items isn't offered.

### The user's own names for accounts

`MultiwardenAccountOptions` has a name for each account, chosen in Settings → Multiwarden. It is stored
on the device only and replaces the email address wherever Multiwarden or the account switcher names an
account. The unlock screen keeps the email address.

Known limits: a client certificate (mTLS) is only sent for the active account, and the "new
item type" check in the lists is the active account's.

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
| `BitwardenShared/Core/Vault/Services/multiwarden/MultiwardenAccountVaults.swift` | Lists the other unlocked accounts, unlocks them in the AutoFill extension, finds which account owns an item and makes the other accounts' QuickType identities. |
| `BitwardenShared/Core/Platform/Services/multiwarden/ClientService+MultiwardenUnlock.swift` | Unlocks an account whose keys are still loaded, by starting over with a new SDK client. |
| `BitwardenShared/Core/Vault/Services/multiwarden/MultiwardenPasskeys.swift` | Lets Bitwarden's SDK sign in with another account's passkey. |
| `BitwardenKit/Core/Platform/multiwarden/MultiwardenBiometricPrompt.swift` | One Face ID prompt for several accounts' keys. |
| `BitwardenKit/Core/Platform/multiwarden/MultiwardenAccountScope.swift` | Acting for another unlocked account without switching (see above). |
| `BitwardenShared/Core/Vault/Services/multiwarden/MultiwardenCombinedVault.swift`, `MultiwardenListMerger.swift`, `MultiwardenAccount.swift` | Combined: which accounts, their lists, merging them, and the label of an account. |
| `BitwardenShared/UI/Vault/Vault/multiwarden/` | What the vault and Send screens call for Combined, the account avatar, the Combined row and the banner on an item's screen. |
| `BitwardenShared/Core/Platform/multiwarden/MultiwardenSettings.swift` | The settings that only exist in Multiwarden: device-wide, in the app group's user defaults so the extensions read them too. |
| `BitwardenShared/Core/Platform/multiwarden/MultiwardenAccountOptions.swift` | The user's own name for each account, and whether AutoFill suggests its items. |
| `BitwardenShared/Core/Platform/multiwarden/MultiwardenSaveAccounts.swift` | The account last used on each website, to save or to fill in, with hashed keys. |
| `BitwardenShared/Core/Vault/Services/multiwarden/MultiwardenTransfer.swift`, `MultiwardenCipherContent.swift`, `BitwardenShared/UI/Vault/Vault/multiwarden/MultiwardenTransferFlow.swift` | Copying and moving items between accounts (see above), and its questions. |
| `BitwardenShared/UI/Autofill/Application/multiwarden/MultiwardenSuggestionURI.swift` | The website of a picked QuickType suggestion. |
| `BitwardenShared/UI/Vault/Vault/multiwarden/MultiwardenSaveAccountPicker.swift`, `BitwardenKit/Core/Platform/multiwarden/MultiwardenAccountChoosing.swift` | "Save to account" in the AutoFill extension. |
| `BitwardenShared/UI/Vault/Vault/multiwarden/MultiwardenItemSort.swift`, `BitwardenShared/Core/Platform/multiwarden/MultiwardenLastUsed.swift` | The order of the vault's items, and when each was last used on this device. |
| `BitwardenShared/UI/Vault/Vault/multiwarden/MultiwardenArchive.swift` | "Hide Premium notices": "Archive" is not offered for items of accounts without Premium. |
| `BitwardenShared/Core/Vault/Services/multiwarden/MultiwardenHealthReport.swift`, `MultiwardenDuplicateGroup.swift`, `MultiwardenHealthVault.swift` | Health: checks the passwords, and finds and merges duplicate logins, across the unlocked accounts. |
| `BitwardenShared/UI/Platform/Settings/multiwarden/` | The Health page in Settings, and the Multiwarden page: the options and About Multiwarden. |
| `BitwardenShared/UI/Platform/Application/multiwarden/MultiwardenStrings.swift` | Multiwarden's own texts (see [Translations](#translations)). |
| `BitwardenResources/Localizations/*.lproj/Multiwarden.strings` | Their translations, generated. |
| `multiwarden/Multiwarden.xcconfig` | Bundle ID `com.multiwarden.ios`, app group, app name, no development team, and the version. |
| `multiwarden/ios/` | Multiwarden's icons and logos, at the same paths as the Bitwarden files they replace. |
| `BitwardenResources/Icons.xcassets/multiwarden24.imageset`, `health24.imageset` | The icons of the Multiwarden and Health rows in Settings, the same drawings as the other apps. |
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
| `BitwardenShared/Core/Platform/Utilities/Constants.swift` | No limit on the number of accounts (upstream: five). |
| `Bitwarden/Application/Services/ErrorReporter/ErrorReporterFactory.swift` | Release builds log errors on the device instead of sending them to Bitwarden's Crashlytics. |
| `BitwardenWatchApp/ExtensionDelegate.swift` | Firebase (Bitwarden's Crashlytics project) is not started. |
| `BitwardenShared/Core/Platform/Services/ServiceContainer.swift` | Creates `MultiwardenAccountVaults.shared` and `MultiwardenCombinedVault.shared` (always on in the extensions), and keeps the QuickType bar up to date with the other accounts. In tests they are `nil` (`ServiceContainerTests.swift` puts that back), so upstream's tests see Bitwarden's behaviour. |
| `BitwardenShared/UI/Vault/Vault/AutofillList/VaultAutofillListProcessor.swift` | The AutoFill list and its search have every unlocked account's items, and picking one acts for its account. A new passkey has "Save to account" above the list; choosing one opens the list again for that account. `VaultAutofillListView.swift` shows the account sections, and the menu. |
| `BitwardenShared/UI/Vault/VaultItem/AddEditItem/` (`AddEditItemProcessor.swift`, `AddEditItemView.swift`, `AddEditItemAction.swift`, `AddEditItemState.swift`), `CipherItemState.swift` | "Save to account" on a new item in the AutoFill extension. |
| `BitwardenShared/UI/Platform/Application/AppProcessor.swift` (`registerExistingPasswordCredential`, `savePasswordCredential`) | A login iOS offers to save is looked for in every unlocked account, and is only saved without asking when one account is unlocked. |
| `BitwardenShared/Core/Vault/Helpers/VaultListDirectors/CombinedMultipleAutofillVaultListDirectorStrategy.swift` | Another account's passkeys in the AutoFill list come from its own vault. |
| `BitwardenShared/Core/Auth/Repositories/AuthRepository.swift`, `BitwardenKit/Core/Platform/Services/KeychainServiceFacade.swift` | In the AutoFill extension, one Face ID prompt unlocks every account that uses it. |
| `BitwardenShared/Core/Autofill/Services/AutofillCredentialService.swift` | QuickType identities include the other accounts' logins, passkeys and verification codes, and not those of an account that is left out. They stay when a locked account becomes active, and follow what is saved in another account. Passkey sign-in answers the SDK for the passkey's account. |
| `BitwardenShared/Core/Billing/Services/BillingService.swift` | "Hide Premium notices": the "Upgrade to Premium" and "Upgraded to Premium" cards are not offered. The card about a problem with an existing subscription still is. |
| `BitwardenShared/UI/Vault/Utilities/CipherMoreOptions.swift`, `BitwardenShared/UI/Vault/VaultItem/CipherItemState.swift`, `BitwardenShared/UI/Vault/Vault/VaultList/VaultListProcessor.swift`, `../VaultGroup/VaultGroupState.swift` | "Hide Premium notices": no "Archive" for items whose account has no Premium, and no archive in the vault while it only leads to an upgrade. Archived items stay reachable. |
| `BitwardenShared/UI/Platform/Settings/Settings/SettingsProcessor.swift` | "Hide Premium notices" hides the Plan row. Opens the Health and Multiwarden pages. |
| `BitwardenShared/UI/Platform/Settings/Settings/SettingsView.swift`, `SettingsAction.swift`, `../SettingsRoute.swift`, `../SettingsCoordinator.swift` | The Health and Multiwarden rows below About, their pages and the items opened from Health. |
| `BitwardenShared/Core/Auth/Repositories/AuthRepository.swift` (`profileItem`), `BitwardenShared/UI/Auth/ProfileSwitcher/` (`ProfileSwitcherItem.swift`, `ProfileSwitcherRow.swift`), `BitwardenShared/UI/Auth/Extensions/Alert+Auth.swift` | The user's own name for an account in the account switcher, and when locking, logging out or removing it. |
| `BitwardenShared/Core/Auth/Repositories/AuthRepository.swift` (`unlockVault`) | An unlock starts over when the account's keys are still loaded. `MockClientService.swift` records it for the tests. |
| `BitwardenShared/UI/Vault/VaultItem/VaultItemManagementMenu/` (`VaultItemManagementMenuView.swift`, `VaultItemManagementMenuAction.swift`), `ViewItem/` (`ViewItemProcessor.swift`, `ViewItemState.swift`, `ViewItemView.swift`), `AddEditItem/AddEditItemProcessor.swift` | "Copy or move to account" in the menu of an item's screen. |
| `BitwardenShared/UI/Vault/Vault/VaultList/` (`VaultListProcessor.swift`, `VaultListView.swift`, `VaultListAction.swift`, `VaultListState.swift`), `../VaultGroup/` (the same four) | The sort button, and the lists and search results in the chosen order. |
| `BitwardenShared/Core/Platform/Services/EventService.swift` | Remembers when an item is opened, copied or filled, for "Recently used". |
| `BitwardenKit/UI/Platform/Application/Utilities/Store.swift`, `Alert/AlertAction.swift`, `BitwardenKit/Core/Platform/Extensions/Publisher+Async.swift`, `BitwardenShared/UI/Vault/VaultItem/VaultItemRoute.swift` | Screens, alert buttons, publishers and dismiss actions keep the account they were made for. A screen acts for the account chosen on it, if it has "Save to account". |
| `BitwardenShared/Core/Platform/Services/StateService.swift`, `EnvironmentService.swift`, `API/AccountTokenProvider.swift` | The active account, its servers and its tokens are those of the account in scope. |
| `BitwardenShared/Core/Vault/Services/SyncService.swift`, `BitwardenShared/UI/Platform/Application/AppProcessor.swift` | Syncing another account doesn't ask the user anything, and an account that is no longer signed in is logged out without touching the active one. |
| `BitwardenShared/UI/Platform/Application/AppProcessor.swift` (`provideCredential`, `provideOTPCredential`, `provideFido2Credential`, `repromptForCredentialIfNecessary`) | A picked QuickType suggestion is filled by the account that owns it. |
| `BitwardenShared/Core/Vault/Services/VaultTimeoutService.swift` | Tells when any account is locked or unlocked. |
| `BitwardenShared/Core/Vault/Repositories/VaultRepository.swift` (`refreshTOTPCodes`) | Codes are made by, and labelled with, the item's own account. |
| `BitwardenShared/UI/Vault/Vault/VaultList/VaultListProcessor.swift`, `VaultListState.swift`, `VaultListItem.swift`, `../VaultGroup/VaultGroupProcessor.swift`, `BitwardenShared/UI/Vault/Utilities/SearchProcessorMediator.swift` | Combined: lists, organizations and search cover every account, an item's actions run in its own account, and something new asks which account it goes into. |
| `BitwardenShared/UI/Vault/Vault/VaultList/VaultListProcessor.swift`, `../VaultGroup/VaultGroupProcessor.swift`, `VaultGroupState.swift`, `BitwardenShared/UI/Vault/Views/VaultListItemRow/VaultListItemRowView.swift` | Premium in Combined: the archive opens when any account has it, and the VoiceOver action to copy a verification code follows the item's own account. |
| `BitwardenShared/UI/Vault/Views/VaultListItemRow/VaultListItemRowView.swift`, `BitwardenShared/UI/Tools/Send/Send/SendList/SendListItemRowView.swift` | The account's avatar on each row in Combined. |
| `BitwardenShared/UI/Tools/Send/Send/SendList/SendListProcessor.swift` | Combined for Sends. |
| `BitwardenShared/UI/Vault/VaultItem/ViewItem/ViewItemView.swift`, `AddEditItem/AddEditItemView.swift`, `BitwardenShared/UI/Tools/Send/SendItem/` (`ViewSendItemView.swift`, `AddEditSendItemView.swift`) | The account at the top of an item opened from Combined. |
| `BitwardenShared/UI/Platform/Settings/Settings/AccountSecurity/AccountSecurityProcessor.swift`, `DeleteAccount/DeleteAccountView.swift`, `DeleteAccount/DeleteAccountProcessor.swift` | "Lock now" locks every account in Combined; "Log out" and "Delete account" ask which one, and the last says which one it deletes, and goes on with the active account afterwards. |
| `BitwardenShared/UI/Platform/Settings/Settings/Vault/VaultSettingsProcessor.swift`, `ExportVault/ExportSettings/ExportSettingsView.swift`, `ExportVault/ExportVaultToFile/ExportVaultView.swift` | "Export vault" asks which account in Combined, and says which one it exports. |
| `BitwardenShared/UI/Vault/Vault/VaultGroup/VaultGroupView.swift`, `VaultGroupAction.swift`, `VaultGroupProcessor.swift` | A folder of one account says which one, and closes when that account is locked. |
| `BitwardenShared/UI/Vault/Views/VaultListItemRow/VaultListItemRowView.swift` | Website icons come from the server of the item's own account. |
| `BitwardenShared/UI/Auth/ProfileSwitcher/` (`ProfileSwitcherAccountsView.swift`, `ProfileSwitcherEffect.swift`, `ProfileSwitcherHandler.swift`, `ProfileSwitcherRow.swift`, `ProfileSwitcherState.swift`, `ProfileSwitcherToolbarView.swift`) | Combined at the top of the vault's account switcher. Every account is always listed in a fixed order. Only the chosen row (an account, or Combined) has a coloured background and a check mark; each account says under its name whether it is locked. While Combined is on, no account is the chosen one, and the button shows the unlocked accounts' avatars. Picking an account ends it. |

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

## Translations

Multiwarden's own texts are in `MultiwardenStrings.swift`, in English, with the browser
extension's keys. Their translations come from
[multiwarden/clients](https://github.com/multiwarden/clients) `multiwarden/locales/`. A key after
`bitwarden:` is one of the extension's own texts, which Bitwarden translates. After
changing a text there or using another one here, run

```sh
node multiwarden/scripts/import-translations.mjs <path to a multiwarden/clients checkout>
```

It checks that the English is the extension's and writes
`BitwardenResources/Localizations/*.lproj/Multiwarden.strings`. There is no English file: with a
second table in `en.lproj`, SwiftGen would rename all of Bitwarden's `Localizations`.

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

## Status

| Area | Status |
| ---- | ------ |
| Branding, theme, own bundle ID | Done. |
| Settings page, Hide Premium notices, About | Done. |
| Autofill (credential provider extension, QuickType bar) | Done: logins, passkeys and verification codes from every account that never locks or uses Face ID, in sections per account. |
| Saving | Done: "Save to account" for a new login or passkey, which starts at the account last used on the website. |
| Vault and Send screens | Done: "Combined" shows every unlocked vault, labelled. |
| Health, sorting, account names, copy or move between accounts | Done. |
| Signed builds | Later, when there is an Apple developer account (probably AltStore PAL in the EU). |
