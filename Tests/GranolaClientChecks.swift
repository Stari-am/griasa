import Foundation

// Checks for the part that talks to Granola, against a stand-in that behaves as
// Granola's published reference says it does: pages of stubs with a cursor, a
// rate limit that answers 429, notes that are missing, transcripts too large to
// send inline, and keys that are refused. No network is touched.

final class GranolaStubState: @unchecked Sendable {
    private let lock = NSLock()
    private var respond: (URLRequest) -> (Int, String) = { _ in (500, "") }
    private var seen: [URLRequest] = []

    func set(_ handler: @escaping (URLRequest) -> (Int, String)) {
        lock.lock(); respond = handler; seen = []; lock.unlock()
    }
    func handle(_ request: URLRequest) -> (Int, String) {
        lock.lock(); seen.append(request); let handler = respond; lock.unlock()
        return handler(request)
    }
    var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return seen }
}

final class GranolaStub: URLProtocol {
    static let state = GranolaStubState()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (code, body) = Self.state.handle(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class ResultBox<T>: @unchecked Sendable { var value: T? }

private func blocking<T>(_ operation: @escaping @Sendable () async -> T) -> T {
    let box = ResultBox<T>(), done = DispatchSemaphore(value: 0)
    Task { box.value = await operation(); done.signal() }
    done.wait()
    return box.value!
}

/// Returns the number of failed checks, so the entry point decides the exit code.
func runGranolaClientChecks() -> Int {
var failures = 0

func check(_ passed: Bool, rule: String, meaning: String, saw: String) {
    if passed { return }
    failures += 1
    print("""

    ✗ \(rule)
      why it matters: \(meaning)
      what happened:  \(saw)
    """)
}

func stubJSON(_ n: Int) -> String {
    "{\"id\":\"not_\(String(format: "%014d", n))\",\"title\":null,\"created_at\":\"2026-11-02T10:00:00Z\",\"updated_at\":\"2026-11-02T10:00:00Z\",\"deleted_at\":null}"
}
func pageJSON(_ ids: [Int], more: Bool, cursor: String?) -> String {
    "{\"notes\":[\(ids.map(stubJSON).joined(separator: ","))],\"hasMore\":\(more),\"cursor\":\(cursor.map { "\"\($0)\"" } ?? "null")}"
}
let noteJSON = "{\"id\":\"not_00000000000001\",\"title\":\"T\",\"created_at\":\"2026-11-02T10:00:00Z\",\"summary_text\":\"x\"}"
let noteID = "not_00000000000001"

@Sendable func makeClient(minimumInterval: TimeInterval = 0) -> GranolaClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [GranolaStub.self]
    return GranolaClient(key: "grn_testkey", session: URLSession(configuration: configuration),
                         minimumInterval: minimumInterval, retryDelay: { _ in 0 })
}
func query(_ request: URLRequest, _ name: String) -> String? {
    URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
}
func outcome(_ id: String, transcript: Bool) -> String {
    blocking {
        do {
            return try await makeClient().note(id: id, transcript: transcript) == nil ? "nil" : "note"
        } catch { return String(describing: error) }
    }
}

// Paging: follow the cursor to the end, asking for the biggest page each time.
GranolaStub.state.set { request in
    switch query(request, "cursor") {
    case nil: return (200, pageJSON([1, 2], more: true, cursor: "c1"))
    case "c1": return (200, pageJSON([3, 4], more: true, cursor: "c2"))
    case "c2": return (200, pageJSON([5], more: false, cursor: nil))
    default: return (400, "")
    }
}
let listed = blocking { try? await makeClient().stubs { _ in } }
let listRequests = GranolaStub.state.requests
check(listed?.map(\.id) == (1...5).map { "not_" + String(format: "%014d", $0) } && listRequests.count == 3,
      rule: "listing follows the cursor through every page, in order, and stops at the last",
      meaning: "stopping after the first page imports thirty notes and says nothing about the rest",
      saw: "\(listed?.count ?? -1) notes in \(listRequests.count) requests")
check(listRequests.allSatisfy { $0.url?.host == "public-api.granola.ai"
                                && $0.value(forHTTPHeaderField: "Authorization") == "Bearer grn_testkey"
                                && query($0, "page_size") == "30" },
      rule: "every request goes to Granola, carries the key as a bearer token, and asks for thirty a page",
      meaning: "the key must be sent to Granola and nowhere else, and ten a page triples the requests",
      saw: listRequests.map { $0.url?.absoluteString ?? "?" }.joined(separator: " | "))

