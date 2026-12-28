# VivoPods v0.1（iOS）

用 Windows 编写、GitHub 云端编译、安装到 iPhone 的 vivo TWS 5 电量读取应用。
第一版只做「读取」：左耳 / 右耳 / 充电盒电量 + 充电状态 + AirPods 风格界面 + 原始帧调试台。**不碰固件升级、配对记录删除等有风险的命令。**

## 一句话结论（先说判断）

**没有 Mac、不付费，也能把 App 真正装进 iPhone。** 把两件事拆开：
**编译**交给 GitHub Actions 的免费云 Mac（产出未签名 IPA），**签名+安装**交给 Windows 上的免费侧载工具 Sideloadly + 你现有的 Apple ID。全程 ¥0，不需要买 Mac，也不需要买开发者账号。

> 顺带排除一条死路：**iOS 网页 / PWA 做不到**。Safari 至今不开放 Web Bluetooth，所有 iOS 浏览器都强制用 WebKit，网页无法直连自定义 BLE 耳机。所以必须装原生 App，但不必为此付费。

## 四问（投入产出）

| 问题 | 回答 |
|---|---|
| 这有什么帮助？ | 把「设计图」变成能装进 iPhone 的真实 App；用 IE 的瓶颈思维看，瓶颈不是写代码，而是**签名与真机验证**，这份工程把瓶颈拆开分别解决 |
| 能直接用什么？ | 完整 Swift 源码 + Xcode 工程 + 协议核心 + 单元测试 + Windows 可跑的协议校验脚本 + 自动产出未签名 IPA 的云端流水线 |
| 投入多少时间？ | Windows 本机跑通协议校验 **1 分钟**；配置 GitHub + 云端首次出 IPA **约 20 分钟**；Windows 侧载安装 **约 10 分钟** |
| 预期是什么？ | 装到 iPhone 打开即可看到电量卡片；若你的 TWS 5 固件帧格式有差异，用内置「协议日志」截图反馈即可定点修正；代价是免费签名 **7 天续签一次** |

## 签名与安装：四条路径对比

| 路径 | 成本 | 需要 Mac 吗 | 步骤 | 适合 |
|---|---|---|---|---|
| **A. GitHub Actions + Sideloadly** | **¥0** | **完全不需要** | GitHub 云端自动出未签名 IPA → Windows 装 Sideloadly + iTunes → USB 连 iPhone → 拖入 IPA → 输入免费 Apple ID → 安装 | **推荐：零成本、最简单** |
| B. GitHub Actions + AltStore / SideStore | ¥0 | 完全不需要 | 未签名 IPA → AltServer(Windows) 装 AltStore 到手机 → 手机内导入 IPA；SideStore 首次配对后可在手机端自行续签 | 不想每周插线、愿意多折腾一步 |
| B2. Codemagic 免费云 Mac + Sideloadly | ¥0 | 完全不需要 | 仓库根目录已有 `codemagic.yaml`，用 GitHub 登录 codemagic.io → 连接 `VivoPods-iOS` → 跑 `vivopods-ios` → 下载未签名 IPA → Sideloadly 签名安装 | GitHub Actions macOS Runner 排队过久时的备用通道（个人免费档每月 250 分钟 macOS M2，2026-12-16 起） |
| C. 借朋友 Mac 30 分钟 | ¥0 | 借一次 | Xcode 登录免费 Apple ID，导出 `.p12` + `.mobileprovision` → 传 GitHub Secrets → 云端出可直接安装 IPA | 有 Mac 可借时 |
| D. Apple Developer 个人账号 | $99/年（约 ¥688） | 完全不需要 | Windows 网页端生成证书 → 上传 GitHub Secrets → 云端出 IPA → TestFlight 安装，1 年有效、无 7 天限制 | 以后想长期维护/上架 |

