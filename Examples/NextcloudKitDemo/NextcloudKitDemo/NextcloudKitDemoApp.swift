// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import SwiftUI

///
/// Entry point of the demo app.
///
/// The demo shows the minimum an app needs to talk to a Nextcloud server with NextcloudKit:
///
/// 1. Configure the shared ``NextcloudKit`` instance once at launch (``init()``).
/// 2. Log in with the ready-made `ServerAddressView` of NextcloudKitUI (``RootView``).
/// 3. Register the account as a session and call the APIs with its `account` identifier
///    (``DemoSession``, ``FolderView``, ``FileView``, ``ServerInfoView``).
///
@main
struct NextcloudKitDemoApp: App {
    private let session = DemoSession()

    init() {
        // Configure NextcloudKit once, before the first request.
        // Pass `groupIdentifier` when app extensions share the sessions through an app group.
        // `clientCertificateDelegate` turns on client certificates, for servers that ask for one.
        NextcloudKit.shared.setup(clientCertificateDelegate: DemoCertificateDelegate(session: session))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
        }
    }
}
