<!--
  - SPDX-FileCopyrightText: Nextcloud GmbH
  - SPDX-FileCopyrightText: 2026 Marino Faggiana
  - SPDX-License-Identifier: GPL-3.0-or-later
-->

# NextcloudKit Demo

A small SwiftUI app that shows how to use NextcloudKit and NextcloudKitUI. It is meant to be read: each screen calls a few APIs and explains them in comments.

| Screen | File | What it shows |
|--------|------|---------------|
| Onboarding and login | [`RootView.swift`](NextcloudKitDemo/RootView.swift) | `OnboardingView` from NextcloudKitUI introduces the app; then `ServerAddressView` runs the complete Login Flow v2, QR code login included. |
| Account setup | [`DemoSession.swift`](NextcloudKitDemo/DemoSession.swift) | `appendSession`, `getUserProfileAsync` and `updateSession` turn the login result into a session, and `getCapabilitiesAsync` tells which features the server has. `deleteAppPasswordAsync` revokes it on log out. |
| Client certificates | [`DemoCertificateDelegate.swift`](NextcloudKitDemo/DemoCertificateDelegate.swift) | `ClientCertificateBannerDelegate` and the calls that go with it, for servers that ask for a client certificate (mTLS). |
| Files | [`FolderView.swift`](NextcloudKitDemo/FolderView.swift) | `readFileOrFolderAsync`, `createFolderAsync`, `uploadAsync` and `deleteFileOrFolderAsync`. |
| File | [`FileView.swift`](NextcloudKitDemo/FileView.swift) | `downloadAsync` with progress, then a Quick Look preview. |
| Sharing | [`ShareView.swift`](NextcloudKitDemo/ShareView.swift) | `UnifiedShareListView` from NextcloudKitUI lists, creates and edits the shares of a file, on servers with unified sharing. |
| Server | [`ServerInfoView.swift`](NextcloudKitDemo/ServerInfoView.swift) | `getServerStatusAsync` and `getCapabilitiesAsync`. |

## Run it

1. Open `Examples/NextcloudKitDemo/NextcloudKitDemo.xcodeproj` in Xcode. It uses the NextcloudKit package from this repository, so your local changes to the library show up in the demo.
   Close `Package.swift` first if it is open in another Xcode window: Xcode opens a local package in one window only.
2. Pick the `NextcloudKitDemo` scheme and an iOS simulator, then run.
3. Log in with any Nextcloud server. For a local one, start a test server with [`create-docker-test-server.sh`](../../create-docker-test-server.sh) and enter `http://localhost:8080` (user `admin`, password `admin`).

To run it on a device, choose your team under *Signing & Capabilities* and change the bundle identifier.

## What a real app does differently

The demo keeps things short on purpose. A real app:

- stores the app password in the Keychain and calls `appendSession` again for each saved account at launch;
- passes an app group to `NextcloudKit.shared.setup(groupIdentifier:)` when extensions share the sessions;
- uploads large files in chunks with `uploadChunkAsync`, and uses `NKBackground` for transfers that continue when the app is suspended;
- checks capabilities before using optional server features.
