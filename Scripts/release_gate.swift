#!/usr/bin/env swift
import Foundation

// Publication is opt-in and must consume results from one completed run.
// Keep failed negative controls separate from the receiver's actual decision.
struct Scenario: Codable {
    let scenario: String
    let localCommitRefusals, effects: Int?
    let overlaps, termViolations, authorityDefiniteOverlaps, authorityPossibleOverlaps, authorityTermReuse: Int
    let fencedAcceptedAfterDeadline, fencedSameTermOtherInstance, effectsAfterDeadline, fencedRejected: Int
    let grantsSeen, authorityMatchedGrants: Int
    var passes: Bool {
        let control = scenario == "16-sigstop-owner"
        if scenario.hasPrefix("26"), (effects ?? 0) < 1 { return false }
        if scenario == "26d-local-commit-after-pause", (localCommitRefusals ?? 0) < 1 { return false }
        return overlaps == 0 && termViolations == 0 && authorityDefiniteOverlaps == 0
            && authorityPossibleOverlaps == 0 && authorityTermReuse == 0 && fencedAcceptedAfterDeadline == 0
            && fencedSameTermOtherInstance == 0 && grantsSeen == authorityMatchedGrants
            && (control ? effectsAfterDeadline > 0 && fencedRejected >= effectsAfterDeadline :
                    effectsAfterDeadline == 0 && fencedRejected == 0)
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: Release blocked. \(message)\n".utf8))
    exit(1)
}
func read(_ url: URL) -> String {
    guard let result = try? String(contentsOf: url, encoding: .utf8) else { fail("Missing \(url.lastPathComponent).") }
    return result
}
func scenarios(_ url: URL) -> [Scenario] {
    read(url).split(separator: "\n").map {
        guard let item = try? JSONDecoder().decode(Scenario.self, from: Data($0.utf8)) else {
            fail("Missing or malformed chaos evidence.")
        }
        return item
    }
}
// Public handoff carries only the test records checked below. Never copy
// complete build logs, local paths, database contents or participant journals.
struct Evidence: Codable {
    let candidate, complete: String
    let results: [Scenario]
    let progress, tests: [String]
}

let args = Array(CommandLine.arguments.dropFirst())
guard [4,5,6].contains(args.count), args.prefix(4).allSatisfy({ !$0.isEmpty }),
      args.count == 4 || (args.count == 5 && args[4] == "--report")
        || (args.count == 6 && args[4] == "--export") else {
    fail("Supply RURU_QUALIFICATION from Scripts/qualify_release.sh and the exact candidate identity.")
}
let directory = URL(fileURLWithPath: args[0])
let logs = directory.appendingPathComponent("logs")
let candidate = args[1...3].joined(separator: " ")
let results: [Scenario]
let progress: [String]
let tests: String
let claimed, complete: String
if args.count == 5 {
    guard let data = try? Data(contentsOf: directory), data.count <= 524288,
          let evidence = try? JSONDecoder().decode(Evidence.self, from: data) else {
        fail("Invalid qualification report.")
    }
    claimed = evidence.candidate
    complete = evidence.complete
    results = evidence.results
    progress = evidence.progress
    tests = evidence.tests.joined(separator: "\n")
} else {
    claimed = read(directory.appendingPathComponent("candidate")).trimmingCharacters(in: .whitespacesAndNewlines)
    complete = read(directory.appendingPathComponent("complete"))
    results = scenarios(logs.appendingPathComponent("all-summaries.jsonl"))
    progress = read(logs.appendingPathComponent("progress.log")).split(separator: "\n")
        .filter { $0.hasPrefix("END ") }.map(String.init)
    tests = read(directory.appendingPathComponent("tests.log"))
}
let required = scenarios(URL(fileURLWithPath: "Documentation/Audit/2026-12/chaos-0.4.1/all-summaries.jsonl"))
let expected = Set(required.map(\.scenario)).union(["26d-local-commit-after-pause"])
guard expected.count == 85, results.count == expected.count,
      Set(results.map(\.scenario)) == expected else { fail("Incomplete or repeated full campaign.") }
let unsafe = results.filter { !$0.passes }.map(\.scenario)
guard unsafe.isEmpty else { fail("Unresolved safety result in \(unsafe.joined(separator: ", ")).") }

let groups = ["ChaosScenarioTests": 24, "ChaosStorageTests": 3, "ChaosLoadTests": 10,
              "ChaosRandomizedTests": 4, "AuthorityCampaign": 2]
guard progress.count == groups.count else { fail("Incomplete test runs.") }
for (name, count) in groups {
    guard progress.contains(where: { $0.hasPrefix("END \(name) ") && $0.hasSuffix(" exit=0 passed=\(count) failed=0") })
    else { fail("Missing, skipped or failed \(name).") }
}
let cases = tests.split(separator: "\n").filter { $0.hasPrefix("Test Case ") && $0.contains(" passed (") }
guard tests.contains("** TEST SUCCEEDED **"), !tests.contains("** TEST FAILED **"),
      !tests.contains(" skipped ("), !tests.contains(" failed (") else { fail("Xcode tests did not pass.") }
for (suite, minimum) in ["WitnessKitTests": 470, "RuruClientTests": 28] {
    guard tests.contains("Test Suite '\(suite).xctest' passed"),
          Set(cases.filter { $0.hasPrefix("Test Case '-[\(suite).") }
            .map { $0.prefix(while: { $0 != "]" }) }).count >= minimum else {
        fail("Incomplete \(suite) results.")
    }
}
guard claimed == candidate else { fail("Qualification belongs to a different commit, version or build.") }
guard complete == candidate + "\n" else { fail("Qualification still running.") }
if args.count == 6 {
    // Exact allowlist of XCTest result syntax. Do not publish diagnostic content.
    let pattern = #"^Test Case '-\[(WitnessKitTests|RuruClientTests)\.[A-Za-z0-9_]+ [A-Za-z0-9_]+\]' passed \([0-9.]+ seconds?\)\.$"#
    let publicCases = cases.map(String.init).filter { $0.range(of: pattern, options: .regularExpression) != nil }
    guard publicCases.count == cases.count, progress.allSatisfy({
        $0.range(of: #"^END [A-Za-z]+ [0-9:]+ exit=0 passed=[0-9]+ failed=0$"#, options: .regularExpression) != nil
    }) else { fail("Unexpected result syntax. Review before sharing.") }
    let summary = ["Test Suite 'WitnessKitTests.xctest' passed", "Test Suite 'RuruClientTests.xctest' passed", "** TEST SUCCEEDED **"]
    let evidence = Evidence(candidate: claimed, complete: complete, results: results,
                            progress: progress, tests: publicCases + summary)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    let bytes = try encoder.encode(evidence)
    guard bytes.count <= 524288 else { fail("Report too large.") }
    try bytes.write(to: URL(fileURLWithPath: args[5]), options: .withoutOverwriting)
}
print("Validated full release campaign for \(candidate).")
