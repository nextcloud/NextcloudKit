// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

///
/// Tests for decoding the Collabora Online servers of the richdocuments capabilities.
///
@Suite("Rich documents capabilities")
struct NKCapabilitiesRichDocumentsTests {
    private func decode(richdocuments: String) async throws -> NKCapabilities.Capabilities {
        let json = """
        {
          "ocs": {
            "meta": { "status": "ok", "statuscode": 100, "message": "OK" },
            "data": {
              "version": { "major": 31, "minor": 0, "micro": 0, "string": "31.0.0" },
              "capabilities": { "richdocuments": \(richdocuments) }
            }
          }
        }
        """

        return try await NextcloudKit.shared.setCapabilitiesAsync(account: "test-\(UUID().uuidString)", data: Data(json.utf8))
    }

    @Test func documentServersAreDecoded() async throws {
        let capabilities = try await decode(richdocuments: """
        {
          "mimetypes": ["application/vnd.oasis.opendocument.text"],
          "direct_editing": true,
          "config": {
            "wopi_url": "https://collabora.internal:9980/",
            "public_wopi_url": "https://office.example.com",
            "disable_certificate_verification": false
          }
        }
        """)

        #expect(capabilities.richDocumentsServers.map(\.absoluteString) == ["https://office.example.com", "https://collabora.internal:9980/"])
        #expect(capabilities.richDocumentsEnabled)
        #expect(capabilities.richDocumentsMimetypes == ["application/vnd.oasis.opendocument.text"])
    }

    @Test func missingConfigHasNoDocumentServers() async throws {
        let capabilities = try await decode(richdocuments: """
        { "mimetypes": ["application/vnd.oasis.opendocument.text"], "direct_editing": true }
        """)

        #expect(capabilities.richDocumentsServers.isEmpty)
        #expect(capabilities.richDocumentsEnabled)
    }

    @Test func unexpectedConfigKeepsTheOtherCapabilities() async throws {
        let empty = try await decode(richdocuments: """
        { "direct_editing": true, "config": [] }
        """)
        let mistyped = try await decode(richdocuments: """
        { "direct_editing": true, "config": { "wopi_url": 1, "public_wopi_url": "" } }
        """)

        #expect(empty.richDocumentsServers.isEmpty)
        #expect(empty.richDocumentsEnabled)
        #expect(mistyped.richDocumentsServers.isEmpty)
        #expect(mistyped.richDocumentsEnabled)
    }
}
