# SongBrief version policy

The source candidate uses **CalVer**, beginning with `27.101.1` for the cut dated
2027-01-01 JST. It was accepted for internal TestFlight as build 2701011400. The current source candidate is 27.102.1 (2027-01-02 JST; not yet uploaded). The current
public App Store version remains `1.2.12`; the last accepted pre-CalVer internal
TestFlight version was `1.2.15` (distribution build `2701011133`).

## Marketing version (the release name)

`YY.<month*100+day>.N`, written as three integers without leading zeroes.
For example:

| Candidate cut (JST) | Marketing version |
| --- | --- |
| 2027-01-01, first | `27.101.1` |
| 2027-01-01, second | `27.101.2` |
| 2027-01-05, first | `27.105.1` |
| 2027-11-05, first | `27.1105.1` |
| 2028-01-01, first | `28.101.1` |

The sequence `N` starts at 1 on a new date and increases for a new candidate
on the same date. Date means the candidate cut in JST (UTC+9), not the CI
machine's clock, TestFlight acceptance, review completion, or public release
date. Freeze the marketing version in `pubspec.yaml` when cutting the candidate.
Rebuilding the same candidate for a later upload retains its marketing version;
a new candidate cut receives a new marketing version. Do not regenerate the
version just because publication is delayed. Compare version parts numerically,
not lexicographically. The migration from `1.2.15` to `27.101.1` increases the
marketing version. Dates are validated (including leap years).

Apple requires three dot-separated integers in `CFBundleShortVersionString`,
which must match the App Store Connect version record. This CalVer satisfies
that shape; no prerelease suffix or leading zero is used. The app and widget
inherit the same Flutter build name; Xcode project version settings reference
`FLUTTER_BUILD_NAME`/`FLUTTER_BUILD_NUMBER`. The signed IPA's actual main-app
and extension Info.plist are checked before upload rather than assuming the
build arguments were propagated.

## Build numbers (independent of marketing date)

The `+25` in `27.101.1+25` is the incremented **source/local** Flutter build
suffix (previous `+24`); it is not the TestFlight build ID. The release workflow
continues the existing UTC `yyMMddHHmm` independent distribution number and
passes it to `flutter build ipa --build-number`. An explicit input can supply
a later valid UTC timestamp integer when necessary. Both defaults and overrides must exceed
the migration floor `2701011133`. Before an upload, the workflow reads the
App Store Connect build and upload records and rejects stale or colliding IDs;
it treats pending/failed upload IDs as reserved, and compares older numeric/dotted IDs numerically. If either read is denied/unavailable or an ID is missing/malformed, the workflow fails closed (no upload). Both endpoints are also used by the existing read-only TestFlight status check, with the same app-scoped API credentials; permission was not exercised in this local candidate. It never changes the candidate marketing version. The release workflow is
serialized across branches for this app. If retries occur within the same
UTC minute or outside uploads race with CI, use a later build number and
retry; Apple is the final authority on acceptance. A successful local check is
not proof of acceptance or publication. For a previously uploaded build, use
its exact version/build when preparing the App Store record; do not rearchive
merely to prepare or submit.

## Validation

- `python tool/ios_release_version.py resolve` resolves the frozen marketing
  version and current UTC distribution number (or `--build` explicitly).
- `python -m unittest discover -s tool -p 'test_ios_release_version.py'`
  tests calendar input, fixed date, numerical order, stale/duplicate build
  guards and mock IPA app/widget version matching.
- `python -m unittest discover -s tool -p 'test_app_store*.py'` tests App Store
  draft/selection/write guards, using fakes. Release notes under
  `docs/release-notes/` and the explicit `WHATS_NEW` entry in
  `tool/app_store_release.py` belong to the same candidate name. Do not rename
  historical/public screenshot sets. New screenshots, when approved, use
  `store_assets/v<marketing-version>/upload-manifest.json` and the exact
  distribution build ID.
- Signature, true IPA, native Xcode build, TestFlight acceptance and App Store
  review remain separate gates. The version migration itself does not upload
  or publish anything.

Official Apple specifications:
[Version number](https://developer.apple.com/help/glossary/version-number),
[Build string](https://developer.apple.com/help/glossary/build-string/),
[Upload builds](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds),
[List builds](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-builds),
[List build uploads](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-apps-_id_-builduploads),
[Create a new version](https://developer.apple.com/help/app-store-connect/update-your-app/create-a-new-version).
