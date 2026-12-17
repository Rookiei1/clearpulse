# 清律 ClearPulse — TestFlight 发布说明

公开源码仓库：`https://github.com/Rookiei1/clearpulse`，默认分支 `main`。

| 项目 | 值 |
| --- | --- |
| 应用名称 | 清律 ClearPulse（若重名可用 `清律 - 极简运动与睡眠`） |
| 桌面显示名 (`CFBundleDisplayName`) | 清律 |
| 平台 | iOS（iPhone）+ 配套 watchOS（Apple Watch SE 2 / watchOS 10+） |
| 主要语言 | 简体中文（`zh-Hans`） |
| iPhone 主应用 Bundle ID | `com.rookiei1.clearpulse` |
| Apple Watch 配套 Bundle ID | `com.rookiei1.clearpulse.watchkitapp` |
| SKU | `clearpulse-ios-001` |
| Team ID | `NGV55K28X8` |
| 复用分发证书 ID | `WUS3HDT696`（`Rookiei1/nofap-signing` 分支 `signing-assets-v2`，只读复用，绝不新建或撤销证书） |
| 主发布 Scheme | `ClearPulse`（自动内嵌 `ClearPulseWatch.app` 到 `Watch/`） |
| 营销版本 (`MARKETING_VERSION`) | `1.0.0` |
| 签名目标 | `ClearPulse.app` + 内嵌 `ClearPulse.app/Watch/ClearPulseWatch.app`（`ClearPulseTests` 不签名上传） |
| 额外 Capabilities | iPhone 主应用启用 **HealthKit**（含 `background-delivery`）；Watch 配套端使用基础能力 |
| 加密合规 | 不使用自有非豁免加密，`ITSAppUsesNonExemptEncryption` 为 `false` |
| 最低系统 | iOS 17.0 / watchOS 10.0 |
| CI 运行环境 | GitHub Actions `macos-26`（Xcode 26.6，Ruby 3.3，fastlane 2.241.0） |

## 工作流入口

1. **双端编译、单元测试与模拟器截图 (`Actions → Test`)**
   - 推送 `main` 或手动触发时运行：敏感文件拦截 → 发布脚本单测 → `xcodegen generate` → 编译 `ClearPulseWatch`（watchOS Simulator）→ 运行 `ClearPulseTests`（iOS Simulator）→ 抓取 5 张高清页面截图上传为 Artifact。
2. **TestFlight 诊断、初始化与发布 (`Actions → TestFlight`)**
   - 仅限仓库所有者在 `main` 分支手动触发：
   - `diagnose`：只读检查两个 Developer App ID、HealthKit capability、App Store Connect 应用记录以及私有签名库证书 `WUS3HDT696`。
   - `bootstrap`：复用 `WUS3HDT696`，通过 API 自动检查/创建两个 App ID、开启 `com.rookiei1.clearpulse` 的 HealthKit capability，并生成 iPhone 与 Watch 两份 App Store Provisioning Profile。
   - `release`：先跑 Watch 编译与 iPhone 单元测试，再只读安装证书与两份 Profile，手动签名归档并导出 IPA，执行 `ci/verify_release.py` 双目标全检，最后上传至 TestFlight 并等待 Apple 处理完成。

## 仓库 Secrets 映射

公开仓库不包含任何私钥、证书或 `.mobileprovision`。需在 `https://github.com/Rookiei1/clearpulse/settings/secrets/actions` 配置与 `FoodLog` / `YKDrop` / `NoFap` 同名同值的 7 个 Repository Secrets：

| Secret 名称 | 用途 |
| --- | --- |
| `ASC_KEY_ID` | App Store Connect API Key ID |
| `ASC_ISSUER_ID` | App Store Connect API Issuer ID |
| `ASC_PRIVATE_KEY` | `.p8` API 私钥完整内容 |
| `MATCH_PASSWORD_NEXT` | 私有签名仓库 `signing-assets-v2` 解密口令（工作流内映射为 `MATCH_PASSWORD`） |
| `SIGNING_CERTIFICATE_ID` | 复用的现有 Apple Distribution 证书 ID（`WUS3HDT696`） |
| `SIGNING_STORE_URL` | 私有签名仓库 SSH 地址（`git@github.com:Rookiei1/nofap-signing.git`） |
| `SIGNING_DEPLOY_KEY` | 私有签名仓库只读 SSH Deploy Key 私钥 |

## 已验证运行记录（2026-12-17）

- **初版双端编译、单元测试与模拟器截图 (`Test`)**：`https://github.com/Rookiei1/clearpulse/actions/runs/49918866543`（提交 `7bfd23e`，`macos-26` / Xcode 26.6，7 项单元测试 0 失败，5 张截图通过验收）
- **TestFlight 正式签名、双目标 HealthKit 校验、上传与 Apple 处理完成 (`1.0.0 (1029)`)**：
  - 发布通道：复用账号既有已配齐 Secrets 与 App Store Connect 应用记录 `6821903104`（`Rookiei1/daily-health` 分支 `main`，提交 `432600b`，旧版已保留备份 tag `backup/v0.1.0-before-clearpulse`；未新建或撤销共享证书 `WUS3HDT696`，只读复用 `signing-assets-v2`）
  - 签名目标：`com.rookiei1.dailyhealth`（iPhone，HealthKit + background-delivery）+ `com.rookiei1.dailyhealth.watchkitapp`（Apple Watch SE 2，已自动开启 HealthKit 能力以支持俯卧撑/深蹲实时心率采样），桌面显示名均为「清律」
  - 成功运行记录：`https://github.com/Rookiei1/daily-health/actions/runs/50005882631`（耗时 5m59s；双目标 Profile、Archive 与导出 IPA 均通过 `verify_app_tree.py` / `verify_signing.py` 校验；Apple 已完成 `1.0.0 - 1029` 构建处理）
  - 状态说明：此为 TestFlight 内部测试版，非 App Store 正式上架；待你在真实 iPhone 17 + Apple Watch SE 2 上完成实机运动、心率与导航同步测试。
  - 下次发布入口：`Rookiei1/daily-health` → `Actions → Daily Health - signed archive and TestFlight → Run workflow`（保留 Secrets：`APPLE_TEAM_ID`、`APP_STORE_CONNECT_KEY_ID`、`APP_STORE_CONNECT_ISSUER_ID`、`APP_STORE_CONNECT_PRIVATE_KEY`、`MATCH_PASSWORD_NEXT`、`P12_PASSWORD`、`SIGNING_STORE_PASSWORD` 与签名分支 `signing-assets-v2`）。
