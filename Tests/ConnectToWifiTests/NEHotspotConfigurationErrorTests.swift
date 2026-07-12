//
//  ConnectToWifiTests
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import Foundation
import NetworkExtension
import Testing
@testable import ConnectToWifi

/// `NEHotspotConfigurationError(by:)` 轉譯單元測試：純邏輯直測、不經任何系統呼叫。
///
/// 轉譯契約：只有 `NEHotspotConfigurationErrorDomain` 網域的錯誤還原成 typed case，
/// 其餘（含 `nil`）一律回 `nil` 留給呼叫端原樣處理。
private final class NEHotspotConfigurationErrorTests {

    /// `nil` 應轉譯為 `nil`——無錯誤即無可還原。
    @Test
    func nilErrorYieldsNil() {
        #expect(NEHotspotConfigurationError(by: nil) == nil)
    }

    /// 非 NEHotspot 網域的錯誤應回 `nil`、不得誤還原成 typed case。
    @Test
    func foreignDomainYieldsNil() {
        let foreignError: NSError = .init(domain: "NEHotspotConfigurationErrorTests.Foreign", code: 13)
        #expect(NEHotspotConfigurationError(by: foreignError) == nil)
    }

    /// NEHotspot 網域的已知代碼應還原成對應 case。
    @Test(arguments: [
        NEHotspotConfigurationError.alreadyAssociated,
        .userDenied,
        .invalidWPAPassphrase
    ])
    func knownCodeRestoresCase(code: NEHotspotConfigurationError) {
        let systemError: NSError = .init(domain: NEHotspotConfigurationErrorDomain, code: code.rawValue)
        #expect(NEHotspotConfigurationError(by: systemError) == code)
    }
}
