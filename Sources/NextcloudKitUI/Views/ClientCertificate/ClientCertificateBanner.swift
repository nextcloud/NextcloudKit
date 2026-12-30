// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

import LucidBanner
import NextcloudKit
import SwiftUI

///
/// The banner for client certificate problems, shown once in every window on the account while its certificate fails.
///
/// NextcloudKit shows it when the app's `NKClientCertificateDelegate` is a ``ClientCertificateBannerDelegate``.
///
@MainActor
public final class ClientCertificateBanner {
    public static let shared = ClientCertificateBanner()

    private struct SceneState {
        /// The banner shown, its account and whether it blocks the app, so repeated errors don't show it again.
        var shown: (token: Int, account: String, isBlocking: Bool)?
        /// Set while the user fixes the certificate or adds an account; the banner waits until they are done.
        /// Without a generation of the certificates, the account's server is checked afterwards anyway.
        var pause: (account: String?, generation: Int?)?
        /// What the banner paused for. The pause ends with it, also when the app closes it without an answer.
        var presented: UIViewController?
        /// Accounts that already got the banner for a 403 in this window.
        var refusedAccounts: Set<String> = []
    }

    private var scenes: [ObjectIdentifier: SceneState] = [:]

    private var store: NKClientIdentityStore? {
        NextcloudKit.shared.nkCommonInstance.clientIdentityStore
    }

    private var delegate: ClientCertificateBannerDelegate? {
        store?.delegate as? ClientCertificateBannerDelegate
    }

