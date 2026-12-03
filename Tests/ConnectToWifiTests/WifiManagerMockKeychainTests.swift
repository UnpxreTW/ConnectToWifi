//
//  ConnectToWifiTests
//
//  Copyright © 2026 Unpxre (GitHub: UnpxreTW)
//  Licensed under the Apache License 2.0. See LICENSE for details.
//
//  SPDX-License-Identifier: Apache-2.0

import Foundation
import Security
import Testing
@testable import ConnectToWifi

/// `WifiManager` 決策邏輯單元測試：注入 ``MockKeychain``、不依賴 keychain entitlement，任何環境都真跑。
///
/// 與 `WifiManagerKeychainTests`（真 Keychain、可寫性 gate）互補：這裡鎖決策鏈
/// （upsert 分支、duplicate 回退、錯誤映射、兩代 key 空間清理），那裡驗證與真系統的整合。
private final class WifiManagerMockKeychainTests {

	/// v1 遺留項的查詢形狀（`kSecAttrGeneric` 放模組識別值、未設 `kSecAttrService`）。
	private static func legacyQuery(account SSID: String) -> [String: Any] {
		[
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrGeneric as String: Data("WifiManager.SSIDPassword".utf8),
			kSecAttrAccount as String: SSID
		]
	}

	/// v2 項的查詢形狀（`kSecAttrService` 命名空間；字串值是持久化契約、刻意寫死鎖住）。
	private static func currentQuery(account SSID: String) -> [String: Any] {
		[
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: "me.unpxre.ConnectToWifi",
			kSecAttrAccount as String: SSID
		]
	}

	/// 項目不存在時 upsert 應走 add 後援新增、值可讀回。
	@Test func updateInsertsWhenItemIsMissing() throws {
		let mockKeychain: MockKeychain = .init()
		let manager: WifiManager = .init(keychain: mockKeychain)
		try manager.update("first-pass", on: "Unit.SSID")
		#expect(try manager.findWifiPassword(by: "Unit.SSID") == "first-pass")
	}

	/// 項目已存在時 upsert 應覆寫值（v1「duplicate 殘留舊密碼」bug 的決策層回歸鎖）。
	@Test func updateOverwritesExistingValue() throws {
		let mockKeychain: MockKeychain = .init()
		let manager: WifiManager = .init(keychain: mockKeychain)
		try manager.update("first-pass", on: "Unit.SSID")
		try manager.update("second-pass", on: "Unit.SSID")
		#expect(try manager.findWifiPassword(by: "Unit.SSID") == "second-pass")
	}

	/// 並發首寫 race：update 判 notFound、add 撞 duplicate 時應回退一次 update 完成覆寫、不拋錯。
	@Test func addFallsBackToUpdateOnDuplicate() throws {
		let mockKeychain: MockKeychain = .init()
		let manager: WifiManager = .init(keychain: mockKeychain)
		// 佈置：項目已存在（模擬他端搶先完成首寫）。
		try manager.update("racing-pass", on: "Unit.SSID")
		// 本端第一次 update 被腳本強制回 notFound → 走 add → 撞 duplicate → 應回退 update。
		mockKeychain.scriptedUpdateStatuses = [errSecItemNotFound]
		try manager.update("later-pass", on: "Unit.SSID")
		#expect(try manager.findWifiPassword(by: "Unit.SSID") == "later-pass")
	}

	/// 查無項目屬正常路徑：應回 `nil`、不拋錯。
	@Test func findMapsNotFoundToNil() throws {
		let mockKeychain: MockKeychain = .init()
		let manager: WifiManager = .init(keychain: mockKeychain)
		#expect(try manager.findWifiPassword(by: "Unit.SSID") == nil)
	}

