import AppKit
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Hides private text in a screenshot before you share it: email addresses, phone, card, account and
/// Social Security numbers, IBANs, keys and tokens, whatever follows a label like "Password:", plus
/// any words you list. Money amounts are left alone. The text is found on this Mac (Vision) and
/// covered with solid black, which can't be undone the way a blur can. Your original file is never changed.
enum Redactor {
    /// One piece of text found in the picture. `rect` is in 0...1 with the origin at the top left.
    struct Region: Equatable {
        let rect: CGRect
        /// Hidden unless you choose otherwise.
        let sensitive: Bool
    }

    // MARK: What counts as private

    private static let email = try! NSRegularExpression(pattern: "[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}", options: [.caseInsensitive])
    /// Phone, card and account numbers: 10 to 19 digits, with the usual separators.
    private static let longNumber = try! NSRegularExpression(pattern: "(?<![\\w.])\\+?\\d(?:[ ().-]{0,2}\\d){9,18}(?![\\w])")
    /// US Social Security numbers written the usual way.
    private static let ssn = try! NSRegularExpression(pattern: "(?<![\\w-])\\d{3}[- ]\\d{2}[- ]\\d{4}(?![\\w-])")
    /// International bank account numbers.
    private static let iban = try! NSRegularExpression(pattern: "\\b[A-Z]{2}\\d{2}(?: ?[A-Z0-9]{4}){2,7}(?: ?[A-Z0-9]{1,4})?\\b")
    /// Whatever follows a label like "Password:" or "CVV =" on the same line.
    private static let labelled = try! NSRegularExpression(
        pattern: "\\b(?:pass(?:word|code|phrase)?|passwd|pwd|pin|cvv2?|cvc2?|security code|ssn|social security(?: number| no\\.?)?|routing(?: number| no\\.?)?|account(?: number| no\\.?)?|acct(?: no\\.?)?|iban|swift|bic|secret(?: key)?|token|api[ _-]?key|access key|private key|exp(?:iry|ires|iration)?(?: date)?)\\s*[:=]\\s*(\\S+)",
        options: [.caseInsensitive])
    private static let date = try! NSRegularExpression(pattern: "\\d{4}[-/.]\\d{1,2}[-/.]\\d{1,2}|\\d{1,2}[-/.]\\d{1,2}[-/.]\\d{4}")

    /// The parts of one line of text to hide. `keep` wins over everything; `always` adds your own words.
    static func sensitiveRanges(in line: String, keep: [String] = [], always: [String] = []) -> [Range<String.Index>] {
        let whole = NSRange(line.startIndex..., in: line)
        var found: [Range<String.Index>] = []
        func add(_ range: NSRange) {
            if let r = Range(range, in: line) { found.append(r) }
        }
        email.enumerateMatches(in: line, range: whole) { match, _, _ in
            if let match { add(match.range) }
        }
        longNumber.enumerateMatches(in: line, range: whole) { match, _, _ in
            guard let match, let r = Range(match.range, in: line) else { return }
            let text = String(line[r])
            // Dates and times are long runs of digits too.
            if date.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil { return }
            add(match.range)
        }
        ssn.enumerateMatches(in: line, range: whole) { match, _, _ in
            if let match { add(match.range) }
        }
        iban.enumerateMatches(in: line, range: whole) { match, _, _ in
            if let match { add(match.range) }
        }
        labelled.enumerateMatches(in: line, range: whole) { match, _, _ in
            if let match, match.numberOfRanges > 1 { add(match.range(at: 1)) }
        }
        // Keys and tokens: one unbroken word that looks like a secret.
        var index = line.startIndex
        while index < line.endIndex {
            guard !line[index].isWhitespace else { index = line.index(after: index); continue }
            let end = line[index...].firstIndex(where: \.isWhitespace) ?? line.endIndex
            let word = String(line[index..<end])
            if word.count >= 20, ClipboardHistory.looksSecret(word) { found.append(index..<end) }
            index = end
        }
        for word in always where !word.isEmpty {
            var from = line.startIndex
            while let r = line.range(of: word, options: [.caseInsensitive], range: from..<line.endIndex) {
                found.append(r)
                from = r.upperBound
            }
        }
        let kept = keep.map { $0.lowercased() }.filter { !$0.isEmpty }
        let filtered = found.filter { range in
            let text = line[range].lowercased()
            return !kept.contains { text.contains($0) || $0.contains(text) }
        }
        // Merge overlaps, in reading order.
        var merged: [Range<String.Index>] = []
        for range in filtered.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    // MARK: Finding text

    /// Every piece of text in the picture: the private parts, and each other line (so you can hide those too).
    static func regions(in image: CGImage, keep: [String], always: [String]) -> [Region] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        var regions: [Region] = []
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let line = candidate.string
            let ranges = sensitiveRanges(in: line, keep: keep, always: always)
            if ranges.isEmpty {
                regions.append(Region(rect: flipped(observation.boundingBox), sensitive: false))
                continue
            }
            for range in ranges {
                let box = (try? candidate.boundingBox(for: range))?.boundingBox ?? observation.boundingBox
                regions.append(Region(rect: flipped(box), sensitive: true))
            }
        }
        return regions
    }

    private static func flipped(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }

    // MARK: Covering it

    static func cover(_ rects: [CGRect], in image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        for rect in rects {
            // Context origin is bottom left. A little margin so no edge of a letter shows.
            let w = rect.width * CGFloat(width), h = rect.height * CGFloat(height)
            let box = CGRect(x: rect.minX * CGFloat(width), y: (1 - rect.maxY) * CGFloat(height), width: w, height: h)
                .insetBy(dx: -max(2, h * 0.12), dy: -max(2, h * 0.12))
            context.addPath(CGPath(roundedRect: box, cornerWidth: min(4, box.height / 4), cornerHeight: min(4, box.height / 4), transform: nil))
            context.fillPath()
        }
        return context.makeImage()
    }

    static func load(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    @discardableResult
    static func writePNG(_ image: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return false }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return true
    }
}

