import Foundation

/// Strips tracking tags (utm_source, fbclid and friends) from a copied link, so what you paste is
/// just the address. Works on this Mac; nothing is looked up.
enum LinkCleaner {
    /// Your own tag names from Settings ("ref, source"), lowercased.
    static func names(from stored: String) -> Set<String> {
        Set(stored.split(whereSeparator: { ",; \n".contains($0) }).map { $0.lowercased() }.filter { !$0.isEmpty })
    }

    /// Removed on every site.
    private static let trackers: Set<String> = [
        "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid", "ttclid",
        "mc_cid", "mc_eid", "igshid", "igsh", "_hsenc", "_hsmi", "__hssc", "__hstc", "__hsfp", "hsctatracking",
        "mkt_tok", "vero_id", "vero_conv", "oly_anon_id", "oly_enc_id", "s_cid", "li_fat_id", "_openstat",
        "ref_src", "ref_url", "rb_clickid", "wickedid", "srsltid", "_ga", "_gl", "si", "feature", "pp",
        "cmpid", "ncid", "ocid", "spm", "scm", "trk", "trkinfo", "share_id", "sharing_token",
    ]
    /// Prefixes removed on every site.
    private static let prefixes = ["utm_", "pk_", "piwik_", "matomo_", "hsa_", "stm_"]
    /// Removed only where they are known to be share tags.
    private static let perHost: [String: Set<String>] = [
        "x.com": ["s", "t"],
        "twitter.com": ["s", "t"],
        "reddit.com": ["share_id", "rdt", "context"],
        "linkedin.com": ["trackingid", "refid", "lipi"],
        "amazon.com": ["tag", "linkcode", "ref_", "pd_rd_r", "pd_rd_w", "pd_rd_wg", "pf_rd_p", "pf_rd_r", "psc", "th", "crid", "sprefix", "qid", "sr"],
        "tiktok.com": ["_r", "_t", "is_from_webapp", "sender_device"],
        "ebay.com": ["mkevt", "mkcid", "mkrid", "campid", "toolid", "customid"],
    ]

    /// The cleaned address, or nil when the text isn't a single web link or has nothing to remove.
    static func clean(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count < 4_000, !trimmed.contains(where: \.isWhitespace),
              trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://"),
              var components = URLComponents(string: trimmed), let host = components.host?.lowercased(),
              let items = components.queryItems, !items.isEmpty else { return nil }
        var hostRules = Set<String>()
        for (site, names) in perHost where host == site || host.hasSuffix("." + site) { hostRules.formUnion(names) }
        // YouTube's "feature" and "pp" are share tags, but "si" style names can be real elsewhere:
        // only the well-known ones are dropped everywhere; a few only where they are tracking.
        let siteOnly: Set<String> = ["si", "feature", "pp"]
        let shareSites = ["youtube.com", "youtu.be", "spotify.com", "music.apple.com"]
        let isShareSite = shareSites.contains { host == $0 || host.hasSuffix("." + $0) }

        let own = Prefs.cleanLinkExtraNames
        let kept = items.filter { item in
            let name = item.name.lowercased()
            if own.contains(name) { return false }
            if name == "kw", isShareSite { return false }
            if hostRules.contains(name) { return false }
            if siteOnly.contains(name) { return !isShareSite }
            if trackers.contains(name) { return false }
            return !prefixes.contains { name.hasPrefix($0) }
        }
        guard kept.count != items.count else { return nil }
        // Keep the original spelling of everything that stays.
        components.percentEncodedQueryItems = kept.isEmpty ? nil : components.percentEncodedQueryItems?.filter { encoded in
            kept.contains { $0.name == (encoded.name.removingPercentEncoding ?? encoded.name) }
        }
        guard let result = components.string, result != trimmed else { return nil }
        return result
    }
}

extension Optional where Wrapped == Bool {
    /// nil counts as false.
    var unwrapped: Bool { self ?? false }
}
