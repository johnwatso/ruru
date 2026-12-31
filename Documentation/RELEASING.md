# Preparing a release

The GitHub repository is **johnwatso/ruru**. **ShipHook owns release
signing, notarisation, publishing and appcast items.** We do not own or export
its private Sparkle signing key. Version **0.2.0** is Ruru's first official
pre-1.0 release. See the [0.3.0 validation record](Audit/2026-12/validation/README.md) for
Intel measurements, rehearsal results and open release checks.

## ShipHook and Sparkle handoff

Ruru embeds Sparkle **2.10.1** as pinned in `project.yml`. ShipHook uses the following publishing inputs.

- Xcode project/scheme: `Ruru.xcodeproj` / `Ruru`, configuration `Release`.
- Bundle identifier: `dev.ruruapp.ruru` (formerly `com.swiftmesh.witness`); product: `Ruru.app`.
- Stable source feed: `docs/appcast.xml`, served at
  `https://johnwatso.github.io/ruru/appcast.xml` (merged into `Website/` by GitHub Pages).
- Beta source feed: `docs/beta/appcast.xml`, served at
  `https://johnwatso.github.io/ruru/beta/appcast.xml`.
- Feed hosting: `.github/workflows/pages.yml` merges `docs/appcast.xml`,
  `docs/beta/appcast.xml`, and `docs/release-notes/` into `Website/` before
  deploying GitHub Pages (matching SwiftMiner).
- Minimum macOS: `15.0`; application, WitnessKit and connector are universal.
- `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` come from `project.yml`.
- Background checks default on; automatic downloads default off.

`SPARKLE_PUBLIC_ED_KEY` in `project.yml` contains the shared ShipHook public
Ed25519 key supplied by the publisher, matching SwiftMiner and Squirrel:
`rxaJsfCpTKtpqRubSfkJwKnztT5S8RHsdAueuT+jKck=`. Regenerate the project after
changing this setting and verify that exact key in the shipped app. ShipHook
holds the corresponding private key; do not generate a local release key or
disable signature verification. The stable feed lists 0.2.0. The beta feed has no items.
Never create an enclosure for a local development ZIP.

ShipHook must sign the **final distributed archive** and include its
`sparkle:edSignature`, exact byte length, archive URL and shipped bundle build
number in the corresponding appcast item. For beta items, the app accepts the
`beta` Sparkle channel. ShipHook must make both the archive and feed reachable
over HTTPS. Updating a source feed alone does not publish it.

Run the read-only preflight against the finished app:

```sh
swift Scripts/validate_sparkle.swift /path/to/Ruru.app
```

Run the whole-bundle artifact check as well:

```sh
swift Scripts/validate_release.swift /path/to/Ruru.app
```

It checks every bundled Mach-O binary, including RuruAlerting, cloudflared and
Sparkle's nested helpers, for Intel and Apple silicon slices and a macOS minimum
no later than Sequoia. It checks non-system linked libraries are bundled,
verifies `Contents/Resources/cloudflared` carries a hardened runtime signature,
and also runs the Sparkle preflight. Launch the final bundle in isolated preview
mode too; static dependency checks do not simulate every dyld load path. Neither
script signs, notarises, publishes, or proves a successful update installation.

The preflight rejects missing public keys, generated-plist/version drift,
missing embedded Sparkle and unsigned/malformed published items. It checks
structure; ShipHook and an actual update installation must verify the final
archive signature. Use `--allow-unconfigured` only for development validation.

### Check an archive before extraction

Use the public key from a trusted Ruru installation and a freshly retrieved
appcast. For example, to check the published 0.2.0 build, run

```sh
swift Scripts/Audit/VerifyUpdate.swift /Applications/Ruru.app appcast.xml Ruru-0.2.0.zip 2026121314
```

This checks the full archive URL, exact length and Ed25519 signature. Verify
the extracted bundle identifier, version, build, signing team, notarisation
and stapled ticket separately. A valid archive alone cannot prove Sparkle
installed it or preserved authority state.

## Build and validate

