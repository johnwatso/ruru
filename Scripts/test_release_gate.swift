#!/usr/bin/env swift
import Foundation

// Synthetic parser fixtures only. Never produce a usable receipt for a real SHA.
let fm = FileManager.default
let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
let logs = directory.appendingPathComponent("logs")
try fm.createDirectory(at: logs, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: directory) }
let binary = directory.appendingPathComponent("gate")
let candidate = "fixture 0 0\n"
let progress = ["ChaosScenarioTests 24", "ChaosStorageTests 3", "ChaosLoadTests 10",
                "ChaosRandomizedTests 4", "AuthorityCampaign 2"].map {
    let parts = $0.split(separator: " ")
    return "END \(parts[0]) 12:00:00 exit=0 passed=\(parts[1]) failed=0"
}.joined(separator: "\n")
let bundles = [("WitnessKitTests", 470), ("RuruClientTests", 28)]
let tests = bundles.map { suite, count in
    (0..<count).map { "Test Case '-[\(suite).Example test\($0)]' passed (0.010 seconds).\n" }.joined()
        + "Test Suite '\(suite).xctest' passed\n"
}.joined() + "** TEST SUCCEEDED **\n"
func put(_ name: String, _ contents: String) throws {
    try Data(contents.utf8).write(to: directory.appendingPathComponent(name))
}
func run(_ path: String, _ arguments: [String]) throws -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = arguments
    try p.run()
    p.waitUntilExit()
    return p.terminationStatus
}
func check(_ allowed: Bool = false, build: String = "0") throws {
    let result = try run(binary.path, [directory.path, "fixture", "0", build])
    guard result == (allowed ? 0 : 1) else { fatalError("Unexpected gate result \(result)") }
}
let code = try run("/usr/bin/xcrun", ["swiftc", "Scripts/release_gate.swift", "-o", binary.path])
guard code == 0 else { fatalError("Cannot compile gate") }
let archive = try String(contentsOfFile: "Documentation/Audit/2026-12/chaos-0.4.1/all-summaries.jsonl", encoding: .utf8)
try put("candidate", candidate)
try put("logs/progress.log", progress)
try put("tests.log", tests)
let refusal = #"{"scenario":"26d-local-commit-after-pause","overlaps":0,"termViolations":0,"authorityDefiniteOverlaps":0,"authorityPossibleOverlaps":0,"authorityTermReuse":0,"fencedAcceptedAfterDeadline":0,"fencedSameTermOtherInstance":0,"effectsAfterDeadline":0,"fencedRejected":0,"grantsSeen":2,"authorityMatchedGrants":2,"effects":2,"localCommitRefusals":1}"#
try put("logs/all-summaries.jsonl", archive + "\n" + refusal)
try put("complete", candidate)
try check() // historical 26a must always block
let hypothetical = try archive.split(separator: "\n").map { line -> String in
    var event = try JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
    if (event["scenario"] as? String)?.hasPrefix("26a-") == true {
        for key in ["fencedAcceptedAfterDeadline", "effectsAfterDeadline", "fencedRejected"] { event[key] = 0 }
        event["safetyHolds"] = true
    }
    return String(decoding: try JSONSerialization.data(withJSONObject: event), as: UTF8.self)
}.joined(separator: "\n") + "\n" + refusal
try put("logs/all-summaries.jsonl", hypothetical.replacingOccurrences(of: #""localCommitRefusals":1}"#, with: #""localCommitRefusals":0}"#))
try check()
try put("logs/all-summaries.jsonl", hypothetical)
try check(true)
// Prove that the portable record carries the same safety checks while excluding raw logs.
let exported = directory.appendingPathComponent("report.json")
let exportArgs = [directory.path, "fixture", "0", "0", "--export", exported.path]
let importArgs = [exported.path, "fixture", "0", "0", "--report"]
try put("tests.log", tests + "diagnostic-only-local-line\n")
guard try run(binary.path, exportArgs) == 0, try run(binary.path, importArgs) == 0 else {
    fatalError("Failed portable evidence round trip")
}
let publicReport = try String(contentsOf: exported, encoding: .utf8)
guard !publicReport.contains("diagnostic-only-local-line"), !publicReport.contains("maxGap") else {
    fatalError("Unrelated data in published record")
}
try put("report.json", publicReport.replacingOccurrences(of: #""localCommitRefusals" : 1"#, with: #""localCommitRefusals" : 0"#))
guard try run(binary.path, importArgs) == 1 else { fatalError("Ignored a missing refusal") }
try put("report.json", publicReport.replacingOccurrences(of: "fixture 0 0", with: "other 0 0"))
guard try run(binary.path, importArgs) == 1 else { fatalError("Ignored mismatched source") }
try put("tests.log", tests)

// Only the publisher's verified, single-file child of the tested SHA may supply a report.
let verifySource = directory.appendingPathComponent("verifySource")
guard try run("/usr/bin/xcrun", ["swiftc", "Scripts/qualification_source.swift", "-o", verifySource.path]) == 0
else { fatalError("Cannot compile proof source verifier") }
let source = String(repeating: "1", count: 40)
let child = String(repeating: "2", count: 40)
let metadata = """
{"sha":"\(child)","author":{"id":22411022},"committer":{"id":19864447},"commit":{"verification":{"verified":true,"reason":"valid"}},"parents":[{"sha":"\(source)"}],"files":[{"filename":"Documentation/Audit/Qualification/\(source).json","status":"added"}]}
"""
for (key, replacement) in [("", ""), ("22411022","1"), ("19864447","2"), ("true","false"),
                           ("valid","unknown"), ("added","modified"), ("Qualification","Other"),
                           (source,child), (child,"not-a-revision")] {
    try put("metadata.json", key.isEmpty ? metadata : metadata.replacingOccurrences(of: key, with: replacement))
    guard try run(verifySource.path, [directory.appendingPathComponent("metadata.json").path, source]) == (key.isEmpty ? 0 : 1)
    else { fatalError("Unexpected source verification result for \(key)") }
}
try check(build: "1")
try put("complete", "")
try check()
try put("complete", candidate)
try put("tests.log", "** TEST SUCCEEDED **\n")
try check()
// Dropping one case and padding the log with a duplicate must fail each bundle.
for (suite, count) in bundles {
    let incomplete = tests.replacingOccurrences(of: "\(suite).Example test\(count - 1)]", with: "\(suite).Example test0]")
    try put("tests.log", incomplete)
    try check()
}
try put("tests.log", tests)
try put("logs/progress.log", progress.replacingOccurrences(of: "passed=24", with: "passed=23"))
try check()
try put("logs/progress.log", progress)
try put("logs/all-summaries.jsonl", hypothetical.split(separator: "\n").dropLast().joined(separator: "\n"))
try check()
print("Release gate fixtures passed.")
