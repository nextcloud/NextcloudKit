// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import NextcloudKit
import SwiftUI

///
/// Host app options for ``ServerAddressView``. The defaults reproduce the plain login screen.
///
public struct LoginFlowConfiguration: Sendable {
    ///
    /// A server the user may pick instead of typing an address.
    ///
    public struct Server: Identifiable, Hashable, Sendable {
        public let name: String
        public let url: URL

        public var id: URL {
            url
        }

        public init(name: String, url: URL) {
            self.name = name
            self.url = url
        }
    }

    ///
    /// A web page the login view offers below the server address.
    ///
    public struct WebLink: Sendable {
        public let title: String
        public let url: URL

        public init(title: String, url: URL) {
            self.title = title
            self.url = url
        }
    }

    ///
    /// How the login flow continues after the server status check failed.
    ///
    public enum Recovery: Sendable {
        /// Start over with this address, e.g. after trusting a certificate or falling back to `http`.
        case retry(URL)

        /// End the login silently, e.g. when the user declined.
        case cancel

        /// Show the error in the login view.
        case presentError
    }

    public typealias ServerErrorHandler = @MainActor @Sendable (_ error: NKError, _ serverURL: URL) async -> Recovery
    public typealias CancelHandler = @MainActor @Sendable () -> Void

    ///
    /// Text and tint color on top of the background. Derived from the background color when `nil`.
    ///
    public var foregroundColor: Color?

    ///
    /// Replaces the placeholder of the server address field.
    ///
    public var serverAddressPrompt: String?

    ///
    /// Replaces the hint below the server address field.
    ///
    public var serverAddressDescription: String?

    ///
    /// Replaces the label of the server picker shown for ``enforcedServers`` until one is picked.
    ///
    public var enforcedServersPrompt: String?

    ///
    /// Prefills the server address field.
    ///
    public var initialServerAddress: String?

    public var isServerAddressEditable = true

    ///
    /// When not empty, a picker over these servers replaces the server address field, and QR codes, sign-ups and shared accounts for other hosts are refused.
    ///
    public var enforcedServers: [Server] = []

    ///
    /// A provider's sign-up page, which must end on the login callback URL with ``loginURLScheme``.
    ///
    public var providerSignUp: WebLink?

    ///
    /// Information about hosting a server, opened in the browser.
    ///
    public var hostingInformation: WebLink?

    ///
    /// Whether an explicit `http` scheme typed by the user is replaced with `https`.
    ///
    public var upgradesInsecureHTTP = false

    ///
    /// The scheme of login QR codes and of the URL the login page redirects to, without `://`.
    ///
    public var loginURLScheme = "nc"

    ///
    /// Shows a cancel button, which ends the login and then calls this. The host dismisses the view.
    ///
    public var onCancel: CancelHandler?

    ///
    /// Lets the host resolve a failed server check, e.g. with its own certificate trust prompt. Without it, the error is shown.
    ///
    public var onServerError: ServerErrorHandler?

    ///
    /// Offers importing a client certificate when the server asks for one, or refuses access in a way that may mean it.
    /// Off for ``AddAccountHandler``, which can't tell the app which certificate to bind to the account.
    ///
    var offersClientCertificateImport = true

    ///
    /// Decides whether to trust a server certificate the system doesn't, given its trust and host.
    /// Used by the in-app login page shown instead of the browser when a client certificate is needed.
    ///
    public var serverTrustEvaluator: (@Sendable (SecTrust, String) -> Bool)?

    public init() {}
}
