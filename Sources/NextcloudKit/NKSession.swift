// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2024 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
@preconcurrency import Alamofire

public struct NKSession: Sendable {
    public var urlBase: String
    public var user: String
    public var userId: String
    public var password: String
    public var account: String
    public var userAgent: String
    public let groupIdentifier: String
    public let httpMaximumConnectionsPerHost: Int
    public let httpMaximumConnectionsPerHostInDownload: Int
    public let httpMaximumConnectionsPerHostInUpload: Int
    public let dav: String = "remote.php/dav"
    public var sharedCookieStorage = ""
    public let sessionData: Alamofire.Session
    public let sessionDataNoCache: Alamofire.Session
    public let sessionDownloadBackground: URLSession
    public let backgroundSessionDelegate: URLSessionDelegate?
    public let sessionUploadBackground: URLSession
    public let sessionUploadBackgroundWWan: URLSession

    /// Background download session for app extensions.
    ///
    /// Its identifier is the same for every account, so one session is shared by the whole process
    /// (see `BackgroundURLSessionCache`). The first account that uses it sets its configuration.
    public var sessionDownloadBackgroundExt: URLSession {
        let identifier = NKCommon().identifierSessionDownloadBackgroundExt
        return BackgroundURLSessionCache.shared.session(identifier: identifier) {
            makeExtensionBackgroundSession(identifier: identifier, httpMaximumConnectionsPerHost: httpMaximumConnectionsPerHostInDownload)
        }
    }

    /// Background upload session for app extensions.
    ///
    /// Its identifier is the same for every account, so one session is shared by the whole process
    /// (see `BackgroundURLSessionCache`). The first account that uses it sets its configuration.
    public var sessionUploadBackgroundExt: URLSession {
        let identifier = NKCommon().identifierSessionUploadBackgroundExt
        return BackgroundURLSessionCache.shared.session(identifier: identifier) {
            makeExtensionBackgroundSession(identifier: identifier, httpMaximumConnectionsPerHost: httpMaximumConnectionsPerHostInUpload)
        }
    }

