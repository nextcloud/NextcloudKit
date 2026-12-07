// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import Alamofire
import Foundation
@testable import NextcloudKit

extension NextcloudKit {
    /// A kit with one session whose requests are answered by `TestURLProtocol`.
    static func makeTestKit(account: String, baseURL: String, user: String = "user", userId: String = "user") -> NextcloudKit {
        let kit = NextcloudKit()

        let configuration = URLSessionConfiguration.af.default
        configuration.protocolClasses = [TestURLProtocol.self]

        let session = NKSession(nkCommonInstance: kit.nkCommonInstance,
                                urlBase: baseURL,
                                user: user,
                                userId: userId,
                                password: "password",
                                account: account,
                                userAgent: "NextcloudKit unit test",
                                groupIdentifier: "",
                                httpMaximumConnectionsPerHost: 6,
                                httpMaximumConnectionsPerHostInDownload: 6,
                                httpMaximumConnectionsPerHostInUpload: 6,
                                sessionDataOverride: Session(configuration: configuration))

        kit.nkCommonInstance.nksessions.append(session)

        return kit
    }
}
