# GLM Usage Menubar

macOS 原生菜单栏小组件：实时显示 GLM Coding Plan 剩余用量（5 小时 Token 窗口 + MCP 调用配额），默认每 60 秒自动刷新。原生 Swift/AppKit 实现，零第三方依赖，无需 Xcode 工程。

## 数据源

智谱开放的（未正式写入文档的）配额查询接口，与 cc-switch、glm-plan-usage 等社区工具使用的相同，ZCode 客户端自身也调用它：

```
GET https://open.bigmodel.cn/api/monitor/usage/quota/limit
Authorization: <你的 API Key>        # 原始 Key，不带 Bearer 前缀
Accept-Language: en-US,en
```

响应关键字段：

```json
{
  "data": {
    "level": "pro",
    "limits": [
      { "type": "TOKENS_LIMIT", "percentage": 28, "nextResetTime": 1788178199891 },  // 5 小时编码窗口（已用百分比）
      { "type": "TIME_LIMIT", "usage": 1000, "currentValue": 9, "remaining": 991,    // MCP 工具调用配额
        "nextResetTime": 1790699517998, "usageDetails": [ { "modelCode": "search-prime", "usage": 6 } ] }
    ]
  }
}
```

国际版（Z.ai）将域名换成 `https://api.z.ai` 即可。

## 构建 & 运行

```bash
./build.sh            # swiftc 编译（arm64 + x86_64 通用二进制）并打包 build/GLM Usage.app
open "build/GLM Usage.app"
```

要求 macOS 13+（登录启动用了 SMAppService）。

## 安装到其他 Mac

三种方式任选：

**方式一：一键脚本（推荐）**

```bash
curl -fsSL https://raw.githubusercontent.com/spaceoi/glm-usage-menubar/main/install.sh | bash
```

自动下载最新 Release 到 /Applications（无权限则装到 ~/Applications）、清除隔离属性并启动。

**方式二：手动下载 Release**

