// SPDX-FileCopyrightText: Nextcloud GmbH
// SPDX-FileCopyrightText: 2026 Milen Pivchev
// SPDX-License-Identifier: GPL-3.0-or-later

#if os(iOS) || os(visionOS)

import Foundation

///
/// Shares the client identity store among all copies of an ``NKCommon``, including copies taken before the store was set.
///
final class NKClientIdentityStoreBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: NKClientIdentityStore?
    private var seenGeneration: Int?

    var store: NKClientIdentityStore? {
        lock.perform { storage }
    }

    ///
    /// Sets the store, unless one is set already, so a later setup without a store doesn't remove it.
    ///
    /// - Returns: Whether the store was set.
    ///
    func set(_ store: NKClientIdentityStore?) -> Bool {
        lock.perform {
            guard storage == nil, let store else { return false }

            storage = store
            seenGeneration = store.generation

            return true
        }
    }

    ///
    /// Records the store's current generation.
    ///
    /// - Returns: Whether it changed since the last call, so connections must start over.
    ///
    func updateGeneration() -> Bool {
        lock.perform {
            guard let storage else { return false }

            let generation = storage.generation

            defer { seenGeneration = generation }

            return seenGeneration != generation
        }
    }
}

#endif
