#!/usr/bin/env swift
import Foundation

// The ShipHook runner receives no local DerivedData or GitHub credential.
// GitHub verifies the publisher's signature. Pin the repository owner's
// numeric identity and the single parent, then read only the immutable SHA.
struct Commit: Decodable {
    struct User: Decodable { let id: Int }
    struct Parent: Decodable { let sha: String }
    struct Detail: Decodable {
        struct Verification: Decodable { let verified: Bool; let reason: String }
        let verification: Verification
    }
    struct Change: Decodable { let filename, status: String }
    let sha: String
    let author, committer: User
    let commit: Detail
    let parents: [Parent]
    let files: [Change]
}

func revision(_ value: String) -> Bool {
    value.utf8.count == 40 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
}
let args = CommandLine.arguments
guard args.count == 3, revision(args[2]),
      let data = try? Data(contentsOf: URL(fileURLWithPath: args[1])), data.count <= 1_048_576,
      let record = try? JSONDecoder().decode(Commit.self, from: data),
      revision(record.sha), record.sha != args[2],
      record.author.id == 22411022, [19864447, 22411022].contains(record.committer.id),
      record.commit.verification.verified, record.commit.verification.reason == "valid",
      record.parents.map(\.sha) == [args[2]], record.files.count == 1,
      record.files[0].filename == "Documentation/Audit/Qualification/" + args[2] + ".json",
      record.files[0].status == "added" else {
    FileHandle.standardError.write(Data("error: Release blocked. Unverified qualification source.\n".utf8))
    exit(1)
}
print(record.sha)
