import Combine
import Foundation

/// Lyrics with a time on every line, read from the LRC format ("[01:23.45] words").
struct SyncedLyrics: Equatable {
    struct Line: Equatable, Identifiable {
        let id: Int
        let time: Double
        let text: String
    }

    let lines: [Line]

    /// Nil when there isn't a single timed line in the text.
    init?(lrc: String) {
        var found: [(time: Double, text: String)] = []
        var offset = 0.0
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var times: [Double] = []
            // A repeated line, like a chorus, can carry several times: [00:10.00][01:10.00] words
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = Self.seconds(tag) {
                    times.append(time)
                } else if tag.lowercased().hasPrefix("offset:"), let shift = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    // In thousandths of a second; positive means the words should come sooner.
                    offset = shift / 1000
                } else if times.isEmpty {
                    // Another tag, like [ar:Artist]. A line of its own, with nothing to show.
                    rest = ""
                    break
                } else {
                    break
                }
                rest = rest[rest.index(after: close)...]
            }
            guard !times.isEmpty else { continue }
            let text = Self.withoutWordTimes(String(rest)).trimmingCharacters(in: .whitespaces)
            found += times.map { (time: $0, text: text) }
        }
        guard found.contains(where: { !$0.text.isEmpty }) else { return nil }
        let sorted = found.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
        lines = sorted.enumerated().map { Line(id: $0.offset, time: max($0.element.element.time - offset, 0), text: $0.element.element.text) }
    }

    /// The line being sung, or nil before the first one.
    func index(at seconds: Double) -> Int? {
        var low = 0
        var high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].time <= seconds { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? nil : low - 1
    }

    /// "1:02.5", "01:02.50" or "01:02:50" as seconds.
    static func seconds(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3, let minutes = Int(parts[0]), minutes >= 0 else { return nil }
        if parts.count == 3 {
            guard let seconds = Int(parts[1]), let hundredths = Double("0.\(parts[2])"), seconds < 60 else { return nil }
            return Double(minutes * 60 + seconds) + hundredths
        }
        guard parts[1].first?.isNumber == true, let seconds = Double(parts[1]), seconds >= 0, seconds < 60 else { return nil }
        return Double(minutes * 60) + seconds
    }

    /// Some files time every word too: "<00:12.00> Hello <00:12.50> there". Only the words are kept.
    private static func withoutWordTimes(_ text: String) -> String {
        guard text.contains("<") else { return text }
        return text.replacingOccurrences(of: #"<\d+:\d+(\.\d+)?>\s*"#, with: "", options: .regularExpression)
    }
}

/// Lyrics that follow the song. Words saved with the song in Apple Music are used first; the rest are looked
/// up at lrclib.net, a free library that needs no account, and only if you turn that on. The request holds
/// the song's title, artist, album and length, and nothing about you. Kept in memory only.
final class LyricsService: ObservableObject {
    static let shared = LyricsService()

    struct Song: Equatable {
        var title: String
        var artist: String
        var album: String
        var duration: Double?
    }

    struct Result: Equatable {
        var synced: SyncedLyrics?
        var plain: String?
        var isEmpty: Bool { synced == nil && plain == nil }
    }

    @Published private(set) var synced: SyncedLyrics?
    @Published private(set) var plain: String?
    @Published private(set) var isLoading = false
    /// The words being sung right now, for the closed notch. Only kept up while that is turned on.
    @Published private(set) var currentLine: String?
    /// The Music section shows the words in place of the progress bar.
    @Published var isShown = Prefs.showLyrics {
        didSet { if isShown != oldValue, !SnapshotMode.isActive { UserDefaults.standard.set(isShown, forKey: Prefs.Extra.showLyrics) } }
    }

    var hasLyrics: Bool { synced != nil || plain != nil }

