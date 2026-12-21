import Foundation
import WebKit

/// Relève les Gmail en veille via le flux Atom de la boîte de réception, en réutilisant
/// la session du service (ses cookies) : pas de vue web chargée, pas de mot de passe stocké.
extension AppModel {
    func checkGmailFeeds() async {
        for s in services where s.isGmail && isAsleep(s.id) {
            await checkGmail(s)
        }
    }

    /// - Parameter baselineOnly: mémorise les mails présents sans notifier (au moment de la mise en veille).
    func checkGmail(_ service: Service, baselineOnly: Bool = false) async {
        let store = WKWebsiteDataStore(forIdentifier: service.id)
        let cookies = await store.httpCookieStore.allCookies().filter {
            let domain = $0.domain.lowercased()
            return domain.hasSuffix("google.com")
        }
        guard !cookies.isEmpty,
              let url = URL(string: "https://mail.google.com/mail/u/0/feed/atom") else { return }

        let started = Date()
        // Les cookies vont dans le magasin (en mémoire) de la session : URLSession choisit
        // lui-même ceux qui correspondent à chaque domaine et suit les redirections de
        // connexion Google en gardant les cookies qu'elles posent. Les coller à la main dans
        // un en-tête menait à une page « CookieMismatch » au lieu du flux.
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpCookieStorage?.cookieAcceptPolicy = .always
        cookies.forEach { config.httpCookieStorage?.setCookie($0) }
        var request = URLRequest(url: url)
        request.setValue(AppModel.userAgent, forHTTPHeaderField: "User-Agent")

        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == "mail.google.com",
              let xml = String(data: data, encoding: .utf8),
              xml.contains("<feed") else {
            // Pas le flux (session expirée, page de connexion…) : on ne touche ni au compteur
            // ni aux mails déjà vus, plutôt que d'afficher une boîte vide.
            DropLog.write("GMAIL \(service.name) : flux indisponible")
            return
        }

        // Pendant le relevé, le service a pu être supprimé, réinitialisé ou réveillé : sa page
        // (ou rien) fait alors foi, pas ce flux.
        guard self.service(service.id) != nil, isAsleep(service.id) else { return }

        let feed = GmailAtom.parse(xml)
        setBadge(feed.unread, for: service.id)

        let ids = Set(feed.entries.map(\.id))
        if baselineOnly {
            gmailSeen[service.id] = ids
        } else if let seen = gmailSeen[service.id] {
            // Nouveaux mails depuis le dernier relevé → notification (la plus récente en premier).
            // Le flux ne liste que les non-lus les plus récents : quand on en lit ailleurs, de plus
            // anciens y apparaissent. Ils sont inconnus mais pas nouveaux, d'où le contrôle de la date.
            let since = gmailNewest[service.id] ?? .distantPast
            for entry in feed.entries where !seen.contains(entry.id) && (entry.date ?? .distantFuture) > since {
                notify(from: service, title: entry.author.isEmpty ? "Nouveau mail" : entry.author,
                       body: entry.title, jsID: "")
            }
            gmailSeen[service.id] = seen.union(ids)
        } else {
            gmailSeen[service.id] = ids // premier relevé : on mémorise sans notifier
        }
        // Référence du prochain relevé : le mail le plus récent vu (moins une marge, pour les mails
        // arrivés presque en même temps), ou l'heure du relevé si la boîte n'a aucun non-lu.
        let newest = feed.entries.compactMap(\.date).max() ?? started
        gmailNewest[service.id] = max(gmailNewest[service.id] ?? .distantPast, newest.addingTimeInterval(-120))
    }
}

enum GmailAtom {
    struct Entry { let id: String; let title: String; let author: String; let date: Date? }
    struct Feed { let unread: Int; let entries: [Entry] }

    static func parse(_ xml: String) -> Feed {
        let unread = Int(firstMatch(xml, tag: "fullcount") ?? "") ?? 0
        let chunks = xml.components(separatedBy: "<entry>").dropFirst()
        let entries: [Entry] = chunks.compactMap { chunk in
            guard let id = firstMatch(chunk, tag: "id") else { return nil }
            let title = decode(firstMatch(chunk, tag: "title") ?? "")
            let author = decode(firstMatch(chunk, tag: "name") ?? "")
            let stamp = firstMatch(chunk, tag: "issued") ?? firstMatch(chunk, tag: "modified")
            let date = stamp.flatMap { try? Date($0, strategy: .iso8601) }
            return Entry(id: id, title: title, author: author, date: date)
        }
        return Feed(unread: unread, entries: entries)
    }

    private static func firstMatch(_ text: String, tag: String) -> String? {
        guard let start = text.range(of: "<\(tag)>"),
              let end = text.range(of: "</\(tag)>", range: start.upperBound..<text.endIndex) else { return nil }
        return String(text[start.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decode(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
