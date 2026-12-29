import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// „An Claude senden“: puts a `FeedbackPacket` into the person's own private GitHub repository and comments on its
/// inbox pull request. Claude's session watches that pull request, so the comment – the notes' text – arrives in its
/// chat on its own, and the pictures and the log are in the commit next to it.
///
/// The Binisoft way for all apps (docs/APP_ARCHITECTURE.md, *Test notes*): one private repository (e.g.
/// `Binisoft-at/test-notes`), per app a branch `inbox-<app>` with an open (draft) pull request to `main` that the
/// app's Claude session follows, and one fine-grained token for that repository alone with Contents and Pull
/// requests: read and write. The token is the person's, in the shared keychain (`FeedbackKeychain`). Sending is
/// refused unless GitHub says the repository is private.
struct FeedbackGitHub: Sendable {
    /// "owner/name".
    let repository: String
    let token: String
    /// The app's name in the shared repository: its branch, its folder, its comments' marker.
    static let app = "serena"
    static let branch = "inbox-\(app)"
    static let api = URL(string: "https://api.github.com")!

    /// "owner/name" from what was typed: also takes a github.com link; nil when it isn't one.
    static func repository(from text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://", "github.com/", "www.github.com/"] where value.lowercased().hasPrefix(prefix) {
            value = String(value.dropFirst(prefix.count))
        }
        if value.hasSuffix(".git") { value = String(value.dropLast(4)) }
        let parts = value.split(separator: "/", omittingEmptySubsequences: true).prefix(2).map(String.init)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard parts.count == 2,
              parts.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains) }) else { return nil }
        return parts.joined(separator: "/")
    }

    /// The inbox pull request's number, once GitHub has said the repository is private; throws a plain-German
    /// error when something is missing.
    func inbox() async throws -> Int {
        let repo = try await call("GET", "/repos/\(repository)")
        guard (repo as? [String: Any])?["private"] as? Bool == true else { throw FeedbackSendError.notPrivate }
        let owner = repository.split(separator: "/").first.map(String.init) ?? ""
        let pulls = try await call("GET", "/repos/\(repository)/pulls?state=open&head=\(owner):\(Self.branch)")
        guard let first = (pulls as? [[String: Any]])?.first, let number = first["number"] as? Int else {
            throw FeedbackSendError.noInbox
        }
        return number
    }

    /// Sends the packet: one commit with its files on `inbox`, then the comment. Returns the comment's link.
    @discardableResult
    func send(_ packet: FeedbackPacket) async throws -> URL? {
        let number = try await inbox()
        let ref = try await call("GET", "/repos/\(repository)/git/ref/heads/\(Self.branch)")
        guard let head = ((ref as? [String: Any])?["object"] as? [String: Any])?["sha"] as? String else {
            throw FeedbackSendError.unexpected
        }
        let commit = try await call("GET", "/repos/\(repository)/git/commits/\(head)")
        guard let baseTree = ((commit as? [String: Any])?["tree"] as? [String: Any])?["sha"] as? String else {
            throw FeedbackSendError.unexpected
        }
        var tree: [[String: Any]] = []
        for file in packet.files {
            let blob = try await call("POST", "/repos/\(repository)/git/blobs",
                                      body: ["content": file.data.base64EncodedString(), "encoding": "base64"])
            guard let sha = (blob as? [String: Any])?["sha"] as? String else { throw FeedbackSendError.unexpected }
            tree.append(["path": file.path, "mode": "100644", "type": "blob", "sha": sha])
        }
        let newTree = try await call("POST", "/repos/\(repository)/git/trees", body: ["base_tree": baseTree, "tree": tree])
        guard let treeSHA = (newTree as? [String: Any])?["sha"] as? String else { throw FeedbackSendError.unexpected }
        let newCommit = try await call("POST", "/repos/\(repository)/git/commits",
                                       body: ["message": packet.commitMessage, "tree": treeSHA, "parents": [head]])
        guard let commitSHA = (newCommit as? [String: Any])?["sha"] as? String else { throw FeedbackSendError.unexpected }
        _ = try await call("PATCH", "/repos/\(repository)/git/refs/heads/\(Self.branch)", body: ["sha": commitSHA])
        let comment = try await call("POST", "/repos/\(repository)/issues/\(number)/comments",
                                     body: ["body": packet.comment + "\n\nCommit: \(commitSHA)"])
        return ((comment as? [String: Any])?["html_url"] as? String).flatMap(URL.init(string:))
    }

    private func call(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> Any {
        guard let url = URL(string: Self.api.absoluteString + path) else { throw FeedbackSendError.badRepository }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Serena-TestNotes", forHTTPHeaderField: "User-Agent")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw FeedbackSendError.network(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw FeedbackSendError(status: status, message: message ?? "")
        }
        return data.isEmpty ? [:] : try JSONSerialization.jsonObject(with: data)
    }
}

/// Why sending didn't work, in plain German for the notes' screen.
enum FeedbackSendError: Error, Equatable, LocalizedError {
    case notSetUp
    case badRepository
    case unauthorized
    case forbidden
    case notFound
    case noInbox
    case notPrivate
    case tooLarge
    case network(String)
    case http(Int, String)
    case unexpected

    init(status: Int, message: String) {
        switch status {
        case 401: self = .unauthorized
        case 403 where message.lowercased().contains("rate limit"): self = .http(status, message)
        case 403: self = .forbidden
        case 404: self = .notFound
        case 413: self = .tooLarge
        default: self = .http(status, message)
        }
    }

    var errorDescription: String? {
        switch self {
        case .notSetUp: "„An Claude senden“ ist noch nicht eingerichtet."
        case .badRepository: "Das Repository bitte als „Name/Repository“ eingeben, zum Beispiel „Binisoft-at/test-notes“."
        case .unauthorized: "GitHub kennt diesen Schlüssel nicht (mehr). Erstelle einen neuen und trag ihn hier ein."
        case .forbidden: "Der Schlüssel darf das nicht. Er braucht für dieses Repository „Contents“ und „Pull requests“ mit „Read and write“."
        case .notFound: "Repository nicht gefunden. Prüf den Namen und ob der Schlüssel Zugriff auf genau dieses Repository hat."
        case .noInbox: "Im Repository gibt es keinen offenen Eingang für Serena (Pull Request vom Zweig „\(FeedbackGitHub.branch)“). Sag Claude Bescheid, dann legt Claude ihn an."
        case .notPrivate: "Das Repository ist öffentlich. Test-Notizen gehen nur in ein privates Repository, weil Bildschirmfotos Schlafdaten zeigen können."
        case .tooLarge: "Das war zu groß für GitHub. Schick weniger Bilder auf einmal."
        case .network(let text): "Keine Verbindung zu GitHub: \(text)"
        case .http(let status, let message): "GitHub hat mit \(status) geantwortet\(message.isEmpty ? "" : ": \(message)")."
        case .unexpected: "GitHub hat unerwartet geantwortet. Versuch es gleich noch einmal."
        }
    }
}
