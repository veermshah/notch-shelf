import AppKit
import Foundation

/// A small guide per app, kept on this Mac and sent with questions about that app (layer 3 of the
/// app-knowledge plan). Built on first use from the app's menus and shortcuts (when Buddy may read
/// them) and the help book many Mac apps ship inside their bundle, then grown with "recipes": steps
/// that worked, saved when you tap This Worked. Rebuilt when the app's version changes.
///
/// Guides hold menus, help text and recipes. Never screenshots, window contents or document text.
/// Folder: ~/Library/Application Support/GoldenNotch/Guides/<bundle id>.md
enum AppGuides {
    struct Summary: Identifiable, Equatable {
        var id: String { bundleID }
        let bundleID: String
        let appName: String
        let version: String
        let recipes: Int
        let size: Int
        let url: URL
    }

    static let maxGuideBytes = 16_000
    static let maxRecipes = 25

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("GoldenNotch/Guides", isDirectory: true)
    }

    static func url(for bundleID: String) -> URL {
        let safe = bundleID.replacingOccurrences(of: "/", with: "_")
        return folder.appendingPathComponent("\(safe).md")
    }

    // MARK: Reading

    /// The guide for this app, building or rebuilding it first when it's missing or for another version.
    /// Call off the main thread: reading a help book touches the disk.
    static func guide(bundleID: String, appName: String, version: String?, appURL: URL?, menus: [String]) -> String? {
        let file = url(for: bundleID)
        let existing = try? String(contentsOf: file, encoding: .utf8)
        let currentVersion = version ?? "unknown"
        if let existing, header(existing)["version"] == currentVersion {
            // Menus can only be read with Accessibility; add them to a guide built without.
            if !menus.isEmpty, !existing.contains("\n## Menus\n") {
                let updated = insertSection("Menus", body: menus.joined(separator: "\n"), into: existing)
                write(updated, to: file)
                return updated
            }
            return existing
        }
        let recipes = existing.map { section("Recipes", in: $0) } ?? ""
        let built = build(bundleID: bundleID, appName: appName, version: currentVersion, appURL: appURL, menus: menus, recipes: recipes)
        write(built, to: file)
        return built
    }

    static func build(bundleID: String, appName: String, version: String, appURL: URL?, menus: [String], recipes: String) -> String {
        var text = "# \(appName) \(version)\n<!-- bundle: \(bundleID) | version: \(version) | built: \(ISO8601DateFormatter().string(from: Date())) -->\n"
        text += "A guide GoldenNotch keeps on this Mac for Buddy. Built from the app's menus and its bundled help.\n"
        if !menus.isEmpty {
            text += "\n## Menus\n" + menus.joined(separator: "\n") + "\n"
        }
        if let appURL, let help = helpBookText(appURL: appURL), !help.isEmpty {
            text += "\n## Help\n" + help + "\n"
        }
        text += "\n## Recipes\n" + recipes
        return trimmed(text)
    }

    /// The bundled help book, as one line per page: its title and opening text.
    static func helpBookText(appURL: URL, budget: Int = 7_000) -> String? {
        guard let bundle = Bundle(url: appURL),
              let folderName = bundle.object(forInfoDictionaryKey: "CFBundleHelpBookFolder") as? String,
              let resources = bundle.resourceURL else { return nil }
        let fm = FileManager.default
        let candidates = [
            resources.appendingPathComponent(folderName),
            resources.appendingPathComponent("en.lproj").appendingPathComponent(folderName),
            resources.appendingPathComponent("English.lproj").appendingPathComponent(folderName),
            resources.appendingPathComponent("Base.lproj").appendingPathComponent(folderName),
        ]
        guard let root = candidates.first(where: { fm.fileExists(atPath: $0.path) }) else { return nil }
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return nil }

        var lines: [String] = []
        var used = 0
        var seen = 0
        for case let file as URL in walker {
            // Prefer English pages when the help book is localized.
            let path = file.path
            if path.contains(".lproj/"), !(path.contains("/en.lproj/") || path.contains("/English.lproj/") || path.contains("/Base.lproj/")) { continue }
            guard ["html", "htm"].contains(file.pathExtension.lowercased()) else { continue }
            seen += 1
            if seen > 400 || used > budget { break }
            guard let data = try? Data(contentsOf: file), data.count < 400_000,
                  let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { continue }
            let title = firstMatch(#"<title[^>]*>(.*?)</title>"#, in: html).map(plain) ?? ""
            var body = html
            if let start = body.range(of: "<body", options: .caseInsensitive) { body = String(body[start.lowerBound...]) }
            let text = plain(body)
            guard !title.isEmpty || text.count > 40 else { continue }
            let line = "- \(title.isEmpty ? "Page" : title): \(text.prefix(260))"
            lines.append(line)
            used += line.count
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // MARK: Recipes

    /// Saves steps that worked, so the next answer to the same question is quick and consistent.
    static func addRecipe(bundleID: String, appName: String, version: String?, question: String, answer: String) {
        let file = url(for: bundleID)
        var text = (try? String(contentsOf: file, encoding: .utf8))
            ?? build(bundleID: bundleID, appName: appName, version: version ?? "unknown", appURL: nil, menus: [], recipes: "")
        let entry = "### \(oneLine(question, max: 160))\n\(oneLine(answer, max: 900))\n"
        var recipes = section("Recipes", in: text)
        // Newest first, one entry per question, capped.
        let entries = recipes.components(separatedBy: "### ").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .filter { !$0.hasPrefix(oneLine(question, max: 160) + "\n") }
        recipes = ([entry] + entries.prefix(maxRecipes - 1).map { "### " + $0 }).joined()
        text = replaceSection("Recipes", body: recipes, in: text)
        write(trimmed(text), to: file)
    }

    // MARK: Managing

    static func all() -> [Summary] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.filter { $0.pathExtension == "md" }.compactMap { file in
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            let info = header(text)
            let title = text.split(separator: "\n").first.map { String($0.dropFirst(2)) } ?? file.lastPathComponent
            let version = info["version"] ?? ""
            let name = version.isEmpty ? title : title.replacingOccurrences(of: " \(version)", with: "")
            return Summary(
                bundleID: info["bundle"] ?? file.deletingPathExtension().lastPathComponent,
                appName: name,
                version: version,
                recipes: section("Recipes", in: text).components(separatedBy: "### ").count - 1,
                size: text.utf8.count,
                url: file
            )
        }.sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
    }

    static func delete(_ bundleID: String) {
        try? FileManager.default.removeItem(at: url(for: bundleID))
    }

    /// Clears everything but the recipes, so the next question rebuilds the menus and help.
    static func rebuild(_ bundleID: String) {
        let file = url(for: bundleID)
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
        let rebuilt = replaceHeaderVersion(in: text)
        write(rebuilt, to: file)
    }

    // MARK: Text helpers

    static func header(_ text: String) -> [String: String] {
        guard let line = firstMatch(#"<!-- (.*?) -->"#, in: text) else { return [:] }
        var result: [String: String] = [:]
        for part in line.components(separatedBy: " | ") {
            let pair = part.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2 { result[pair[0]] = pair[1] }
        }
        return result
    }

    static func section(_ name: String, in text: String) -> String {
        guard let start = text.range(of: "\n## \(name)\n") else { return "" }
        let rest = text[start.upperBound...]
        if let end = rest.range(of: "\n## ") { return String(rest[..<end.lowerBound]) + "\n" }
        return String(rest)
    }

    private static func replaceSection(_ name: String, body: String, in text: String) -> String {
        guard let start = text.range(of: "\n## \(name)\n") else { return text + "\n## \(name)\n" + body }
        let rest = text[start.upperBound...]
        let end = rest.range(of: "\n## ")?.lowerBound ?? text.endIndex
        return String(text[..<start.upperBound]) + body + String(text[end...])
    }

    private static func insertSection(_ name: String, body: String, into text: String) -> String {
        if let help = text.range(of: "\n## Help\n") ?? text.range(of: "\n## Recipes\n") {
            return String(text[..<help.lowerBound]) + "\n## \(name)\n" + body + "\n" + String(text[help.lowerBound...])
        }
        return text + "\n## \(name)\n" + body + "\n"
    }

    private static func replaceHeaderVersion(in text: String) -> String {
        text.replacingOccurrences(of: #"version: [^|]*\|"#, with: "version: rebuild |", options: .regularExpression)
    }

    /// Keeps a guide under the size limit by cutting the help section first, then menus. Recipes stay.
    private static func trimmed(_ text: String) -> String {
        guard text.utf8.count > maxGuideBytes else { return text }
        var result = text
        for name in ["Help", "Menus"] where result.utf8.count > maxGuideBytes {
            let body = section(name, in: result)
            guard !body.isEmpty else { continue }
            let over = result.utf8.count - maxGuideBytes
            var lines = body.split(separator: "\n", omittingEmptySubsequences: false)
            var removed = 0
            while removed < over, !lines.isEmpty {
                removed += lines.removeLast().utf8.count + 1
            }
            result = replaceSection(name, body: lines.joined(separator: "\n") + "\n", in: result)
        }
        return result
    }

    private static func write(_ text: String, to file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? text.write(to: file, atomically: true, encoding: .utf8)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    /// HTML to one plain line: drops scripts, styles and tags, decodes the common entities.
    private static func plain(_ html: String) -> String {
        var text = html.replacingOccurrences(of: #"<(script|style)[^>]*>.*?</\1>"#, with: " ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, char) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&rsquo;", "'"), ("&ldquo;", "\""), ("&rdquo;", "\"")] {
            text = text.replacingOccurrences(of: entity, with: char)
        }
        return oneLine(text, max: 2000)
    }

    private static func oneLine(_ text: String, max: Int) -> String {
        let collapsed = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return String(collapsed.prefix(max))
    }
}