    init() {
        NotificationCenter.default.addObserver(self, selector: #selector(sceneDidDisconnect), name: UIScene.didDisconnectNotification, object: nil)
    }

    // MARK: - Showing

    ///
    /// Shows a banner that blocks the app until the user fixes the certificate or moves to another account.
    ///
    /// A 403 alone may come from a firewall rather than a certificate check, so its banner can be dismissed and shows once per window.
    /// Call it for the client certificate errors of your own requests; NextcloudKit only reports those of the server status check.
    ///
    /// - Parameters:
    ///   - error: A client certificate error, or a 403 that may hide one.
    ///   - account: The account whose request failed.
    ///
    public func show(_ error: NKError, account: String) {
        guard let delegate, let serverURL = serverURL(of: account) else { return }

        for case let windowScene as UIWindowScene in UIApplication.shared.connectedScenes where delegate.activeAccount(in: windowScene) == account {
            show(error, account: account, serverURL: serverURL, in: windowScene, delegate: delegate)
        }
    }

    private func show(_ error: NKError, account: String, serverURL: URL, in windowScene: UIWindowScene, delegate: ClientCertificateBannerDelegate) {
        let sceneID = ObjectIdentifier(windowScene)

        guard !isPaused(notingErrorOf: account, sceneID: sceneID) else { return }

        // LucidBanner drops banners in the background; the app checks the server again when it comes back.
        guard windowScene.activationState != .background, let bounds = windowScene.appWindow?.safeAreaLayoutGuide.layoutFrame else { return }

        // Only a certificate error replaces a banner of the same account, and only the dismissable one of a 403.
        if let shown = scenes[sceneID]?.shown,
           shown.account == account,
           shown.isBlocking || !error.isClientCertificateError,
           isShown(in: windowScene) {
            return
        }

        guard let isBlocking = willShow(for: error, account: account, sceneID: sceneID) else { return }

        let hasCertificate = store?.identity(forAccount: account) != nil
        let text = Self.text(for: error, hasCertificate: hasCertificate)
        let accountLabel = "\(delegate.displayName(of: account)) · \(serverURL.hostAndPort)"

        // LucidBanner reads the texts to VoiceOver.
        let payload = LucidBannerPayload(
            title: text.title,
            subtitle: text.message,
            footnote: accountLabel,
            vPosition: .top,
            verticalMargin: 10,
            horizontalLayout: windowScene.traitCollection.userInterfaceIdiom == .pad ? .centered(width: min(500, bounds.width)) : .stretch(margins: 20),
            swipeToDismiss: !isBlocking,
            blocksTouches: isBlocking
        )

        let otherAccounts = delegate.allAccounts()
            .filter { $0.account != account }
            .map { ClientCertificateBannerView.Account(id: $0.account, name: delegate.displayName(of: $0.account), host: $0.serverURL.hostAndPort) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        let banner = LucidBannerRegistry.shared.banner(for: windowScene)

        // Presents right away, so the banner counts as shown at once and no other banner's .replace can drop it from the queue.
        banner.dismissAll(animated: false)

        let token = banner.show(payload: payload, policy: .replace) { state in
            ClientCertificateBannerView(state: state, hasCertificate: hasCertificate, otherAccounts: otherAccounts, canAddAccount: delegate.canAddAccount) {
                self.repair(account: account, serverURL: serverURL, reason: text.message, hasCertificate: hasCertificate, in: windowScene)
            } onSwitch: { otherAccount in
                self.dismiss(in: windowScene)
                delegate.switchAccount(to: otherAccount, in: windowScene)
            } onAdd: {
                self.pause(in: windowScene)
                delegate.addAccount(in: windowScene) {
                    self.resume(in: windowScene)
                }
            } onRemove: {
                self.confirmRemoval(of: account, label: accountLabel, in: windowScene, delegate: delegate)
            } onClose: {
                self.dismiss(in: windowScene)
            }
            .task {
                // The banner goes away once the server accepts the account again.
                while (try? await Task.sleep(for: .seconds(15))) != nil {
                    // Its own task, so dismissing the banner on success doesn't cancel what the app loads next.
                    await Task {
                        self.dismissIfAccountChanged(in: windowScene)
                        await delegate.checkServer(of: account, in: windowScene)
                    }.value
                }
            }
        }

        scenes[sceneID, default: SceneState()].shown = (token, account, isBlocking)

        // LucidBanner drops it if the app goes to the background now, maybe before the user saw it, so it may show again.
        if windowScene.activationState != .foregroundActive {
            scenes[sceneID]?.refusedAccounts.remove(account)
        }
    }

    ///
    /// Whether the banner for the error blocks the app, or `nil` when the account already got the dismissable banner of a 403 in this window, which this remembers.
    ///
    func willShow(for error: NKError, account: String, sceneID: ObjectIdentifier) -> Bool? {
        guard !error.isClientCertificateError else { return true }

        return scenes[sceneID, default: SceneState()].refusedAccounts.insert(account).inserted ? false : nil
    }

    ///
    /// A 403 isn't proof of a certificate problem, so its text only suggests one.
    ///
    private static func text(for error: NKError, hasCertificate: Bool) -> (title: String, message: String) {
        switch error.kind {
        case .clientCertificateRequired:
            return (String(localized: "Client Certificate Required", bundle: .module, comment: "Title of the banner shown when a server asks for a client certificate."),
                    String(localized: "Import the certificate from your administrator to keep using this account.", bundle: .module, comment: "Message of the banner shown when a server asks for a client certificate."))
        case .clientCertificateRejected:
            return (String(localized: "Client Certificate Rejected", bundle: .module, comment: "Title of the banner shown when a server refuses the client certificate."),
                    String(localized: "The certificate may have expired or been revoked. Replace it with a new one from your administrator.", bundle: .module, comment: "Message of the banner shown when a server refuses the client certificate."))
        default:
            let message = hasCertificate
                ? String(localized: "This server may need a different client certificate. If your administrator gave you a new one, replace it.", bundle: .module, comment: "Message of the banner shown when a server refuses access to an account with a client certificate.")
                : String(localized: "This server may need a client certificate. If your administrator gave you one, import it.", bundle: .module, comment: "Message of the banner shown when a server refuses access to an account without a client certificate.")

            return (String(localized: "Access Refused", bundle: .module, comment: "Title of the banner shown when a server refuses access, which may be about a client certificate."), message)
        }
    }

    // MARK: - Hiding

    ///
    /// Whether the banner is up. Don't show another LucidBanner in the window then, as that would replace it.
    ///
    public func isShown(in windowScene: UIWindowScene) -> Bool {
        guard let shown = scenes[ObjectIdentifier(windowScene)]?.shown else { return false }

        return LucidBannerRegistry.shared.banner(for: windowScene).isAlive(shown.token)
    }

    ///
    /// Removes the banner of an account from all windows. Call it when the server accepted the account.
    ///
    public func dismiss(account: String) {
        for case let windowScene as UIWindowScene in UIApplication.shared.connectedScenes where scenes[ObjectIdentifier(windowScene)]?.shown?.account == account {
            dismiss(in: windowScene)
        }
    }

    ///
    /// Removes the banner of the previous account. Call it after the window switched to another account.
    ///
    public func dismissIfAccountChanged(in windowScene: UIWindowScene) {
        guard let shown = scenes[ObjectIdentifier(windowScene)]?.shown, shown.account != delegate?.activeAccount(in: windowScene) else { return }

        dismiss(in: windowScene)
    }

    private func dismiss(in windowScene: UIWindowScene) {
        guard let shown = scenes[ObjectIdentifier(windowScene)]?.shown else { return }

        scenes[ObjectIdentifier(windowScene)]?.shown = nil

        LucidBannerRegistry.shared.banner(for: windowScene).dismiss(for: shown.token)
    }

    ///
    /// Hides the banner while the user is in the account's settings, which it would cover, until ``resume(in:)``.
    ///
    public func pause(in windowScene: UIWindowScene) {
        pause(in: windowScene, presenting: nil)
    }

    private func pause(in windowScene: UIWindowScene, presenting viewController: UIViewController?) {
        let sceneID = ObjectIdentifier(windowScene)

        // The user didn't close it, so another 403 may show it again afterwards.
        if isShown(in: windowScene), let account = scenes[sceneID]?.shown?.account {
            scenes[sceneID]?.refusedAccounts.remove(account)
        }

        startPause(account: delegate?.activeAccount(in: windowScene), generation: store?.generation, presenting: viewController, sceneID: sceneID)
        dismiss(in: windowScene)
    }

    func startPause(account: String?, generation: Int?, presenting viewController: UIViewController? = nil, sceneID: ObjectIdentifier) {
        scenes[sceneID, default: SceneState()].presented = viewController

        if let pause = scenes[sceneID]?.pause, pause.account == account { return }

        let isShown = scenes[sceneID]?.shown != nil

        scenes[sceneID]?.pause = (account, isShown ? nil : generation)
    }

    ///
    /// Whether the banner waits for the user, which remembers that the account's server is to be checked afterwards.
    ///
    func isPaused(notingErrorOf account: String, sceneID: ObjectIdentifier) -> Bool {
        if let presented = scenes[sceneID]?.presented, presented.presentingViewController == nil {
            _ = endPause(generation: nil, sceneID: sceneID)
        }

        guard scenes[sceneID]?.pause != nil else { return false }

        scenes[sceneID]?.pause = (account, nil)

        return true
    }

    ///
    /// - Returns: The account whose server to check, or `nil` when there was no problem and no certificate changed.
    ///
    func endPause(generation: Int?, sceneID: ObjectIdentifier) -> String? {
        guard let pause = scenes[sceneID]?.pause else { return nil }

        scenes[sceneID]?.pause = nil
        scenes[sceneID]?.presented = nil

        return pause.generation == nil || pause.generation != generation ? pause.account : nil
    }

    ///
    /// Ends ``pause(in:)`` and checks the server again if there was a problem or a certificate changed, so the banner returns if the account is still active and its certificate still fails.
    ///
    public func resume(in windowScene: UIWindowScene) {
        guard let account = endPause(generation: store?.generation, sceneID: ObjectIdentifier(windowScene)),
              let delegate,
              account == delegate.activeAccount(in: windowScene),
              serverURL(of: account) != nil else {
            return
        }

        Task {
            await delegate.checkServer(of: account, in: windowScene)
        }
    }

    @objc private func sceneDidDisconnect(_ notification: Notification) {
        guard let windowScene = notification.object as? UIWindowScene else { return }

        dismiss(in: windowScene)

        scenes[ObjectIdentifier(windowScene)] = nil
        LucidBannerRegistry.shared.remove(for: windowScene)
    }

    // MARK: - Actions

    private func repair(account: String, serverURL: URL, reason: String, hasCertificate: Bool, in windowScene: UIWindowScene) {
        guard let store else { return }

        let view = ClientCertificateRepairView(store: store, account: account, serverURL: serverURL, reason: reason, hasCertificate: hasCertificate)
            .onDisappear {
                self.resume(in: windowScene)
            }

        let host = UIHostingController(rootView: view)

        host.isModalInPresentation = true

        present(host, in: windowScene)
    }

    private func confirmRemoval(of account: String, label: String, in windowScene: UIWindowScene, delegate: ClientCertificateBannerDelegate) {
        let alert = UIAlertController(title: String(localized: "Remove Account from This Device?", bundle: .module, comment: "Title of the confirmation before removing an account from the app."), message: label, preferredStyle: .alert)

        alert.addAction(UIAlertAction(title: String(localized: "Remove Account", bundle: .module, comment: "Button label which removes an account from the app."), style: .destructive) { _ in
            // Closed with an answer, so the pause lasts until the account is gone.
            self.scenes[ObjectIdentifier(windowScene)]?.presented = nil

            Task {
                await delegate.removeAccount(account)

                self.dismiss(account: account)
                self.resume(in: windowScene)
            }
        })

        alert.addAction(UIAlertAction(title: String(localized: "Cancel", bundle: .module, comment: "Button label"), style: .cancel) { _ in
            self.resume(in: windowScene)
        })

        present(alert, in: windowScene)
    }

    ///
    /// Presents on top of the app, without the banner, which would cover it.
    ///
    private func present(_ viewController: UIViewController, in windowScene: UIWindowScene) {
        guard var presenter = windowScene.appWindow?.rootViewController else { return }

        while let presented = presenter.presentedViewController {
            presenter = presented
        }

        pause(in: windowScene, presenting: viewController)
        presenter.present(viewController, animated: true)
    }

    private func serverURL(of account: String) -> URL? {
        delegate?.allAccounts().first { $0.account == account }?.serverURL
    }
}

private extension UIWindowScene {
    /// The app's own window, not one above it such as a banner or a passcode screen.
    var appWindow: UIWindow? {
        windows.first { $0.windowLevel == .normal && !$0.isHidden && $0.rootViewController != nil }
    }
}

private extension URL {
    var hostAndPort: String {
        [host, port.map(String.init)].compactMap { $0 }.joined(separator: ":")
    }
}
