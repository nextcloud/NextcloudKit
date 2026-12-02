// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Claudio Cambra
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing
@testable import NextcloudKit

struct ServerOriginTests {
    static let cases: [(String, String?)] = [
        ("https://[::1]:8080/nextcloud", "https://[::1]:8080"),
        ("https://[2001:db8::1]/nextcloud", "https://[2001:db8::1]"),
        ("https://alice:password@cloud.example:8080/nextcloud?query=value#fragment", "https://cloud.example:8080"),
        ("file:///nextcloud", nil),
        ("//cloud.example/nextcloud", nil)
    ]

    @Test(arguments: ServerOriginTests.cases)
    func extractsServerOrigin(serverURL: String, expectedOrigin: String?) {
        #expect(NKCommon().getHostName(urlString: serverURL) == expectedOrigin)
    }
}
