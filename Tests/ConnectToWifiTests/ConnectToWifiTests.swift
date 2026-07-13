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

/// `ConnectToWifi.bySSID` 進入點單元測試：注入 ``MockKeychain`` 與 ``MockHotspot``，
/// 鎖住決策鏈——密碼補位、`.alreadyAssociated` 特判、錯誤轉譯邊界、Keychain 寫回時機。
///
/// 真正對系統套用設定的 ``SystemHotspot`` 是不可測薄殼、不在此範圍；本套件的分支決策全數在此覆蓋。
private final class ConnectToWifiTests {

    /// 組出 `apply` 回報用的 NEHotspot 網域錯誤（系統回呼的原始形狀）。
    private static func hotspotNSError(_ code: NEHotspotConfigurationError) -> NSError {
        NSError(domain: NEHotspotConfigurationErrorDomain, code: code.rawValue)
    }

    /// 套用成功應把密碼 upsert 進 Keychain，且 SSID、密碼、`joinOnce` 原樣傳給系統套用層。
    @Test
    func applySuccessSavesPasswordToKeychain() async throws {
        let mockKeychain: MockKeychain = .init()
        let mockHotspot: MockHotspot = .init()
        let manager: WifiManager = .init(keychain: mockKeychain)
        try await ConnectToWifi.bySSID(
            "Unit.SSID",
            password: "unit-pass",
            saveToKeychain: true,
            joinOnce: false,
            manager: manager,
            hotspot: mockHotspot
        )
        #expect(mockHotspot.invocations.count == 1)
        #expect(mockHotspot.invocations.first?.SSID == "Unit.SSID")
        #expect(mockHotspot.invocations.first?.passphrase == "unit-pass")
        #expect(mockHotspot.invocations.first?.joinOnce == false)
        #expect(try manager.findWifiPassword(by: "Unit.SSID") == "unit-pass")
    }

    /// `saveToKeychain: false` 應照常連線、但不把密碼寫進 Keychain。
    @Test
    func saveToKeychainFalseSkipsWrite() async throws {
        let mockKeychain: MockKeychain = .init()
        let mockHotspot: MockHotspot = .init()
        let manager: WifiManager = .init(keychain: mockKeychain)
        try await ConnectToWifi.bySSID(
            "Unit.SSID",
            password: "unit-pass",
            saveToKeychain: false,
            joinOnce: false,
            manager: manager,
            hotspot: mockHotspot
        )
        #expect(mockHotspot.invocations.count == 1)
        #expect(try manager.findWifiPassword(by: "Unit.SSID") == nil)
    }

    /// `joinOnce` 應原樣傳遞給系統套用層、且與 `saveToKeychain` 正交（仍可存密碼）。
    @Test
    func joinOncePassesThroughToApply() async throws {
        let mockKeychain: MockKeychain = .init()
        let mockHotspot: MockHotspot = .init()
        let manager: WifiManager = .init(keychain: mockKeychain)
        try await ConnectToWifi.bySSID(
            "Unit.SSID",
            password: "unit-pass",
            saveToKeychain: true,
            joinOnce: true,
            manager: manager,
            hotspot: mockHotspot
        )
        #expect(mockHotspot.invocations.first?.joinOnce == true)
        #expect(try manager.findWifiPassword(by: "Unit.SSID") == "unit-pass")
    }

    /// 未給密碼時應以 Keychain 既存密碼補位連線。
    @Test
    func passwordFallsBackToKeychain() async throws {
        let mockKeychain: MockKeychain = .init()
        let mockHotspot: MockHotspot = .init()
        let manager: WifiManager = .init(keychain: mockKeychain)
        try manager.update("stored-pass", on: "Unit.SSID")
        try await ConnectToWifi.bySSID(
            "Unit.SSID",
            password: nil,
            saveToKeychain: true,
            joinOnce: false,
            manager: manager,
            hotspot: mockHotspot
        )
        #expect(mockHotspot.invocations.first?.passphrase == "stored-pass")
    }

    /// 未給密碼且 Keychain 查無時應拋 `.missingPassword`、且不觸發系統套用。
    @Test
    func missingPasswordThrowsBeforeApply() async {
        let mockKeychain: MockKeychain = .init()
        let mockHotspot: MockHotspot = .init()
        let manager: WifiManager = .init(keychain: mockKeychain)
        do {
            try await ConnectToWifi.bySSID(
                "Unit.SSID",
                password: nil,
                saveToKeychain: true,
                joinOnce: false,
                manager: manager,
                hotspot: mockHotspot
            )
            Issue.record("無密碼可用應拋 .missingPassword")
        } catch ConnectToWifiError.missingPassword {
            #expect(mockHotspot.invocations.isEmpty)
        } catch {
            Issue.record("錯誤型別不符：\(error)")
        }
    }