    private func makeExtensionBackgroundSession(identifier: String, httpMaximumConnectionsPerHost: Int) -> URLSession {
        let config = URLSessionConfiguration.background(withIdentifier: identifier)
        config.sharedContainerIdentifier = groupIdentifier
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.allowsCellularAccess = true
        config.requestCachePolicy = .useProtocolCachePolicy
        config.httpMaximumConnectionsPerHost = httpMaximumConnectionsPerHost
        config.httpCookieStorage = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: sharedCookieStorage)
        #if os(iOS) || targetEnvironment(macCatalyst)
        config.multipathServiceType = .handover
        #endif
        return URLSession(configuration: config, delegate: extensionSessionDelegate, delegateQueue: .main)
    }

    /// The delegate of the extension sessions, without an account, so they answer client certificate challenges by host only.
    private let extensionSessionDelegate: URLSessionDelegate

    init(nkCommonInstance: NKCommon,
         urlBase: String,
         user: String,
         userId: String,
         password: String,
         account: String,
         userAgent: String,
         groupIdentifier: String,
         httpMaximumConnectionsPerHost: Int,
         httpMaximumConnectionsPerHostInDownload: Int,
         httpMaximumConnectionsPerHostInUpload: Int,
         sessionDataOverride: Alamofire.Session? = nil) {
        self.urlBase = urlBase
        self.user = user
        self.userId = userId
        self.password = password
        self.account = account
        self.userAgent = userAgent
        self.groupIdentifier = groupIdentifier
        self.httpMaximumConnectionsPerHost = httpMaximumConnectionsPerHost
        self.httpMaximumConnectionsPerHostInDownload = httpMaximumConnectionsPerHostInDownload
        self.httpMaximumConnectionsPerHostInUpload = httpMaximumConnectionsPerHostInUpload
        self.backgroundSessionDelegate = NKBackground(nkCommonInstance: nkCommonInstance, account: account)
        self.extensionSessionDelegate = NKBackground(nkCommonInstance: nkCommonInstance)

        // Strange but works ?!?!
        sharedCookieStorage = user + "@" + urlBase

        sessionData = sessionDataOverride ?? Self.makeSessionData(nkCommonInstance: nkCommonInstance,
                                                                  account: account,
                                                                  cachePolicy: .useProtocolCachePolicy,
                                                                  usesMultipath: true,
                                                                  httpMaximumConnectionsPerHost: httpMaximumConnectionsPerHost,
                                                                  sharedCookieStorage: sharedCookieStorage)
        sessionDataNoCache = Self.makeSessionData(nkCommonInstance: nkCommonInstance,
                                                  account: account,
                                                  cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
                                                  usesMultipath: false,
                                                  httpMaximumConnectionsPerHost: httpMaximumConnectionsPerHost,
                                                  sharedCookieStorage: sharedCookieStorage)

        // Session Download Background
        let configurationDownloadBackground = URLSessionConfiguration.background(withIdentifier: NKCommon().getSessionConfigurationIdentifier(NKCommon().identifierSessionDownloadBackground, account: account))
        configurationDownloadBackground.allowsCellularAccess = true

        if #available(macOS 11, *) {
            configurationDownloadBackground.sessionSendsLaunchEvents = true
        }

        configurationDownloadBackground.isDiscretionary = false
        configurationDownloadBackground.httpMaximumConnectionsPerHost = self.httpMaximumConnectionsPerHostInDownload
        configurationDownloadBackground.requestCachePolicy = .useProtocolCachePolicy

        #if os(iOS) || targetEnvironment(macCatalyst)
            configurationDownloadBackground.multipathServiceType = .handover
        #endif

        configurationDownloadBackground.httpCookieStorage = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: sharedCookieStorage)
        sessionDownloadBackground = URLSession(configuration: configurationDownloadBackground, delegate: backgroundSessionDelegate, delegateQueue: OperationQueue.main)

        // Session Upload Background
        let configurationUploadBackground = URLSessionConfiguration.background(withIdentifier: NKCommon().getSessionConfigurationIdentifier(NKCommon().identifierSessionUploadBackground, account: account))
        configurationUploadBackground.allowsCellularAccess = true

        if #available(macOS 11, *) {
            configurationUploadBackground.sessionSendsLaunchEvents = true
        }

        configurationUploadBackground.isDiscretionary = false
        configurationUploadBackground.httpMaximumConnectionsPerHost = self.httpMaximumConnectionsPerHostInUpload
        configurationUploadBackground.requestCachePolicy = .useProtocolCachePolicy

        #if os(iOS) || targetEnvironment(macCatalyst)
            configurationUploadBackground.multipathServiceType = .handover
        #endif

        configurationUploadBackground.httpCookieStorage = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: sharedCookieStorage)
        sessionUploadBackground = URLSession(configuration: configurationUploadBackground, delegate: backgroundSessionDelegate, delegateQueue: OperationQueue.main)

        // Session Upload Background WWan
        let configurationUploadBackgroundWWan = URLSessionConfiguration.background(withIdentifier: NKCommon().getSessionConfigurationIdentifier(NKCommon().identifierSessionUploadBackgroundWWan, account: account))
        configurationUploadBackgroundWWan.allowsCellularAccess = false

        if #available(macOS 11, *) {
            configurationUploadBackgroundWWan.sessionSendsLaunchEvents = true
        }

        configurationUploadBackgroundWWan.isDiscretionary = false
        configurationUploadBackgroundWWan.httpMaximumConnectionsPerHost = self.httpMaximumConnectionsPerHostInUpload
        configurationUploadBackgroundWWan.requestCachePolicy = .useProtocolCachePolicy
        configurationUploadBackgroundWWan.httpCookieStorage = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: sharedCookieStorage)
        sessionUploadBackgroundWWan = URLSession(configuration: configurationUploadBackgroundWWan, delegate: backgroundSessionDelegate, delegateQueue: OperationQueue.main)
    }

    ///
    /// The session with new Alamofire sessions, so new connections and TLS handshakes are made. The background sessions can't be recreated and stay.
    ///
    init(resetting session: NKSession, nkCommonInstance: NKCommon) {
        self.urlBase = session.urlBase
        self.user = session.user
        self.userId = session.userId
        self.password = session.password
        self.account = session.account
        self.userAgent = session.userAgent
        self.groupIdentifier = session.groupIdentifier
        self.httpMaximumConnectionsPerHost = session.httpMaximumConnectionsPerHost
        self.httpMaximumConnectionsPerHostInDownload = session.httpMaximumConnectionsPerHostInDownload
        self.httpMaximumConnectionsPerHostInUpload = session.httpMaximumConnectionsPerHostInUpload
        self.sharedCookieStorage = session.sharedCookieStorage
        self.backgroundSessionDelegate = session.backgroundSessionDelegate
        self.extensionSessionDelegate = session.extensionSessionDelegate
        self.sessionDownloadBackground = session.sessionDownloadBackground
        self.sessionUploadBackground = session.sessionUploadBackground
        self.sessionUploadBackgroundWWan = session.sessionUploadBackgroundWWan
        self.sessionData = Self.makeSessionData(nkCommonInstance: nkCommonInstance,
                                                account: session.account,
                                                cachePolicy: .useProtocolCachePolicy,
                                                usesMultipath: true,
                                                httpMaximumConnectionsPerHost: session.httpMaximumConnectionsPerHost,
                                                sharedCookieStorage: session.sharedCookieStorage)
        self.sessionDataNoCache = Self.makeSessionData(nkCommonInstance: nkCommonInstance,
                                                       account: session.account,
                                                       cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
                                                       usesMultipath: false,
                                                       httpMaximumConnectionsPerHost: session.httpMaximumConnectionsPerHost,
                                                       sharedCookieStorage: session.sharedCookieStorage)
    }

    private static func makeSessionData(nkCommonInstance: NKCommon,
                                        account: String,
                                        cachePolicy: URLRequest.CachePolicy,
                                        usesMultipath: Bool,
                                        httpMaximumConnectionsPerHost: Int,
                                        sharedCookieStorage: String) -> Alamofire.Session {
        let configuration = URLSessionConfiguration.af.default
        configuration.requestCachePolicy = cachePolicy
        configuration.httpMaximumConnectionsPerHost = httpMaximumConnectionsPerHost

        #if os(iOS) || targetEnvironment(macCatalyst)
        if usesMultipath {
            configuration.multipathServiceType = .handover
        }
        #endif

        configuration.httpCookieStorage = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: sharedCookieStorage)

        return Alamofire.Session(configuration: configuration,
                                 delegate: NextcloudKitSessionDelegate(nkCommonInstance: nkCommonInstance, account: account),
                                 rootQueue: nkCommonInstance.rootQueue,
                                 requestQueue: nkCommonInstance.requestQueue,
                                 serializationQueue: nkCommonInstance.serializationQueue,
                                 eventMonitors: [NKMonitor(nkCommonInstance: nkCommonInstance)])
    }
}
