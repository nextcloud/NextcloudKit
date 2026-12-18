// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

/// The request and response headers written to the log must never contain credentials.
@Suite("Credential headers in the log")
struct NKMonitorRedactionTests {
    @Test("Credential headers are redacted", arguments: ["Authorization", "Proxy-Authorization", "Cookie", "Set-Cookie"])
    func redactsCredentialHeader(name: String) {
        let headers = NKMonitor.redactingCredentials(in: [name: "secret"])

        #expect(headers == [name: NKMonitor.redactedValue])
    }

    @Test("Header names are matched without regard to case", arguments: ["authorization", "AUTHORIZATION", "set-cookie"])
    func ignoresCase(name: String) {
        let headers = NKMonitor.redactingCredentials(in: [name: "secret"])

        #expect(headers[name] == NKMonitor.redactedValue)
    }

    @Test("Other headers keep their value")
    func keepsOtherHeaders() {
        let headers = NKMonitor.redactingCredentials(in: ["Accept": "application/json", "Authorization": "Basic c2VjcmV0", "OCS-APIRequest": "true"])

        #expect(headers == ["Accept": "application/json", "Authorization": NKMonitor.redactedValue, "OCS-APIRequest": "true"])
    }

    @Test("Response headers, which are not typed as strings, are redacted too")
    func redactsResponseHeaders() throws {
        let url = try #require(URL(string: "https://cloud.example.com"))
        let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Set-Cookie": "session=secret", "Content-Length": "42"]))
        let headers = NKMonitor.redactingCredentials(in: response.allHeaderFields)

        #expect(headers["Set-Cookie"] == NKMonitor.redactedValue)
        #expect(headers["Content-Length"] == "42")
        #expect(!headers.description.contains("secret"))
    }
}
