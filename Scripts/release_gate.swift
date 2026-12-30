#!/usr/bin/env swift
import Foundation

// Publication is opt-in and must consume results from one completed run.
// Keep failed negative controls separate from the receiver's actual decision.
struct Scenario: Decodable {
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
let args = Array(CommandLine.arguments.dropFirst())
guard let path = args.first, !path.isEmpty else { fail("Supply RURU_QUALIFICATION from Scripts/qualify_release.sh.") }
let directory = URL(fileURLWithPath: path, isDirectory: true)
let logs = directory.appendingPathComponent("logs")
let required = scenarios(URL(fileURLWithPath: "Documentation/Audit/2026-12/chaos-0.4.1/all-summaries.jsonl"))
let results = scenarios(logs.appendingPathComponent("all-summaries.jsonl"))
let expected = Set(required.map(\.scenario)).union(["26d-local-commit-after-pause"])
guard expected.count == 85, results.count == expected.count,
      Set(results.map(\.scenario)) == expected else { fail("Incomplete or repeated full campaign.") }
let unsafe = results.filter { !$0.passes }.map(\.scenario)
guard unsafe.isEmpty else { fail("Unresolved safety result in \(unsafe.joined(separator: ", ")).") }

let progress = read(logs.appendingPathComponent("progress.log")).split(separator: "\n").filter { $0.hasPrefix("END ") }
let groups = ["ChaosScenarioTests": 24, "ChaosStorageTests": 3, "ChaosLoadTests": 10,
              "ChaosRandomizedTests": 4, "AuthorityCampaign": 2]
guard progress.count == groups.count else { fail("Incomplete test runs.") }
for (name, count) in groups {
    guard progress.contains(where: { $0.hasPrefix("END \(name) ") && $0.hasSuffix(" exit=0 passed=\(count) failed=0") })
    else { fail("Missing, skipped or failed \(name).") }
}
let tests = read(directory.appendingPathComponent("tests.log"))
let cases = tests.split(separator: "\n").filter { $0.hasPrefix("Test Case ") && $0.contains(" passed (") }
guard tests.contains("** TEST SUCCEEDED **"), !tests.contains("** TEST FAILED **"),
      !tests.contains(" skipped ("), !tests.contains(" failed (") else { fail("Xcode tests did not pass.") }
for (suite, minimum) in ["WitnessKitTests": 444, "RuruClientTests": 26] {
    guard tests.contains("Test Suite '\(suite).xctest' passed"),
          Set(cases.filter { $0.hasPrefix("Test Case '-[\(suite).") }
            .map { $0.prefix(while: { $0 != "]" }) }).count >= minimum else {
        fail("Incomplete \(suite) results.")
    }
}
guard args.count == 4, !args[1].isEmpty, !args[2].isEmpty, !args[3].isEmpty else { fail("Missing candidate identity.") }
let candidate = args.dropFirst().joined(separator: " ")
guard read(directory.appendingPathComponent("candidate")).trimmingCharacters(in: .whitespacesAndNewlines) == candidate
else { fail("Qualification belongs to a different commit, version or build.") }
guard read(directory.appendingPathComponent("complete")) == candidate + "\n" else { fail("Qualification still running.") }
print("Validated full release campaign for \(candidate).")
