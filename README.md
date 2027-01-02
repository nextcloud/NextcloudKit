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
| **NextcloudKitUI** | Ready-made SwiftUI screens shared by the Nextcloud apps: the complete login (Login Flow v2 with QR code login), the sharing screens of unified sharing, onboarding and the account menu. Built for iOS 17 or later. |

## Try the demo app

[`Examples/NextcloudKitDemo`](Examples/NextcloudKitDemo) is a small SwiftUI app that logs in with NextcloudKitUI and then browses, uploads, downloads, deletes and shares files. Open `NextcloudKitDemo.xcodeproj`, run it on a simulator and log in to any Nextcloud server. Every screen points to the APIs it uses.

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

`LoginFlowConfiguration` lets you change the texts and colors, preset the server address or restrict it to a list, add sign-up and hosting links, show a cancel button, and recover from server errors, for example by asking the user to trust a certificate. Accounts that other Nextcloud apps on the device share through an app group (`NKShareAccounts`) can be passed as `sharedAccounts` for a one-tap login.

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

Most APIs don't throw: each one returns an `NKError` that is `.success` when the request worked. A few newer `async` APIs, such as `uploadChunkAsync`, throw instead. Most APIs come in two forms: an `async` one ending in `Async`, and one with a completion handler.

### 4. Share a file (optional)

On servers with unified sharing, `UnifiedShareListView` shows the shares of a file and lets the user create and edit them: invite people or create links, pick permissions and fill in the options the server asks for, such as a password or an expiration date.

```swift
import NextcloudKit
import NextcloudKitUI
import SwiftUI

struct SharingView: View {
    let account: String
    let file: NKFile
    @State private var isUnifiedSharingEnabled = false

    var body: some View {
        Group {
            if isUnifiedSharingEnabled {
                // `sourceId` is the id of the file to share.
                UnifiedShareListView(account: account, sourceId: file.fileId, isDirectory: file.directory)
            }
        }
        .task {
            let result = await NextcloudKit.shared.getCapabilitiesAsync(account: account)
            isUnifiedSharingEnabled = result.capabilities?.unifiedSharingEnabled ?? false
        }
    }
}
```

To open the editor for a new share from your own button, pass a `CreateUnifiedShareTrigger` and set its `isPresenting` to `true`.

## What's inside

### Server APIs

