//
//  ConnectToWifi
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import Foundation
import Security

/// Keychain `SecItem*` 操作的注入縫：production 直通 Security framework、測試注入 in-memory 替身。
///
/// 介面刻意鏡射 C API 形狀（query 字典進、`OSStatus` 出），讓 ``WifiManager`` 的 upsert 與清理
/// 決策邏輯不必依賴 keychain entitlement（無 host app 的測試 bundle 拿不到）就能被單元測試覆蓋。
protocol KeychainStoring: Sendable {

    /// 對應 `SecItemAdd`：以 `attributes` 新增一筆項目（含 primary key 屬性與值）。
    func add(_ attributes: [String: Any]) -> OSStatus

    /// 對應 `SecItemUpdate`：把所有符合 `query` 的項目套上 `attributesToUpdate`。
    func update(_ query: [String: Any], with attributesToUpdate: [String: Any]) -> OSStatus

    /// 對應 `SecItemDelete`：刪除所有符合 `query` 的項目。
    func delete(_ query: [String: Any]) -> OSStatus

    /// 對應 `SecItemCopyMatching`：查詢符合 `query` 的項目，結果依 `kSecReturn*` 指定的形式寫入 `result`。
    func copyMatching(_ query: [String: Any], _ result: inout AnyObject?) -> OSStatus
}

/// ``KeychainStoring`` 的 production 實作：無狀態、逐呼叫直通系統 Keychain。
struct SystemKeychain: KeychainStoring {

    func add(_ attributes: [String: Any]) -> OSStatus {
        SecItemAdd(attributes as CFDictionary, nil)
    }

    func update(_ query: [String: Any], with attributesToUpdate: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }

    func copyMatching(_ query: [String: Any], _ result: inout AnyObject?) -> OSStatus {
        withUnsafeMutablePointer(to: &result) {
            SecItemCopyMatching(query as CFDictionary, UnsafeMutablePointer($0))
        }
    }
}