> 免费 Apple ID 签名的限制（Apple 规定，与工具无关）：**每个 App 7 天有效**，需重新签名；**同时最多 3 个侧载 App**；iOS 16+ 需在手机「设置 → 隐私与安全性 → 开发者模式」开启并重启。Sideloadly 可开启自动刷新，电脑与 iPhone 同 Wi-Fi 时到期前自动续签，数据不丢。
> 安全建议：可以专门注册一个备用免费 Apple ID 用于侧载，与主账号隔离；IPA 只从 sideloadly.io 下载工具，只装自己编译的 IPA。

## Windows 上现在就能做的验证

```bash
# 1. 协议回归测试（真机抓包向量 + 官方 App 时间应答逐字节比对）
python tools/vivo_protocol_check.py

# 2. 校验 Xcode 工程文件语法与对象引用
python tools/check_xcodeproj.py

# 3. 如新增 Swift 文件，重新生成 Xcode 工程与共享 Scheme
python tools/generate_xcodeproj.py
```

## Windows → GitHub → iPhone 完整流程（零成本路径）

1. **准备工具**：这台 Windows 已具备 Git 2.55 / Python 3.13 / VS Code；另需安装
   [iTunes（官网网页版，非 Microsoft Store 版）](https://www.apple.com/itunes/download/) 和
   [Sideloadly](https://sideloadly.io/)（免费）。iTunes 主要提供 Apple Mobile Device USB 驱动。
2. **建仓库**：在 GitHub 新建仓库 `VivoPods-iOS`（公有仓库 macOS Runner 免费额度更宽松；私有也可，个人账号每月 2000 分钟，macOS 按 10 倍折算约 200 分钟，够用几十次），然后在本项目根目录执行：
   ```bash
   git config user.name "你的名字"
   git config user.email "你的邮箱"
   git add .
   git commit -m "VivoPods v0.1: iOS CoreBluetooth battery reader"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/VivoPods-iOS.git
   git push -u origin main
   ```
3. **云端自动出 IPA**：push 后 `.github/workflows/build-ios.yml` 在 `macos-latest` 上依次执行
   `python3 tools/vivo_protocol_check.py` → `swift test` → `xcodebuild` 模拟器编译 → `xcodebuild -sdk iphoneos CODE_SIGNING_ALLOWED=NO` 打包。
   在 Actions 运行记录里下载构件 **`VivoPods-unsigned-IPA`**（`VivoPods-unsigned.ipa`）。
   **全程不需要 Mac、不需要配置任何签名 Secrets。**
4. **Windows 侧载安装**：
   - USB 连接 iPhone，解锁并点「信任此电脑」；
   - 打开 Sideloadly，设备列表选中 iPhone，把 `VivoPods-unsigned.ipa` 拖进去；
   - 输入免费 Apple ID（建议用备用号）→ 点 Start → 若触发双重认证输入验证码；
   - 手机「设置 → 通用 → VPN 与设备管理」点信任该 Apple ID；
   - iOS 16+ 还需「设置 → 隐私与安全性 → 开发者模式」开启并重启；
   - 打开 VivoPods，允许蓝牙权限，开盖靠近 iPhone。
5. **续签**：Sideloadly 勾选自动刷新，或每 7 天连一次电脑/同 Wi-Fi 重新签名（覆盖安装，数据保留）。
   若想彻底不插电脑：改用 **SideStore**（首次配对后手机端自行续签，需 LocalDevVPN）。

### 可选：以后想签一次管一年

在仓库 Settings → Secrets and variables → Actions 添加 4 个 Secret，工作流会自动额外产出可直接安装的 `VivoPods-IPA`：
`SIGNING_CERTIFICATE_P12`（p12 文件 base64）、`SIGNING_CERTIFICATE_PASSWORD`、`MOBILE_PROVISION`（描述文件 base64）、`DEVELOPMENT_TEAM_ID`（10 位 Team ID）。

## 协议要点（已核对公开实测资料）

```
服务    00001100-D102-11E1-9B23-00025B00A5A5
写      00001101-D102-11E1-9B23-00025B00A5A5  properties = 0x04 (writeWithoutResponse)
通知    00001102-D102-11E1-9B23-00025B00A5A5  properties = 0x12 (notify)
```

iOS 通道是 **GATT 裸 content**（没有 `FF` 帧头 / version / flags / length）：

```
握手    00 0A 03 00        → 00 0A 83 00
查电量  00 1B 02 07        → 00 1B 82 07 [status][左][右][仓][充电位]
                              充电位 bit0=左 bit1=右 bit2=仓；>100（如 0xFF）= 无效
主动请求 00 1B 85 09       → 回 00 1B 05 09 [世纪][年][月][日][时][分][秒]（二进制，非 BCD）
埋点    00 1B 82 24        → payload 内嵌 JSON，"C":"85_94" 可用于交叉验证左右耳
```

关键差异（TWS 5 与老型号）：
- **TWS 5 不发 `0x0202~0x0206` 注册通知链**，直接握手 → 查电量 → 15 秒轮询 + 接收主动推送；
- 写特征 `0x04` 必须用 `.withoutResponse`，用 `.withResponse` 会报 `Writing is not permitted.`，表现为「能收不能发」；
- 已配对且正在出声的耳机通常不再广播，因此 App 启动时会先 `retrieveConnectedPeripherals(withServices:)`，并记住上次连接的设备 identifier。
- 0xFF 表示该项无效（例如耳机不在盒中时仓电量为 0xFF），UI 置灰并保留上次有效读数，不显示 0% 或 255%。

## 关于「开盖自动弹窗」（第二阶段）

iOS 允许声明 `UIBackgroundModes: bluetooth-central`，但系统仍可能暂停或终止后台应用，**普通 App 无法像 AirPods 那样在系统层弹出全局电量窗**（那需要系统级/私有接口）。v0.1 是应用内弹窗卡片；第二阶段可以评估「后台重连 + 本地通知 + 快捷指令」的组合方案，但不承诺与 AirPods 完全一致的系统弹窗。

## 目录

```
Sources/VivoPodsKit/VivoProtocol.swift      纯 Foundation 协议核心（GATT 帧、电量、缓存、时间同步、FastPair）
Tests/VivoPodsKitTests/                     Swift XCTest 单元测试
VivoPodsApp/VivoPods/                       CoreBluetooth 管理与 SwiftUI 界面
VivoPodsApp/VivoPods.xcodeproj/             可在 Xcode 直接打开的工程（含共享 Scheme）
tools/vivo_protocol_check.py                Windows 可运行的协议回归测试
tools/check_xcodeproj.py                    pbxproj 语法校验
tools/generate_xcodeproj.py                 确定性重建 Xcode 工程
.github/workflows/build-ios.yml             云端 macOS 编译 → 未签名 IPA（+ 可选签名 IPA）
```

## 真机联调时怎么反馈问题

打开 App → 右上角终端图标「协议日志」→ 让耳机开盖/连接 → 截图发回。重点看：
- 是否出现 `▶ 握手 00 0A 03 00` 与 `◀ 收到 [...]`
- 是否收到 `00 1B 82 07 ...` 帧
- 若收到帧但数值不对， payload 原文即可定位字节偏移

## 协议来源与许可

协议事实来自社区公开逆向与真机验证，本项目以 **GPL-3.0-only** 发布并致谢上游：
- [Zhaoyi-ya/TWS-Pods-PC](https://github.com/Zhaoyi-ya/TWS-Pods-PC)（`vivo/PROTOCOL.md`）
- [FxRayHughes/vivopods-mac](https://github.com/FxRayHughes/vivopods-mac)（`VivoPodsKit`，vivo TWS 5 真机验证）
- [silverpoetry/HyperEars](https://github.com/silverpoetry/HyperEars)
