//
//  ConnectToWifiTests
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import Foundation
import Security
@testable import ConnectToWifi

/// In-memory Keychain 替身：以屬性字典陣列模擬 GenericPassword 儲存，讓單元測試在無 keychain
/// entitlement 的環境也能真跑 `WifiManager` 的 upsert / 錯誤映射 / 兩代清理決策。
///
/// 模擬語意刻意最小化：primary key 視為（`kSecClass`、`kSecAttrService`、`kSecAttrAccount`），
/// 查詢比對只認 `kSecClass` / `kSecAttrService` / `kSecAttrAccount` / `kSecAttrGeneric` 四鍵——
/// 足以重現 v1（`kSecAttrGeneric`、無 service）與 v2（`kSecAttrService`）兩代 key 空間的隔離。
final class MockKeychain: KeychainStoring, @unchecked Sendable {

    /// 依序覆寫 `update(_:with:)` 回傳值的腳本（FIFO 消耗、消耗時不動儲存內容；空則走真模擬）。
    var scriptedUpdateStatuses: [OSStatus] = []

    /// 依序覆寫 `copyMatching(_:_:)` 回傳值的腳本（FIFO 消耗、消耗時不寫結果；空則走真模擬）。
    var scriptedCopyStatuses: [OSStatus] = []

    /// 模擬儲存：每筆是一個屬性字典（primary key 屬性、`kSecValueData` 等）。
    private var items: [[String: Any]] = []

    /// 保護 `items` 與腳本佇列的鎖（`KeychainStoring` 要求 Sendable）。
    private let lock: NSLock = .init()

    // MARK: 測試佈置與斷言

    /// 直接塞入一筆項目（跳過 duplicate 檢查），供測試佈置 v1 / v2 既存狀態。
    func seed(_ attributes: [String: Any]) {
        lock.lock()
        defer { lock.unlock() }
        items.append(attributes)
    }

    /// 回傳符合查詢的項目數，供測試斷言某代 key 空間已清空或仍存在。
    func itemCount(matching query: [String: Any]) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return items.filter { MockKeychain.matches($0, query: query) }.count
    }

    // MARK: KeychainStoring

    func add(_ attributes: [String: Any]) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        let duplicated = items.contains {
            MockKeychain.isEqual($0[kSecClass as String], attributes[kSecClass as String])
                && MockKeychain.isEqual($0[kSecAttrService as String], attributes[kSecAttrService as String])
                && MockKeychain.isEqual($0[kSecAttrAccount as String], attributes[kSecAttrAccount as String])
        }
        guard !duplicated else { return errSecDuplicateItem }
        items.append(attributes)
        return errSecSuccess
    }

    func update(_ query: [String: Any], with attributesToUpdate: [String: Any]) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        if !scriptedUpdateStatuses.isEmpty { return scriptedUpdateStatuses.removeFirst() }
        let matchingIndices = items.indices.filter { MockKeychain.matches(items[$0], query: query) }
        guard !matchingIndices.isEmpty else { return errSecItemNotFound }
        for index in matchingIndices {
            for (key, value) in attributesToUpdate {
                items[index][key] = value
            }
        }
        return errSecSuccess
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        let remaining = items.filter { !MockKeychain.matches($0, query: query) }
        guard remaining.count < items.count else { return errSecItemNotFound }
        items = remaining
        return errSecSuccess
    }

    func copyMatching(_ query: [String: Any], _ result: inout AnyObject?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        if !scriptedCopyStatuses.isEmpty { return scriptedCopyStatuses.removeFirst() }
        let matching = items.filter { MockKeychain.matches($0, query: query) }
        guard let firstMatch = matching.first else { return errSecItemNotFound }
        if MockKeychain.isEqual(query[kSecMatchLimit as String], kSecMatchLimitAll) {
            result = matching as AnyObject
        } else if query[kSecReturnData as String] as? Bool == true {
            result = firstMatch[kSecValueData as String] as AnyObject?
        }
        return errSecSuccess
    }

    // MARK: Private Static Function

    /// 查詢比對：query 有指定的 match 鍵（class / service / account / generic）都相等才算命中。
    private static func matches(_ item: [String: Any], query: [String: Any]) -> Bool {
        let matchKeys: [CFString] = [kSecClass, kSecAttrService, kSecAttrAccount, kSecAttrGeneric]
        return matchKeys.allSatisfy { key in
            guard let expected = query[key as String] else { return true }
            return isEqual(item[key as String], expected)
        }
    }

    /// `Any?` 值相等判斷：Keychain 屬性值實務上是 String（CFString 橋接）或 Data（CFData 橋接）。
    private static func isEqual(_ lhs: Any?, _ rhs: Any?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case let (lhsValue as String, rhsValue as String):
            return lhsValue == rhsValue
        case let (lhsValue as Data, rhsValue as Data):
            return lhsValue == rhsValue
        default:
            return false
        }
    }
}
