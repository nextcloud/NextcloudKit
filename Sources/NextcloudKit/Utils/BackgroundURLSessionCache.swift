// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Marino Faggiana
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Keeps one background `URLSession` per configuration identifier for the whole process.
///
/// Apple allows only one session per background identifier in a process; creating a second one with the
/// same identifier has undefined behavior: tasks may not run and their delegate callbacks may never arrive.
///
/// `NKSession` is a struct and is copied every time it is read from `SynchronizedNKSessionArray`, so a session
/// stored in it (for example in a `lazy var`) would be created again on every copy. Sessions whose identifier
/// does not depend on the account, such as the app extension ones, are therefore kept here instead.
final class BackgroundURLSessionCache: @unchecked Sendable {
    static let shared = BackgroundURLSessionCache()

    private let lock = NSLock()
    private var sessions: [String: URLSession] = [:]

    /// Returns the session for `identifier`, creating it on the first call.
    ///
    /// Later calls return the same session and ignore their `makeSession` closure, so the first caller's
    /// configuration and delegate win.
    ///
    /// - Parameters:
    ///   - identifier: The background configuration identifier.
    ///   - makeSession: Creates the session; called at most once per identifier.
    func session(identifier: String, makeSession: () -> URLSession) -> URLSession {
        lock.lock()
        defer { lock.unlock() }

        if let session = sessions[identifier] {
            return session
        }
        let session = makeSession()
        sessions[identifier] = session
        return session
    }
}
