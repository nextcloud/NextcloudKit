// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing
@testable import NextcloudKit

///
/// Tests for how sessions hand authentication challenges to the app's delegate.
///
@Suite("Session delegate")
struct NextcloudKitSessionDelegateTests {
    @Test func challengesGoToTheDelegate() async {
        let nextcloudKit = NextcloudKit()
        nextcloudKit.setup(delegate: TestNextcloudKitDelegate())

        let delegate = NextcloudKitSessionDelegate(nkCommonInstance: nextcloudKit.nkCommonInstance)
        let challenge = TestAuthenticationChallengeSender.challenge(host: "cloud.example.com")

        // The delegate's default implementation used to never complete, which stalled the request.
        let disposition = await withCheckedContinuation { continuation in
            delegate.urlSession(URLSession.shared, didReceive: challenge) { disposition, _ in
                continuation.resume(returning: disposition)
            }
        }

        #expect(disposition == .performDefaultHandling)
    }
}
