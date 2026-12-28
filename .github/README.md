<p align="center"><img src="../multiwarden/branding/logo512.png" width="112" alt="Multiwarden"></p>

<h1 align="center">Multiwarden for iOS</h1>

<p align="center">
  All your vaults, working as one.
</p>

<p align="center">
  <a href="https://github.com/multiwarden/ios/actions/workflows/multiwarden-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/multiwarden/ios/multiwarden-ci.yml?style=flat-square&label=build&color=5e5feb" alt="Build status"></a>
  <img src="https://img.shields.io/badge/license-GPL--3.0-5e5feb?style=flat-square" alt="GPL-3.0">
  <img src="https://img.shields.io/badge/status-experimental-473ecf?style=flat-square" alt="Experimental">
</p>

<p align="center">
  <a href="https://multiwarden.com">Website</a> ·
  <a href="https://github.com/multiwarden/ios/releases">Releases</a> ·
  <a href="https://github.com/multiwarden/android">Android app</a> ·
  <a href="https://github.com/multiwarden/clients">Browser extension and desktop app</a> ·
  <a href="../multiwarden/README.md">Maintainer notes</a>
</p>

---

## Overview

The official Bitwarden app lets you sign in to several accounts, but only the _active_ account
takes part in autofill, saving and passkeys. To use a login from another account you first have to
switch to it.

Multiwarden for iOS is an unofficial fork of the Bitwarden iOS app in which every unlocked account
takes part. It is the iPhone counterpart of
[Multiwarden for Android](https://github.com/multiwarden/android) and the
[Multiwarden browser extension and desktop app](https://github.com/multiwarden/clients), and stays
close to upstream in the same way: new behaviour lives in separate files, and upstream code only
receives small, marked hooks.

> [!NOTE]
> Multiwarden is experimental. It is not audited and not supported by Bitwarden. There is no
> App Store or TestFlight version yet, only unsigned test builds.

## What changes

| Area              | Upstream Bitwarden                 | Multiwarden                                                                                                    |
| ----------------- | ---------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| **AutoFill list** | Active account only                | Matching logins, passkeys and verification codes from every account AutoFill can unlock, a section per account |
| **QuickType bar** | Active account only                | Suggestions from those same accounts; iOS doesn't let them name the account                                    |
| **Saving**        | Active account                     | Asks which account a new login or passkey goes to, pre-set to the one last used on that website                |
| **Vault view**    | One account at a time              | Optional **Combined** view: all vaults and Sends in one list, each item marked with its account                |
| **Health**        | Not in the app                     | Exposed, weak and reused passwords of every unlocked account, and merging duplicate logins                     |
| **Copy or move**  | Not between accounts               | Copies or moves an item to another account, with its passkeys and attachments, even between servers            |
| **Accounts**      | Up to five, shown by email address | No limit, with your own name for each; any of them can be left out of AutoFill                                 |
| **App**           | Bitwarden                          | Own bundle ID, name, icon and indigo theme, so it installs next to the official app                            |
| **Crash reports** | Sent to Bitwarden's Crashlytics    | Never sent; errors are only logged on the device                                                               |

iOS runs AutoFill in a separate process where every account starts locked. An account takes part
when it uses **Face ID or Touch ID**, which is asked once for all of them, or has the vault timeout
**Never**. An account with only a PIN or master password doesn't, unless it is the active one.

Also included: sorting the vault list and a **Settings → Multiwarden** page. The
[feature parity table](https://github.com/multiwarden/multiwarden/blob/main/spec/parity.md)
lists what works on which platform and since which version.

## Install

There is no signed build yet, because Multiwarden does not have an Apple developer account.
Every [CI run](https://github.com/multiwarden/ios/actions/workflows/multiwarden-ci.yml) and
[release](https://github.com/multiwarden/ios/releases) has:

- `multiwarden-<version>-simulator.zip`: the app for the iOS Simulator. Unzip it and run
  `xcrun simctl install booted Bitwarden.app`.
- `multiwarden-<version>-unsigned.ipa`: an unsigned build for iPhone, for sideloading tools that
  sign apps themselves, such as [SideStore](https://sidestore.io) or
  [AltStore](https://altstore.io). Features that need Apple-granted entitlements (autofill,
  push notifications, iCloud) may not work with a free Apple ID.

Or build it yourself in Xcode, see the [maintainer notes](../multiwarden/README.md).

## How it is built

```
bitwarden/ios  ──nightly sync──▶  multiwarden/ios  ──CI──▶  tested simulator app and unsigned IPA
                                     │
                                     ├─ multiwarden-only files   (all new logic, branding)
                                     └─ "Multiwarden:" hooks     (small, marked edits upstream)
```

- **Hooks, not rewrites.** `git grep -n "Multiwarden:"` lists every place upstream code is touched.
- **Upstream sync.** A nightly workflow applies each new Bitwarden release with a 3-way merge and
  opens a PR.
- **Branding from one script.** `multiwarden/scripts/apply-branding.py` writes the icons, logos and
  theme colours into Bitwarden's asset catalogs, and CI checks that nothing is missing.

## Repositories

| Repository                                                            | Contents                                     |
| --------------------------------------------------------------------- | -------------------------------------------- |
| [multiwarden/clients](https://github.com/multiwarden/clients)         | The browser extension and the desktop app    |
| [multiwarden/android](https://github.com/multiwarden/android)         | The Android app                              |
| [multiwarden/ios](https://github.com/multiwarden/ios)                 | The iOS app (this repository)                |
| [multiwarden/multiwarden](https://github.com/multiwarden/multiwarden) | The website, brand material and feature spec |

## License and trademarks

Multiwarden is licensed under the GNU GPL v3, like the upstream code it is based on.

Multiwarden is **not affiliated with, endorsed by, or supported by Bitwarden, Inc.** "Bitwarden"
is a registered trademark of Bitwarden Inc., used here only to describe compatibility. Please
report Multiwarden issues [here](https://github.com/multiwarden/ios/issues), not to Bitwarden.