    /// 連線前讀 Keychain 失敗（非查無）應拋 `.keychain`、不得誤映成 `.missingPassword`，且不觸發系統套用。
    @Test
    func keychainReadFailurePropagatesBeforeApply() async {
        let mockKeychain: MockKeychain = .init()
        mockKeychain.scriptedCopyStatuses = [errSecInteractionNotAllowed]
        let mockHotspot: MockHotspot = .init()
        let manager: WifiManager = .init(keychain: mockKeychain)
        do {
            try await ConnectToWifi.bySSID(
                "Unit.SSID",
                password: nil,
                saveToKeychain: true,
                joinOnce: false,
                manager: manager,
                hotspot: mockHotspot
            )
            Issue.record("Keychain 讀取失敗應拋 .keychain")
        } catch ConnectToWifiError.keychain(let status) {
            #expect(status == errSecInteractionNotAllowed)
            #expect(mockHotspot.invocations.isEmpty)
        } catch {
            Issue.record("錯誤型別不符：\(error)")
        }
    }

    /// 系統回報 `.alreadyAssociated`（已連上目標網路）應視為成功返回，
    /// 且不把本次未經系統驗證的密碼寫進 Keychain（避免覆蓋既存的已驗證密碼）。
    @Test
    func alreadyAssociatedSucceedsWithoutSaving() async throws {
        let mockKeychain: MockKeychain = .init()
        let mockHotspot: MockHotspot = .init()
        mockHotspot.scriptedErrors = [ConnectToWifiTests.hotspotNSError(.alreadyAssociated)]
        let manager: WifiManager = .init(keychain: mockKeychain)
        try await ConnectToWifi.bySSID(
            "Unit.SSID",
            password: "unverified-pass",
            saveToKeychain: true,
            joinOnce: false,
            manager: manager,
            hotspot: mockHotspot
        )
        #expect(try manager.findWifiPassword(by: "Unit.SSID") == nil)
    }

    /// 其他 NEHotspot 網域錯誤應轉譯成 `.hotspotConfiguration` 並保留原始 case，且不寫 Keychain。
    @Test
    func hotspotErrorIsTranslatedToTypedCase() async throws {
        let mockKeychain: MockKeychain = .init()
        let mockHotspot: MockHotspot = .init()
        mockHotspot.scriptedErrors = [ConnectToWifiTests.hotspotNSError(.userDenied)]
        let manager: WifiManager = .init(keychain: mockKeychain)
        do {
            try await ConnectToWifi.bySSID(
                "Unit.SSID",
                password: "unit-pass",
                saveToKeychain: true,
                joinOnce: false,
                manager: manager,
                hotspot: mockHotspot
            )
            Issue.record("NEHotspot 網域錯誤應轉譯成 .hotspotConfiguration")
        } catch ConnectToWifiError.hotspotConfiguration(let hotspotError) {
            #expect(hotspotError == .userDenied)
            #expect(try manager.findWifiPassword(by: "Unit.SSID") == nil)
        } catch {
            Issue.record("錯誤型別不符：\(error)")
        }
    }

    /// 非 NEHotspot 網域的錯誤應原樣往上拋、不得包成本套件錯誤。
    @Test
    func foreignErrorRethrownAsIs() async {
        let mockKeychain: MockKeychain = .init()
        let mockHotspot: MockHotspot = .init()
        let foreignError: NSError = .init(domain: "ConnectToWifiTests.Foreign", code: 42)
        mockHotspot.scriptedErrors = [foreignError]
        let manager: WifiManager = .init(keychain: mockKeychain)
        do {
            try await ConnectToWifi.bySSID(
                "Unit.SSID",
                password: "unit-pass",
                saveToKeychain: true,
                joinOnce: false,
                manager: manager,
                hotspot: mockHotspot
            )
            Issue.record("非 NEHotspot 網域錯誤應原樣往上拋")
        } catch let error as NSError {
            #expect(error.domain == "ConnectToWifiTests.Foreign")
            #expect(error.code == 42)
        }
    }

    /// 連線成功但 Keychain 寫回失敗應拋 `.keychain`——此時 Wi-Fi 已連上、僅密碼未存（DocC 明載的契約）。
    @Test
    func keychainWriteFailureAfterConnectThrows() async {
        let mockKeychain: MockKeychain = .init()
        mockKeychain.scriptedUpdateStatuses = [errSecInteractionNotAllowed]
        let mockHotspot: MockHotspot = .init()
        let manager: WifiManager = .init(keychain: mockKeychain)
        do {
            try await ConnectToWifi.bySSID(
                "Unit.SSID",
                password: "unit-pass",
                saveToKeychain: true,
                joinOnce: false,
                manager: manager,
                hotspot: mockHotspot
            )
            Issue.record("Keychain 寫回失敗應拋 .keychain")
        } catch ConnectToWifiError.keychain(let status) {
            #expect(status == errSecInteractionNotAllowed)
            #expect(mockHotspot.invocations.count == 1)
        } catch {
            Issue.record("錯誤型別不符：\(error)")
        }
    }
}