1. Update `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`, run `xcodegen`, and review the release notes.
2. Commit the candidate and use a clean checkout. Run the local qualification from the repository root. The destination must be a new private directory outside the checkout. The qualification command runs the ordinary Xcode tests and the full process campaign. It performs no publication.

   ```sh
   export RURU_QUALIFICATION="/Volumes/Dev/DeveloperStorage/Validation/Ruru-$(git rev-parse HEAD)"
   Scripts/qualify_release.sh "$RURU_QUALIFICATION"
   xcodebuild -project Ruru.xcodeproj -scheme Ruru -configuration Release \
     -onlyUsePackageVersionsFromResolvedFile ONLY_ACTIVE_ARCH=NO \
     -derivedDataPath "$RURU_QUALIFICATION/ReleaseBuild" \
     RURU_QUALIFICATION="$RURU_QUALIFICATION" build
   ```

   The release phases check the source revision, version, build, both test bundles, five completed chaos groups, 43 tests and all 85 scenario summaries. The current suite requires at least 470 distinct WitnessKit cases and 28 distinct RuruClient cases. Keep the minimum counts in `Scripts/release_gate.swift` and the fixture in `Scripts/test_release_gate.swift` current as coverage grows. Repeating a case cannot replace a missing case. The only expected delayed effects are the rejected suspension controls in scenario 16. A late acceptance, term reuse, ambiguous overlap, missing result or unmatched grant blocks qualification. The archived 26a example remains a regression fixture. The local worker now checks both the captured session and the installed grant after preparation, at commit. Declined attempts are retained as `commit_refused` in the participant journal and counted in `localCommitRefusals`. Scenario 26d suspends the only participant just before its second commit, requires a successful valid effect and requires refusal of the expired operation. The gate still rejects every late acceptance. Scenario 16 separately keeps the already-dispatched external receiver control, where the worker cannot stop delivery. Run `swift Scripts/test_release_gate.swift` to test rejection and acceptance using synthetic identities.

   For a local universal build with ad hoc signing, use `RURU_VALIDATION_ONLY=YES` on the Xcode build command. Such a bundle has no receipt and cannot pass distribution validation. Archive builds require qualification. Keep evidence from a trusted clean runner outside the source tree. The build needs the qualification directory or the verified hosted archive handoff described below. Retain the original for final distribution validation. The repository cannot prevent an external publisher serving a previously built archive.

3. Run `validate_release.swift` against the final app. Verify all bundled code, including `RuruAlerting.framework` and Sparkle helpers, has **x86_64 and arm64** slices and supports macOS **15.0**. Check the generated `ruru.icns` fallback and launch an isolated `--preview`.
4. Run the fault-injection suite on an idle Mac. It runs only against temporary storage on 127.0.0.1, never against live services.
   - Run `Scripts/Chaos/run_chaos.sh` (quick tier) for every release.
   - Run `Scripts/Chaos/run_chaos.sh --full` for any change to `LeaseStore`, the high-water record, lease sessions, admission or RuruClient's lease code.
   - Then compare `SUMMARY.md` and the per-scenario summaries with the latest archive (`Documentation/Audit/2026-12/fixed-chaos-0.2.1/`).
   - Any participant or definite authority overlap, any term violation or reuse, or any failed test blocks the release. Scenario 16 (FO-13) deliberately demonstrates late delivery to a receiver
     that cannot reject stale actions. The exception only covers the expected
     synthetic late effects in that scenario. A confirmed ownership overlap,
     a reused term, an effect accepted by the fenced receiver after expiry or
     an unexpected assertion failure still blocks release. For a managed
     integration, separately check dispatch and cancellation at the application
     boundary. Never promise exactly-once delivery to an external receiver.
   - Archive the new results beside the previous ones.
5. Verify behaviour on the Intel Sequoia/OpenCore deployment Mac. Complete Primary loss, recovery, authority loss, restart quarantine, and network-partition drills with paired bots before describing that revision as deployment-validated.

## Qualification on a separate ShipHook Mac

The full run and raw logs stay on a trusted runner. Set `RURU_QUALIFICATION` for a local build and for final distribution validation. Never reuse a result after changing the commit, version or build. The release check still requires a clean checkout. Only ShipHook's generated `.shiphook/` and `release-artifacts/` directories have been added to the ignore list.

For a hosted archive without a local evidence directory, export a public report after the full campaign succeeds. Supply the exact version and build from the qualified checkout. Use an output path outside the source tree.

```sh
MARKETING_VERSION=0.5.0 CURRENT_PROJECT_VERSION=2026123114 \
  Scripts/qualify_release.sh --export "$RURU_QUALIFICATION" "$RURU_QUALIFICATION/public.json"
```

Review the exported data before publishing. It includes the candidate identity, allowlisted XCTest results, the five group results and typed safety counts. It excludes raw logs, paths and credentials. Keep the original evidence for final verification. Do not publish the original qualification folder.

