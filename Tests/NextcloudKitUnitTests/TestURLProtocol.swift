// SPDX-FileCopyrightText: 2026 Nextcloud GmbH and Nextcloud contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

final class TestURLProtocol: URLProtocol {
    struct Reply {
        let status: Int
        let data: Data
        let headers: [String: String]
    }

    private static let lock = NSLock()
    private static var reply: Reply?
    private static var hostReplies: [String: Reply] = [:]
    private static var recordedRequests: [URLRequest] = []

    static func setReply(status: Int, data: Data, headers: [String: String] = [:], forHost host: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        let reply = Reply(status: status, data: data, headers: headers)
        if let host {
            hostReplies[host] = reply
        } else {
            self.reply = reply
            recordedRequests = []
        }
    }

    static func reset(forHost host: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        if let host {
            hostReplies.removeValue(forKey: host)
        } else {
            reply = nil
            recordedRequests = []
        }
    }

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recordedRequests
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let reply: Reply?
        if let host = request.url?.host, let hostReply = Self.hostReplies[host] {
            reply = hostReply
        } else {
            Self.recordedRequests.append(request)
            reply = Self.reply
        }
        Self.lock.unlock()

        guard let reply, let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