	/// 非 notFound 的讀取失敗應拋 `.keychain` 並保留原始狀態碼，不得誤映成 `nil`。
	@Test func findThrowsOnNonNotFoundStatus() {
		let mockKeychain: MockKeychain = .init()
		mockKeychain.scriptedCopyStatuses = [errSecInteractionNotAllowed]
		let manager: WifiManager = .init(keychain: mockKeychain)
		do {
			_ = try manager.findWifiPassword(by: "Unit.SSID")
			Issue.record("errSecInteractionNotAllowed 應拋 .keychain、不得回 nil")
		} catch ConnectToWifiError.keychain(let status) {
			#expect(status == errSecInteractionNotAllowed)
		} catch {
			Issue.record("錯誤型別不符：\(error)")
		}
	}

	/// 一筆都沒存時 `SSIDList()` 應回空陣列、不拋錯（`errSecItemNotFound` 屬正常路徑）。
	@Test
	private func `SSID list is empty when nothing is stored`() throws {
		let mockKeychain: MockKeychain = .init()
		let manager: WifiManager = .init(keychain: mockKeychain)
		#expect(try manager.SSIDList().isEmpty)
	}

	/// 已存多筆時 `SSIDList()` 應列出全部 SSID。
	@Test
	private func `SSID list returns every stored SSID`() throws {
		let mockKeychain: MockKeychain = .init()
		let manager: WifiManager = .init(keychain: mockKeychain)
		try manager.update("pass-a", on: "Unit.SSID.A")
		try manager.update("pass-b", on: "Unit.SSID.B")
		#expect(try manager.SSIDList().sorted() == ["Unit.SSID.A", "Unit.SSID.B"])
	}

	/// 非 notFound 的讀取失敗應拋 `.keychain` 並保留原始狀態碼，不得誤映成空清單。
	///
	/// 空清單會讓呼叫端把「這次讀不到」當成「沒存過」——與 `findWifiPassword(by:)` 同一條判準。
	@Test
	private func `SSID list throws on a status other than not found`() {
		let mockKeychain: MockKeychain = .init()
		mockKeychain.scriptedCopyStatuses = [errSecInteractionNotAllowed]
		let manager: WifiManager = .init(keychain: mockKeychain)
		do {
			_ = try manager.SSIDList()
			Issue.record("errSecInteractionNotAllowed 應拋 .keychain、不得回空清單")
		} catch let ConnectToWifiError.keychain(status) {
			#expect(status == errSecInteractionNotAllowed)
		} catch {
			Issue.record("錯誤型別不符：\(error)")
		}
	}

	/// v2 寫入成功後應清除同 SSID 的 v1 遺留項，且 v2 新項不受影響。
	@Test func updateRemovesLegacyItem() throws {
		let mockKeychain: MockKeychain = .init()
		var legacyItem: [String: Any] = WifiManagerMockKeychainTests.legacyQuery(account: "Unit.SSID")
		legacyItem[kSecValueData as String] = Data("stale-pass".utf8)
		mockKeychain.seed(legacyItem)
		let manager: WifiManager = .init(keychain: mockKeychain)
		try manager.update("fresh-pass", on: "Unit.SSID")
		#expect(mockKeychain.itemCount(matching: WifiManagerMockKeychainTests.legacyQuery(account: "Unit.SSID")) == 0)
		#expect(try manager.findWifiPassword(by: "Unit.SSID") == "fresh-pass")
	}

	/// `deleteConfig(by:)` 應同時刪除 v2 與 v1 兩代 key 空間的項目。
	@Test func deleteConfigRemovesBothGenerations() throws {
		let mockKeychain: MockKeychain = .init()
		let manager: WifiManager = .init(keychain: mockKeychain)
		try manager.update("current-pass", on: "Unit.SSID")
		var legacyItem: [String: Any] = WifiManagerMockKeychainTests.legacyQuery(account: "Unit.SSID")
		legacyItem[kSecValueData as String] = Data("stale-pass".utf8)
		mockKeychain.seed(legacyItem)
		try manager.deleteConfig(by: "Unit.SSID")
		#expect(mockKeychain.itemCount(matching: WifiManagerMockKeychainTests.currentQuery(account: "Unit.SSID")) == 0)
		#expect(mockKeychain.itemCount(matching: WifiManagerMockKeychainTests.legacyQuery(account: "Unit.SSID")) == 0)
	}
}
