// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2019 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(macOS)
import Foundation
#else
import UIKit
#endif
import Alamofire
import SwiftyJSON

open class NextcloudKit: @unchecked Sendable {
#if swift(<6.0)
    public static let shared: NextcloudKit = {
        let instance = NextcloudKit()
        return instance
    }()
#endif
#if !os(watchOS)
    private let reachabilityManager = Alamofire.NetworkReachabilityManager()
#endif
    public var nkCommonInstance = NKCommon()

    internal func log(debug message: String, minimumLogLevel: NKLogLevel = .compact) {
        NKLogFileManager.shared.writeLog(debug: message, minimumLogLevel: minimumLogLevel)
    }

    private let unauthorizedSessionLock = NSLock()
    private var unauthorizedSessionStorage: Alamofire.Session?

    /// The session for requests of no account, such as the login. Recreated after ``resetUnauthorizedSession()``.
    internal var unauthorizedSession: Alamofire.Session {
        #if os(iOS) || os(visionOS)
        resetSessionsIfClientIdentitiesChanged()
        #endif

        return unauthorizedSessionLock.perform {
            if let unauthorizedSessionStorage {
                return unauthorizedSessionStorage
            }

            let configuration = URLSessionConfiguration.af.default
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

            let session = Alamofire.Session(configuration: configuration,
                                            delegate: NextcloudKitSessionDelegate(nkCommonInstance: nkCommonInstance),
                                            eventMonitors: [NKMonitor(nkCommonInstance: self.nkCommonInstance)])
            unauthorizedSessionStorage = session

            return session
        }
    }

    ///
    /// Starts new connections for requests of no account, such as the login, e.g. after a client certificate was imported.
    ///
    /// Running requests finish on the previous session, which is "retired".
    ///
    public func resetUnauthorizedSession() {
        let previous = unauthorizedSessionLock.perform {
            defer { unauthorizedSessionStorage = nil }

            return unauthorizedSessionStorage
        }

        if let previous {
            NKRetiringSessions.shared.retire(previous)
        }
    }

#if swift(<6.0)
    init() {
#if !os(watchOS)
        startNetworkReachabilityObserver()
#endif
    }
#else
    public init() {
#if !os(watchOS)
        startNetworkReachabilityObserver()
#endif
    }
#endif

    deinit {
#if !os(watchOS)
        stopNetworkReachabilityObserver()
#endif
#if os(iOS) || os(visionOS)
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
#endif
    }

    // MARK: - Session setup

    public func setup(groupIdentifier: String? = nil,
                      delegate: NextcloudKitDelegate? = nil,
                      memoryCapacity: Int = 30,
                      diskCapacity: Int = 500,
                      removeAllCachedResponses: Bool = false) {
        self.nkCommonInstance.delegate = delegate
        self.nkCommonInstance.groupIdentifier = groupIdentifier

        /// Cache URLSession
        ///
        let memoryCapacity = memoryCapacity * 1024 * 1024   // default 30 MB in RAM
        let diskCapacity = diskCapacity * 1024 * 1024       // default 500 MB on Disk
        let urlCache = URLCache(memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, diskPath: nil)
        URLCache.shared = urlCache

        if removeAllCachedResponses {
            URLCache.shared.removeAllCachedResponses()
        }
    }

    public func appendSession(account: String,
                              urlBase: String,
                              user: String,
                              userId: String,
                              password: String,
                              userAgent: String,
                              httpMaximumConnectionsPerHost: Int = 6,
                              httpMaximumConnectionsPerHostInDownload: Int = 6,
                              httpMaximumConnectionsPerHostInUpload: Int = 6,
                              groupIdentifier: String) {
        if nkCommonInstance.nksessions.contains(account: account) {
            return updateSession(account: account, urlBase: urlBase, userId: userId, password: password, userAgent: userAgent)
        }

        let nkSession = NKSession(
            nkCommonInstance: nkCommonInstance,
            urlBase: urlBase,
            user: user,
            userId: userId,
            password: password,
            account: account,
            userAgent: userAgent,
            groupIdentifier: groupIdentifier,
            httpMaximumConnectionsPerHost: httpMaximumConnectionsPerHost,
            httpMaximumConnectionsPerHostInDownload: httpMaximumConnectionsPerHostInDownload,
            httpMaximumConnectionsPerHostInUpload: httpMaximumConnectionsPerHostInUpload
        )

        nkCommonInstance.nksessions.append(nkSession)
    }

    /// Updates an existing `NKSession` stored in the synchronized array.
    ///
    /// This method looks up the session by its `account` identifier and applies any non-nil
    /// parameters to it in one step under the array's lock, so a concurrent ``resetSessions(account:)`` isn't undone.
    ///
    /// - Parameters:
    ///   - account: The account identifier used to locate the session to update.
    ///   - urlBase: An optional new base URL for the session.
    ///   - user: An optional new username for the session.
    ///   - userId: An optional new user identifier for the session.
    ///   - password: An optional new password or token for the session.
    ///   - userAgent: An optional new User-Agent string for the session.
    public func updateSession(account: String,
                              urlBase: String? = nil,
                              user: String? = nil,
                              userId: String? = nil,
                              password: String? = nil,
                              userAgent: String? = nil) {
        nkCommonInstance.nksessions.update(account: account) { session in
            var newSession = session

            if let urlBase {
                newSession.urlBase = urlBase
            }
            if let user {
                newSession.user = user
            }
            if let userId {
                newSession.userId = userId
            }
            if let password {
                newSession.password = password
            }
            if let userAgent {
                newSession.userAgent = userAgent
            }

            return newSession
        }
    }

