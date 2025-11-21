# SuiKit 整合指南

本文檔說明如何在 Zyra NFC Pay 專案中整合真實的 SuiKit Swift SDK。

## 步驟 1: 添加 SuiKit 依賴

### 方法 A: 使用 Xcode (推薦)

1. 開啟 `pay_nfc.xcodeproj` 或 `pay_nfc.xcworkspace`
2. 在 Xcode 中選擇專案導航器中的專案檔案
3. 選擇 "pay_nfc" target
4. 點擊頂部的 "Package Dependencies" 標籤
5. 點擊 "+" 按鈕添加新的包依賴
6. 在搜索框中輸入: `https://github.com/opendive/SuiKit.git`
7. 選擇版本規則: "Up to Next Major" 並輸入 "1.3.0"
8. 點擊 "Add Package"
9. 確認 "SuiKit" 已被添加到 target 中

### 方法 B: 手動編輯 Package.resolved

如果您使用 Swift Package Manager，SuiKit 的依賴配置應該會自動添加到 `Package.resolved` 文件中。

## 步驟 2: 移除或禁用 MockSuiKit

一旦 SuiKit 安裝完成，您應該：

1. 移除或重命名 `pay_nfc/Services/MockSuiKit.swift` 文件
2. 或者在編譯設置中排除該文件

## 步驟 3: 驗證導入

在 `SUIZkLoginService.swift` 和 `SUIBlockchainService.swift` 中，確保以下導入語句正常工作：

```swift
import SuiKit
```

如果出現 "No such module 'SuiKit'" 錯誤：
- 清理建置資料夾 (Product > Clean Build Folder)
- 重新建置專案 (Product > Build)
- 重啟 Xcode

## 步驟 4: 測試整合

建置並運行專案，測試以下功能：
1. zkLogin 認證流程
2. 錢包地址生成
3. 交易簽名和提交

## SuiKit 主要 API 使用

### 生成 zkLogin 地址

```swift
import SuiKit

let authenticator = ZkLoginAuthenticator()
let address = try await authenticator.derivezkLoginAddress(
    jwt: jwtToken,
    userSalt: userSalt
)
```

### 創建臨時密鑰對

```swift
let ephemeralKeyPair = try await authenticator.generateEphemeralKeypair()
```

### 生成 Nonce

```swift
let nonce = try await authenticator.generateNonce(
    ephemeralPublicKey: ephemeralKeyPair.publicKey
)
```

### 創建 zkLogin Signer

```swift
let signer = try await authenticator.createzkLoginSigner(
    jwt: jwtToken,
    userSalt: userSalt,
    ephemeralKeyPair: ephemeralKeyPair
)
```

## 疑難排解

### 問題: "No such module 'SuiKit'"

**解決方案:**
1. 確認 SuiKit 已正確添加到專案依賴中
2. 清理建置資料夾並重新建置
3. 檢查 Xcode 的 Package Dependencies 頁面，確認 SuiKit 狀態為 "Up to Date"

### 問題: 編譯錯誤 "Type 'xxx' conflicts with..."

**解決方案:**
這通常是因為 MockSuiKit 和真實 SuiKit 有命名衝突。請：
1. 完全移除 MockSuiKit.swift 檔案
2. 或者將其重命名並確保不被編譯

### 問題: zkLogin 地址計算錯誤

**解決方案:**
確保：
1. JWT token 是有效的 Google OAuth JWT
2. userSalt 是一個有效的字符串（可以是十六進制或十進制）
3. 網絡連接正常（部分 API 可能需要網絡訪問）

## 參考資源

- [SuiKit GitHub Repository](https://github.com/OpenDive/SuiKit)
- [Sui Official zkLogin Documentation](https://docs.sui.io/guides/developer/cryptography/zklogin-integration)
- [SuiKit Examples](https://github.com/OpenDive/SuiKit/tree/main/Examples)
