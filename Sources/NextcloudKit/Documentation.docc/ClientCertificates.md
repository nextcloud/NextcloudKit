# Client Certificates

Let users connect to servers that ask for a client certificate (mTLS).

## Overview

NextcloudKit imports and stores the certificates, shows them to the right servers and offers the import during the login. This page lists what is left for your app. It needs iOS 17 or visionOS.

Files, the Nextcloud app for iOS, is the reference implementation.

### What every app needs

**1. One store, set up in every process.** The app and its extensions create the store the same way:

```swift
let store = NKClientIdentityStore(accessGroup: nil, groupIdentifier: "group.com.example.app")

NextcloudKit.shared.setup(groupIdentifier: "group.com.example.app",
                          delegate: networkingDelegate, // Your NextcloudKitDelegate, if you have one.
                          clientIdentityStore: store,
                          clientCertificateDelegate: certificateDelegate)
```

This replaces the setup call your app already has.

With `accessGroup: nil` the certificates go to the first keychain access group in the entitlements. The app and all extensions must share that group; otherwise name one they do share. Don't use a group that another app uses too: the keychain keeps one copy of a certificate per group, so apps that import the same one take it from each other, even with different namespaces.

Extensions pass `nil` as `clientCertificateDelegate`.

**2. A delegate.** `NKClientCertificateDelegate` has two functions, for what only your app knows:

```swift
extension AppDelegate: NKClientCertificateDelegate {
    nonisolated func allAccounts() -> [(account: String, serverURL: URL)] {
        // Every stored account, also those without a certificate. Called on any thread.
    }

    func clientCertificateProblem(_ error: NKError, account: String) {
        // Tell the user, and lead them to the certificate settings.
    }
}
```

NextcloudKit reports problems of the server status check only, so call `getServerStatusAsync(serverUrl:account:)` with the account when the app opens. For errors of other requests, check `NKError.isClientCertificateError` where you show them.

**3. Three calls.**

| When | Call |
|---|---|
| Your accounts are loaded at launch | `store.finishAccountRemovals()` |
| The login's account is stored | `store.bind(fingerprint, account: account, serverURL: serverURL)` |
| An account was removed, and `allAccounts()` no longer lists it | `store.accountRemoved(account)` |

The fingerprint is in the `AddAccountContext` that `ServerAddressView` passes to your closure as fourth value. A certificate that isn't bound is deleted after a day, so the login doesn't offer the import to a closure without the context.

When the user logs in to an account the app already has, bind before that account's first request. Otherwise the request presents the old certificate, which may be why the user logs in again.

Use the same `account` string as in `appendSession(account:…)` everywhere.

**4. A settings entry.** `ClientCertificateSettingsView` of NextcloudKitUI shows, replaces and removes an account's certificate.

### What some apps need

- **Your own `URLSession`:** answer its challenges with `store.answer(_:account:)`. Create a new session when `store.generation` changed, as open connections keep the old certificate.
- **Web views:** answer their challenges with `store.answer(_:account:)` too. Call `store.allowEditorHosts(of:capabilities:forAccount:)` before opening an editor, which may run on another host.
- **Your own login screen:** show `ClientCertificateImportView`, then call `store.setLoginAttempt(_:hosts:)` and repeat the request.
- **The server revoked the app password:** call `store.accountRemoved(account, identity: .keepForServer)`, so logging in again needs no import.
- **Remote wipe:** call `store.accountRemoved(account, identity: .deferred)`, confirm the wipe to the server, then call `store.accountRemoved(account)`. Keep the account's session until then.
- **App reset, and the first launch after an install:** call `store.removeAll()`, as keychain items outlive the app.

A 403 can come from a proxy that wants another certificate. Don't discard local data because of one, unless your server app sent it.

### Known limits

- `AVPlayer`, VLC and PhotoKit upload jobs can't present a certificate. Download media before playing it, and upload without PhotoKit.
- Safari and in-app Safari views only use certificates installed on the device.
- The login page shown in the app can't use passkeys.
- WebRTC connections, such as calls, can't present a certificate.
- A session shared by several accounts can't tell them apart, so it may present another account's certificate for the same server.
- On your own sessions a lost connection can look like a refused certificate, as NextcloudKit doesn't see their responses.
- When a user removes a certificate in the settings, accounts on the same server that relied on it lose it too.
