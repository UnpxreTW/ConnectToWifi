//
//  ConnectToWifi
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import NetworkExtension

/// NEHotspot 套用動作的注入縫：production 直通 `NEHotspotConfigurationManager.shared`、單元測試注入替身。
///
/// 介面收斂成（SSID、密碼、`joinOnce`）參數形而非傳 `NEHotspotConfiguration`——
/// `NEHotspotConfiguration` 的 passphrase 寫入後讀不回來，替身拿到整包設定也驗不了密碼；
/// 參數形讓測試能逐一斷言傳給系統的每個值。
protocol HotspotConfiguring: Sendable {

    /// 對應 `NEHotspotConfigurationManager.apply(_:)`：套用 Wi-Fi 設定並等待系統回報結果。
    func apply(to SSID: String, passphrase: String, joinOnce: Bool) async throws
}

/// ``HotspotConfiguring`` 的 production 實作：無狀態、直通系統 `NEHotspotConfigurationManager`。
///
/// 純系統呼叫薄殼、不入單元測試範圍；分支決策全在 ``ConnectToWifi`` 的可測路徑。
struct SystemHotspot: HotspotConfiguring {

    func apply(to SSID: String, passphrase: String, joinOnce: Bool) async throws {
        let configuration: NEHotspotConfiguration = .init(ssid: SSID, passphrase: passphrase, isWEP: false)
        configuration.joinOnce = joinOnce
        try await NEHotspotConfigurationManager.shared.apply(configuration)
    }
}
