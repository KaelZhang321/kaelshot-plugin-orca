# kaelshot-plugin-orca

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![kaelShot Plugin v1](https://img.shields.io/badge/kaelShot%20Plugin-v1-orange.svg)](https://github.com/KaelZhang321/kaelShot)
[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black.svg)](#requirements)

**Official open-source [kaelShot](https://github.com/KaelZhang321/kaelShot) plugin for sending screenshots directly into [Orca](https://github.com/KaelZhang321/kaelShot).**

将 **kaelShot** 截图一键（或截图后自动）发送到 **Orca** 的 AI Agent 对话、Orca Bot 附件邮箱或当前工作区标签页。

---

## Features / 功能特性

- **Send to Agent Chat（发送给 Agent 对话）**：通过 `orca agent launch` 直接将截图路径和自定义提示词发往当前活跃工作区的 Claude / Codex / Antigravity 会话。
- **Send to Orca Bot（带图片附件发给 Bot）**：通过 `orca orchestration send --to bot:<name> --file <imagePath>` 将真实 PNG 图片文件作为附件发送给指定 Orca Bot（支持跨机配对环境）。
- **Open as Tab in Workspace（在工作区标签页打开）**：通过 `orca file open` 直接在当前 Orca 工作区打开截图预览。
- **Zero GUI Simulation**：完全基于官方 `orca` CLI，不依赖辅助功能按键模拟，稳定可靠且返回结构化 JSON 回执。

---

## Requirements / 环境要求

- macOS 15.0+
- [kaelShot](https://github.com/KaelZhang321/kaelShot)（支持 Plugin v1 规范）
- 已安装 **Orca.app**（内置 `/Applications/Orca.app/Contents/Resources/bin/orca`）

---

## Installation / 安装方式

### 方式一：在 kaelShot 设置页一键安装（推荐）

1. 打开 **kaelShot → 设置 → 插件（Plugins）**；
2. 点击 **从 GitHub 安装**（或直接点「一键安装 Send to Orca」）；
3. 输入仓库地址：`https://github.com/KaelZhang321/kaelshot-plugin-orca`。

### 方式二：命令行安装

```bash
git clone https://github.com/KaelZhang321/kaelshot-plugin-orca.git
cd kaelshot-plugin-orca
./install.sh
```

脚本会自动将插件安装至：
```text
~/Library/Application Support/com.kaelzhang.kaelshot/plugins/com.kaelzhang.kaelshot.plugin.orca/
```

---

## Configuration / 配置项说明

在 **kaelShot → 设置 → 插件 → Send to Orca** 中可视化配置：

| Key | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `mode` | `select` | `agentLaunch` | 发送模式：`agentLaunch`（发给 Agent 对话）、`botMail`（带附件发给 Bot）、`fileOpen`（工作区打开标签页） |
| `worktree` | `string` | `active` | 目标工作区选择器，如 `active`、`branch:main`、`path:/...` |
| `agent` | `select` | `claude` | `agentLaunch` 模式下的 Agent ID（`claude` / `codex` / `antigravity`） |
| `botName` | `string` | `""` | `botMail` 模式下的目标 Bot 名称 |
| `promptTemplate` | `string` | `Please inspect this screenshot: {{imagePath}}` | 支持占位符 `{{imagePath}}`、`{{appName}}`、`{{windowTitle}}`、`{{width}}`、`{{height}}` |
| `focusOrca` | `bool` | `true` | 发送后是否将 Orca 窗口置前 |
| `orcaBinary` | `string` | `""` | 可选自定义 `orca` CLI 路径；留空自动探测 |

---

## Development & Testing / 本地测试

本仓库包含完整的自动化测试（使用 Mock `orca` CLI 验证 `manifest.json` 与全部 3 种发送模式）：

```bash
chmod +x run.sh install.sh tests/test_plugin.sh
./tests/test_plugin.sh
```

---

## License

Released under the [MIT License](LICENSE).
