import Foundation
import AuthenticationServices
import GoogleSignIn
import CryptoKit
import JWTDecode
import WebKit
import SuiKit  // 使用真實的 SuiKit

class SUIZkLoginService: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published var walletAddress: String = ""
    @Published var isAuthenticating: Bool = false
    @Published var errorMessage: String?

    func isUserLoggedIn() -> Bool {
        let loggedIn = !walletAddress.isEmpty && jwtToken != nil
        print("ZkLoginService.isUserLoggedIn(): \(loggedIn) [walletAddress非空: \(!walletAddress.isEmpty), jwtToken非空: \(jwtToken != nil)]")
        return loggedIn
    }
    
    // zkLogin配置
    private let network: NetworkType = .testnet

    // SuiKit Authenticator
    private let zkLoginAuthenticator = ZkLoginAuthenticator()

    // 存储在UserDefaults中的键
    private let saltKey = "zkLoginUserSalt"
    private let addressKey = "zkLoginUserAddress"
    private let jwtKey = "zkLoginJWT"
    private let ephemeralKey = "zkLoginEphemeralKey"

    // zkLogin会话和数据
    private var zkLoginSession: ASWebAuthenticationSession?
    private var ephemeralKeyPair: EphemeralKeypair?  // 使用 SuiKit 的類型
    private var userSalt: String?
    private var jwtToken: String?
    private var maxEpoch: UInt64?
    private var suiProvider: SuiProvider?
    
    override init() {
        super.init()
        self.suiProvider = SuiProvider(network: network)
        self.loadUserData()
        
        // 注册URL回调通知
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleURLCallback(_:)),
            name: Notification.Name("HandleURLCallback"),
            object: nil
        )
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    // 檢查並通知登入狀態變化
    private func checkAndNotifyLoginStatusChanged(previousStatus: Bool) {
        let currentStatus = isUserLoggedIn()
        if previousStatus != currentStatus {
            print("zkLoginService 登入狀態變更: \(previousStatus) -> \(currentStatus)")
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: Notification.Name("LoginStatusChanged"),
                    object: nil
                )
            }
        }
    }
    
    /// 登出並清除凭据
    func signOut() {
        // 記錄當前登入狀態
        let previousLoginStatus = isUserLoggedIn()
        
        // 登出Google账号
        GIDSignIn.sharedInstance.signOut()
        
        // 清除本地存储的信息
        walletAddress = ""
        userSalt = nil
        jwtToken = nil
        ephemeralKeyPair = nil
        
        // 移除UserDefaults中保存的数据
        UserDefaults.standard.removeObject(forKey: saltKey)
        UserDefaults.standard.removeObject(forKey: addressKey)
        UserDefaults.standard.removeObject(forKey: jwtKey)
        UserDefaults.standard.removeObject(forKey: ephemeralKey)
        
        print("✅ 用户已成功登出")
        
        // 檢查並通知登入狀態變化
        checkAndNotifyLoginStatusChanged(previousStatus: previousLoginStatus)
        
        // 直接發送額外通知，確保其他元件知道登出事件
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: Notification.Name("LoginStatusChanged"),
                object: nil
            )
        }
    }
    
    // MARK: - 公共方法
    
    /// 开始zkLogin认证流程
    func startZkLoginAuthentication() {
        isAuthenticating = true

        Task {
            do {
                // 1. 生成临时密钥对 - 使用真實的 SuiKit API
                ephemeralKeyPair = try await zkLoginAuthenticator.generateEphemeralKeypair()
                guard let ephemeralKeyPair = ephemeralKeyPair else {
                    throw NSError(domain: "SUIZkLogin", code: 1001, userInfo: [NSLocalizedDescriptionKey: "无法生成临时密钥对"])
                }

                // 保存臨時密鑰對（實際應用中應更安全地存儲）
                // 注意：這裡需要序列化 EphemeralKeypair，可能需要轉換為 JSON 或其他格式
                // 暫時保存公鑰以便後續使用
                if let publicKeyData = try? JSONEncoder().encode(ephemeralKeyPair.publicKey) {
                    UserDefaults.standard.set(publicKeyData, forKey: ephemeralKey)
                }

                // 2. 获取当前的epoch信息 - 使用真實的 SuiKit API
                let currentEpoch = try await zkLoginAuthenticator.getCurrentEpoch()
                self.maxEpoch = currentEpoch + 10 // 设置10个epoch的有效期
                print("当前Epoch: \(currentEpoch), 设置最大有效期Epoch: \(String(describing: self.maxEpoch))")

                // 3. 获取或生成用户盐值
                if self.userSalt == nil {
                    self.userSalt = self.generateRandomSalt()
                    UserDefaults.standard.set(self.userSalt, forKey: self.saltKey)
                }

                guard let maxEpoch = self.maxEpoch else {
                    throw NSError(domain: "SUIZkLogin", code: 1003, userInfo: [NSLocalizedDescriptionKey: "无法获取最大Epoch"])
                }

                // 4. 生成 zkLogin nonce - 使用真實的 SuiKit API
                let nonce = try await zkLoginAuthenticator.generateNonce(
                    ephemeralPublicKey: ephemeralKeyPair.publicKey,
                    maxEpoch: maxEpoch,
                    randomness: zkLoginAuthenticator.generateRandomness()
                )

                print("生成的zkLogin nonce: \(nonce)")

                // 5. 启动OAuth流程
                DispatchQueue.main.async {
                    self.startGoogleAuthFlow(nonce: nonce)
                }
            } catch {
                print("启动zkLogin失败: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self.errorMessage = "启动登录失败: \(error.localizedDescription)"
                    self.isAuthenticating = false
                }
            }
        }
    }
    
    // MARK: - 私有方法
    
    /// 启动Google OAuth认证流程
    private func startGoogleAuthFlow(nonce: String) {
        guard let clientId = AppConfig.shared.clientId, let redirectUri = AppConfig.shared.redirectUri else {
            print("[配置错误] 缺少clientId或redirectUri")
            return
        }
        let encodedRedirectURI = redirectUri.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? redirectUri
        
        // 构建Google OAuth URL
        let authURL = "https://accounts.google.com/o/oauth2/v2/auth"
        + "?client_id=\(clientId)"
        + "&redirect_uri=\(encodedRedirectURI)"
        + "&response_type=code"
        + "&scope=openid%20email%20profile"
        + "&nonce=\(nonce)"
        + "&prompt=select_account"
        
        print("Auth URL: \(authURL)")
        
        // 清除旧的cookie
        let dataStore = WKWebsiteDataStore.default()
        dataStore.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                 for: records.filter { $0.displayName.contains("google") },
                                 completionHandler: {})
        }
        
        // 启动OAuth会话
        zkLoginSession = ASWebAuthenticationSession(
            url: URL(string: authURL)!,
            callbackURLScheme: "com.googleusercontent.apps.179459479770-aeoaa73k7savslnhbrru749l8jqcno6q",
            completionHandler: { [weak self] callbackURL, error in
                guard let self = self else { return }
                
                if let error = error {
                    DispatchQueue.main.async {
                        self.errorMessage = "认证失败: \(error.localizedDescription)"
                        self.isAuthenticating = false
                    }
                    return
                }
                
                if let callbackURL = callbackURL {
                    print("收到回调URL: \(callbackURL)")
                    self.handleAuthCallback(url: callbackURL)
                }
            }
        )
        
        zkLoginSession?.presentationContextProvider = self
        zkLoginSession?.start()
    }
    
    /// 处理OAuth回调
    @objc private func handleURLCallback(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let url = userInfo["url"] as? URL else {
            return
        }
        
        print("SUIZkLoginService收到URL回调: \(url)")
        handleAuthCallback(url: url)
    }
    
    /// 处理认证回调URL
    private func handleAuthCallback(url: URL) {
        print("处理认证回调URL: \(url)")
        
        // 1. 从URL中提取 code
        guard let urlComponents = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let code = urlComponents.queryItems?.first(where: { $0.name == "code" })?.value else {
            print("❌ 无法从回调URL中提取 code")
            DispatchQueue.main.async {
                self.errorMessage = "认证失败：无法获取 code"
                self.isAuthenticating = false
            }
            return
        }
        print("✅ 成功提取 code: \(code.prefix(15))...")
        
        // 2. 用 code 换取 id_token 和 access_token
        guard let clientId = AppConfig.shared.clientId, let redirectUri = AppConfig.shared.redirectUri else {
            print("[配置错误] 缺少clientId或redirectUri")
            return
        }
        let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        let params = [
            "code": code,
            "client_id": clientId,
            "redirect_uri": redirectUri,
            "grant_type": "authorization_code"
        ]
        request.httpBody = params.map { "\($0.key)=\($0.value)" }.joined(separator: "&").data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                print("❌ 获取Token失败: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self.errorMessage = "认证失败：无法获取Token: \(error.localizedDescription)"
                    self.isAuthenticating = false
                }
                return
            }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                print("❌ Token响应解析失败")
                DispatchQueue.main.async {
                    self.errorMessage = "认证失败：Token响应解析失败"
                    self.isAuthenticating = false
                }
                return
            }
            let idToken = json["id_token"] as? String
            let accessToken = json["access_token"] as? String
            
            guard let token = idToken else {
                print("❌ 无法从Token响应中提取ID token")
                DispatchQueue.main.async {
                    self.errorMessage = "认证失败：无法获取ID token"
                    self.isAuthenticating = false
                }
                return
            }
            
            // 保存tokens
            self.jwtToken = token
            UserDefaults.standard.set(token, forKey: self.jwtKey)
            
            if let accessToken = accessToken {
                print("✅ 成功提取access token: \(accessToken.prefix(15))...")
                // 可以选择保存access token用于API调用
            }
            
            print("✅ 成功提取ID token: \(token.prefix(15))...")
            
            // 3. 完成zkLogin流程
            DispatchQueue.main.async {
                self.completeZkLogin(idToken: token)
            }
        }
        task.resume()
    }
    
    /// 完成zkLogin流程，获取zkProof并派生SUI地址
    private func completeZkLogin(idToken: String) {
        // --- REAL zkLogin wallet creation using SuiKit ---
        guard let salt = userSalt, !salt.isEmpty else {
            print("❌ 使用者鹽值為空或 nil")
            self.errorMessage = "无法获取zkLogin所需数据: 鹽值為空"
            self.isAuthenticating = false
            return
        }

        print("🔑 使用鹽值: \(salt)")

        // 使用真實的 SuiKit ZkLoginAuthenticator API
        Task {
            do {
                // 使用 SuiKit 的 derivezkLoginAddress 方法來計算 zkLogin 地址
                let zkAddress = try await zkLoginAuthenticator.derivezkLoginAddress(
                    jwt: idToken,
                    userSalt: salt
                )
                print("✅ 成功計算 zkLogin 地址: \(zkAddress)")

                // 繼續處理計算出的地址
                if !zkAddress.isEmpty {
                    DispatchQueue.main.async {
                        // 紀錄更新前的登入狀態以便檢查變化
                        let previousLoginStatus = self.isUserLoggedIn()

                        self.walletAddress = zkAddress
                        UserDefaults.standard.set(zkAddress, forKey: self.addressKey)
                        print("✅ zkLogin认证成功!")
                        print("📝 钱包地址: \(self.walletAddress)")

                        // 發送認證完成通知
                        NotificationCenter.default.post(
                            name: Notification.Name("AuthenticationCompleted"),
                            object: nil
                        )

                        // 檢查並通知登入狀態變化
                        self.checkAndNotifyLoginStatusChanged(previousStatus: previousLoginStatus)

                        self.isAuthenticating = false
                        self.errorMessage = nil
                    }
                } else {
                    DispatchQueue.main.async {
                        print("❌ 計算出的地址為空")
                        self.errorMessage = "无法生成有效的 zkLogin 地址"
                        self.isAuthenticating = false
                    }
                }
            } catch {
                print("❌ zkLogin 地址計算失敗: \(error)")
                DispatchQueue.main.async {
                    self.errorMessage = "zkLogin 地址计算失败: \(error.localizedDescription)"
                    self.isAuthenticating = false
                }
            }
        }
        // --- END REAL zkLogin ---
    }
    
    /// 使用授權碼交換 Token
    func exchangeCodeForToken(code: String) {
        print("開始使用 code 交換 token...")
        
        guard let clientId = AppConfig.shared.clientId, let redirectUri = AppConfig.shared.redirectUri else {
            print("[配置錯誤] 缺少clientId或redirectUri")
            DispatchQueue.main.async {
                self.errorMessage = "認證失敗：配置錯誤"
                self.isAuthenticating = false
            }
            return
        }
        
        let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        let params = [
            "code": code,
            "client_id": clientId,
            "redirect_uri": redirectUri,
            "grant_type": "authorization_code"
        ]
        request.httpBody = params.map { "\($0.key)=\($0.value)" }.joined(separator: "&").data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        
        let task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            
            if let error = error {
                print("❌ 獲取Token失敗: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self.errorMessage = "認證失敗：無法獲取Token: \(error.localizedDescription)"
                    self.isAuthenticating = false
                }
                return
            }
            
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                print("❌ Token響應解析失敗")
                DispatchQueue.main.async {
                    self.errorMessage = "認證失敗：Token響應解析失敗"
                    self.isAuthenticating = false
                }
                return
            }
            
            let idToken = json["id_token"] as? String
            let accessToken = json["access_token"] as? String
            
            guard let token = idToken else {
                print("❌ 無法從Token響應中提取ID token")
                DispatchQueue.main.async {
                    self.errorMessage = "認證失敗：無法獲取ID token"
                    self.isAuthenticating = false
                }
                return
            }
            
            // 保存tokens
            self.jwtToken = token
            UserDefaults.standard.set(token, forKey: self.jwtKey)
            
            if let accessToken = accessToken {
                print("✅ 成功提取access token: \(accessToken.prefix(15))...")
                // 可以選擇保存access token用於API調用
            }
            
            print("✅ 成功提取ID token: \(token.prefix(15))...")
            
            // 3. 完成zkLogin流程
            DispatchQueue.main.async {
                self.completeZkLogin(idToken: token)
            }
        }
        task.resume()
    }
    
    /// 从UserDefaults加载用户数据
    private func loadUserData() {
        if let salt = UserDefaults.standard.string(forKey: saltKey) {
            userSalt = salt
        }
        
        if let address = UserDefaults.standard.string(forKey: addressKey) {
            walletAddress = address
        }
        
        if let jwt = UserDefaults.standard.string(forKey: jwtKey) {
            jwtToken = jwt
        }
    }
    
    /// 生成随机盐值
    private func generateRandomSalt() -> String {
        return generateSecureRandomString(length: 32)
    }
    
    /// 生成加密安全的随机字符串
    private func generateSecureRandomString(length: Int) -> String {
        let randomData = generateSecureRandomData(length: length / 2) // 每个字节产生2个十六进制字符
        return randomData.map { String(format: "%02x", $0) }.joined()
    }
    
    /// 生成加密安全的随机数据
    private func generateSecureRandomData(length: Int) -> Data {
        var randomBytes = [UInt8](repeating: 0, count: length)
        let result = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        
        if result == errSecSuccess {
            return Data(randomBytes)
        } else {
            // 备用方法
            return Data((0..<length).map { _ in UInt8.random(in: 0...255) })
        }
    }
    
    // MARK: - ASWebAuthenticationPresentationContextProviding
    
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        return ASPresentationAnchor()
    }
}

// MARK: - 辅助结构体

struct ZkProofResponse: Codable {
    let zkProof: String
    let inputs: [String]
    // 其他字段...
}