1. Create the branch `qualification-<full source SHA>` in johnwatso/ruru at the clean candidate. Use the repository owner's authenticated GitHub account and [createCommitOnBranch](https://github.blog/changelog/2021-09-13-a-simpler-api-for-authoring-commits/) with that expected head to add exactly one file, `Documentation/Audit/Qualification/<full source SHA>.json`. Keep that commit off the release branch. It records the evidence without changing the source being qualified.
2. For an archive only, the pre-build and post-build phases query GitHub for the qualification branch. They require GitHub's verified signature verdict, the pinned owner ID, the owner or GitHub web interface as committer, the exact single parent and the expected added path. They download only that JSON at the verified immutable commit. No downloaded code runs. The same gate rechecks all required cases, results and identity fields. A failed lookup, rate limit, mismatched source, missing evidence or invalid local folder blocks the build. An explicit local path always takes precedence.
3. ShipHook remains the only release signer and publisher. Verify the receipt in the downloaded app against the original completion record and run the distribution checks from the qualified checkout. A passing parser fixture or a validation-only build is insufficient.

## Isolated local preview

An ad-hoc Release build has no signing team. Its distribution entitlements
enforce library validation, so macOS can reject WitnessKit at launch even
when the bundle passes structural checks. For a local smoke test only, give
a **temporary copy** the development entitlements. Leave the original and
the Release configuration unchanged. Quit the preview before removing the
temporary directory. Never archive this copy for distribution.

```sh
preview=$(mktemp -d) &&
  mkdir "$preview/home" &&
  ditto /tmp/ruru-release/Build/Products/Release/Ruru.app "$preview/Ruru.app" &&
  codesign --force --sign - --options runtime \
    --entitlements Configuration/Development.entitlements "$preview/Ruru.app" &&
  codesign --verify --deep --strict "$preview/Ruru.app" &&
  CFFIXED_USER_HOME="$preview/home" HOME="$preview/home" \
    "$preview/Ruru.app/Contents/MacOS/Ruru" --preview
```

Repeat the launch check on the final ShipHook artifact without re-signing it.

## Distribution signing

ShipHook must configure a Developer ID Application identity and team for the
app, frameworks and helpers, including Sparkle's nested executables and XPC
services. The `Release` configuration in `project.yml` already uses
`Configuration/Distribution.entitlements`, which omits development
library-validation relaxation, without removing any upstream entitlements needed
by Sparkle helpers. A `Sign bundled cloudflared` build phase signs
`Contents/Resources/cloudflared` with `EXPANDED_CODE_SIGN_IDENTITY`, hardened
runtime (`--options runtime`), and `--timestamp` (for Developer ID identities)
before Xcode seals `Ruru.app`. The repository's
`Configuration/Development.entitlements` is only for ad-hoc development builds.
ShipHook signs all embedded code, notarises the distribution and staples the
ticket. Verify the finished app with `codesign --verify --deep --strict` and
Gatekeeper before publishing.

The current local ZIP is an ad-hoc development export and must not be described as notarised.

## Package

Package directly from a clean build directory, rather than a loose app copied into a synced folder. Finder metadata added to a copied bundle can invalidate strict signature checks.

```sh
mkdir -p Build/Release
ditto -c -k --sequesterRsrc --keepParent \
  /tmp/ruru-release/Build/Products/Release/Ruru.app Build/Release/Ruru.zip
shasum -a 256 Build/Release/Ruru.zip
```

Extract the ZIP into a fresh temporary directory and repeat signature, architecture, minimum-OS, and icon checks. Confirm the archive contains only the app, its dependencies, licences, and resources. Never include a database, user settings, Keychain exports, or credentials.

## GitHub release

Once distribution validation is complete, ShipHook publishes a versioned tag
and archive to [GitHub Releases](https://github.com/johnwatso/ruru/releases), with
the SHA-256 checksum and release notes, then publishes the matching signed
appcast enclosure. Update the README's installation instructions and preview
status when a new release becomes available.

Verify the actual hosted feed and archive against the shipped app, including a
manual update from an older build and automatic-download/install-on-quit flow.
An update may briefly interrupt authority service; verify listener/connector
shutdown, preserved terms and restart quarantine. Checking for updates must not
restart the authority. Do not claim automatic updates work before this test.

Release notes should explain the Ruru rename, DuckDB storage, macOS 15 minimum, universal architecture support, and the absence of SQLite migration. Existing SQLite authorities must be replaced offline with a new cluster configuration; link to [ownership and storage](STORAGE.md).

Update [the development log](ROADMAP.md) with completed validation and remaining limits. Preparing this repository does not publish a release or modify a live authority.
