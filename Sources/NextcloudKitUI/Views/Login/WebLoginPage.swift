// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

///
/// The page of a ``WebLoginModel`` with its loading and error states, colored like the page as in Safari.
///
struct WebLoginPage: View {
    let model: WebLoginModel

    /// The accessibility identifier of the retry button shown on errors.
    let retryIdentifier: String

    var body: some View {
        ZStack {
            WebView(webView: model.webView)
                .ignoresSafeArea(edges: .bottom)

            if let errorMessage = model.errorMessage {
                ContentUnavailableView {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                } actions: {
                    Button(String(localized: "Retry", bundle: .module)) {
                        model.retry()
                    }
                    .accessibilityIdentifier(retryIdentifier)
                }
                .background(Color(uiColor: .systemBackground))
            } else if model.isLoading {
                ProgressView()
                    .controlSize(.large)
            }
        }
        .navigationTitle(model.url.host ?? "")
        .navigationBarTitleDisplayMode(.inline)
        // Colored like the page, as in Safari, since the bar does not track the web view's scrolling.
        .toolbarBackground(model.pageColor ?? Color(uiColor: .systemBackground), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(model.pageColor.map { $0.readable == .white ? .dark : .light }, for: .navigationBar)
        .onAppear {
            model.start()
        }
    }
}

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
