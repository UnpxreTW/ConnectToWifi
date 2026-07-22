//
//  ConnectToWifiTests
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing
@testable import ConnectToWifi

/// 探測本測試環境是否能寫 Keychain。
///
/// 無 host app 的 SwiftPM 測試 bundle 沒有 keychain-access-group entitlement，`SecItemAdd` 會回
/// `errSecMissingEntitlement (-34018)`；此時 Keychain 相關測試前提不成立，應顯式跳過而非誤判失敗。
/// 探測本身加一筆隨機 throwaway 項再刪除，不碰本套件的正式命名空間。
private func keychainIsWritable() -> Bool {
    let probe: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "ConnectToWifi.KeychainProbe",
        kSecAttrAccount as String: UUID().uuidString,
        kSecValueData as String: Data("probe".utf8)
    ]
    let status = SecItemAdd(probe as CFDictionary, nil)
    if status == errSecSuccess {
        SecItemDelete(probe as CFDictionary)
    }
    return status != errSecMissingEntitlement
}

/// `WifiManager` Keychain upsert 回歸測試。
///
/// 鎖住 v1 曾壞掉的路徑：v1 連線成功只做 `SecItemAdd`，SSID 已存在時回 `errSecDuplicateItem`、值不更新，
/// 改密碼後 `findWifiPassword` 擈到舊密碼、免密重連失敗。v2 的 `update(_:on:)` 走 upsert（`SecItemUpdate`、找不到才 add）修正之。
///
/// - Note: 直接打真實 Keychain，故以 `keychainIsWritable()` 為 gate——無 host app 的測試 bundle 會顯式跳過（非失敗）。
private final class WifiManagerKeychainTests {

    /// 改密碼後 `findWifiPassword` 應回新密碼、而非 v1 會殘留的舊密碼。
    @Test(
        .enabled(
            if: keychainIsWritable(),
            "測試環境無 keychain entitlement（errSecMissingEntitlement）——真 Keychain 整合前提不成立；決策見 WifiManagerMockKeychainTests"
        )
    )
    func updateOverwritesStoredPassword() throws {
        let manager: WifiManager = .init()
        let ssid: String = "ConnectToWifi.Regression.\(UUID().uuidString)"
        defer { try? manager.deleteConfig(by: ssid) }
        try manager.update("first-pass", on: ssid)
        #expect(try manager.findWifiPassword(by: ssid) == "first-pass")
        try manager.update("second-pass", on: ssid)
        #expect(try manager.findWifiPassword(by: ssid) == "second-pass")
    }
}
