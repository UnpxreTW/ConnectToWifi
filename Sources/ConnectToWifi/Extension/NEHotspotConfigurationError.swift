//
//  ConnectToWifi
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import NetworkExtension

extension NEHotspotConfigurationError {

    /// 把 `apply(_:)` 丟出的 `Error` 還原成本列舉；非 `NEHotspotConfigurationErrorDomain` 網域（或 `nil`）回 `nil`。
    ///
    /// `NEHotspotConfigurationError` 是純 `NS_ENUM`、未橋接成 `NS_ERROR_ENUM`，無法直接 `as?`，故手動比對網域 + rawValue。
    init?(by error: Error?) {
        guard let error = error else { return nil }
        let nsError = error as NSError
        if nsError.domain == "NEHotspotConfigurationErrorDomain" {
            self.init(rawValue: nsError.code)
        } else {
            return nil
        }
    }
}
