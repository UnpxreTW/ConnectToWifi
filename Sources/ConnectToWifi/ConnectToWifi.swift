//
//  ConnectToWifi
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import NetworkExtension

/// 程式化連線到指定 Wi-Fi SSID 的進入點（IoT 裝置熱點場景）。
///
/// 無實例狀態，是純命名空間；所有能力都挂在型別層。
public enum ConnectToWifi {

    /// 連線到指定 SSID，必要時把密碼存進 Keychain 供下次免密重連。
    ///
    /// 走 `NEHotspotConfiguration(ssid:passphrase:isWEP:)` 的 passphrase 路徑（`isWEP` 恆為 `false`）。
    /// SDK 明文支援的是 WPA / WPA2 Personal；WPA2/WPA3 transition mode 網路實務上可連
    /// （系統以相容模式協商），但 WPA3 不在 SDK 背書範圍、純 WPA3（SAE-only）網路無支援承諾。
    /// v1 遺留的 `isWEP` 參數已移除。
    ///
    /// - Parameters:
    ///   - SSID: 目標網路名稱。
    ///   - password: WPA / WPA2 Personal 密碼；傳 `nil` 時改用 Keychain 內既存的密碼，擈不到才丟 `.missingPassword`。
    ///   - saveToKeychain: 連線成功後是否把密碼以 upsert 寫回 Keychain（預設 `true`）。
    ///     系統回報 `.alreadyAssociated` 時一律不寫：該路徑下本次傳入的密碼未經系統驗證，
    ///     寫入會拿可能錯誤的值覆蓋 Keychain 內既存（曾驗證過）的密碼。
    ///   - joinOnce: 對應 `NEHotspotConfiguration.joinOnce`。傳 `true` 時系統只連這一次、不持久化設定，
    ///     App 進背景後即忘記此網路；預設 `false`（沿用 v1 行為，讓系統記住並自動重連）。
    ///     與 `saveToKeychain` 正交：即使 `joinOnce` 為 `true`，仍可存密碼供日後主動重連。
    /// - Throws: ``ConnectToWifiError``。系統回報 `.alreadyAssociated`（已連上目標網路）視為成功、不丟。
    ///   拋 ``ConnectToWifiError/keychain(_:)`` 時 Wi-Fi 已連線成功、系統端設定已套用
    ///   （`joinOnce` 為 `false` 時已持久化），僅密碼未存進 Keychain——不需重連，
    ///   可用 ``WifiManager/update(_:on:)`` 補存。
    public static func bySSID(
        _ SSID: String,
        password: String? = nil,
        saveToKeychain: Bool = true,
        joinOnce: Bool = false
    ) async throws {
        try await bySSID(
            SSID,
            password: password,
            saveToKeychain: saveToKeychain,
            joinOnce: joinOnce,
            manager: WifiManager(),
            hotspot: SystemHotspot()
        )
    }

    // MARK: Internal Function

    /// 依賴注入版進入點——單元測試用的縫，不對外公開。
    ///
    /// 決策鏈（密碼補位、錯誤轉譯、`.alreadyAssociated` 特判、Keychain 寫回時機）全在此；
    /// 公開版只負責帶入 production 依賴（``WifiManager`` 與 ``SystemHotspot``）。行為契約見公開版 DocC。
    ///
    /// 6 個參數 = 4 個設定值（SSID／password／saveToKeychain／joinOnce）+ 2 個測試注入協作者
    /// （manager／hotspot）；拆成子結構只為壓行數會模糊「設定 vs 依賴」的語意，故保留原樣。
    static func bySSID( // swiftlint:disable:this function_parameter_count
        _ SSID: String,
        password: String?,
        saveToKeychain: Bool,
        joinOnce: Bool,
        manager: WifiManager,
        hotspot: any HotspotConfiguring
    ) async throws {
        guard let password = try password ?? manager.findWifiPassword(by: SSID) else {
            throw ConnectToWifiError.missingPassword
        }
        do {
            try await hotspot.apply(to: SSID, passphrase: password, joinOnce: joinOnce)
        } catch {
            // 非 NEHotspot 網域的錯誤原樣往上拋；屬 NEHotspot 的才轉成本套件錯誤。
            guard let hotspotError = NEHotspotConfigurationError(by: error) else { throw error }
            guard hotspotError == .alreadyAssociated else {
                throw ConnectToWifiError.hotspotConfiguration(hotspotError)
            }
            // `.alreadyAssociated`：裝置已連上目標網路，視為成功；但此路徑系統未驗證本次傳入的密碼，
            // 不寫 Keychain——寫入會拿未驗證（可能錯誤）的值覆蓋既存的已驗證密碼。
            return
        }
        if saveToKeychain {
            try manager.update(password, on: SSID)
        }
    }
}
