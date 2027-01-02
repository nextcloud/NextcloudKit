// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKitUI
import SwiftUI

///
/// Shows the onboarding on launch, then the login until an account exists, then the account's content.
///
/// Like the Nextcloud apps, the demo uses both first-run screens of NextcloudKitUI: `OnboardingView`
/// and `ServerAddressView`. A real app shows the onboarding only once and remembers that it did.
///
struct RootView: View {
    @Environment(DemoSession.self) private var session

    /// The Nextcloud blue. `ServerAddressView` derives a readable text color from it.
    @State private var backgroundColor = Color(red: 0, green: 0.51, blue: 0.79)

    @State private var showsOnboarding = true

    var body: some View {
        if let account = session.current {
            AccountView(account: account)
        } else if showsOnboarding {
            // The icon defaults to the app's own icon, which the demo does not have, so none is shown.
            OnboardingView(title: "Welcome to the NextcloudKit Demo",
                           features: [
                               OnboardingFeature(icon: Image(systemName: "person.badge.key"),
                                                 title: "Log In",
                                                 description: "The complete login of the Nextcloud apps, QR codes included."),
                               OnboardingFeature(icon: Image(systemName: "folder"),
                                                 title: "Browse Your Files",
                                                 description: "List, upload, download and delete files over WebDAV."),
                               OnboardingFeature(icon: Image(systemName: "person.2"),
                                                 title: "Share",
                                                 description: "Create and edit shares on servers with unified sharing.")
                           ],
                           tint: backgroundColor) {
                showsOnboarding = false
            }
        } else {
            // The whole Login Flow v2 comes from NextcloudKitUI: server address check, login in the
            // browser, polling for the app password and QR code login. The app only stores the result.
            ServerAddressView(backgroundColor: $backgroundColor,
                              brandImage: Image(systemName: "cloud.fill"),
                              sharedAccounts: [],
                              userAgent: DemoSession.userAgent) { host, name, password, context in
                try await session.addAccount(host: host, name: name, password: password, context: context)
            }
        }
    }
}