    private var songKey: String?
    private var track: NowPlayingService.Track?
    private var saved: [String: Result] = [:]
    private var order: [String] = []
    private var pausedUntil = Date.distantPast
    private var lookup: Task<Void, Never>?
    private var lineTimer: Timer?

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 12
        return URLSession(configuration: config)
    }()

    // MARK: Following the song

    /// The song, its position or its own lyrics changed.
    func update(track: NowPlayingService.Track?, embedded: String?) {
        self.track = track
        guard let track else {
            clear()
            return
        }
        if track.songKey != songKey {
            clear()
            songKey = track.songKey
            show(saved[track.songKey] ?? Result())
        }
        if let embedded, !embedded.isEmpty, synced == nil {
            let result = Result(synced: SyncedLyrics(lrc: embedded), plain: embedded)
            if result.synced != nil || plain == nil { show(result) }
        }
        if synced == nil { lookUpIfNeeded(track) }
        followLine()
    }

    private func clear() {
        lookup?.cancel()
        lookup = nil
        songKey = nil
        if isLoading { isLoading = false }
        show(Result())
        followLine()
    }

    private func show(_ result: Result) {
        if synced != result.synced { synced = result.synced }
        if plain != result.plain { plain = result.plain }
    }

    /// Keeps `currentLine` on the line being sung, waking up only when the next one starts.
    private func followLine() {
        lineTimer?.invalidate()
        lineTimer = nil
        guard Prefs.lyricsInNotch, let synced, let track, track.isPlaying, track.position != nil else {
            if currentLine != nil { currentLine = nil }
            return
        }
        let now = track.elapsed(at: Date())
        let index = synced.index(at: now)
        let text = index.map { synced.lines[$0].text } ?? ""
        let line = text.isEmpty ? nil : text
        if currentLine != line { currentLine = line }
        let next = index.map { $0 + 1 } ?? 0
        guard next < synced.lines.count else { return }
        let timer = Timer(timeInterval: max(synced.lines[next].time - now, 0.05), repeats: false) { [weak self] _ in self?.followLine() }
        RunLoop.main.add(timer, forMode: .common)
        lineTimer = timer
    }

    // MARK: Looking them up

    private func lookUpIfNeeded(_ track: NowPlayingService.Track) {
        guard Prefs.onlineLyrics, !SnapshotMode.isActive, lookup == nil, saved[track.songKey] == nil, Date() > pausedUntil,
              !track.title.isEmpty else { return }
        let key = track.songKey
        let songs = Self.guesses(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
        isLoading = true
        lookup = Task { @MainActor [weak self] in
            guard let self else { return }
            var result: Result? = Result()
            for song in songs {
                result = await self.fetch(song)
                // Nil is a failed connection: nothing learned, so nothing is remembered.
                guard let found = result, !Task.isCancelled else { break }
                if !found.isEmpty { break }
            }
            guard !Task.isCancelled, self.songKey == key else { return }
            self.lookup = nil
            self.isLoading = false
            guard let result else {
                // Offline or busy. Try again in a minute rather than with every update of the position.
                self.pausedUntil = max(self.pausedUntil, Date().addingTimeInterval(60))
                return
            }
            self.remember(result, for: key)
            if !result.isEmpty { self.show(Result(synced: result.synced, plain: result.plain ?? self.plain)) }
            self.followLine()
        }
    }

    private func remember(_ result: Result, for key: String) {
        saved[key] = result
        order.append(key)
        if order.count > 60 { saved[order.removeFirst()] = nil }
    }

    /// The exact song first, then a looser search. An empty result means the library doesn't have it.
    @MainActor
    private func fetch(_ song: Song) async -> Result? {
        guard let exact = Self.exactURL(song), let search = Self.searchURL(song) else { return Result() }
        guard let first = await answer(from: exact) else { return nil }
        if let found = try? JSONDecoder().decode(Found.self, from: first), found.result.synced != nil { return found.result }
        guard !Task.isCancelled, let second = await answer(from: search) else { return nil }
        let list = (try? JSONDecoder().decode([Found].self, from: second)) ?? []
        return Self.best(list, duration: song.duration)?.result ?? (try? JSONDecoder().decode(Found.self, from: first))?.result ?? Result()
    }

    /// The body, empty when the library has nothing, or nil when it couldn't be asked.
    @MainActor
    private func answer(from url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else { return nil }
        switch http.statusCode {
        case 200: return data
        case 404: return Data()
        case 429:
            let wait = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 300
            pausedUntil = Date().addingTimeInterval(min(max(wait, 30), 3600))
            return nil
        default: return nil
        }
    }

    struct Found: Decodable {
        var duration: Double?
        var syncedLyrics: String?
        var plainLyrics: String?
        var instrumental: Bool?

        var result: Result {
            guard instrumental != true else { return Result() }
            let words = plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Result(synced: syncedLyrics.flatMap(SyncedLyrics.init(lrc:)), plain: words.flatMap { $0.isEmpty ? nil : $0 })
        }
    }

    /// Timed lyrics for a recording about as long as this one, so the lines land where they are sung.
    static func best(_ list: [Found], duration: Double?) -> Found? {
        let timed = list.filter { $0.result.synced != nil }
        guard let duration, duration > 0 else { return timed.first ?? list.first { !$0.result.isEmpty } }
        let close = timed
            .filter { abs(($0.duration ?? .infinity) - duration) <= 4 }
            .min { abs(($0.duration ?? 0) - duration) < abs(($1.duration ?? 0) - duration) }
        if let close { return close }
        // A different cut (a video with an intro): the words are still right, the times are not.
        return list.first { $0.plainLyrics?.isEmpty == false }.map { Found(duration: $0.duration, syncedLyrics: nil, plainLyrics: $0.plainLyrics, instrumental: $0.instrumental) }
    }

    static var userAgent: String {
        "GoldenNotch/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") (macOS app)"
    }

    static func exactURL(_ song: Song) -> URL? {
        var items = [URLQueryItem(name: "track_name", value: song.title), URLQueryItem(name: "artist_name", value: song.artist)]
        if !song.album.isEmpty { items.append(URLQueryItem(name: "album_name", value: song.album)) }
        if let duration = song.duration, duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        return url("get", items)
    }

    static func searchURL(_ song: Song) -> URL? {
        var items = [URLQueryItem(name: "track_name", value: song.title)]
        if !song.artist.isEmpty { items.append(URLQueryItem(name: "artist_name", value: song.artist)) }
        return url("search", items)
    }

    private static func url(_ path: String, _ items: [URLQueryItem]) -> URL? {
        guard var parts = URLComponents(string: "https://lrclib.net/api/\(path)") else { return nil }
        parts.queryItems = items
        // URLComponents leaves "+" alone, and servers read a bare "+" as a space.
        let query = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts.percentEncodedQuery = query
        return parts.url
    }

    /// Players label songs differently: a YouTube tab says "Artist - Song (Official Video)" by a channel
    /// called "ArtistVEVO". These are the readings worth asking about, best first.
    static func guesses(title: String, artist: String, album: String, duration: Double?) -> [Song] {
        let cleanTitle = clean(title)
        let cleanArtist = artist
            .replacingOccurrences(of: #"(\s*-\s*Topic|VEVO)$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        var songs: [Song] = []
        if album.isEmpty, let dash = cleanTitle.range(of: #"\s+[-–—]\s+"#, options: .regularExpression) {
            let left = String(cleanTitle[..<dash.lowerBound]).trimmingCharacters(in: .whitespaces)
            let right = String(cleanTitle[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !left.isEmpty, !right.isEmpty { songs.append(Song(title: right, artist: left, album: "", duration: duration)) }
        }
        // Without an artist there is nothing to tell two songs with the same name apart.
        if !cleanArtist.isEmpty, !cleanTitle.isEmpty {
            songs.append(Song(title: cleanTitle, artist: cleanArtist, album: album, duration: duration))
        }
        return songs
    }

    /// Drops "(Official Video)", "[Lyrics]", "(Remastered 2011)" and the like; keeps "(Live)" and "(Acoustic)".
    static func clean(_ title: String) -> String {
        let extras = "official|video|audio|lyric|visuali[sz]er|remaster|explicit|\\bhd\\b|\\bhq\\b|\\b4k\\b|\\bmv\\b|\\bm/v\\b"
        let pattern = "\\s*[\\(\\[][^\\)\\]]*(\(extras))[^\\)\\]]*[\\)\\]]"
        let short = title
            .replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+-\s+(\d{4}\s+)?Remaster(ed)?(\s+\d{4})?$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? title : short
    }
}

// MARK: Sample data for rendered screenshots

extension LyricsService {
    func preview(lrc: String, track: NowPlayingService.Track) {
        self.track = track
        songKey = track.songKey
        synced = SyncedLyrics(lrc: lrc)
    }
}