| Area | What you get | Source |
|------|--------------|--------|
| Login | Login Flow v2, one-time and app passwords | [`NextcloudKit+Login.swift`](Sources/NextcloudKit/NextcloudKit+Login.swift) |
| Server and user | Server status and reachability, user profile and metadata, avatars, capabilities, terms of service, remote wipe, client diagnostics | [`NextcloudKit+API.swift`](Sources/NextcloudKit/NextcloudKit+API.swift), [`NextcloudKit+Capabilities.swift`](Sources/NextcloudKit/NextcloudKit+Capabilities.swift), [`NextcloudKit+TermsOfService.swift`](Sources/NextcloudKit/NextcloudKit+TermsOfService.swift) |
| Files | List, read by file id, create, copy, move, delete, favorites, validated trash bin listings, WebDAV search, previews | [`NextcloudKit+WebDAV.swift`](Sources/NextcloudKit/NextcloudKit+WebDAV.swift), [`NextcloudKit+API.swift`](Sources/NextcloudKit/NextcloudKit+API.swift) |
| Transfers | Downloads, uploads, chunked uploads, background transfers, direct download links | [`NextcloudKit+Download.swift`](Sources/NextcloudKit/NextcloudKit+Download.swift), [`NextcloudKit+Upload.swift`](Sources/NextcloudKit/NextcloudKit+Upload.swift), [`NextcloudKitBackground.swift`](Sources/NextcloudKit/NextcloudKitBackground.swift), [`NextcloudKit+API.swift`](Sources/NextcloudKit/NextcloudKit+API.swift) |
| Sharing | Shares, sharee search, download limits, unified sharing | [`NextcloudKit+Share.swift`](Sources/NextcloudKit/NextcloudKit+Share.swift), [`NextcloudKit+ShareDownloadLimit.swift`](Sources/NextcloudKit/NextcloudKit+ShareDownloadLimit.swift), [`NextcloudKit+UnifiedSharing.swift`](Sources/NextcloudKit/NextcloudKit+UnifiedSharing.swift) |
| Collaboration | Comments, tags, file locking, group folders, governance labels | [`NextcloudKit+Comments.swift`](Sources/NextcloudKit/NextcloudKit+Comments.swift), [`NextcloudKit+Tags.swift`](Sources/NextcloudKit/NextcloudKit+Tags.swift), [`NextcloudKit+FilesLock.swift`](Sources/NextcloudKit/NextcloudKit+FilesLock.swift), [`NextcloudKit+Groupfolders.swift`](Sources/NextcloudKit/NextcloudKit+Groupfolders.swift), [`NextcloudKit+Governance.swift`](Sources/NextcloudKit/NextcloudKit+Governance.swift) |
| Teams | List and create teams, members, invitations, shared resources, team avatars, the Collectives folder | [`NextcloudKit+Teams.swift`](Sources/NextcloudKit/NextcloudKit+Teams.swift) |
| Activity and notifications | Activity stream, notifications, push notification subscription on the server and the push proxy | [`NextcloudKit+API.swift`](Sources/NextcloudKit/NextcloudKit+API.swift), [`NextcloudKit+PushNotification.swift`](Sources/NextcloudKit/NextcloudKit+PushNotification.swift) |
| Search and dashboard | Unified search, recommended files, dashboard widgets | [`NextcloudKit+Search.swift`](Sources/NextcloudKit/NextcloudKit+Search.swift), [`NextcloudKit+RecommendedFiles.swift`](Sources/NextcloudKit/NextcloudKit+RecommendedFiles.swift), [`NextcloudKit+Dashboard.swift`](Sources/NextcloudKit/NextcloudKit+Dashboard.swift) |
| Photos | Albums, albums shared with you, sharing an album with users, groups and public links, places (photos grouped by city), tags on images and the photos with a tag, folders that hold photos and folders shared with you, live photos | [`NextcloudKit+Albums.swift`](Sources/NextcloudKit/NextcloudKit+Albums.swift), [`NextcloudKit+Tags.swift`](Sources/NextcloudKit/NextcloudKit+Tags.swift), [`NextcloudKit+PhotoFolders.swift`](Sources/NextcloudKit/NextcloudKit+PhotoFolders.swift), [`NextcloudKit+Livephoto.swift`](Sources/NextcloudKit/NextcloudKit+Livephoto.swift) |
| Office | Nextcloud Office templates and documents, direct editing | [`NextcloudKit+Richdocuments.swift`](Sources/NextcloudKit/NextcloudKit+Richdocuments.swift), [`NextcloudKit+DirectEditing.swift`](Sources/NextcloudKit/NextcloudKit+DirectEditing.swift) |
| Assistant | Text processing (v1), task processing and chat (v2) | [`NextcloudKit+Assistant.swift`](Sources/NextcloudKit/NextcloudKit+Assistant.swift), [`NextcloudKit+AssistantV2.swift`](Sources/NextcloudKit/NextcloudKit+AssistantV2.swift) |
| People | User status, hovercards | [`NextcloudKit+UserStatus.swift`](Sources/NextcloudKit/NextcloudKit+UserStatus.swift), [`NextcloudKit+Hovercard.swift`](Sources/NextcloudKit/NextcloudKit+Hovercard.swift) |
| Server apps | Client integration actions that server apps add to files, external sites | [`NextcloudKit+ClientIntegration.swift`](Sources/NextcloudKit/NextcloudKit+ClientIntegration.swift), [`NextcloudKit+API.swift`](Sources/NextcloudKit/NextcloudKit+API.swift) |
| Security | End-to-end encryption keys, certificates and metadata | [`NextcloudKit+E2EE.swift`](Sources/NextcloudKit/NextcloudKit+E2EE.swift) |

### Transfers in detail

- **Uploads and downloads** (`uploadAsync`, `downloadAsync`) report progress and expose the `URLSessionTask` so you can cancel it. Uploads can set the creation and modification dates and create missing parent folders (`autoMkcol`). Downloads return the full HTTP response, so the ETag and modification date are at hand.
- **Chunked uploads** (`uploadChunkAsync`) send large files in pieces of the size you choose, with progress per chunk and for the whole file. An interrupted upload resumes from the chunks already on the server. The server assembles the file at the end; you can add a whole-file checksum and replace the destination only if its ETag still matches (`ifMatch`).
- **Background transfers** (`NKBackground`) run on background `URLSession`s, so they continue while the app is suspended. Progress and completion arrive through `NextcloudKitDelegate`.
- **Previews and avatars** (`downloadPreviewAsync`, `downloadAvatarAsync`) accept an ETag to skip downloading images that did not change.

### End-to-end encryption in detail

