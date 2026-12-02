import Foundation

/// Reads a user's own notes from Granola's Personal API. One request at a time,
/// spaced under the documented limit, so a rate limit is the exception.
///
/// Foundation only, so `test.sh` can reach it.
enum GranolaError: LocalizedError {
    case invalidKey, noAccess, rateLimited, server(Int), unreadable, tooLarge

    var errorDescription: String? {
        switch self {
        case .invalidKey:
            return "Granola did not accept that key. Create a new one in Granola under Settings → Connectors → API keys."
        case .noAccess:
            return "That key may not read notes. Create one that can read your notes."
        case .rateLimited:
            return "Granola kept asking to slow down. Nothing was lost; run the import again in a minute."
        case .server(let code):
            return "Granola answered with an error (\(code)). Try again later."
        case .unreadable:
            return "Granola sent something this version of Griasa cannot read."
        case .tooLarge:
            return "That transcript is too large for Granola to send in one piece."
        }
    }
}

actor GranolaClient {
    private let key: String
    private let session: URLSession
    private var lastRequest = Date.distantPast

    private let minimumInterval: TimeInterval
    private let retryDelay: @Sendable (Int) -> TimeInterval

    /// `session`, `minimumInterval` and `retryDelay` are there so a check can
    /// stand in for Granola and not wait out real delays; the app passes none.
    init(key: String, session: URLSession? = nil,
         minimumInterval: TimeInterval = GranolaImport.minimumInterval,
         retryDelay: @escaping @Sendable (Int) -> TimeInterval = { GranolaImport.retryDelay(attempt: $0) }) {
        self.key = key
        self.minimumInterval = minimumInterval
        self.retryDelay = retryDelay
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 30
            self.session = URLSession(configuration: configuration)
        }
    }

    /// Every note stub the key can read, newest first.
    func stubs(progress: @Sendable (Int) -> Void) async throws -> [GranolaImport.Stub] {
        var all: [GranolaImport.Stub] = []
        var cursor: String?
        var seenCursors = Set<String>()
        for _ in 0..<500 {  // a response that never ends is not a list
            guard let url = GranolaImport.listURL(cursor: cursor),
                  let data = try await get(url),
                  let page = try? GranolaImport.decoder().decode(GranolaImport.Page.self, from: data)
            else { throw GranolaError.unreadable }
            all += page.notes
            progress(all.count)
            guard page.hasMore == true, let next = page.cursor, seenCursors.insert(next).inserted
            else { break }
            cursor = next
        }
        return all
    }

    /// Nil when Granola has no such note for this key — one without a generated
    /// summary, or one the key may not read.
    func note(id: String, transcript: Bool) async throws -> GranolaImport.Note? {
        guard let url = GranolaImport.noteURL(id: id, transcript: transcript) else { return nil }
        do {
            guard let data = try await get(url) else { return nil }
            return try? GranolaImport.decoder().decode(GranolaImport.Note.self, from: data)
        } catch GranolaError.tooLarge {
            // Granola refuses transcripts it cannot send inline; the meeting is
            // still worth having without one.
            return try await note(id: id, transcript: false)
        }
    }

    private func get(_ url: URL) async throws -> Data? {
        for attempt in 0...GranolaImport.maximumRetries {
            let wait = minimumInterval - Date().timeIntervalSince(lastRequest)
            if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            lastRequest = Date()

            var request = URLRequest(url: url)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw GranolaError.unreadable }
            switch http.statusCode {
            case 200: return data
            case 401: throw GranolaError.invalidKey
            case 403: throw GranolaError.noAccess
            case 404: return nil
            case 413: throw GranolaError.tooLarge
            case 429:
                try await Task.sleep(nanoseconds: UInt64(retryDelay(attempt) * 1_000_000_000))
            default: throw GranolaError.server(http.statusCode)
            }
        }
        throw GranolaError.rateLimited
    }
}
