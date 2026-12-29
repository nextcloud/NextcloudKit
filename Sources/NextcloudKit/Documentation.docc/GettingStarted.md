# Getting Started

Log in to a Nextcloud server, register a session and list the user's files.

## Overview

Using NextcloudKit takes three steps: get credentials, register a session for them, and call the APIs with that session's `account` identifier.

### Add the package

In Xcode, choose *File ▸ Add Package Dependencies…*, enter `https://github.com/nextcloud/NextcloudKit` and add the `NextcloudKit` library to your target. Add `NextcloudKitUI` too if you want the ready-made login screen.

### Configure NextcloudKit

Call ``NextcloudKit/NextcloudKit/setup(groupIdentifier:delegate:memoryCapacity:diskCapacity:removeAllCachedResponses:)`` once at launch, before the first request:

```swift
import NextcloudKit

NextcloudKit.shared.setup()
```

Pass `groupIdentifier` when app extensions share the sessions through an app group. Servers that ask for a client certificate need a different setup, see <doc:ClientCertificates>.

### Get credentials

Nextcloud apps never store the user's password. They ask the server for an *app password* through Login Flow v2: the user logs in on a web page, and the app polls the server until it hands out the app password.

The easiest way is `ServerAddressView` of the NextcloudKitUI library. It runs the whole flow, QR code login included, and calls your closure with the server address, the login name and the app password:

```swift
import NextcloudKitUI
import SwiftUI

ServerAddressView(backgroundColor: $color,
                  brandImage: Image(systemName: "cloud.fill"),
                  sharedAccounts: [],
                  userAgent: "MyApp/1.0") { host, user, appPassword in
    // Store the app password in the Keychain and register the session.
}
```

To build your own screen, start the flow with `getLoginFlowV2Async(serverUrl:)`, open the returned login address in a browser and poll `getLoginFlowV2PollAsync(token:endpoint:)` until it returns the credentials.

### Register a session

A session ties an `account` identifier to a server address and credentials. Register one per account, again at every launch for saved accounts:

```swift
let account = "alice https://cloud.example.com"

NextcloudKit.shared.appendSession(account: account,
                                  urlBase: "https://cloud.example.com",
                                  user: "alice",
                                  userId: "alice",
                                  password: appPassword,
                                  userAgent: "MyApp/1.0",
                                  groupIdentifier: "")
```

The `account` string is yours to choose. The Nextcloud apps use `"<user> <server address>"`, which stays unique when one user logs in on several servers.

The user id can differ from the login name, for example with LDAP. Read the real one and update the session:

```swift
let result = await NextcloudKit.shared.getUserProfileAsync(account: account)

if result.error == .success, let profile = result.userProfile {
    NextcloudKit.shared.updateSession(account: account, userId: profile.userId)
}
```

### Call the APIs

File APIs take the full WebDAV address of an item. ``NKDav`` builds the address of the user's root folder:

```swift
let home = NKDav.homeURLStringNoSlash(urlBase: "https://cloud.example.com", userId: profile.userId)

let result = await NextcloudKit.shared.readFileOrFolderAsync(serverUrlFileName: home,
                                                             depth: "1",
                                                             account: account)

if result.error == .success {
    for file in result.files ?? [] {
        print(file.fileName, file.size)
    }
}
```

With depth `"1"` the result holds the folder itself followed by its content.

### Handle errors

Most APIs don't throw. Each returns an ``NKError``: compare it with ``NKError/success`` and read ``NKError/errorCode`` and ``NKError/errorDescription`` otherwise. A few newer `async` APIs, such as `uploadChunkAsync`, throw instead.

Most APIs come in two forms: an `async` one ending in `Async`, and one with a completion handler. ``NKRequestOptions`` tunes a single request, for example its timeout or the queue that receives the completion.

### Check what the server supports

Optional features depend on the server version and its installed apps. Fetch the capabilities after the login and check them before using a feature:

```swift
let result = await NextcloudKit.shared.getCapabilitiesAsync(account: account)

if let capabilities = result.capabilities, capabilities.filesUndelete {
    // The trash bin is available.
}
```

NextcloudKit keeps the last capabilities of each account in ``NKCapabilities``.
