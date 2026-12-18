// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

///
/// The login page in the app, which presents the client certificate bound to its host. It closes once the login succeeded.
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
                }
        }
    }
}
