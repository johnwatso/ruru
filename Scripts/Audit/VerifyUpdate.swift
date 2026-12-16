#!/usr/bin/env swift
import CryptoKit
import Foundation

// Verify a specific full update before extracting it. The public key comes
// from the trusted installed app, never the feed or the downloaded archive.
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Verification failed: \(message)\n".utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count == 5 else {
    fail("Usage: swift Scripts/Audit/VerifyUpdate.swift trusted.app appcast.xml update.zip expectedBuild")
}
do {
    let info = URL(fileURLWithPath: args[1]).appendingPathComponent("Contents/Info.plist")
    let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil) as? [String: Any]
    guard plist?["CFBundleIdentifier"] as? String == "dev.ruruapp.ruru",
          let encoded = plist?["SUPublicEDKey"] as? String,
          let keyData = Data(base64Encoded: encoded) else { fail("Missing trusted Ruru public key") }
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
    let feed = try XMLDocument(data: Data(contentsOf: URL(fileURLWithPath: args[2])),
                               options: [.nodeLoadExternalEntitiesNever])
    let archive = URL(fileURLWithPath: args[3])
    let namespace = "http://www.andymatuschak.org/xml-namespaces/sparkle"
    let entries = try feed.nodes(forXPath: "/rss/channel/item").compactMap { $0 as? XMLElement }.filter {
        $0.elements(forLocalName: "version", uri: namespace).first?.stringValue == args[4]
    }
    guard entries.count == 1, let item = entries.first,
          item.elements(forName: "enclosure").count == 1,
          let enclosure = item.elements(forName: "enclosure").first,
          let url = enclosure.attribute(forName: "url")?.stringValue,
          url == "https://github.com/johnwatso/ruru/releases/download/v\(item.elements(forLocalName: "shortVersionString", uri: namespace).first?.stringValue ?? "")/\(archive.lastPathComponent)",
          let length = enclosure.attribute(forName: "length")?.stringValue,
          let signature = enclosure.attribute(forLocalName: "edSignature", uri: namespace)?.stringValue,
          let bytes = Data(base64Encoded: signature) else { fail("Expected one matching Ruru release and archive") }
    let data = try Data(contentsOf: archive, options: .mappedIfSafe)
    guard data.count == Int(length), key.isValidSignature(bytes, for: data) else { fail("Length or signature mismatch") }
    print("Verified \(archive.lastPathComponent) against build \(args[4]) (\(data.count) bytes).")
} catch {
    fail(error.localizedDescription)
}
