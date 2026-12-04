// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

@Suite("Background URL session cache")
struct BackgroundURLSessionCacheTests {
    @Test("The same identifier returns the same session and creates it only once.")
    func sameIdentifierReusesSession() {
        let cache = BackgroundURLSessionCache()
        var created = 0
        let makeSession = {
            created += 1
            return URLSession(configuration: .ephemeral)
        }

        let first = cache.session(identifier: "test.session", makeSession: makeSession)
        let second = cache.session(identifier: "test.session", makeSession: makeSession)

        #expect(first === second)
        #expect(created == 1)
        first.invalidateAndCancel()
    }

    @Test("Different identifiers get different sessions.")
    func differentIdentifiersGetDifferentSessions() {
        let cache = BackgroundURLSessionCache()

        let upload = cache.session(identifier: "test.upload") { URLSession(configuration: .ephemeral) }
        let download = cache.session(identifier: "test.download") { URLSession(configuration: .ephemeral) }

        #expect(upload !== download)
        upload.invalidateAndCancel()
        download.invalidateAndCancel()
    }

    /// Regression test: the extension sessions were `lazy var`s of the `NKSession` struct, so every copy read from
    /// `SynchronizedNKSessionArray` created a new background session with the same identifier.
    @Test("Copies of an NKSession share the extension background sessions.")
    func sessionCopiesShareExtensionSessions() {
        let original = Self.makeSession()
        let copy = original

        #expect(original.sessionUploadBackgroundExt === copy.sessionUploadBackgroundExt)
        #expect(original.sessionDownloadBackgroundExt === copy.sessionDownloadBackgroundExt)
        #expect(original.sessionUploadBackgroundExt !== original.sessionDownloadBackgroundExt)
    }

    private static func makeSession() -> NKSession {
        NKSession(
            nkCommonInstance: NKCommon(),
            urlBase: "https://example.invalid",
            user: "user",
            userId: "user",
            password: "password",
            account: "user https://example.invalid",
            userAgent: "NextcloudKit unit test",
            groupIdentifier: "",
            httpMaximumConnectionsPerHost: 1,
            httpMaximumConnectionsPerHostInDownload: 1,
            httpMaximumConnectionsPerHostInUpload: 1
        )
    }
}