NextcloudKit covers the server side of [end-to-end encryption](https://github.com/nextcloud/end_to_end_encryption): it moves keys, certificates and encrypted metadata, and your app does the cryptography. All calls use API v2 unless you set another version in `NKRequestOptions`, and `e2EEEnabled` / `e2EEApiVersion` in the capabilities tell you what the server supports.

- **Keys and certificates**: sign the user's certificate from a CSR (`signE2EECertificateAsync`), store and fetch the encrypted private key (`storeE2EEPrivateKeyAsync`, `getE2EEPrivateKeyAsync`), fetch the certificates of the user or of other users to share with (`getE2EECertificateAsync`), read the server's public key (`getE2EEPublicKeyAsync`), and delete keys when the user resets encryption.
- **Encrypted folders**: mark or unmark a folder as encrypted (`markE2EEFolderAsync`), and lock it with a token and counter while you change it (`lockE2EEFolderAsync`), so two clients never write at the same time.
- **Metadata**: read the encrypted metadata of a folder with its signature (`getE2EEMetadataAsync`) and store or update it (`putE2EEMetadataAsync`).

### Tools for your app

| Tool | What you get | Source |
|------|--------------|--------|
| Logging | Log file with levels, rotation and filters, `nkLog(...)` functions | [`Log/NKLogFileManager.swift`](Sources/NextcloudKit/Log/NKLogFileManager.swift), [`Log/NKLog.swift`](Sources/NextcloudKit/Log/NKLog.swift), [`NextcloudKit+Logging.swift`](Sources/NextcloudKit/NextcloudKit+Logging.swift) |
| Errors | `NKError` with HTTP, WebDAV and OCS codes, a `kind` and localized messages for users | [`NKError.swift`](Sources/NextcloudKit/NKError.swift), [`NKError+Kind.swift`](Sources/NextcloudKit/NKError+Kind.swift) |
| File names | Check names against the server's rules and fix them automatically | [`Utils/FileNameValidator.swift`](Sources/NextcloudKit/Utils/FileNameValidator.swift), [`Utils/FileAutoRenamer.swift`](Sources/NextcloudKit/Utils/FileAutoRenamer.swift) |
| File types | Type class and icon of a file, from its MIME type, extension and type identifier | [`TypeIdentifiers/NKFilePropertyResolver.swift`](Sources/NextcloudKit/TypeIdentifiers/NKFilePropertyResolver.swift), [`TypeIdentifiers/NKTypeIdentifiers.swift`](Sources/NextcloudKit/TypeIdentifiers/NKTypeIdentifiers.swift) |
| Sessions and requests | Several accounts at once, per-request options (headers, timeout, queue, pagination), cancellable searches with `NKOperationHandle` | [`NKSession.swift`](Sources/NextcloudKit/NKSession.swift), [`NKRequestOptions.swift`](Sources/NextcloudKit/NKRequestOptions.swift), [`NKOperationHandle.swift`](Sources/NextcloudKit/NKOperationHandle.swift) |
| Events | Certificate challenges, network reachability and transfer progress through `NextcloudKitDelegate` | [`NKCommon.swift`](Sources/NextcloudKit/NKCommon.swift) |
| Client certificates | Import, storage and presentation of certificates for servers with mTLS (iOS and visionOS), see the [guide](Sources/NextcloudKit/Documentation.docc/ClientCertificates.md) | [`ClientCertificate`](Sources/NextcloudKit/ClientCertificate) |
| Shared accounts | `NKShareAccounts` stores and reads the accounts that Nextcloud apps on the device share through an app group, for one-tap login in other apps | [`Models/NKShareAccounts.swift`](Sources/NextcloudKit/Models/NKShareAccounts.swift) |
| Custom requests | `generalWithEndpoint` calls any OCS or WebDAV endpoint that has no dedicated API, with the session's credentials | [`NextcloudKit+API.swift`](Sources/NextcloudKit/NextcloudKit+API.swift) |

### NextcloudKitUI screens

| Screen | Types | What it does |
|--------|-------|--------------|
| Login | `ServerAddressView`, `LoginFlowConfiguration`, `SharedAccount` | Complete Login Flow v2: address check and cleanup, login page, polling for the app password, QR code login, one-tap login with accounts of other Nextcloud apps. Configurable texts, colors, preset or enforced servers, sign-up and hosting links, cancel button and server error recovery |
| Unified sharing | `UnifiedShareListView`, `UnifiedShareEditView`, `CreateUnifiedShareTrigger` | Lists a file's shares and their recipients; creates and edits shares for invited people or anyone with the link, with permission presets or custom permissions and the share options the server defines (passwords, dates, choices, text) |
| Onboarding | `OnboardingView`, `OnboardingFeature` | First-run screen with the app icon, a title, a list of features and a Continue button; adapts to Dynamic Type and Reduce Motion |
| Account menu | `AccountButtonView`, `Account` | Toolbar button with a popover to switch between accounts, add one and open the settings |
| Client certificates | `ClientCertificateBannerDelegate`, `ClientCertificateSettingsView` | Banner for a missing or refused certificate, with import, account switch and account removal; certificate page for the account settings. See the [guide](Sources/NextcloudKit/Documentation.docc/ClientCertificates.md) |
| Building blocks | `FormDetailView`, `WebView`, `Image.appIcon` | A label and value row for forms; a `WKWebView` with a custom user agent, no stored website data and Safari inspection; the app's own icon |

Sources: [`Sources/NextcloudKitUI`](Sources/NextcloudKitUI).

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
