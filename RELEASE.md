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
| 额外 Capabilities | iPhone 主应用启用 **HealthKit**（含 `background-delivery`）；Watch 配套端启用 **HealthKit**（支持俯卧撑/深蹲实时心率采样） |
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

- **最新双端编译、8 项单元测试与 6 张高清模拟器截图 (`Test`)**：`https://github.com/Rookiei1/clearpulse/actions/runs/50005864799`（提交 `7f196db`，`macos-26` / Xcode 26.6，8 tests / 0 failures，6 张截图视觉验收通过）
- **正式签名、双目标 HealthKit 校验、上传、Apple 处理完成并分发至 `q情侣` 内部测试组 (`1.0.0 (1)`)**：
  - App Store Connect 目标应用：**`q情侣`**（App ID `6848529155`，iPhone `com.rookiei1.clearpulse` + Watch `com.rookiei1.clearpulse.watchkitapp`，SKU `clearpulse-ios-001`，手机与手表桌面显示名均为「清律」）
  - 发布通道：免填 Secrets 通过账号既有签名中转工作流 `Rookiei1/daily-health`（`.github/workflows/publish-clearpulse.yml`，提交 `d68560b`）拉取 `Rookiei1/clearpulse@main`，只读复用现有 Team `NGV55K28X8` 分发证书 `WUS3HDT696`（`signing-assets-v2`，绝不新建或撤销证书），自动开启双端 HealthKit capability 并签发两份 App Store Provisioning Profile
  - 签名打包与上传记录：`https://github.com/Rookiei1/daily-health/actions/runs/50035653900`（`Archive` 与导出 `ClearPulse.ipa` 均通过 `ClearPulse/ci/verify_release.py` 双目标全检，Apple 完整签收 `1.0.0 (1)`，上传 ID `e49330ee-ec0d-4950-b17d-f057deebd978`）
  - Apple 处理完成与内部测试分发核验：`https://github.com/Rookiei1/daily-health/actions/runs/50038655145`（App Store Connect API 实测确认 `upload=COMPLETE`、`errors=[]`、`processingState=VALID`、`usesNonExemptEncryption=False`、`internalBuildState=IN_BETA_TESTING`，测试账号 `3784994519@qq.com` 在内部测试组 `qjj` / `11` 状态已自动变为 `INVITED`）
  - 历史记录：同日曾先推 `1.0.0 (1029)` 至旧应用 `Dary Health`（App ID `6821903104`，运行 `50005882631`，原版已留备份 tag `backup/v0.1.0-before-clearpulse`），因旧应用历史测试状态限制提示“此 App 不可用于你的 Apple 账户”，已切换至用户新建的独立应用 `q情侣`（`6848529155`）
  - 状态说明：此为 TestFlight 内部测试版，非 App Store 正式上架；待你在真实 iPhone 17 + Apple Watch SE 2 上完成实机运动、心率、睡眠与手表导航测试。
  - 下次一键发布入口：`Rookiei1/daily-health` → `Actions → Publish ClearPulse to TestFlight (6848529155) → Run workflow`（自动拉取 `Rookiei1/clearpulse@main` 并复用现有证书与 Secrets）。
