//
//  ConnectToWifi
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import Foundation
import NetworkExtension

/// `ConnectToWifi` 連線流程可能丟出的錯誤。
public enum ConnectToWifiError: Error {

    /// 未提供密碼、且 Keychain 內也沒有該 SSID 的既存密碼。
    case missingPassword

    /// `NEHotspotConfigurationManager` 套用設定時回報的失敗（`.alreadyAssociated` 不歸此類、視為成功）。
    case hotspotConfiguration(NEHotspotConfigurationError)

    /// Keychain 讀寫失敗，附帶 `SecItem*` 回傳的 `OSStatus` 狀態碼。
    case keychain(OSStatus)
}