1. 到 [Releases](https://github.com/spaceoi/glm-usage-menubar/releases/latest) 下载 `GLM-Usage-macos.zip`
2. 解压并把 `GLM Usage.app` 拖到 /Applications
3. 应用未做 Apple 公证，首次打开被 Gatekeeper 拦截时执行：
   ```bash
   xattr -cr "/Applications/GLM Usage.app"
   ```
   然后正常打开（或者右键 → 打开）。

**方式三：源码构建**

目标机器装好 Xcode Command Line Tools（`xcode-select --install`）后克隆本仓库，`./build.sh` 即可。本机编译的二进制无 Gatekeeper 问题。

**新机器上的 Key 配置**：应用按 `GLM_API_KEY` 环境变量 → `~/.glm-usage-menubar/config.json` → `~/.zcode/cli/config.json` 的顺序找 key。没有 ZCode 的机器上，点菜单栏图标 → 编辑配置…，填入 GLM Coding Plan API Key，再点一次菜单生效。

## API Key 解析顺序

1. 环境变量 `GLM_API_KEY`
2. `~/.glm-usage-menubar/config.json` 的 `apiKey`
3. `~/.zcode/cli/config.json` 里 zai-mcp-server 的 `Z_AI_API_KEY`（本机 ZCode 配置，开箱即用）

配置文件模板（菜单里点「编辑配置…」会自动创建）：

```json
{
  "apiKey": "在这里填入你的 GLM Coding Plan API Key",
  "baseUrl": "https://open.bigmodel.cn",
  "intervalSeconds": 60,
  "panelVisible": false
}
```

其他环境变量（调试/多实例用）：`GLM_BASE_URL`、`GLM_INTERVAL`（秒）覆盖默认值；`GLM_CONFIG_DIR` 指定配置目录（默认 `~/.glm-usage-menubar`）；`GLM_SILENT=1` 静默模式，不申请也不发送任何通知。改完 config.json 后点一次菜单栏图标或按「立即刷新」即生效。

## 显示形式

- **菜单栏状态项（默认）**：`52% 2h47m`（窗口剩余百分比 + 距 5 小时窗口重置的紧凑倒计时，超过 24 小时为 `2d3h` 形式，≤20% 变橙、≤5% 变红），点击弹出详情：套餐等级、Token 窗口用量与重置倒计时、MCP 调用配额与按模型明细、立即刷新、编辑配置、登录时启动、退出。
- **桌面悬浮窗（可选）**：菜单里「显示悬浮窗」开启，或配置 `panelVisible: true`。毛玻璃胶囊样式，单击弹菜单，拖动移动（位置记忆在 `~/.glm-usage-menubar/state.json`）。

注意：若菜单栏已被其他状态项占满（尤其带刘海的机型），macOS 会把放不下的状态项藏进隐藏溢出区——此时需要精简菜单栏或使用 Bartender/Ice 等管理工具，或改用悬浮窗模式。

## 重置券（ZCode 账号登录）

菜单里的「🔑 登录 ZCode 账号」走 ZCode 的 OAuth CLI 流程（浏览器授权一次），之后可查询/使用**重置券**：

- `5 小时重置券: N 张（最早 yyyy-MM-dd HH:mm 到期）` / `周重置券: M 张`（周券会同步重置 5h 额度）
- `最近使用` 历史
- `⚡ 使用一张 5 小时重置券`：立即重置当前 5 小时窗口（弹确认框，消耗一张券）
- `♻️ 自动用券: 开/关`：自动用券功能的当前状态（见下节）

说明：

- 接口为 `GET/POST /api/v1/coding-plan/reset/(status|use)`（ZCode 后端 `zcode.z.ai`），鉴权用 OAuth 换取的双令牌（`Authorization: Bearer <zcode JWT>` + `X-Bigmodel-Authorization: Bearer <MaaS token>`），纯 API Key 不被接受
- 令牌保存在 `~/.glm-usage-menubar/credentials.json`（权限 0600），与 ZCode 自身登录互不影响；过期后菜单会提示重新登录
- 所有 API 时间默认按**系统本地时区**显示，无任何额外标注；如需固定时区（例如对齐智谱网页的北京时间），在 config.json 设 `"displayTimezone": "Asia/Shanghai"`（任意 IANA 名称，`null` 恢复默认），生效时底部信息会标注当前时区
- 默认网关 `https://zcode.z.ai`，可在 config.json 用 `zcodeApiBase` 覆盖

## 自动使用即将过期的重置券（可选）

开启后，每轮轮询若同时满足下面两条，就自动用掉这张券重置窗口，并发送系统通知 + Pushover（「GLM 已自动使用重置券」），避免马上要过期的券白白浪费：

1. 5 小时 Token 窗口剩余低于 `alertThresholdPercent`（默认 3%）
2. **最早到期的 5 小时重置券**将在 `autoResetExpiringHours`（默认 3）小时内到期

```json
{
  "autoResetEnabled": true,
  "autoResetExpiringHours": 3
}
```

默认**关闭**：自动消耗券是不可逆操作，需要显式开启。规则与防误用措施：

- **只动 5 小时重置券**，周重置券永不自动使用
- `reset/use` 接口不接收券 ID、扣哪张由服务端决定（ZCode 客户端的确认文案以最早到期的券为准），所以判定以**最早到期**的那张为准：最早的那张不在窗口内就不触发，不会误用更晚到期的券
- 「3 小时内」以接口返回的 `server_time` 为基准计算（缺失时不自动用券，不退回本机时钟），并在窗口两侧各留 60 秒余量——到期时间落在 `(now + 60s, now + 3h − 60s]` 才算即将过期。上沿余量保证不会用掉 3 小时以后才到期的券；下沿余量把马上要过期的券视为已失效：请求往返期间一旦过期，服务端会改扣下一张最早的，可能是很晚到期的券
- 每轮判定都重新拉取当前券状态，不复用上一轮轮询的缓存
- 三道防连扣：同一重置窗口只尝试一次（无论成败）；两次自动用券至少间隔 10 分钟（记入 `state.json`，重启后依然有效）；5 分钟内刚用过券（手动或其他客户端，含周券）则跳过。配额接口滞后或窗口标识抖动都不会连扣多张
- 用券成功后不再对该窗口发「额度即将耗尽」告警；没用成时告警照发并注明原因（未登录 / 没有可用的券 / 最早的券何时才到期 / 刚用过券 / 券状态查询失败）；用券请求本身失败则改发「GLM 自动用券失败」通知
- 需先登录 ZCode 账号；登录过期会清除登录态，并在告警里注明

## 额度告警（系统通知 + Pushover）

5 小时窗口剩余低于阈值时，弹一条系统通知，并可同时发送 Pushover 消息：

- `alertThresholdPercent`：阈值，默认 `3`（剩余 <3% 时告警）；**每个重置窗口只告警一次**，窗口轮换后自动重新武装
- `resetReminderMinutes`：重置前提醒，默认 `2`（距重置不足 2 分钟时再发一条系统通知 + Pushover，每窗口一次）
- `pushoverToken` / `pushoverUser` / `pushoverDevice`：Pushover 应用令牌、用户 Key、目标设备（可选）。未配置 token/user 时只弹系统通知
- 首次启动会请求系统通知权限（拒绝后系统通知不再可用，Pushover 不受影响）
- 开启自动用券后，告警会让位给自动用券：用券成功只发「已自动使用重置券」，没用成才发「额度即将耗尽」并注明原因

config.json 示例：

```json
{
  "alertThresholdPercent": 3,
  "pushoverToken": "apxxxxxxxxxxxxxxxxxxxxxxxxxx",
  "pushoverUser": "uxxxxxxxxxxxxxxxxxxxxxxxxxxxx",
  "pushoverDevice": "iphone"
}
```

## 现成的替代方案（调研结论）

| 项目 | 形态 | 说明 |
|---|---|---|
| [glm-usage-tray](https://github.com/Everglow28/glm-usage-tray) | 跨平台托盘（dmg） | Electron 风格托盘，30/60/120s 刷新 |
| [UsageBoard](https://github.com/marsmay/UsageBoard) | 原生 macOS 菜单栏 | 插件化聚合多个服务的用量 |
| [glm-quota-monitor](https://github.com/Ngaizean/glm-quota-monitor) | macOS/Windows 桌面 | 额度管理、多账号、预警 |
| [glm-plan-usage](https://github.com/jukanntenn/glm-plan-usage) | Claude Code 插件 | CLI 内查询 |
| cc-switch（≥3.16.3） | 供应商切换器 | 内置智谱用量查询模板 |

本项目的差异点：原生 Swift、无依赖、自动复用 ZCode 已配置的 Key、菜单栏+悬浮窗双形态、即将过期的重置券自动兜底。

## 文件结构

```
main.swift                      # 界面与网络：API/配置/轮询/告警/菜单栏/悬浮窗
AutoResetPolicy.swift           # 重置券状态模型 + 自动用券判定（纯逻辑，可单独测试）
Tests/AutoResetPolicyTests.swift  # 自动用券判定的单元测试（./test.sh）
build.sh                        # swiftc 双架构编译 + .app 打包（arm64 + x86_64）
release.sh                      # 打 zip 并发布 GitHub Release（./release.sh v1.0.0）
install.sh                      # 其他 Mac 一键安装最新 Release
Info.plist                      # LSUIElement=true（无 Dock 图标）
```
