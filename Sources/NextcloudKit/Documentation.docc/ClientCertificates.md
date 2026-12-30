# Client Certificates

Let users connect to servers that ask for a client certificate (mTLS).

## Overview

NextcloudKit imports and stores the certificates, shows them to the right servers, offers the import during the login, and tells the user when a certificate is missing or refused. This page lists what is left for your app. It needs iOS 17; without NextcloudKitUI, visionOS works too.

The demo app shows all of it in `Examples/NextcloudKitDemo`; start with `DemoCertificateDelegate.swift`. Files, the Nextcloud app for iOS, also covers what only some apps need.

### What every app needs

**1. The setup, in the app and in every extension.** Pass a `clientCertificateDelegate` to the setup call your app already has. Call it at launch, before the login can open:

```swift
NextcloudKit.shared.setup(groupIdentifier: "group.com.example.app",
                          delegate: networkingDelegate, // Your NextcloudKitDelegate, if you have one.
                          clientCertificateDelegate: certificateDelegate)
```

Extensions pass `nil`. The app and its extensions must share the first keychain access group of their entitlements; see *Another keychain group* below if they don't. An app without extensions needs no `groupIdentifier`.

**2. A delegate,** for what only your app knows. `ClientCertificateBannerDelegate` is in NextcloudKitUI, which then shows the problems and lets the user fix them:

```swift
final class CertificateDelegate: ClientCertificateBannerDelegate {
    nonisolated func allAccounts() -> [(account: String, serverURL: URL)] {
        // Every stored account, also those without a certificate. Called on any thread.
    }

    func activeAccount(in windowScene: UIWindowScene) -> String? {
        // The account this window shows.
    }

    func displayName(of account: String) -> String {
        // The name the user knows it by.
    }

    func switchAccount(to account: String, in windowScene: UIWindowScene) {
        // Show the other account. With a single account, this is never called.
    }

    func removeAccount(_ account: String) async {
        // Remove it, then show another account or the login.
    }
}
```

It works the same in UIKit and SwiftUI apps. Two more functions are optional. `addAccount(in:onClose:)`, with `canAddAccount`, puts the login behind a button. `checkServer(of:in:)` replaces the default check of the server status, which runs every 15 seconds while the banner is up: implement it to also load what failed, and call `ClientCertificateBanner.shared.dismiss(account:)` once the server accepts the account.

NextcloudKit reports problems of the server status check only, so call `getServerStatusAsync(serverUrl:account:)` with the account when the app opens, comes back or switches to another account. For errors of other requests, call `ClientCertificateBanner.shared.show(_:account:)` when `NKError.isClientCertificateError` is true.

**3. Two calls.**

| When | Call |
|---|---|
| The login's account is stored | `try context.bindClientCertificate(to: account)` |
| An account was removed, and `allAccounts()` no longer lists it | `NextcloudKit.shared.accountRemoved(account)` |

The context is the fourth value `ServerAddressView` passes to your closure. A certificate that isn't bound is deleted after a day, so the login doesn't offer the import to a closure without the context.

When the user logs in to an account the app already has, bind before that account's first request. Otherwise the request presents the old certificate, which may be why the user logs in again. The account keeps its certificate unless the login imported another one.

When a request fails while your closure adds the account, throw its `NKError` itself. The login then offers the import and runs the closure again.

Use the same `account` string as in `appendSession(account:…)` everywhere.

**4. A settings entry.** `ClientCertificateSettingsView(account:serverURL:)` shows, replaces and removes an account's certificate. Push it onto a navigation stack. The banner would cover it, so call `ClientCertificateBanner.shared.pause(in:)` when your settings open and `resume(in:)` when they close.

### What some apps need

The store is `NextcloudKit.shared.nkCommonInstance.clientIdentityStore`.

- **Another keychain group:** certificates go to the first keychain access group in the entitlements, which the app and all extensions must share. Otherwise pass `clientIdentityStore: NKClientIdentityStore(accessGroup:groupIdentifier:)` to the setup, with a group they do share. Don't use a group that another app uses too: the keychain keeps one copy of a certificate per group, so apps that import the same one take it from each other, even with different namespaces.
- **Your own LucidBanners:** don't show one while `ClientCertificateBanner.shared.isShown(in:)`, as it would replace the certificate banner.
- **Several accounts:** call `ClientCertificateBanner.shared.dismissIfAccountChanged(in:)` after a window switched accounts.
- **No NextcloudKitUI:** adopt `NKClientCertificateDelegate` and show the problems yourself.
- **Your own `URLSession`:** answer its challenges with `await NextcloudKit.shared.answer(challenge, account: account)`. It refuses self-signed servers unless you pass a `serverTrustEvaluator`. Create a new session when `store.generation` changed, as open connections keep the old certificate.
- **Web views:** answer their challenges the same way, in `webView(_:respondTo:)`. Call `store.allowEditorHosts(of:capabilities:forAccount:)` before opening an editor, which may run on another host.
- **Your own login screen:** call `store.finishAccountRemovals()` when it opens. Show `ClientCertificateImportView`, then call `store.setLoginAttempt(_:hosts:)` and repeat the request. Create an `AddAccountContext(serverURL:)` to bind the certificate.
- **The server revoked the app password:** call `NextcloudKit.shared.accountRemoved(account, identity: .keepForServer)`, so logging in again needs no import. Then call `ClientCertificateBanner.shared.dismiss(account:)`, as its banner may still be up.
- **Remote wipe:** call `NextcloudKit.shared.accountRemoved(account, identity: .deferred)`, confirm the wipe to the server, then call `NextcloudKit.shared.accountRemoved(account)`. Keep the account's session until then.
- **App reset, and the first launch after an install:** call `store.removeAll()`, as keychain items outlive the app.

A 403 can come from a proxy that wants another certificate. Don't discard local data because of one, unless your server app sent it.

### Known limits

- `AVPlayer`, VLC and PhotoKit upload jobs can't present a certificate. Download media before playing it, and upload without PhotoKit.
- Safari and in-app Safari views only use certificates installed on the device.
- The login page shown in the app can't use passkeys.
- During the login only the server, its login page and its poll endpoint get the certificate, so single sign-on on another host that requires it doesn't work.
- WebRTC connections, such as calls, can't present a certificate.
- A session shared by several accounts can't tell them apart, so it may present another account's certificate for the same server.
- On your own sessions a lost connection can look like a refused certificate, as NextcloudKit doesn't see their responses.
- When a user removes a certificate in the settings, accounts on the same server that relied on it lose it too.
