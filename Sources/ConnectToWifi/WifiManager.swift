//
//  ConnectToWifi
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import os
import NetworkExtension

/// Keychain 與系統 Wi-Fi 設定的存取層：存 / 取 SSID→密碼，並查詢系統已設定的 SSID。
///
/// 無共享可變狀態，是輕量值型別；每次使用直接 `WifiManager()` 建立即可。
///
/// 顯式宣告 `Sendable`：public 型別的 Sendable 合成不會跨 module 生效，
/// 少了顯式宣告，Swift 6 嚴格並行的呼叫端跨 await 持有實例會編譯失敗。
public struct WifiManager: Sendable {

    /// Keychain `kSecAttrService` 命名空間，把本套件存的密碼項與其他 App / 用途的 GenericPassword 隔開。
    ///
    /// - Note: v1 誤把 `kSecAttrGeneric`（非 GenericPassword 的 primary key）當命名空間、且未設 `kSecAttrService`，
    ///   同 SSID 在空 service 下互撞、無真隔離。v2 改用 `kSecAttrService`（primary key 之一）取得真正的命名空間。
    ///   這是破壞性變更：v1 寫入的舊項落在不同 primary key，v2 查詢不到、視同全新儲存；
    ///   舊項不遺留成孤兒——v2 寫入成功與 `deleteConfig(by:)` 時順手清除同 SSID 的 v1 項。
    private static let service: String = "me.unpxre.ConnectToWifi"

    /// v1 寫進 `kSecAttrGeneric` 的模組識別值；v2 只在建構「清除 v1 遺留項」的查詢時使用。
    ///
    /// `kSecAttrGeneric` 非 primary key、v2 項也不設此屬性，以它查詢只會命中 v1 舊項、碰不到 v2 項。
    private static let legacyGenericKey: Data = .init("WifiManager.SSIDPassword".utf8)

    /// 記錄 Keychain 操作失敗的診斷訊息；錯誤本身仍以 ``ConnectToWifiError`` 往上拋。
    private static let logger: Logger = .init(subsystem: "ConnectToWifi", category: "WifiManager")

    /// 實際執行 `SecItem*` 操作的介面；production 為直通系統的 ``SystemKeychain``，單元測試注入替身。
    private let keychain: any KeychainStoring

    /// 建立一個存取層實例（無狀態、直通系統 Keychain）。
    public init() {
        self.init(keychain: SystemKeychain())
    }

    /// 注入自訂 Keychain 實作——單元測試用的縫，不對外公開。
    init(keychain: any KeychainStoring) {
        self.keychain = keychain
    }

    // MARK: Private Static Function

    /// 建構鎖定本套件命名空間（`kSecAttrService`）的 GenericPassword 基礎查詢，選擇性帶上 `kSecAttrAccount`。
    ///
    /// 命名空間只在此一處設定，讓所有 `SecItem*` 操作共用同一 primary key、杜絕各處查詢漂移互撞。
    private static func baseQuery(account SSID: String? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        if let SSID {
            query[kSecAttrAccount as String] = SSID
        }
        return query
    }

    // MARK: Public Function

    /// 取得系統目前已設定的 Wi-Fi SSID 清單（由本 App 透過 `NEHotspotConfiguration` 設定者）。
    ///
    /// `NEHotspotConfigurationManager` 只提供 completion handler 版、未自動橋接 async，故用 `withCheckedContinuation` 包成 async。
    ///
    /// - Note: 已知限制——continuation 不參與 task cancellation：取消呼叫端的 Task 不會中斷本方法，
    ///   仍會等到系統回呼後才返回（回呼必達、不會懸掛）。
    public func getConfiguredSSIDs() async -> [String] {
        await withCheckedContinuation { continuation in
            NEHotspotConfigurationManager.shared.getConfiguredSSIDs { continuation.resume(returning: $0) }
        }
    }

