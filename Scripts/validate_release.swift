#!/usr/bin/env swift
import Foundation

// Read-only local artifact validation. ShipHook owns signing and publication.
let arguments = Array(CommandLine.arguments.dropFirst())
guard let path = arguments.first(where: { !$0.hasPrefix("--") }) else {
    fputs("Usage: swift Scripts/validate_release.swift /path/Ruru.app [--allow-unconfigured] [--distribution]\n", stderr)
    exit(2)
}
let app = URL(fileURLWithPath: path).standardizedFileURL
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
var failures: [String] = []

func run(_ executable: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

func isMachO(_ url: URL) throws -> Bool {
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let magic = Array(try file.read(upToCount: 4) ?? Data())
    return [[0xcf, 0xfa, 0xed, 0xfe], [0xce, 0xfa, 0xed, 0xfe],
            [0xfe, 0xed, 0xfa, 0xcf], [0xfe, 0xed, 0xfa, 0xce],
            [0xca, 0xfe, 0xba, 0xbe], [0xca, 0xfe, 0xba, 0xbf],
            [0xbe, 0xba, 0xfe, 0xca], [0xbf, 0xba, 0xfe, 0xca]].contains(magic.map(Int.init))
}

/// Checks non-system install names against the bundle, including framework runpaths.
/// This is a packaging check, not a substitute for launching the packaged app.
func verifyLinkedLibraries(_ binary: URL, relative: String, architecture: String) throws {
    let linked = try run("/usr/bin/otool", ["-arch", architecture, "-L", binary.path])
    let commands = try run("/usr/bin/otool", ["-arch", architecture, "-l", binary.path])
    guard linked.status == 0, commands.status == 0 else {
        failures.append("\(relative) [\(architecture)]: cannot inspect linked libraries")
        return
    }
    let loader = binary.deletingLastPathComponent()
    var executables = [app.appendingPathComponent("Contents/MacOS"), loader]
    var ancestor = loader
    while ancestor.path.count > app.path.count {
        if ancestor.lastPathComponent == "Contents",
           ["app", "xpc"].contains(ancestor.deletingLastPathComponent().pathExtension) {
            executables.append(ancestor.appendingPathComponent("MacOS"))
        }
        ancestor.deleteLastPathComponent()
    }
    func expand(_ path: String) -> [URL] {
        if path.hasPrefix("@loader_path/") { return [loader.appendingPathComponent(String(path.dropFirst(13)))] }
        if path.hasPrefix("@executable_path/") { return executables.map { $0.appendingPathComponent(String(path.dropFirst(17))) } }
        if path == "@loader_path" { return [loader] }
        if path == "@executable_path" { return executables }
        return path.hasPrefix("/") ? [URL(fileURLWithPath: path)] : []
    }
    var runpaths = [app.appendingPathComponent("Contents/Frameworks")]
    let expression = try NSRegularExpression(pattern: "(?s)cmd LC_RPATH\\s+cmdsize \\d+\\s+path (.*?) \\(offset ")
    for match in expression.matches(in: commands.output, range: NSRange(commands.output.startIndex..., in: commands.output)) {
        if let range = Range(match.range(at: 1), in: commands.output) { runpaths += expand(String(commands.output[range])) }
    }
    for line in linked.output.split(separator: "\n").dropFirst() {
        guard let marker = line.range(of: " (compatibility version") else { continue }
        let name = String(line[..<marker.lowerBound]).trimmingCharacters(in: .whitespaces)
        if name.hasPrefix("/System/Library/") || name.hasPrefix("/usr/lib/") { continue }
        // Older-deployment SwiftPM dependencies (e.g. DuckDB on Xcode 16 x86_64) link
        // Apple's system Swift runtime via @rpath/libswift*.dylib, resolved from /usr/lib/swift on macOS 15+.
        if name.hasPrefix("@rpath/libswift"), name.hasSuffix(".dylib") { continue }
        let candidates = name.hasPrefix("@rpath/")
            ? runpaths.map { $0.appendingPathComponent(String(name.dropFirst(7))) } : expand(name)
        let contained = candidates.contains { candidate in
            let resolved = candidate.resolvingSymlinksInPath().standardizedFileURL.path
            return resolved.hasPrefix(app.resolvingSymlinksInPath().path + "/")
                && FileManager.default.fileExists(atPath: resolved)
        }
        if !contained { failures.append("\(relative) [\(architecture)]: linked library is not bundled: \(name)") }
    }
}

do {
    let required = ["Contents/MacOS/Ruru", "Contents/Frameworks/WitnessKit.framework/WitnessKit",
                    "Contents/Frameworks/RuruAlerting.framework/RuruAlerting",
                    "Contents/Frameworks/Sparkle.framework/Sparkle", "Contents/Resources/cloudflared"]
    for relative in required {
        let file = app.appendingPathComponent(relative)
        if !FileManager.default.fileExists(atPath: file.path) {
            failures.append("Missing required binary: \(relative)")
        } else if try !isMachO(file) {
            failures.append("Required binary is not Mach-O: \(relative)")
        }
    }
    guard let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: [.isRegularFileKey],
                                                    options: [], errorHandler: { url, error in
        failures.append("Cannot inspect \(url.lastPathComponent): \(error.localizedDescription)")
        return true
    }) else { throw CocoaError(.fileReadNoSuchFile) }
    var checked: Set<String> = []
    for case let file as URL in files {
        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
              try isMachO(file) else { continue }
        let resolved = file.resolvingSymlinksInPath().path
        guard checked.insert(resolved).inserted else { continue }
        let relative = String(file.path.dropFirst(app.path.count + 1))
        let architectures = try run("/usr/bin/lipo", ["-archs", resolved])
        let slices = Set(architectures.output.split(whereSeparator: \.isWhitespace).map(String.init))
        guard architectures.status == 0, slices.isSuperset(of: ["x86_64", "arm64"]) else {
            failures.append("\(relative): missing Intel or Apple silicon slice")
            continue
        }
        for architecture in ["x86_64", "arm64"] {
            try verifyLinkedLibraries(file, relative: relative, architecture: architecture)
            let build = try run("/usr/bin/xcrun", ["vtool", "-arch", architecture, "-show-build", resolved])
            let modern = try NSRegularExpression(pattern: "(?m)^\\s*minos\\s+([0-9.]+)\\s*$")
            let legacy = try NSRegularExpression(pattern: "(?s)LC_VERSION_MIN_MACOSX\\s+cmdsize\\s+\\d+\\s+version\\s+([0-9.]+)")
            let range = NSRange(build.output.startIndex..., in: build.output)
            let match = modern.firstMatch(in: build.output, range: range) ?? legacy.firstMatch(in: build.output, range: range)
            guard build.status == 0, let match, let value = Range(match.range(at: 1), in: build.output),
                  build.output.contains("platform MACOS") || build.output.contains("LC_VERSION_MIN_MACOSX") else {
                failures.append("\(relative) [\(architecture)]: cannot establish macOS deployment target")
                continue
            }
            let minimum = String(build.output[value])
            if minimum.compare("15.0", options: .numeric) == .orderedDescending {
                failures.append("\(relative) [\(architecture)]: requires macOS \(minimum), above Sequoia")
            }
        }
        print("Universal: \(relative)")
    }
    if checked.isEmpty { failures.append("No Mach-O binaries found in app bundle") }
    let cloudflared = app.appendingPathComponent("Contents/Resources/cloudflared")
    if FileManager.default.fileExists(atPath: cloudflared.path) {
        let signInfo = try run("/usr/bin/codesign", ["-dv", cloudflared.path])
        if signInfo.status != 0 || !signInfo.output.contains("runtime") {
            failures.append("Contents/Resources/cloudflared: missing hardened runtime code signature")
        }
    }
    // SEC-A-08: the vendored binary must match its committed, reviewed digest.
    // Signing changes the bundled copy, so the repository copy is the one checked.
    let vendored = root.appendingPathComponent("Resources/cloudflared")
    if let recorded = try? String(contentsOf: root.appendingPathComponent("Resources/cloudflared.sha256"), encoding: .utf8)
        .split(whereSeparator: \.isWhitespace).first.map(String.init) {
        let digest = try run("/usr/bin/shasum", ["-a", "256", vendored.path])
        let actual = digest.output.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        if digest.status != 0 || actual != recorded {
            failures.append("Resources/cloudflared does not match Resources/cloudflared.sha256")
        } else { print("cloudflared digest matches the committed record.") }
    } else { failures.append("Missing Resources/cloudflared.sha256") }
    let details = try run("/usr/bin/codesign", ["-dvv", app.path])
    let team = details.output.split(separator: "\n").first { $0.hasPrefix("TeamIdentifier=") }
    if !arguments.contains("--distribution"), details.output.contains("Signature=adhoc") {
        let entitlements = try run("/usr/bin/codesign", ["-d", "--entitlements", "-", "--xml", app.path])
        if details.output.contains("runtime"),
           !entitlements.output.contains("com.apple.security.cs.disable-library-validation") {
            print("Warning: ad-hoc Release has no signing team. Library validation blocks launch. See Documentation/RELEASING.md for an isolated preview.")
        } else {
            print("Ad-hoc development build only. Do not distribute this app.")
        }
    }
    // SEC-A-07: a distribution build must be Developer ID signed, notarised
    // and free of development entitlements. ShipHook produces it; this checks it.
    if arguments.contains("--distribution") {
        let record = app.appendingPathComponent("Contents/Resources/RuruQualification.txt")
        let evidence = ProcessInfo.processInfo.environment["RURU_QUALIFICATION"] ?? ""
        let info = Bundle(url: app)?.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? ""
        let build = (info?["CFBundleVersion"] as? String) ?? ""
        let head = try run("/usr/bin/git", ["-C", root.path, "rev-parse", "HEAD"])
        let revision = head.output.trimmingCharacters(in: .whitespacesAndNewlines)
        let expected = "\(revision) \(version) \(build)\n"
        if evidence.isEmpty || head.status != 0 || (try? String(contentsOf: record, encoding: .utf8)) != expected {
            failures.append("Missing or mismatched qualification. Set RURU_QUALIFICATION and use the exact qualified checkout and build.")
        } else {
            let check = try run("/usr/bin/env", ["MARKETING_VERSION=\(version)", "CURRENT_PROJECT_VERSION=\(build)",
                                                  root.appendingPathComponent("Scripts/qualify_release.sh").path, "--check", evidence])
            if check.status != 0 { failures.append("Release campaign did not qualify this build.") }
        }
        let strict = try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-v", app.path])
        if strict.status != 0 { failures.append("codesign --verify --deep --strict failed: \(strict.output)") }
        if team == nil || team == "TeamIdentifier=not set" { failures.append("App is not signed with a Team ID") }
        if !details.output.contains("Authority=Developer ID Application") { failures.append("App is not Developer ID signed") }
        if let team, team != "TeamIdentifier=not set" {
            for binary in checked.sorted() {
                let info = try run("/usr/bin/codesign", ["-dvv", binary])
                if info.status != 0 || !info.output.split(separator: "\n").contains(team) {
                    failures.append("\(URL(fileURLWithPath: binary).lastPathComponent) is not signed by the app's team")
                }
            }
        }
        let entitlements = try run("/usr/bin/codesign", ["-d", "--entitlements", "-", "--xml", app.path])
        for forbidden in ["com.apple.security.get-task-allow", "com.apple.security.cs.disable-library-validation",
                          "com.apple.security.cs.allow-unsigned-executable-memory", "com.apple.security.cs.allow-dyld-environment-variables"]
        where entitlements.output.contains(forbidden) {
            failures.append("Distribution entitlement not allowed: \(forbidden)")
        }
        let gatekeeper = try run("/usr/sbin/spctl", ["-a", "-vv", app.path])
        if gatekeeper.status != 0 { failures.append("Gatekeeper rejects the app: \(gatekeeper.output)") }
        let staple = try run("/usr/bin/xcrun", ["stapler", "validate", app.path])
        if staple.status != 0 { failures.append("No valid notarisation ticket is stapled") }
    }
    var sparkleArguments = [root.appendingPathComponent("Scripts/validate_sparkle.swift").path, app.path]
    if arguments.contains("--allow-unconfigured") { sparkleArguments.append("--allow-unconfigured") }
    let sparkle = try run("/usr/bin/swift", sparkleArguments)
    print(sparkle.output, terminator: "")
    if sparkle.status != 0 { failures.append("Sparkle release preflight failed") }
} catch {
    failures.append(error.localizedDescription)
}

if failures.isEmpty {
    if arguments.contains("--distribution") {
        print("Distribution artifact checks passed. Verify Intel execution and update installation separately.")
    } else {
        print("Bundle structure and update configuration checks passed. Launch, Intel execution, distribution signing, notarisation and update installation still need verification.")
    }
} else {
    failures.forEach { fputs("Error: \($0)\n", stderr) }
    exit(1)
}
