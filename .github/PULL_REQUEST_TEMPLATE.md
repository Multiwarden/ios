## What this changes

<!-- What does this pull request do, and why? Link the issue it fixes, e.g. "Fixes #12". -->

<!-- Multiwarden: for a feature from https://github.com/multiwarden/multiwarden/tree/main/spec/features,
     keep this line (one per feature) so the release notes link to its spec page. -->

Feature: <!-- spec ID, for example save-account-picker; delete the line if none -->

## How it was tested

<!-- Devices or simulators and iOS versions, and the steps you followed. -->

## Screenshots

<!-- For visible changes. Delete this section if there are none. -->

## Checklist

- [ ] New logic is in Multiwarden-only files; upstream files only have marked `Multiwarden:` hooks
- [ ] `multiwarden/hooks.json` is updated if hooks were added, moved or removed
- [ ] SwiftLint and the unit tests pass
- [ ] `multiwarden/scripts/apply-branding.py --check` passes
- [ ] No vault data, keys or personal data are logged
