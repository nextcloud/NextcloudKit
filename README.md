<!--
  - SPDX-FileCopyrightText: 2022 Nextcloud GmbH and Nextcloud contributors
  - SPDX-License-Identifier: GPL-3.0-or-later
-->

<div align="center">
    <img src="NextcloudKit.png" alt="Logo of NextcloudKit" width="256" height="256" />
    <h1>NextcloudKit</h1>
    <p><strong>The official Swift library for building apps on top of Nextcloud.</strong></p>
    <a href="https://github.com/nextcloud/NextcloudKit/releases"><img src="https://img.shields.io/github/v/tag/nextcloud/NextcloudKit?label=version&sort=semver" alt="Latest version" /></a>
    <a href="https://swift.org/package-manager/"><img src="https://img.shields.io/badge/SwiftPM-compatible-orange" alt="Swift Package Manager compatible" /></a>
    <img src="https://img.shields.io/badge/platforms-iOS%20%7C%20macOS%20%7C%20tvOS%20%7C%20watchOS%20%7C%20visionOS-lightgrey" alt="Platforms" />
    <a href="LICENSE.txt"><img src="https://img.shields.io/badge/license-GPLv3-blue" alt="License GPLv3" /></a>
    <img src="https://api.reuse.software/badge/github.com/nextcloud/NextcloudKit" alt="REUSE status" />
</div>

