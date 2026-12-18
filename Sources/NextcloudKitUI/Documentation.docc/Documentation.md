# ``NextcloudKitUI``

Common user interface elements of the Nextcloud apps, written in SwiftUI and shipped as a library of NextcloudKit.

## Overview

The demo app in `Examples/NextcloudKitDemo` shows ``ServerAddressView`` handling the whole login and the app turning its result into a NextcloudKit session.

Key traits of this package:

- **Swift 6.1**. Latest language features independent from the consuming projects.
- **iOS and iPadOS**. Other platforms are not supported for now.
- **Strict concurrency checks enabled**. Avoiding technical debt from the start as far as possible.
- **Built for the future**. The minimum requirement is iOS 17. This enables the use of modern APIs which improve code and work significantly. [Nextcloud Notes](http://github.com/nextcloud/notes-ios) is the first app to adopt this and already requires iOS 17 by itself.
- **SwiftLint**. SwiftLint is used as a build tool plugin to enforce certain code style and quality.
- **Unit tests**. Existing projects did lack test coverage so these are considered where possible.
- **Separation of concerns**. This is a user interface package. Business logic such as account persistence and post-login bootstrap is left to consumers through closures. The shared Login Flow v2 (server status, login flow request and polling) is provided here on top of [NextcloudKit](https://github.com/nextcloud/nextcloudkit) so every app shares one implementation.
- **String catalogs**. The user interface naturally contains localizable strings. To leverage latest technologies and learnings, this package is using [string catalogs](https://developer.apple.com/documentation/xcode/localizing-and-varying-text-with-a-string-catalog) to _automatically on build_ update all the localizations in a single resource, including pluralization.
- **Localization**. The localizable texts in the user interface provided by this package are maintained on [Transifex](https://app.transifex.com/nextcloud/nextcloud/swiftnextcloudui/).


## Topics

### Onboarding

The Nextcloud apps show ``OnboardingView`` on the first launch, before ``ServerAddressView``. Each ``OnboardingFeature`` is one row with an icon, a title and an optional description.

- ``OnboardingView``
- ``OnboardingFeature``

### Login

Apps with branding, managed configuration or their own certificate handling pass a ``LoginFlowConfiguration`` to ``ServerAddressView``. With ``LoginFlowConfiguration/validateServer`` they can refuse a server before its login page opens, e.g. one without an app installed that they need. The view stays busy until the ``AddAccountHandler`` returns and shows the error it throws. With ``LoginFlowConfiguration/providerSignUp`` and ``LoginFlowConfiguration/hostingInformation`` it also offers to sign up with a provider and to read about hosting a server.

- ``ServerAddressView``
- ``AddAccountHandler``
- ``LoginFlowConfiguration``

### Unified Sharing

On servers whose capabilities report `unifiedSharingEnabled`, ``UnifiedShareListView`` lists the shares of a file and opens ``UnifiedShareEditView`` to create or edit them. Set ``CreateUnifiedShareTrigger/isPresenting`` to open the editor for a new share from a button of your own.

- ``UnifiedShareListView``
- ``UnifiedShareEditView``
- ``CreateUnifiedShareTrigger``

### Account Menu

- ``AccountButtonView``

### Generic Views

- ``FormDetailView``
- ``WebView``

### Data Models

- ``Account``
- ``SharedAccount``
