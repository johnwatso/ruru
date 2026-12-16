# Repeating the two local integration checks

These are test sources for a disposable Mac development checkout. The authority and the delayed receiver use loopback, temporary DuckDB files and fixed synthetic identities. Never reuse these identities or point a working bot at these processes. No Discord login, production data, tunnel or real Keychain is needed. The SwiftBot test uses its normal XCTest in-memory credential store.

## Prepare the Ruru fixtures

From the Ruru repository in zsh, build the debug products with Xcode. Keep the same shell open. Choose a scratch volume with space for the Xcode dependencies. The two tools link the Xcode-built WitnessKit and RuruClient products. They do not build the app as a Swift package.

```zsh
work=$(mktemp -d -t RuruAudit)
fixtures="$PWD/Documentation/Audit/2026-12/readiness-0.3.0/fixtures"
xcodebuild -project Ruru.xcodeproj -scheme Ruru -configuration Debug \
  -derivedDataPath "$work/ruru-dd" build-for-testing
products="$work/ruru-dd/Build/Products/Debug"
for name in Authority RelayCheck; do
  xcrun swiftc -parse-as-library -I "$products" -F "$products" \
    -framework WitnessKit -Xlinker -rpath -Xlinker "$products" \
    "$products/RuruClient.o" "$fixtures/$name.swift" -o "$work/$name"
done
```

## Check the acknowledgement window

```zsh
mkdir "$work/slow"
"$work/RelayCheck" "$work/slow"
```

[RelayCheck.swift](RelayCheck.swift) uses a fresh port, a 60-second lease, real encryption and the public Swift client. Only the receiving session adds 50 ms per request. The sender polls the directory 20 times at one-second intervals, matching the loop in SwiftBot’s `finalRuruCheckpoint` at audit time. The test continues observing after the cutoff. Compare the first receipt check with the eventual integrity and acknowledgement results. A successful process exit means the observation completed. The timing gate requires an acknowledgement **within** the app’s wait window. If the production wait loop changes, update this observation too.

## Check two SwiftBot coordinators

Use a disposable SwiftBot copy that contains the managed-service changes and resolves the same RuruClient. Keep it adjacent to Ruru when using the development package path. Copy the project, dependencies, SwiftLint config, resources and tests. For the audited copy the local signing post-action was omitted, the Debug host was ad-hoc signed, and a separate test home was used. Keep your working project unmodified.

[BridgeTests.swift](BridgeTests.swift) is a test fragment. Append it once to the disposable copy’s `Tests/SwiftBotTests/RuruManagedTests.swift`, after the existing class. It shares that file’s imports. Build the SwiftBot scheme for testing before starting the authority. In the same shell, from the disposable SwiftBot directory, run the following.

```zsh
mkdir "$work/home" "$work/bridge"
export TEST_RUNNER_CFFIXED_USER_HOME="$work/home"
export TEST_RUNNER_RURU_BRIDGE="$work/bridge"
xcodebuild -project SwiftBot.xcodeproj -scheme SwiftBot -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$work/bot-dd" \
  CODE_SIGN_IDENTITY=- ENABLE_HARDENED_RUNTIME=NO build-for-testing
"$work/Authority" "$work/bridge" &
fixture_pid=$!
for n in {1..150}; do
  [[ -s "$work/bridge/port" ]] && break
  sleep 0.1
done
xcodebuild -project SwiftBot.xcodeproj -scheme SwiftBot -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$work/bot-dd" \
  test-without-building -only-testing:SwiftBotTests/ReleaseBridgeTests
wait "$fixture_pid"
```

[Authority.swift](Authority.swift) responds to local file markers for transfer, Stop and completion. It times out after 120 seconds per marker. Use a fresh directory for each run. Do not run the fragment as part of the normal SwiftBot suite without the companion authority.

The assertions sample coordinator ownership, verify a 64 KiB payload and receipt, require the successor’s term to rise, and check that Stop leaves both passive and the authority without an owner. The harness supplies candidate readiness, lease callbacks and the transfer request. It deliberately bypasses AppModel timers, real credential import, Discord and WAN routing. Use the [two-site checklist](../../managed-preview/README.md#two-site-acceptance-record) to cover those boundaries.
