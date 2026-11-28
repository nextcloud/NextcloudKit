// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

///
/// The login page in the app, which presents the client certificate bound to its host. It closes once the login succeeded.
///
/// Passkeys and security keys don't work in it, so it offers the browser and a QR code instead.
///
struct LoginWebPageView: View {
    let model: LoginFlowModel
    let page: WebLoginModel

    var body: some View {
        NavigationStack {
            WebLoginPage(model: page, retryIdentifier: "retryLoginPage")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            model.cancel()
                        } label: {
                            Text("Cancel", bundle: .module, comment: "Button label")
                        }
                        .accessibilityIdentifier("cancelLoginPage")
                    }

                    ToolbarItem(placement: .primaryAction) {
                        alternatives
                    }
                }
        }
    }

    private var alternatives: some View {
        Menu {
            Section {
                Button {
                    model.openLoginPageInBrowser()
                } label: {
                    Label {
                        Text("Open in Safari", bundle: .module, comment: "Menu item which continues the login in the browser. It can only present certificates installed with a configuration profile.")
                    } icon: {
                        Image(systemName: "safari")
                    }
                }
                .accessibilityIdentifier("openLoginPageInBrowser")

                Button {
                    model.switchLoginPageToCodeScanner()
                } label: {
                    Label {
                        Text("Log in with QR code", bundle: .module, comment: "Button label which opens the QR code scanner in the login view.")
                    } icon: {
                        Image(systemName: "qrcode.viewfinder")
                    }
                }
                .accessibilityIdentifier("loginPageCodeScanner")
            } header: {
                Text("Passkeys and security keys don't work on this page. Safari only has certificates installed with a configuration profile.", bundle: .module, comment: "Explanation in the menu of the in-app login page for client certificates.")
            }
        } label: {
            Label {
                Text("Other Ways to Log In", bundle: .module, comment: "Accessibility label of the menu with other ways to log in on the in-app login page.")
            } icon: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .accessibilityIdentifier("loginPageAlternatives")
    }
}