// MARK: Screenshots, with private text hidden

extension ScreenshotStore {
    /// What was found in one screenshot.
    struct Analysis {
        let regions: [Redactor.Region]
        let modified: Date?
    }

    /// What to share for a screenshot: the copy with private text covered, or the original when
    /// nothing is hidden (or hiding is off). `hidden` is how many pieces were covered.
    struct Shareable {
        let url: URL
        let hidden: Int
    }

    private static let redactQueue = DispatchQueue(label: "goldennotch.redact", qos: .userInitiated)
    private static var analyses: [URL: Analysis] = [:]
    /// Your own choice for a screenshot: which regions (by index) are hidden.
    private static var choices: [URL: Set<Int>] = [:]

    private static var redactedFolder: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("GoldenNotch/redacted", isDirectory: true)
    }

    /// Removes covered copies older than a day (they are made again when needed).
    static func cleanRedactedCopies() {
        redactQueue.async {
            let fm = FileManager.default
            for url in (try? fm.contentsOfDirectory(at: redactedFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if Date().timeIntervalSince(date) > 86_400 { try? fm.removeItem(at: url) }
            }
        }
    }

    /// Runs on the redaction queue.
    private static func analysis(for url: URL) -> Analysis? {
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let cached = analyses[url], cached.modified == modified { return cached }
        guard let image = Redactor.load(url) else { return nil }
        let result = Analysis(regions: Redactor.regions(in: image, keep: Prefs.redactKeep, always: Prefs.redactAlways), modified: modified)
        analyses[url] = result
        choices[url] = nil
        return result
    }

    private static func hiddenIndexes(_ url: URL, _ analysis: Analysis) -> Set<Int> {
        choices[url] ?? Set(analysis.regions.indices.filter { analysis.regions[$0].sensitive })
    }

    /// Runs on the redaction queue.
    private static func shareableNow(_ url: URL, force: Bool) -> Shareable {
        guard force || Prefs.redactShots, let analysis = analysis(for: url) else { return Shareable(url: url, hidden: 0) }
        let hidden = hiddenIndexes(url, analysis).sorted()
        guard !hidden.isEmpty, let image = Redactor.load(url),
              let covered = Redactor.cover(hidden.map { analysis.regions[$0].rect }, in: image) else { return Shareable(url: url, hidden: 0) }
        let fm = FileManager.default
        try? fm.createDirectory(at: redactedFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let out = redactedFolder.appendingPathComponent(url.deletingPathExtension().lastPathComponent + " (private text hidden).png")
        guard Redactor.writePNG(covered, to: out) else { return Shareable(url: url, hidden: 0) }
        return Shareable(url: out, hidden: hidden.count)
    }

    /// The file to copy, drag or attach. Calls back on the main thread.
    func shareable(_ shot: Shot, completion: @escaping (Shareable) -> Void) {
        Self.redactQueue.async {
            let result = Self.shareableNow(shot.url, force: false)
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// For a drag, which asks for the file from another thread and waits.
    func shareableBlocking(_ shot: Shot) -> Shareable {
        Self.redactQueue.sync { Self.shareableNow(shot.url, force: false) }
    }

    /// Everything found in a screenshot and which parts are hidden now, for choosing by hand.
    func regions(_ shot: Shot, completion: @escaping ([Redactor.Region], Set<Int>) -> Void) {
        Self.redactQueue.async {
            guard let analysis = Self.analysis(for: shot.url) else {
                DispatchQueue.main.async { completion([], []) }
                return
            }
            let hidden = Self.hiddenIndexes(shot.url, analysis)
            DispatchQueue.main.async { completion(analysis.regions, hidden) }
        }
    }

    /// Remembers your choice for this screenshot (until GoldenNotch quits or the file changes).
    func setHidden(_ hidden: Set<Int>, for shot: Shot) {
        Self.redactQueue.async { Self.choices[shot.url] = hidden }
    }

    /// Forgets what was found, so changed settings (your "never hide" and "always hide" words) apply.
    static func forgetAnalyses() {
        redactQueue.async { analyses.removeAll(); choices.removeAll() }
    }

    /// Copies the screenshot with your current choice of hidden text (even when automatic hiding is off).
    func copyShareable(_ shot: Shot, force: Bool = false, completion: @escaping (Int) -> Void) {
        Self.redactQueue.async {
            let result = Self.shareableNow(shot.url, force: force)
            DispatchQueue.main.async {
                let board = NSPasteboard.general
                board.clearContents()
                var objects: [NSPasteboardWriting] = []
                if let image = NSImage(contentsOf: result.url) { objects.append(image) }
                objects.append(result.url as NSURL)
                board.writeObjects(objects)
                completion(result.hidden)
            }
        }
    }
}

// MARK: Covering private text in a new screenshot as it is saved

extension ScreenshotStore {
    /// Untouched originals of screenshots that were covered, kept for a week.
    private static var originalsFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("GoldenNotch/screenshot-originals", isDirectory: true)
    }

    private static func originalURL(for url: URL) -> URL {
        originalsFolder.appendingPathComponent(url.lastPathComponent)
    }

    func hasOriginal(_ shot: Shot) -> Bool {
        FileManager.default.fileExists(atPath: Self.originalURL(for: shot.url).path)
    }

    /// Covers private text in the file itself (PNG only, the format macOS saves). The original goes to
    /// a private folder first; if that copy can't be made, the file is left alone. Calls back on the
    /// main thread with whether the file changed.
    func redactOnCapture(_ shot: Shot, completion: @escaping (Bool) -> Void) {
        guard Prefs.redactOnCapture, shot.url.pathExtension.lowercased() == "png" else { completion(false); return }
        Self.redactQueue.async {
            let changed = Self.coverInPlace(shot.url)
            DispatchQueue.main.async { completion(changed) }
        }
    }

    private static func coverInPlace(_ url: URL) -> Bool {
        guard let analysis = analysis(for: url) else { return false }
        let hidden = analysis.regions.filter(\.sensitive).map(\.rect)
        guard !hidden.isEmpty, let image = Redactor.load(url), let covered = Redactor.cover(hidden, in: image) else { return false }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: originalsFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let keep = originalURL(for: url)
            try? fm.removeItem(at: keep)
            try fm.copyItem(at: url, to: keep)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keep.path)
            // Written over the same file (not swapped in), so its dates and screenshot tag stay.
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return false }
            CGImageDestinationAddImage(destination, covered, nil)
            guard CGImageDestinationFinalize(destination) else { return false }
            try (data as Data).write(to: url)
        } catch {
            Log.error("screenshots", "Couldn't cover private text in a new screenshot: \(error.localizedDescription)")
            return false
        }
        analyses[url] = nil
        Log.info("screenshots", "Covered \(hidden.count) piece(s) of private text in a new screenshot")
        return true
    }

    /// Puts the untouched original back.
    func restoreOriginal(_ shot: Shot) {
        Self.redactQueue.async { [weak self] in
            let keep = Self.originalURL(for: shot.url)
            guard let data = try? Data(contentsOf: keep), (try? data.write(to: shot.url)) != nil else { return }
            try? FileManager.default.removeItem(at: keep)
            Self.analyses[shot.url] = nil
            DispatchQueue.main.async { self?.forgetThumbnail(shot) }
        }
    }

    /// Originals older than a week are deleted.
    static func cleanOriginals() {
        redactQueue.async {
            let fm = FileManager.default
            for url in (try? fm.contentsOfDirectory(at: originalsFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if Date().timeIntervalSince(date) > 7 * 86_400 { try? fm.removeItem(at: url) }
            }
        }
    }
}
