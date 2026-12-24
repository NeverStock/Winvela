import Foundation

// Public GitHub release data only. Profile data and credentials never enter this client.
struct WinvelaRelease: Sendable {
    struct Version: Comparable, Sendable {
        private let parts: [UInt32]

        init?(_ text: String) {
            let values = text.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt32($0) }
            guard values.count == 3, values.map(String.init).joined(separator: ".") == text else { return nil }
            parts = values
        }
        static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
    }

    private struct Response: Decodable {
        let tag_name: String
        let prerelease, draft: Bool
        let body: String?
        let assets: [Asset]
    }
    private struct Asset: Decodable {
        let name, state, browser_download_url: String
        let size: Int
        let digest: String?
    }

    let version: String
    let size: Int
    let digest: String
    let notes: [Note]
    static let api = URL(string: "https://api.github.com/repos/NeverStock/Winvela/releases/latest")!
    static let releases = "https://github.com/NeverStock/Winvela/releases"
    var download: URL { Self.imageURL(version) }

    private static func imageURL(_ version: String) -> URL {
        URL(string: "\(releases)/download/v\(version)/Winvela-\(version)-macOS-arm64.dmg")!
    }

    static func parse(_ data: Data, current: String) throws -> Self? {
        let release = try JSONDecoder().decode(Response.self, from: data)
        guard !release.draft, !release.prerelease else { return nil }
        let tag = release.tag_name
        let text = String(tag.dropFirst())
        guard tag.first == "v", let version = Version(text), let installed = Version(current) else {
            throw URLError(.cannotParseResponse)
        }
        guard version > installed else { return nil }
        let url = imageURL(text)
        let matches = release.assets.filter { $0.name == url.lastPathComponent }
        guard matches.count == 1, let image = matches.first, image.state == "uploaded",
              image.browser_download_url == url.absoluteString, (1...128*1024*1024).contains(image.size),
              let hash = image.digest, hash.hasPrefix("sha256:"), hash.utf8.count == 71,
              hash.dropFirst(7).allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw URLError(.badServerResponse)
        }
        return Self(version: text, size: image.size, digest: String(hash.dropFirst(7)).lowercased(),
                    notes: changes(in: release.body))
    }

    struct Note: Sendable {
        struct Span: Sendable {
            let text: String
            let bold: Bool
            let code: Bool
        }
        let spans: [Span]
        let isHeading: Bool
        let isItem: Bool
    }

    // The published page also has a download banner, installation steps and a checksum.
    // Prefer the changelog sections, with plain Markdown as a fallback for short releases.
    static func changes(in body: String?) -> [Note] {
        guard let body, !body.isEmpty,
              let document = try? AttributedString(markdown: body, options: .init(
                allowsExtendedAttributes: false, failurePolicy: .returnPartiallyParsedIfPossible))
        else { return [] }
        var notes = [Note]()
        var foundChanges = false, skipping = false
        for (intent, range) in document.runs[\.presentationIntent] {
            let block = document[range]
            let parts = intent?.components ?? []
            let heading = parts.contains { if case .header = $0.kind { return true }; return false }
            let item = parts.contains { if case .listItem = $0.kind { return true }; return false }
            if heading {
                let title = String(block.characters).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                skipping = ["install", "how to install", "download", "dmg sha", "sha-256",
                            "checksums", "установка", "скачать"].contains(where: title.hasPrefix)
                let primary = ["new in ", "fixed in ", "highlights", "what's new", "what’s new",
                               "what's changed", "what’s changed", "changelog", "что нового"].contains(where: title.hasPrefix)
                if primary && !foundChanges {
                    notes.removeAll()
                    foundChanges = true
                    continue
                }
            }
            guard !skipping else { continue }
            // Drop link-only footers, images and raw HTML. No remote content is loaded.
            var spans = [Note.Span]()
            var visible = false
            for run in block.runs {
                let style = run.inlinePresentationIntent ?? []
                guard run.imageURL == nil, !style.contains(.blockHTML), !style.contains(.inlineHTML) else { continue }
                let text = String(block[run.range].characters)
                if (run.link == nil || item) && text.contains(where: { !$0.isWhitespace && $0 != "|" }) {
                    visible = true
                }
                spans.append(.init(text: text, bold: style.contains(.stronglyEmphasized), code: style.contains(.code)))
            }
            if visible { notes.append(Note(spans: spans, isHeading: heading, isItem: item)) }
        }
        return notes
    }

    static func latest(current: String) async throws -> Self? {
        var request = URLRequest(url: api, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Winvela", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 1024*1024 else {
            throw URLError(.badServerResponse)
        }
        return try parse(data, current: current)
    }

    // The only redirect needed is the signed asset URL issued by GitHub.
    private final class Redirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            guard task.originalRequest?.url?.host == "github.com",
                  let url = request.url, url.scheme == "https", url.port == nil,
                  url.host == "release-assets.githubusercontent.com" else {
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 180
        return URLSession(configuration: config, delegate: Redirects(), delegateQueue: nil)
    }()
}
