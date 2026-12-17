import Foundation

enum ConsolePage {
    static let names = [
        "Overview", "Services", "Monitors", "Locations", "Internet", "Incidents", "Activity", "Remote Access",
        "Users", "Settings",
    ]
    static let paths = [
        "M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z",
        "M3 8l9-5 9 5-9 5zM3 12l9 5 9-5M3 16l9 5 9-5",
        "M2 12h5l3-8 4 16 3-8h5",
        "M19 10c0 5-7 11-7 11S5 15 5 10a7 7 0 1 1 14 0M14 10a2 2 0 1 1-4 0 2 2 0 1 1 4 0",
        "M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0M3 12h18M12 3q-8 9 0 18 8-9 0-18",
        "M4 17h16l-2-4V9a6 6 0 0 0-12 0v4zM10 20q2 2 4 0",
        "M2 11l3 3 3-3M5 13a8 8 0 1 1 2 5M13 7v5l3 2",
        "M4 4h16v12H4zM8 20h8M12 16v4",
        "M4 8h10m4 0h2M4 16h3m4 0h9M14 6h4v4h-4zM7 14h4v4H7z",
        "M4 12h16M12 4v16", "M4 12h1m6 0h1m6 0h1",
        "M2 4h20v13H2zM8 21h8M12 17v4",
        "M2 8h20v9H2zM6 12h.3M10 12h.3M18 12h.3",
        "M3 11a9 9 0 0 1 17-3l1 3-4-2M21 13a9 9 0 0 1-17 3l-1-3 4 2",
        "M4 12l5 6L20 5", "M5 5h14v14H5z", "M4 7h16l-4-4M20 17H4l4 4",
        "M6 9l6 6 6-6", "M12 2l9 4v6q0 6-9 10-9-4-9-10V6zM7 11l4 4 6-7",
        // SwiftBot WebUI · Lucide 0.469.0 fingerprint. See Lucide-LICENSE.txt.
        "M12 10a2 2 0 0 0-2 2c0 1.02-.1 2.51-.26 4"
            + "M14 13.12c0 2.38 0 6.38-1 8.88"
            + "M17.29 21.02c.12-.6.43-2.3.5-3.02"
            + "M2 12a10 10 0 0 1 18-6"
            + "M2 16h.01"
            + "M21.8 16c.2-2 .131-5.354 0-6"
            + "M5 19.5C5.5 18 6 15 6 12a6 6 0 0 1 .34-2"
            + "M8.65 22c.21-.66.45-1.32.57-2"
            + "M9 6.8a6 6 0 0 1 9 5.2v2",
        "M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2M13 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0M17 3a4 4 0 0 1 0 8M22 21v-2a4 4 0 0 0-3-4",
    ]
    static let passkeyIcon = icon(19)
    static func icon(_ n: Int) -> String {
        "<svg aria-hidden=true viewBox='0 0 24 24'><path d='\(paths[n])'/></svg>"
    }
    static func link(_ page: String, _ text: String, _ service: String = "", css: String = "link") -> String {
        "<button class='\(css)' data-page='\(page.escaped)' data-service='\(service.escaped)'>\(text)</button>"
    }
    static func nav(_ page: String, bottom: Bool = false) -> String {
        let primary = ["Overview", "Services", "Incidents"]
        let items = bottom ? primary + ["More"] : names
        return items.map { name in
            let selected = name == page || (name == "Activity" && page == "Audit Log")
                || (name == "More" && !primary.contains(page))
            let divider = !bottom && ["Incidents", "Remote Access"].contains(name) ? "<hr>" : ""
            let symbol = switch name {
            case "Users": 20
            case "Settings": 8
            case "More": 10
            default: names.firstIndex(of: name) ?? 0
            }
            return divider + link(name, icon(symbol) + name, css: selected ? "selected" : "")
        }.joined()
    }
    static let wordmark = "<span>Ruru<span class=brand-dot aria-hidden=true>.</span></span>"
    static let brand = "<b class=brand><img src=/owl.png alt=''>\(wordmark)</b>"
    static func shell(_ page: String, _ content: String, title: String = "", user: ConsoleIdentity? = nil) -> String {
        let crumb = title.isEmpty ? page : "\(page)　›　<strong>\(title.escaped)</strong>"
        return """
            <aside>\(brand)<nav>\(nav(page))</nav>
            <footer><hr>\(link("Settings", "<i>\(passkeyIcon)</i><span>\(user?.name.escaped ?? "Owner")<small>\(user?.isOwner == false ? "Admin" : "Owner") · Passkey</small></span>", css: "profile"))</footer></aside>
            <main><header><span>\(crumb)</span>\(brand)<small id=fresh>Updated just now</small></header>
            \(content)</main><nav class=bottom>\(nav(page,bottom:true))</nav>
            """
    }
    static func asset(_ path: String, invitationAvailable: Bool = false) -> ConsoleReply {
        switch path {
        case "/": .init(type: "text/html; charset=utf-8", body: Data(document(invitationAvailable).utf8))
        case "/invitation": .json(["html": invitationAvailable ? invitationForm : ""])
        case "/console.css": .init(type: "text/css", body: Data(styles.utf8))
        case "/console.js": .init(type: "text/javascript", body: Data(bridge.utf8))
        case "/owl.png", "/bot.png":
            .init(type: "image/png", body: path == "/owl.png" ? owl : bot)
        default: .init(status: 404)
        }
    }
    static func image(_ name: String) -> Data {
        Bundle.main.url(forResource: name, withExtension: "png").flatMap { try? Data(contentsOf: $0) } ?? Data()
    }
    static let owl = image("ruru-owl"), bot = image("ManagementSwiftBot")
    private static let invitationForm = """
        <details><summary>Set up with an invitation</summary>
        <label>Invitation from the owner or Ruru Mac<input type=password autocomplete=off id=token></label>
        <button id=register>\(passkeyIcon) Register a passkey</button></details>
        """
    private static func document(_ invitationAvailable: Bool) -> String {
        """
        <!doctype html><html lang=en><head><meta charset=utf-8>
        <meta name=viewport content="width=device-width,initial-scale=1,viewport-fit=cover">
        <title>Ruru</title><link rel=icon href=/owl.png><link rel=stylesheet href=/console.css>
        <script defer src=/console.js></script></head><body>
        <div id=app></div><div id=notice role=status></div><dialog id=box></dialog>
        <template id=login><div class=welcome><section>
        <img src=/owl.png alt=""><h1>\(wordmark)</h1><p>Sign in to manage your services.</p>
        <button class=primary id=signin>\(passkeyIcon) Sign in with passkey</button>
        <details><summary>Trouble signing in?</summary><p>Use a device or security key with your passkey. Check the address and unlock your device. For recovery, use Remote Access on the Ruru Mac.</p></details>
        <div id=invitation>\(invitationAvailable ? invitationForm : "")</div>
        </section></div></template></body></html>
        """
    }
}

extension String {
    var escaped: String {
        replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
