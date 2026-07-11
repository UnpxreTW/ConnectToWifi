//
//  ConnectToWifiTests
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import ConnectToWifi

/// Hotspot 套用層替身：記錄 `apply` 收到的參數並回放腳本錯誤，
/// 讓單元測試不碰真 `NEHotspotConfigurationManager`（真連網不可測）就能驅動 `bySSID` 的分支決策。
final class MockHotspot: HotspotConfiguring, @unchecked Sendable {

    /// 一次 `apply` 呼叫收到的完整參數組。
    struct Invocation {

        /// 目標網路名稱。
        let SSID: String

        /// 傳給系統的密碼。
        let passphrase: String

        /// 是否只連這一次、不持久化設定。
        let joinOnce: Bool
    }

    /// `apply` 要丟出的錯誤腳本（FIFO 消耗；空則模擬套用成功）。
    var scriptedErrors: [Error] = []

    /// 依呼叫順序記錄的 `apply` 參數；空陣列＝系統套用從未被觸發。
    private(set) var invocations: [Invocation] = []

    /// 保護記錄與腳本佇列的鎖（`HotspotConfiguring` 要求 Sendable）。
    private let lock: NSLock = .init()

    func apply(to SSID: String, passphrase: String, joinOnce: Bool) async throws {
        // !!!: `lock()` / `unlock()` 被 SDK 標為 async context 不可用，改走 `withLock` scoped locking。
        try lock.withLock {
            invocations.append(Invocation(SSID: SSID, passphrase: passphrase, joinOnce: joinOnce))
            if !scriptedErrors.isEmpty { throw scriptedErrors.removeFirst() }
        }
    }
}
