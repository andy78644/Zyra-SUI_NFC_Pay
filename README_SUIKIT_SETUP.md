# SuiKit 整合完成指南

本專案已更新為使用真實的 **SuiKit** Swift SDK 進行 zkLogin 錢包整合。以下是完成整合所需的步驟。

## ✅ 已完成的修改

1. **更新 SUIZkLoginService.swift**
   - 使用 `ZkLoginAuthenticator` 進行 zkLogin 認證
   - 使用 `generateEphemeralKeypair()` 生成臨時密鑰對
   - 使用 `generateNonce()` 生成 OAuth nonce
   - 使用 `derivezkLoginAddress()` 計算 zkLogin 地址

2. **更新 SUIBlockchainService.swift**
   - 已導入真實的 SuiKit
   - 使用 SuiKit 的類型進行交易處理

3. **備份 MockSuiKit.swift**
   - 原有的 mock 實現已重命名為 `MockSuiKit.swift.backup`
   - 避免與真實 SuiKit 產生命名衝突

## 🚀 完成整合的步驟

### 步驟 1: 在 Xcode 中添加 SuiKit 依賴

#### 使用 Xcode UI（推薦）

1. 在 Xcode 中開啟 `pay_nfc.xcodeproj` 或 `pay_nfc.xcworkspace`
2. 在專案導航器中選擇專案檔案（最上層的藍色圖標）
3. 選擇 **pay_nfc** target
4. 點擊上方的 **"Package Dependencies"** 標籤
5. 點擊 **"+"** 按鈕
6. 在搜索框中輸入:
   ```
   https://github.com/opendive/SuiKit.git
   ```
7. 選擇版本規則: **"Up to Next Major"**，版本填入: **"1.3.0"**
8. 點擊 **"Add Package"**
9. 確認 **SuiKit** 被勾選並添加到 **pay_nfc** target
10. 點擊 **"Add Package"** 完成

#### 驗證安裝

安裝完成後，您應該會在專案導航器中看到 **"Package Dependencies"** 部分出現 **SuiKit**。

### 步驟 2: 清理並重建專案

1. 在 Xcode 中選擇 **Product > Clean Build Folder**（或按 ⇧⌘K）
2. 選擇 **Product > Build**（或按 ⌘B）
3. 確保沒有編譯錯誤

### 步驟 3: 移除 MockSuiKit 備份檔案（可選）

如果一切正常運作，您可以安全地刪除備份檔案：

```bash
rm pay_nfc/Services/MockSuiKit.swift.backup
```

或者在 Xcode 中將其從專案中移除。

### 步驟 4: 測試 zkLogin 功能

1. 在實體 iPhone 設備上運行應用（NFC 功能需要實體設備）
2. 點擊 **"Connect with zkLogin"** 按鈕
3. 使用 Google 帳號登入
4. 驗證是否成功生成 SUI 錢包地址
5. 測試 NFC 掃描和交易功能

## 📝 主要 API 變更

### SUIZkLoginService

**之前（Mock）：**
```swift
ephemeralKeyPair = try KeyPair()
let nonce = UUID().uuidString
// 手動計算地址...
```

**現在（真實 SuiKit）：**
```swift
ephemeralKeyPair = try await zkLoginAuthenticator.generateEphemeralKeypair()
let nonce = try await zkLoginAuthenticator.generateNonce(
    ephemeralPublicKey: ephemeralKeyPair.publicKey,
    maxEpoch: maxEpoch,
    randomness: zkLoginAuthenticator.generateRandomness()
)
let zkAddress = try await zkLoginAuthenticator.derivezkLoginAddress(
    jwt: idToken,
    userSalt: salt
)
```

## 🐛 疑難排解

### 問題 1: "No such module 'SuiKit'"

**解決方法：**
- 確認已在 Package Dependencies 中正確添加 SuiKit
- 執行 Product > Clean Build Folder
- 重啟 Xcode
- 檢查網絡連接（Xcode 需要下載套件）

### 問題 2: 編譯錯誤 "Type 'XXX' is ambiguous"

**解決方法：**
- 確認 `MockSuiKit.swift.backup` 沒有被編譯
- 在 Xcode 的 File Inspector 中，取消勾選該檔案的 Target Membership
- 或完全刪除該備份檔案

### 問題 3: zkLogin 地址生成失敗

**可能原因：**
- JWT token 無效或已過期
- 網絡連接問題（某些 API 需要訪問 Sui 網絡）
- userSalt 格式錯誤

**解決方法：**
- 檢查控制台日誌中的詳細錯誤信息
- 確認 Google OAuth 配置正確（clientId 和 redirectUri）
- 確保使用測試網（testnet）進行開發

### 問題 4: 交易簽名失敗

**注意事項：**
目前 zkLogin 簽名功能可能需要額外配置。SuiKit 的 zkLogin 簽名需要：
- 有效的 ephemeral keypair
- JWT token
- zkProof（可能需要從 Mysten Labs 的 prover service 獲取）

詳細信息請參考：
- [SuiKit zkLogin Documentation](https://github.com/OpenDive/SuiKit)
- [Sui zkLogin Integration Guide](https://docs.sui.io/guides/developer/cryptography/zklogin-integration)

## 📚 參考資源

- **SuiKit GitHub**: https://github.com/OpenDive/SuiKit
- **SuiKit 整合詳細指南**: [SUIKIT_INTEGRATION.md](./SUIKIT_INTEGRATION.md)
- **Sui 官方文檔**: https://docs.sui.io
- **zkLogin 文檔**: https://sui.io/zklogin

## 🎉 完成！

完成以上步驟後，您的應用應該已經成功整合真實的 SuiKit zkLogin 功能！

如有任何問題，請參考：
1. 控制台日誌輸出
2. [SUIKIT_INTEGRATION.md](./SUIKIT_INTEGRATION.md) 詳細指南
3. SuiKit 和 Sui 官方文檔
