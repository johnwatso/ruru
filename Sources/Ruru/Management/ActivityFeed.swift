import Foundation

extension ConsoleEvent {
    /// Only group repetitions for one identity, without crossing an opposing transition
    /// or a time-range boundary. Preserve each source event in the disclosure.
    struct Group {
        let first: ConsoleEvent
        let ranges: [String]
        var others = [ConsoleEvent]()

        var html: String {
            let e = first
            let stamp = e.time.formatted(date: .abbreviated, time: .standard)
            let clock = UI.clockText(e.time)
            let day = Calendar.current.isDateInToday(e.time) ? "" : "<small>\(e.time.formatted(.dateTime.day().month(.abbreviated)))</small>"
            let times = others.last.map { " · \(others.count + 1) reports in \(UI.age(e.time.timeIntervalSince($0.time)))" } ?? ""
            let history = ([e] + others).map { record in
                let instant = record.time.formatted(date: .abbreviated, time: .standard)
                return "<small>\(instant) · \(record.category) · \(record.kind.escaped) · \(record.detail.escaped)</small>"
            }.joined()
            let hidden = ranges.contains("recent") ? "" : " hidden"
            return """
                <details class='moment \(e.tone.rawValue)' data-record='feed-\(e.recordKey)' data-stable='feed-\(e.recordKey)'
                data-ranges='\(ranges.joined(separator: " "))'\(hidden)>
                <summary><time title='\(stamp.escaped)'>\(clock)\(day)</time><span class=pin></span>
                <span><b>\(e.title.escaped)\(times)</b><small>\(e.detail.escaped)</small></span></summary>
                <div class=provenance>\(history)</div></details>
                """
        }
    }

    static func groups(_ events: [ConsoleEvent], now: Date, calendar: Calendar = .current) -> [Group] {
        let today = calendar.startOfDay(for: now)
        let startDay = calendar.component(.hour, from: now) < 18 ? calendar.date(byAdding: .day, value: -1, to: today) ?? today : today
        let start = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: startDay) ?? startDay
        let next = calendar.date(byAdding: .day, value: 1, to: startDay) ?? today
        let end = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: next) ?? next
        var groups = [Group]()
        var latest = [String: Int]()
        for e in events where !e.routine && e.time <= now {
            let age = now.timeIntervalSince(e.time)
            var ranges = ["retained"]
            if age <= 86400 { ranges.append("day") }
            if age <= 3600 { ranges.append("hour") }
            if e.time >= start && e.time < end { ranges.append("night") }
            let key = e.category + "/" + e.subject + "/" + (e.node ?? "")
            if !e.subject.isEmpty, e.category != "Ownership", let index = latest[key] {
                let group = groups[index]
                if group.first.kind == e.kind, group.first.title == e.title,
                   group.first.time.timeIntervalSince(e.time) <= 180,
                   group.ranges.filter({ $0 != "recent" }) == ranges {
                    groups[index].others.append(e)
                    continue
                }
            }
            if groups.count < 6 { ranges.append("recent") }
            latest[key] = groups.count
            groups.append(.init(first: e, ranges: ranges))
        }
        return groups
    }
}

extension ConsolePage {
    /// Timeline labels must remain chronological on hosts set to a 12-hour clock.
    /// The incident and receipt labels can also span midnight.
    static func clockText(_ date: Date, seconds: Bool = true, includeDay: Bool = false,
                          calendar: Calendar = .current) -> String {
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        guard let h = time.hour, let m = time.minute, let s = time.second else { return "Unknown time" }
        let value = seconds ? String(format: "%02d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", h, m)
        if includeDay && !calendar.isDateInToday(date) {
            return date.formatted(date: .abbreviated, time: .omitted) + " · " + value
        }
        return value
    }

    static func eventFeed(_ entries: [ConsoleEvent], service: String?, reliability: String = "") -> String {
        let groups = ConsoleEvent.groups(entries, now: Date())
        let link = link("Activity", "View activity" + icon(21), service ?? "")
        guard !groups.isEmpty else {
            return section("Recent activity", link, "<p>No changes recorded yet.</p>")
        }
        if service == nil {
            return section("Recent activity", link, groups.prefix(6).map(\.html).joined() + reliability)
        }
        let selector = """
            <select id=range aria-label="Service timeline range">
            <option value=recent>Recent</option><option value=hour>Last hour</option>
            <option value=night>Overnight</option><option value=day>Last 24 hours</option>
            <option value=retained>Retained</option></select>
            """
        let zone = TimeZone.current.abbreviation() ?? "Local time"
        let footer = "<div class='row feedFoot'><small>\(zone.escaped) · Overnight 18:00–06:00</small>\(link)</div>"
        let hint = groups.count > 60 ? "<small>Latest 60 changes shown. Open Activity for earlier events.</small>" : ""
        return section("Service timeline", selector, groups.prefix(60).map(\.html).joined()
            + "<p id=rangeEmpty hidden>No retained changes in this period.</p>" + hint + footer)
    }
}
