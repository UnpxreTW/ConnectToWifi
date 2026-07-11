# ConnectToWifi

Swift Package，用 `NEHotspotConfigurationManager` 包裝出一個精簡的 API：程式化連線到指定 SSID 的 Wi-Fi 熱點（IoT 裝置 companion App 情境），並在 Keychain 存一份 SSID→密碼供下次免密重連。

## 需求

- iOS 14+
- Swift 6 / Xcode 16+（`swift-tools-version:6.0`）
- **Hotspot Configuration entitlement**：`com.apple.developer.networking.HotspotConfiguration`（Boolean，設為 `true`）。這是 Apple 特殊 entitlement，需先為 App ID 申請開通，才能在 Xcode 專案的 Signing & Capabilities 加入「Hotspot Configuration」能力；未開通時呼叫本套件 API 會在系統套用設定階段失敗。

## 安裝

Swift Package Manager：

```swift
.package(url: "https://github.com/UnpxreTW/ConnectToWifi.git", from: "2.0.0")
```

## 使用

```swift
import ConnectToWifi

// 連線並存密碼（預設行為）
try await ConnectToWifi.bySSID("MyDeviceHotspot", password: "correct horse battery staple")

// 之後重連可省略密碼，改用 Keychain 內既存的
try await ConnectToWifi.bySSID("MyDeviceHotspot")

// 只連這一次、不讓系統持久化設定（App 進背景後即忘記此網路）
try await ConnectToWifi.bySSID("MyDeviceHotspot", password: "…", joinOnce: true)

// 連線成功但不想覆寫 Keychain 既存密碼
try await ConnectToWifi.bySSID("MyDeviceHotspot", password: "…", saveToKeychain: false)
```

錯誤處理：

```swift
do {
    try await ConnectToWifi.bySSID("MyDeviceHotspot", password: "…")
} catch ConnectToWifiError.missingPassword {
    // 沒傳密碼、Keychain 也沒有既存密碼
} catch ConnectToWifiError.hotspotConfiguration(let hotspotError) {
    // NEHotspotConfigurationManager 回報的失敗（.alreadyAssociated 已視為成功、不會落到這裡）
} catch ConnectToWifiError.keychain(let status) {
    // Wi-Fi 已連線成功、只是密碼沒存進 Keychain；可用 WifiManager().update(_:on:) 補存
}
```

管理已存的設定：

```swift
let manager = WifiManager()

manager.getSSIDList()                 // Keychain 內已存密碼的 SSID 清單
await manager.getConfiguredSSIDs()    // 系統目前已設定（本 App 透過 NEHotspotConfiguration 設定）的 SSID
try manager.deleteConfig(by: "MyDeviceHotspot")  // 刪 Keychain 項並移除系統設定
```

## 與系統記憶行為的關係

`NEHotspotConfigurationManager` 本身會持久化設定（`joinOnce` 為 `false` 時），系統之後在該 SSID 附近會自動重連——但**系統不會把密碼還給 App**。若 App 需要在下次啟動時不重問使用者、主動觸發連線（例如開機自動連 IoT 裝置熱點），仍得自行留一份密碼；本套件的 Keychain 層即為此而存在，並非與系統記憶重工。

`joinOnce: true` 是另一種情境：只連這一次、不讓系統持久化設定，適合一次性配對流程。

## WPA3 支援範圍

走 `NEHotspotConfiguration(ssid:passphrase:isWEP:)` 的 passphrase 路徑（`isWEP` 恆為 `false`）。SDK 明文支援 WPA / WPA2 Personal；WPA2/WPA3 transition mode 網路實務上可連（系統以相容模式協商），但純 WPA3（SAE-only）網路不在 SDK 背書範圍內。

## 授權

Apache-2.0，詳見 `LICENSE`、`NOTICE`。
