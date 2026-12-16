#!/usr/bin/env swift
import Foundation

// Run as the logged-in owner. The running app handles every operation.
let args = Array(CommandLine.arguments.dropFirst())
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
guard let command = args.first,
    ["scope", "status", "enable", "invite", "approve", "cancel", "reset", "disable"].contains(command)
else {
    fail(
        "Use status, scope read|service CLUSTER|monitoring|full, enable HOST PORT, invite, approve DIGITS, cancel, reset HOST PORT or disable."
    )
}
if command == "reset" {
    print("Revoke all browser access for this hostname? Type RESET to continue.")
    guard readLine() == "RESET" else { fail("Cancelled.") }
}
umask(0o077)
let fm = FileManager.default
let folder = fm.homeDirectoryForCurrentUser.appendingPathComponent(".ruru-control")
try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
let attrs = try fm.attributesOfItem(atPath: folder.path)
guard attrs[.ownerAccountID] as? UInt32 == getuid(), attrs[.type] as? FileAttributeType == .typeDirectory,
    let mode = attrs[.posixPermissions] as? Int, mode & 0o077 == 0
else { fail("Expected a private owner directory.") }
let ref = UUID().uuidString
let reply = folder.appendingPathComponent(ref)
let request = folder.appendingPathComponent("request")
let data = try JSONEncoder().encode([ref] + args)
let pending = folder.appendingPathComponent("pending-" + ref)
try data.write(to: pending, options: .withoutOverwriting)
defer { try? fm.removeItem(at: pending) }
try fm.linkItem(at: pending, to: request)
try fm.removeItem(at: pending)
for _ in 0..<500 {
    if let result = try? String(contentsOf: reply, encoding: .utf8), !result.isEmpty {
        try? fm.removeItem(at: reply)
        print(result)
        exit(0)
    }
    Thread.sleep(forTimeInterval: 0.02)
}
if (try? Data(contentsOf: request)) == data { try? fm.removeItem(at: request) }
try? fm.removeItem(at: pending)
fail("No reply. Check Ruru in the logged-in owner's macOS session before retrying.")