    ///
    /// Starts new connections and TLS handshakes for the account, or for every account when `nil`, e.g. after its client certificate changed.
    ///
    /// The Alamofire sessions are replaced; background sessions can't be and stay. Running requests finish on the previous sessions,
    /// which ``dataSessionTasks(account:)`` still lists.
    ///
    public func resetSessions(account: String? = nil) {
        let accounts = account.map { [$0] } ?? nkCommonInstance.nksessions.all.map(\.account)
        let nkCommonInstance = nkCommonInstance

        for account in accounts {
            nkCommonInstance.nksessions.update(account: account) { session in
                NKRetiringSessions.shared.retire(session.sessionData, account: account)
                NKRetiringSessions.shared.retire(session.sessionDataNoCache)

                return NKSession(resetting: session, nkCommonInstance: nkCommonInstance)
            }
        }
    }

    ///
    /// The unfinished tasks of the account's data session, including those still running on the sessions ``resetSessions(account:)`` replaced.
    ///
    /// shortcut: task identifiers are unique per session only, so a retired task can share one with a current task; tag tasks if cancels by identifier misfire.
    ///
    public func dataSessionTasks(account: String) async -> (data: [URLSessionDataTask], upload: [URLSessionUploadTask], download: [URLSessionDownloadTask]) {
        // Looked up first, as the lookup may reset and retire the current session.
        let current = nkCommonInstance.nksessions.session(forAccount: account)?.sessionData
        var result: (data: [URLSessionDataTask], upload: [URLSessionUploadTask], download: [URLSessionDownloadTask]) = ([], [], [])

        for session in NKRetiringSessions.shared.sessions(account: account) + [current].compactMap({ $0 }) {
            let tasks = await session.session.tasks

            result.data += tasks.0
            result.upload += tasks.1
            result.download += tasks.2
        }

        return result
    }

    public func deleteCookieStorageForAccount(_ account: String) {
        guard let nkSession = nkCommonInstance.nksessions.session(forAccount: account) else {
            return
        }

        if let cookieStore = nkSession.sessionData.session.configuration.httpCookieStorage {
            for cookie in cookieStore.cookies ?? [] {
                cookieStore.deleteCookie(cookie)
            }
        }
    }

    // MARK: - Reachability

#if !os(watchOS)
    public func isNetworkReachable() -> Bool {
        return reachabilityManager?.isReachable ?? false
    }

    private func startNetworkReachabilityObserver() {
        reachabilityManager?.startListening(onUpdatePerforming: { status in
            switch status {
            case .unknown:
                self.nkCommonInstance.delegate?.networkReachabilityObserver(.unknown)
            case .notReachable:
                self.nkCommonInstance.delegate?.networkReachabilityObserver(.notReachable)
            case .reachable(.ethernetOrWiFi):
                self.nkCommonInstance.delegate?.networkReachabilityObserver(.reachableEthernetOrWiFi)
            case .reachable(.cellular):
                self.nkCommonInstance.delegate?.networkReachabilityObserver(.reachableCellular)
            }
        })
    }

    private func stopNetworkReachabilityObserver() {
        reachabilityManager?.stopListening()
    }
#endif

    /// Evaluates a generic Alamofire response into NKError with simple HTTP-aware rules.
    /// - Note:
    ///   - Explicit cancellations return `.cancelled`.
    ///   - Any HTTP 2xx is considered success, regardless of body presence.
    ///   - If no HTTP status is available, fall back to Alamofire's `Result`.
    func evaluateResponse<Data>(_ response: AFDataResponse<Data>) -> NKError {
        // 1) Cancellations take precedence
        if let afError = response.error?.asAFError,
           afError.isExplicitlyCancelledError {
            return .cancelled
        }

        // 2) Prefer HTTP status code when available
        if let code = response.response?.statusCode {
            if (200...299).contains(code) {
                return .success
            }
            // Non-2xx: let the error flow below (even if serializer said "success")
        }

        // 3) Fall back to Alamofire's result (covers transport errors and missing status)
        switch response.result {
        case .success:
            return .success

        case .failure(let error):
            // No need to special-case inputDataNilOrZeroLength here:
            // - If it was a 2xx, we already returned above.
            // - If it's not 2xx or no status code, it's a real failure for our purposes.
            return NKError(error: error, afResponse: response, responseData: response.data)
        }
    }

    /// Converts the completed download result, including failures after a successful HTTP response.
    func evaluateDownloadResponse<Data>(_ response: AFDownloadResponse<Data>) -> NKError {
        guard let error = response.error else {
            return .success
        }
        if error.isExplicitlyCancelledError {
            return .cancelled
        }
        if let code = response.response?.statusCode, (200..<300).contains(code) {
            return NKError(error: error.underlyingError ?? error)
        }
        return NKError(error: error, afResponse: response)
    }
}