// A response that never ends is not a list.
GranolaStub.state.set { _ in (200, pageJSON([1], more: true, cursor: "same")) }
let looped = blocking { try? await makeClient().stubs { _ in } }
check(looped != nil && GranolaStub.state.requests.count <= 3,
      rule: "a cursor that repeats ends the listing",
      meaning: "a server that returns the same cursor forever would otherwise keep the import running for good",
      saw: "\(GranolaStub.state.requests.count) requests")

// Unreadable list.
GranolaStub.state.set { _ in (200, "not json") }
let unreadable = blocking { () async -> String in
    do { _ = try await makeClient().stubs { _ in }; return "no error" } catch { return String(describing: error) }
}
check(unreadable == "unreadable",
      rule: "a list that is not JSON is reported as unreadable",
      meaning: "an empty result would look like an account with no notes",
      saw: unreadable)

// A note.
GranolaStub.state.set { _ in (200, noteJSON) }
check(outcome(noteID, transcript: false) == "note",
      rule: "a note is fetched and decoded",
      meaning: "the basic path",
      saw: outcome(noteID, transcript: false))

// Rate limited twice, then fine: the third attempt gets the note.
let attempts = GranolaStubState()
GranolaStub.state.set { _ in
    _ = attempts.handle(URLRequest(url: URL(string: "https://x")!))
    return attempts.requests.count <= 2 ? (429, "") : (200, noteJSON)
}
let retried = outcome(noteID, transcript: false)
check(retried == "note" && GranolaStub.state.requests.count == 3,
      rule: "a 429 is waited out and the request tried again",
      meaning: "Granola allows five a second; a limit that ends the import loses everything after it",
      saw: "\(retried) after \(GranolaStub.state.requests.count) requests")

// Rate limited for good: give up after the stated number of retries, say why.
GranolaStub.state.set { _ in (429, "") }
let limited = outcome(noteID, transcript: false)
check(limited == "rateLimited" && GranolaStub.state.requests.count == GranolaImport.maximumRetries + 1,
      rule: "a key that stays rate limited stops after the retries, with an error that says so",
      meaning: "retrying for ever hangs the import; giving up silently looks like a note that is not there",
      saw: "\(limited) after \(GranolaStub.state.requests.count) requests")

// Refused keys.
GranolaStub.state.set { _ in (401, "") }
let refused = outcome(noteID, transcript: false)
GranolaStub.state.set { _ in (403, "") }
let forbidden = outcome(noteID, transcript: false)
check(refused == "invalidKey" && forbidden == "noAccess",
      rule: "401 means the key is wrong and 403 means it cannot read notes, each said apart",
      meaning: "\"create a new key\" and \"create one that can read notes\" are different fixes",
      saw: "\(refused), \(forbidden)")

// A note Granola has none of: no summary yet, or not readable with this key.
GranolaStub.state.set { _ in (404, "{\"code\":\"NOTE_NOT_FOUND\"}") }
check(outcome(noteID, transcript: false) == "nil",
      rule: "404 is a note to skip, not an error",
      meaning: "Granola returns only notes with a summary; one without must not stop the other two hundred",
      saw: outcome(noteID, transcript: false))

// A transcript too large to send inline: the meeting still comes in, without it.
GranolaStub.state.set { request in
    query(request, "include") == "transcript" ? (413, "{\"code\":\"TRANSCRIPT_TOO_LARGE\"}") : (200, noteJSON)
}
let large = outcome(noteID, transcript: true)
let largeRequests = GranolaStub.state.requests
check(large == "note" && largeRequests.count == 2 && query(largeRequests[1], "include") == nil,
      rule: "a 413 on the transcript retries the note without it",
      meaning: "the meeting is worth having without its transcript; dropping it would punish the longest meetings",
      saw: "\(large), \(largeRequests.count) requests")

// Spacing: requests do not go out faster than the interval, whatever the caller does.
GranolaStub.state.set { _ in (200, noteJSON) }
let started = Date()
_ = blocking { () async -> Int in
    let client = makeClient(minimumInterval: 0.1)
    for _ in 0..<4 { _ = try? await client.note(id: noteID, transcript: false) }
    return 0
}
let elapsed = Date().timeIntervalSince(started)
check(elapsed >= 0.28,
      rule: "requests are spaced by the interval, not sent as fast as they can be",
      meaning: "five a second is the limit; hitting it costs more waiting than staying under it",
      saw: String(format: "four requests took %.2fs at 0.1s apart", elapsed))

return failures
}
