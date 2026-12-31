import CryptoKit
import Foundation

enum ConsolePage {
    static let names = [
        "Overview", "Services", "Monitors", "Locations", "Internet", "Incidents", "Activity", "Remote Access",
        "Users", "Settings",
    ]
    // Lucide 0.469.0 fingerprint, grouped from the centre out for the sign-in animation.
    private static let fingerprint = [
        "M12 10a2 2 0 0 0-2 2c0 1.02-.1 2.51-.26 4M14 13.12c0 2.38 0 6.38-1 8.88M8.65 22c.21-.66.45-1.32.57-2",
        "M5 19.5C5.5 18 6 15 6 12a6 6 0 0 1 .34-2M9 6.8a6 6 0 0 1 9 5.2v2M17.29 21.02c.12-.6.43-2.3.5-3.02",
        "M2 12a10 10 0 0 1 18-6M21.8 16c.2-2 .131-5.354 0-6M2 16h.01",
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
        // Lucide 0.469.0 rotate-cw. See Lucide-LICENSE.txt.
        "M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8M21 3v5h-5",
        "M4 12l5 6L20 5", "M5 5h14v14H5z", "M4 7h16l-4-4M20 17H4l4 4",
        "M6 9l6 6 6-6", "M12 2l9 4v6q0 6-9 10-9-4-9-10V6zM7 11l4 4 6-7",
        fingerprint.joined(),
        "M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2M13 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0M17 3a4 4 0 0 1 0 8M22 21v-2a4 4 0 0 0-3-4",
        "M9 6l6 6-6 6", "M4 12h16M10 6l-6 6 6 6",
        "M12 9v4m0 4h.01M12 3L2 21h20z", "M10 3a7 7 0 1 1 0 14 7 7 0 0 1 0-14m5 12 6 6",
        "M5 5h10v4M15 15v4H5V5m6 7h10m-4-4 4 4-4 4",
    ]
    static let passkeyIcon = icon(19)
    static let signInIcon = """
        <svg aria-hidden=true viewBox="0 0 24 24">
        <path d="\(paths[19])"/>
        <g>\(fingerprint.map { "<path d='\($0)'/>" }.joined())</g>
        </svg>
        """
    static func icon(_ n: Int) -> String {
        "<svg aria-hidden=true viewBox='0 0 24 24'><path d='\(paths[n])'/></svg>"
    }
    /// A locator is for navigation only. It confers no access and contains no raw identifier.
    static func routeID(_ page: String, _ id: String) -> String {
        SHA256.hash(data: Data("\(page)/\(id)".utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
    static func link(_ page: String, _ text: String, _ service: String = "", css: String = "link") -> String {
        let ref = service.isEmpty ? "" : " data-ref='\(routeID("Services", service))'"
        return "<button class='\(css)' data-page='\(page.escaped)' data-service='\(service.escaped)'\(ref)>\(text)</button>"
    }
    static func destination(_ page: String, _ id: String, _ label: String, css: String = "link") -> String {
        "<button class='\(css)' data-page='\(page)' data-ref='\(routeID(page, id))'>\(label)</button>"
    }
    static let groups = [
        ("Workspace", ["Overview", "Services", "Incidents", "Monitors", "Activity"]),
        ("Administration", ["Remote Access", "Users", "Settings"])
    ]
    static func parent(_ page: String) -> String {
        switch page {
        case "Manage", "Choose": "Services"
        case "Audit Log": "Activity"
        case "Internet", "Locations": "Monitors"
        case "Notifications", "Passkeys", "Storage": "Settings"
        default: page
        }
    }
    static func nav(_ page: String, bottom: Bool = false, more: Bool = false, incidents: Int = 0) -> String {
        let current = parent(page)
        let mobile = Array(groups[0].1.prefix(4))
        func item(_ name: String) -> String {
            let selected = current == name || (name == "More" && !mobile.contains(current))
            let symbol = ["Incidents": 23, "Users": 20, "Settings": 8, "More": 10][name] ?? names.firstIndex(of: name) ?? 0
            let count = name == "Incidents" && incidents > 0
                ? "<span class=incidentCount>\(incidents)<span class=sr> open \(incidents == 1 ? "incident" : "incidents")</span></span>" : ""
            let label = icon(symbol) + "<span>\(name)</span>" + count + (more ? icon(21) : "")
            return "<button class='\(selected ? "selected" : "")' data-page='\(name)'"
                + (selected ? " aria-current=page" : "") + ">\(label)</button>"
        }
        if bottom { return (mobile + ["More"]).map(item).joined() }
        return groups.map { title, items in
            let pages = more ? items.filter { !mobile.contains($0) } : items
            return "<div class=navGroup><b>\(title)</b>" + pages.map(item).joined() + "</div>"
        }.joined()
    }
    static let wordmark = "<span>Ruru<span class=brand-dot aria-hidden=true>.</span></span>"
    static let brand = "<b class=brand><img src=/owl.png alt=''>\(wordmark)</b>"
    static let appearance = """
        <label class=appearance>Appearance<select id=appearance>
        <option value=system>System</option><option value=light>Light</option><option value=dark>Dark</option>
        </select></label>
        """
    static func shell(_ page: String, _ content: String, title: String = "", user: ConsoleIdentity? = nil, incidents: Int = 0) -> String {
        let scope = permission?.scope ?? .read
        let account = "<i>\(passkeyIcon)</i><span>\(user?.name.escaped ?? "Owner")<small>\(user?.isOwner == false ? "Admin" : "Owner") · Passkey</small></span>"
        let access = scope == .full ? "" : link("Remote Access", icon(18) + scope.title, css: "access")
        let context = parent(page)
        let crumb = !title.isEmpty ? link("Overview", "Overview") + icon(21) + link("Choose", "Services")
            : context == page ? "" : link(context, context) + icon(21) + page.escaped
        return """
            <a class=skip tabindex=0 href=#content>Skip to content</a>
            <aside>\(brand)<nav aria-label=Main>\(nav(page, incidents: incidents))</nav>
            <footer>\(link("Users", account, css: "profile"))\(form("logout", icon(25) + "<span class=sr>Sign out</span>"))</footer></aside>
            <main><header>\(brand)<span class=crumb>\(crumb)</span>
            \(access)<div class=connection><b id=connection>Management connected</b><small id=fresh>Just updated</small></div>
            <button id=refresh aria-label="Refresh view" title="Refresh view">\(icon(13))</button></header>
            <div id=warning role=status></div><div id=content tabindex=-1>\(content)</div>
            </main><nav class=bottom aria-label=Mobile>\(nav(page, bottom: true, incidents: incidents))</nav>
            """
    }

    enum Tone: String { case good, warn, bad, quiet, accent }
    static func badge(_ text: String, _ tone: Tone = .quiet) -> String {
        "<span class='badge \(tone.rawValue)'>\(text.escaped)</span>"
    }
    static func empty(_ title: String, _ detail: String, _ symbol: Int, _ action: String = "") -> String {
        "<div class=empty><i>\(icon(symbol))</i><div><b>\(title.escaped)</b><small>\(detail.escaped)</small></div>\(action)</div>"
    }
    static func section(_ title: String, _ action: String, _ content: String) -> String {
        "<section><div class=row><h2>\(title.escaped)</h2>\(action)</div>\(content)</section>"
    }
    static func filters(_ placeholder: String, _ options: [String], sort: Bool = false) -> String {
        let category = options.isEmpty ? "" : select("Show", "category", (["All"] + options).map { ($0, $0) })
        let order = sort ? select("Sort by", "sort", [("status","Status"), ("name","Name"), ("latency","Latency"), ("recent","Last check")]) : ""
        return """
            <div class=filters><label class=search>\(icon(24))<input type=search id=filter aria-label="\(placeholder.escaped)" placeholder="\(placeholder.escaped)"></label>
            \(category)\(order)</div>
            <p id=noResults hidden>No matching results. Try another search or filter.</p>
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
    // Mirror the five routes around the owl. The pulses on each side have independent timing.
    private static let loginConnections: String = {
        let routes = [
            ("M-354 -167H-296C-195 -167 -221 -44 -112 -44H-34", -354, -167),
            ("M-660 -87H-354C-256 -87 -267 -22 -160 -22H-34", -419, -87),
            ("M-680 0H-34", -314, 0),
            ("M-654 91H-378C-275 91 -269 22 -152 22H-34", -420, 91),
            ("M-395 176H-372C-261 176 -294 44 -160 44H-34", -395, 176),
        ]
        let paths = routes.enumerated().map { index, route in
            "<path id='wire\(index)' pathLength='100' d='\(route.0)'/>"
        }.joined()
        let lines = routes.enumerated().map { index, route in
            """
            <g>
            <use class=wire href='#wire\(index)'/>
            <g class=pulse>
                <use class=trail href='#wire\(index)'/><use class=beam href='#wire\(index)'/><use class=tip href='#wire\(index)'/>
            </g>
            <g transform='translate(\(route.1) \(route.2))'>
                <circle class=socket r='7'/><circle fill='currentColor' r='3'/>
            </g>
            </g>
            """
        }.joined()
        return """
            <svg class=loginConnections viewBox="-680 -240 1360 480" preserveAspectRatio="none">
            <defs>\(paths)</defs>
            <g class=leftWires>\(lines)</g><g class=rightWires transform="scale(-1 1)">\(lines)</g>
            </svg>
            """
    }()

    // Ruru's unframed layers from ruru.icon/Assets, with Lucide 0.469.0 shield-check (Lucide-LICENSE.txt).
    private static let loginArt = """
        <div class=loginArt aria-hidden=true>
        \(loginConnections)
        <svg class=loginOwl viewBox="108 165 816 725">
        <defs>
            <radialGradient id="plumage" cx=".42" cy=".17" r=".93">
                <stop stop-color="#eae6ff"/><stop offset=".54" stop-color="#b8b4ec"/><stop offset="1" stop-color="#6e67ae"/>
            </radialGradient>
            <linearGradient id="wing" x2="1" y2="1">
                <stop stop-color="#e0ddff"/><stop offset="1" stop-color="#9691d0"/>
            </linearGradient>
            <linearGradient id="enamel" x2=".35" y2="1">
                <stop stop-color="#ffc564"/><stop offset="1" stop-color="#fa6725"/>
            </linearGradient>
            <path id="shield" d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"/>
        </defs>
        <path fill="url(#plumage)" d="M252 275C252 242 266 216 292 208C322 214 350 228 372 238C430 205 560 205 618 238C640 228 668 214 698 208C724 216 738 242 738 275C738 330 772 400 768 480C764 570 700 680 600 740C540 778 480 795 420 798C300 806 205 760 180 670C160 595 190 490 225 420C245 380 252 330 252 275Z"/>
        <path fill="url(#wing)" d="M193.6 661.6C211.2 626.4 281.6 608.8 334.4 615.8C396 624.6 429.4 666 424.2 710C418.9 758.4 369.6 789.2 316.8 815.6C286 831.4 257 844.6 237.6 848.2C225.3 849.9 215.6 842.9 209.4 830.6C184.8 784.8 171.6 714.4 193.6 661.6Z"/>
        <path fill="#fff" d="M497 330C460 300 420 292 385 292C310 292 258 345 258 418C258 485 325 535 415 560C445 568 472 572 497 572C522 572 549 568 579 560C669 535 736 485 736 418C736 345 684 292 609 292C574 292 534 300 497 330Z"/>
        <g fill="#34305b">
            <g class="owlEyes">
                <circle cx="392" cy="428" r="44"/><circle cx="602" cy="428" r="44"/>
            </g>
            <path d="M467 470C467 458 477 452 497 452C517 452 527 458 527 470C527 482 512 508 503 520C500 524 494 524 491 520C482 508 467 482 467 470Z"/>
        </g>
        <g transform="translate(720 667) scale(15.25) translate(-12 -12)">
            <g class="lucide lucide-shield-check">
                <use href="#shield" fill="url(#enamel)" stroke="#ff8b32" stroke-width="1.65"/>
                <use href="#shield" stroke="#ffdc9a" stroke-width=".38" transform="translate(1.42 1.14) scale(.882 .9)"/>
                <path stroke="#fff" stroke-width="2.05" d="m9 12 2 2 4-4"/>
            </g>
        </g>
        </svg>
        </div>
        """
    private static let invitationForm = """
        <details><summary>Set up with an invitation\(icon(17))</summary>
        <label>Invitation from the owner or Ruru Mac<input type=password autocomplete=off id=token></label>
        <button id=register>\(passkeyIcon) Register a passkey</button></details>
        """
    private static func document(_ invitationAvailable: Bool) -> String {
        """
        <!doctype html><html lang=en><head><meta charset=utf-8>
        <meta name=viewport content="width=device-width,initial-scale=1,viewport-fit=cover">
        <meta name=apple-mobile-web-app-capable content=yes><link rel=apple-touch-icon href=/owl.png>\n        <title>Ruru</title><link rel=icon href=/owl.png><link rel=stylesheet href=/console.css>
        <script defer src=/console.js></script></head><body>
        <div id=app><div class=loading role=status>Connecting to Ruru…</div></div>
        <div id=notice role=status></div><dialog id=box aria-labelledby=dialogTitle></dialog>
        <template id=login><main class=welcome>
        <div class=signInPanel>
        \(loginArt)
        <h1>Welcome to \(wordmark)</h1>
        <p>Sign in to manage your services.</p>
        <div class=signInActions>
        <button class=primary id=signin>\(signInIcon) Sign in with passkey</button>
        <div id=invitation>\(invitationAvailable ? invitationForm : "")</div>
        </div></div>
        </main></template></body></html>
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
