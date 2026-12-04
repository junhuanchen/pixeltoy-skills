# PixelToy Skills（中文）

[English](README.md)

用于「用 AI 设计兼容 PICO-8 的游戏」的 Agent Skills。让 Claude Code、Kilo 或任何支持
[Agent Skills](https://agentskills.io) 格式的助手，直接编写、校验、交付能在 PixelToy
掌机上运行的文本卡带游戏（`.p8`）。

本仓库是 AI 辅助游戏设计的工具集——不是产品介绍，也不是销售。游戏运行在 PixelToy 上；
PixelToy 能运行 PICO-8 的游戏，并带有少量设备专属的扩展能力，skills 把这些准确文档化，
让 AI 第一次就能产出可用的卡带。

## 仓库里的 Skills

| Skill | 给你的 AI 提供什么 |
|---|---|
| [`pixeltoy-cart`](pixeltoy-cart/) | 编写、修改、校验 `.p8` 游戏卡带（兼容 PICO-8 游戏，含 PixelToy 扩展 API）：API 说明、卡带格式、兼容性检查清单、可运行的示例游戏，以及一个用于检查 AI 生成卡带的 `validate_cart.py` 校验脚本。 |
| [`pixeltoy-media`](pixeltoy-media/) | 把真实媒体转换成掌机内容：MIDI 转可播放的音乐卡带、设备壁纸与调色板测试图、Wi-Fi 配网音频、精简 .sf2 音色库，以及通过 UDP 从电脑控制/查看设备。 |

## 安装

把 skill 文件夹复制到你的 AI 助手的 skills 目录：

- **Claude Code** — 个人级：复制 `pixeltoy-cart/` 到 `~/.claude/skills/`；项目级：复制到 `<项目>/.claude/skills/`。
- **Kilo** — 复制到 `<项目>/.kilo/skills/` 或全局 skills 目录。
- **其他支持 Agent Skills 的助手** — 放到该助手扫描 skills 的位置即可（`SKILL.md` 和内部资源的相对结构保持不变）。

无需编译：skills 就是 Markdown 加脚本。`validate_cart.py` 用系统自带的 Python 3 即可运行。

## 典型用法

> 「给我的 PixelToy 做一个贪吃蛇游戏。」

AI 会从 `pixeltoy-cart/assets/template.p8` 出发，按文档里的 API 写代码，运行
`validate_cart.py` 校验，最后交回一个 `.p8` 文件——你在掌机旁边的 PixelToy 网页工作台
上传即可运行。

> 「把这个 MIDI 变成设备能播放的东西。」

用 `pixeltoy-media/scripts/embed_midi_p8.py` 生成可播放的卡带。

## 说明

- 能运行 PICO-8 游戏的不同环境之间，时序、内存和边界情况可能不同，AI 生成的卡带必须在
  真机上实测后才能算可用。这一检查已经写进 skill 的工作流程里。
- 设备上机通过掌机旁边的 PixelToy 网页工作台完成。

## 归属声明

PixelToy 是独立设备，与 Lexaloffle Software 无关联，也未获其背书。PICO-8 由
Lexaloffle Software 出品；文中提及仅作功能兼容性说明。

联系：[@junhuanchen](https://github.com/junhuanchen)。