NextcloudKit talks to [Nextcloud](https://nextcloud.com) servers for you: login, files over WebDAV, sharing, search, notifications, the Assistant and more, with `async` APIs and typed errors. It powers the official Nextcloud apps:

- [Nextcloud Files for iOS](https://github.com/nextcloud/ios)
- [Nextcloud Notes for iOS](https://github.com/nextcloud/notes-ios)
- [Nextcloud Talk for iOS](https://github.com/nextcloud/talk-ios)
- [Nextcloud Desktop client](https://github.com/nextcloud/desktop)

The package has two libraries:

| Library | What it gives you |
|---------|-------------------|
| **NextcloudKit** | The server APIs. Runs on iOS 17, macOS 11, tvOS 14, watchOS 7 and visionOS 1 or later. |
| **NextcloudKitUI** | Ready-made SwiftUI screens shared by the Nextcloud apps: the complete login (Login Flow v2 with QR code login), onboarding, the account menu and sharing. Built for iOS 17 or later. |

## Try the demo app

[`Examples/NextcloudKitDemo`](Examples/NextcloudKitDemo) is a small SwiftUI app that logs in with NextcloudKitUI and then browses, uploads, downloads and deletes files. Open `NextcloudKitDemo.xcodeproj`, run it on a simulator and log in to any Nextcloud server. Every screen points to the APIs it uses.

## Installation

### Swift Package Manager

In Xcode, choose *File ▸ Add Package Dependencies…* and enter `https://github.com/nextcloud/NextcloudKit`.

In a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/nextcloud/NextcloudKit", .upToNextMajor(from: "7.0.0"))
]
```

Then add the `NextcloudKit` library to your target, and `NextcloudKitUI` if you want the login screens.

### Local copy

Clone this repository and drag the folder into the Project navigator of your Xcode project. Xcode picks it up as a local Swift package. Then add the libraries to your app target under *General ▸ Frameworks, Libraries, and Embedded Content*.

From another Swift package, reference it by path:

```swift
dependencies: [
    .package(path: "../NextcloudKit")
]
```

## Quick start

### 1. Log in

`ServerAddressView` runs the whole login: it checks the server, opens the login page, waits for the user to grant access and also logs in from a QR code. You only store the credentials it hands back.

```swift
import NextcloudKitUI
import SwiftUI

struct LoginView: View {
    @State private var color = Color.blue

    var body: some View {
        ServerAddressView(backgroundColor: $color,
                          brandImage: Image(systemName: "cloud.fill"),
                          sharedAccounts: [],
                          userAgent: "MyApp/1.0") { host, user, appPassword in
            // Store the app password in the Keychain, then register the session (step 2).
        }
    }
}
```

`LoginFlowConfiguration` lets you preset or restrict server addresses, add a sign-up link and handle server errors.

You can also build your own login screen on top of `getLoginFlowV2Async` and `getLoginFlowV2PollAsync`.

### 2. Register a session

Every API takes an `account` string that names a session. Create the session once per account, at launch for saved accounts:

```swift
import NextcloudKit

NextcloudKit.shared.setup()

let account = "alice https://cloud.example.com"

NextcloudKit.shared.appendSession(account: account,
                                  urlBase: "https://cloud.example.com",
                                  user: "alice",
                                  userId: "alice",
                                  password: appPassword,
                                  userAgent: "MyApp/1.0",
                                  groupIdentifier: "")
```

The user id can differ from the login name. Read it with `getUserProfileAsync(account:)` after the login and update the session with `updateSession(account:userId:)`.

### 3. Call the APIs

```swift
let home = NKDav.homeURLStringNoSlash(urlBase: "https://cloud.example.com", userId: "alice")
let result = await NextcloudKit.shared.readFileOrFolderAsync(serverUrlFileName: home,
                                                             depth: "1",
                                                             account: account)

if result.error == .success {
    for file in result.files ?? [] {
        print(file.fileName, file.size)
    }
} else {
    print(result.error.errorDescription)
}
```

APIs don't throw. Each one returns an `NKError` that is `.success` when the request worked. Most APIs come in two forms: an `async` one ending in `Async`, and one with a completion handler.

## What's inside

| Area | Some of the APIs | Source |
|------|------------------|--------|
| Login | Login Flow v2, app passwords | [`NextcloudKit+Login.swift`](Sources/NextcloudKit/NextcloudKit+Login.swift) |
| Server and user | Server status, user profile, capabilities | [`NextcloudKit+API.swift`](Sources/NextcloudKit/NextcloudKit+API.swift), [`NextcloudKit+Capabilities.swift`](Sources/NextcloudKit/NextcloudKit+Capabilities.swift) |
| Files | List, create, copy, move, delete, favorites, trash bin | [`NextcloudKit+WebDAV.swift`](Sources/NextcloudKit/NextcloudKit+WebDAV.swift) |
| Transfers | Downloads, uploads, chunked uploads, background transfers | [`NextcloudKit+Download.swift`](Sources/NextcloudKit/NextcloudKit+Download.swift), [`NextcloudKit+Upload.swift`](Sources/NextcloudKit/NextcloudKit+Upload.swift), [`NextcloudKitBackground.swift`](Sources/NextcloudKit/NextcloudKitBackground.swift) |
| Sharing | Shares, download limits, unified sharing | [`NextcloudKit+Share.swift`](Sources/NextcloudKit/NextcloudKit+Share.swift), [`NextcloudKit+UnifiedSharing.swift`](Sources/NextcloudKit/NextcloudKit+UnifiedSharing.swift) |
| Collaboration | Comments, tags, file locking, group folders | [`NextcloudKit+Comments.swift`](Sources/NextcloudKit/NextcloudKit+Comments.swift), [`NextcloudKit+Tags.swift`](Sources/NextcloudKit/NextcloudKit+Tags.swift), [`NextcloudKit+FilesLock.swift`](Sources/NextcloudKit/NextcloudKit+FilesLock.swift) |
| Search and dashboard | Unified search, recommended files, dashboard widgets | [`NextcloudKit+Search.swift`](Sources/NextcloudKit/NextcloudKit+Search.swift), [`NextcloudKit+Dashboard.swift`](Sources/NextcloudKit/NextcloudKit+Dashboard.swift) |
| Photos | Albums, live photos | [`NextcloudKit+Albums.swift`](Sources/NextcloudKit/NextcloudKit+Albums.swift), [`NextcloudKit+Livephoto.swift`](Sources/NextcloudKit/NextcloudKit+Livephoto.swift) |
| Office | Nextcloud Office, direct editing | [`NextcloudKit+Richdocuments.swift`](Sources/NextcloudKit/NextcloudKit+Richdocuments.swift), [`NextcloudKit+DirectEditing.swift`](Sources/NextcloudKit/NextcloudKit+DirectEditing.swift) |
| Assistant | Text processing and task processing | [`NextcloudKit+AssistantV2.swift`](Sources/NextcloudKit/NextcloudKit+AssistantV2.swift) |
| User | User status, hovercards, push notifications, terms of service | [`NextcloudKit+UserStatus.swift`](Sources/NextcloudKit/NextcloudKit+UserStatus.swift), [`NextcloudKit+PushNotification.swift`](Sources/NextcloudKit/NextcloudKit+PushNotification.swift) |
| Security | End-to-end encryption keys and metadata | [`NextcloudKit+E2EE.swift`](Sources/NextcloudKit/NextcloudKit+E2EE.swift) |

The full reference is at **[nextcloud.github.io/NextcloudKit](https://nextcloud.github.io/NextcloudKit/documentation/nextcloudkit/)**.

## Testing

### Unit tests

Most functions call a server, so unit tests mock the Alamofire requests with [Mocker](https://github.com/WeTransfer/Mocker). See `Tests/NextcloudKitUnitTests`.

### Integration tests

Integration tests need a Nextcloud server at `http://localhost:8080` with the user `admin` and password `admin`.

1. Start one with Docker: `./create-docker-test-server.sh`. You can also use [nextcloud-easy-test](https://github.com/szaimen/nextcloud-easy-test).
2. If your server differs, change `Tests/NextcloudKitIntegrationTests/Common/TestConstants.swift`.
3. Run the `NextcloudKit-Package` scheme's tests.

## Contributing

Contributions are welcome! Read [`AGENTS.md`](AGENTS.md) for the conventions of this repository: it is written for AI agents but is just as useful for people.

Nextcloud doesn't require a CLA (Contributor License Agreement). The copyright belongs to all the individual contributors. Every new file starts with an SPDX header:

```
SPDX-FileCopyrightText: Nextcloud GmbH
SPDX-FileCopyrightText: <year> <your name>
SPDX-License-Identifier: GPL-3.0-or-later
```

Please read the [Code of Conduct](https://nextcloud.com/code-of-conduct/). It offers guidance so that Nextcloud participants can cooperate effectively in a positive and inspiring atmosphere.

More about contributing to Nextcloud: [nextcloud.com/contribute](https://nextcloud.com/contribute/).

## License

[GPLv3](LICENSE.txt) with the [Apple App Store exception](COPYING.iOS).