    /// 列出本套件存在 Keychain 內的所有 SSID。
    public func getSSIDList() -> [String] {
        var query: [String: Any] = WifiManager.baseQuery()
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var resultRef: AnyObject?
        let status = keychain.copyMatching(query, &resultRef)
        guard status == errSecSuccess, let items = resultRef as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    /// 把密碼以 upsert 寫入 Keychain：項目已存在則更新值、不存在則新增。
    ///
    /// 修正 v1 真 bug——v1 連線成功只做 `SecItemAdd`，SSID 已存在時回 `errSecDuplicateItem`、值不更新，
    /// 導致改密碼後讀回的仍是舊密碼、免密重連失敗。寫入成功後順手清除同 SSID 的 v1 遺留項（見 `service` 的 Note）。
    /// - Throws: ``ConnectToWifiError/keychain(_:)`` 當 `SecItem*` 回非預期狀態碼。
    public func update(_ password: String, on SSID: String) throws {
        let passwordData: Data = .init(password.utf8)
        let matchQuery: [String: Any] = WifiManager.baseQuery(account: SSID)
        let attributesToUpdate: [String: Any] = [kSecValueData as String: passwordData]
        let status = keychain.update(matchQuery, with: attributesToUpdate)
        switch status {
        case errSecSuccess:
            break
        case errSecItemNotFound:
            try add(passwordData, on: SSID)
        default:
            WifiManager.logger.error("Keychain update failed (OSStatus \(status, privacy: .public))")
            throw ConnectToWifiError.keychain(status)
        }
        deleteLegacyItem(for: SSID)
    }

    /// 從 Keychain 刪除指定 SSID 的密碼（v2 項與 v1 遺留項一併刪），並移除系統上對應的 Wi-Fi 設定。
    /// - Throws: ``ConnectToWifiError/keychain(_:)`` 當 v2 項刪除回非 `errSecSuccess` / `errSecItemNotFound` 的狀態碼。
    public func deleteConfig(by SSID: String) throws {
        let query: [String: Any] = WifiManager.baseQuery(account: SSID)
        let status = keychain.delete(query)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            WifiManager.logger.error("Keychain delete failed (OSStatus \(status, privacy: .public))")
            throw ConnectToWifiError.keychain(status)
        }
        deleteLegacyItem(for: SSID)
        NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: SSID)
    }

    // MARK: Internal Function

    /// 從 Keychain 取出指定 SSID 的既存密碼；項目不存在回 `nil`。
    ///
    /// 只把 `errSecItemNotFound` 視為「查無」；其他狀態碼（如首次解鎖前的 `errSecInteractionNotAllowed`）
    /// 是「暫時讀不到」而非「沒存過」，一律拋錯——誤映成 `nil` 會讓呼叫端誤報 `.missingPassword`。
    /// - Throws: ``ConnectToWifiError/keychain(_:)`` 當狀態碼非 `errSecSuccess` / `errSecItemNotFound`。
    func findWifiPassword(by SSID: String) throws -> String? {
        var query: [String: Any] = WifiManager.baseQuery(account: SSID)
        query[kSecReturnData as String] = true
        var resultRef: AnyObject?
        let status = keychain.copyMatching(query, &resultRef)
        switch status {
        case errSecSuccess:
            guard let data = resultRef as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        case errSecItemNotFound:
            return nil
        default:
            WifiManager.logger.error("Keychain read failed (OSStatus \(status, privacy: .public))")
            throw ConnectToWifiError.keychain(status)
        }
    }

    // MARK: Private Function

    /// `SecItemAdd` 新增一筆密碼項（`update(_:on:)` 在項目不存在時的後援路徑），套用命名空間與 `ThisDeviceOnly` 可存取性。
    ///
    /// 撞 `errSecDuplicateItem` 時回退一次 `SecItemUpdate`：兩端並發首寫會同時判定「不存在」而都走進 add，
    /// 後到者必撞 duplicate——此時項目已在，改寫值即可，不應把 race 的必然結果當錯誤拋給呼叫端。
    private func add(_ passwordData: Data, on SSID: String) throws {
        var query: [String: Any] = WifiManager.baseQuery(account: SSID)
        query[kSecValueData as String] = passwordData
        // !!!: `ThisDeviceOnly` 讓 Wi-Fi 密碼首次解鎖後可讀、且不隨加密備份移轉他機（v1 未設可存取性）。
        // 直接內用此 CFString 常數、不存為 static——CFString 非 Sendable，Swift 6 下 static 儲存屬性會被判 data race。
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = keychain.add(query)
        switch status {
        case errSecSuccess:
            break
        case errSecDuplicateItem:
            let attributesToUpdate: [String: Any] = [kSecValueData as String: passwordData]
            let updateStatus = keychain.update(WifiManager.baseQuery(account: SSID), with: attributesToUpdate)
            guard updateStatus == errSecSuccess else {
                WifiManager.logger.error(
                    "Keychain add fallback update failed (OSStatus \(updateStatus, privacy: .public))"
                )
                throw ConnectToWifiError.keychain(updateStatus)
            }
        default:
            WifiManager.logger.error("Keychain add failed (OSStatus \(status, privacy: .public))")
            throw ConnectToWifiError.keychain(status)
        }
    }

    /// 清除 v1 遺留的同 SSID 密碼項（一次性遷移的機會式清理）。
    ///
    /// v1 項落在不同 primary key（`kSecAttrGeneric` 誤當命名空間、未設 `kSecAttrService`），
    /// v2 的正常查詢碰不到、會永久殘留成孤兒；以 `kSecClass` + `kSecAttrGeneric` + `kSecAttrAccount`
    /// 可精準查回。v2 寫入成功與 `deleteConfig(by:)` 時順手執行；清理失敗只記 log、不影響主流程——
    /// 遺留項無害於 v2 正確性，下次寫入還會再試。
    private func deleteLegacyItem(for SSID: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrGeneric as String: WifiManager.legacyGenericKey,
            kSecAttrAccount as String: SSID
        ]
        let status = keychain.delete(query)
        if status != errSecSuccess, status != errSecItemNotFound {
            WifiManager.logger.error("Legacy keychain item cleanup failed (OSStatus \(status, privacy: .public))")
        }
    }
}
