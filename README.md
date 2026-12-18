# LittleBigMouse 一键简体中文汉化补丁

面向官方 [LittleBigMouse](https://github.com/mgth/LittleBigMouse)（Avalonia / .NET 10）的非官方简体中文一键汉化工具，支持 **自动备份原版、一键还原、以及随上游新版本自动更新**。

> **开源合规说明**：本仓库仅包含独立编写的汉化脚本与中文词典（MIT 协议），**不分发上游程序的二进制文件**。上游项目 [mgth/LittleBigMouse](https://github.com/mgth/LittleBigMouse) 归原作者 Mathieu GRENET 所有并遵循 **GPL-3.0** 协议，详见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。

---

## 特性

- **精准无损替换**：基于 `Mono.Cecil` 按「程序集 + UI 类上下文」白名单替换界面文案，精准跳过下拉项配置 ID（如 `Strait` / `Cross` / `PerModel` / `Normal`）及内部属性名，不破坏任何配置读写与核心功能。
- **自动备份 & 一键还原**：首次运行自动备份原版 DLL 至 `backup\`，随时双击 `一键还原.bat` 即可秒级恢复官方英文版。
- **全自动同步上游**：内置 GitHub Actions 工作流（每 6 小时检测一次 `mgth/LittleBigMouse` 新版本），自动下载解包上游新版完成兼容性校验、发布最新汉化补丁包 Release，并在发现新增未翻译英文词条时自动创建 Issue 提醒补充。

---

## 使用方法

1. 从官方下载安装 [LittleBigMouse](https://github.com/mgth/LittleBigMouse/releases/latest)（默认安装在 `C:\Program Files\LittleBigMouse`）。
2. 从本仓库 **Releases** 下载最新版本的 `LittleBigMouse-zh-CN-*.zip` 并解压到任意目录（Release 包已预打包 `Mono.Cecil.dll`，支持离线运行）。
3. 双击 **`一键汉化.bat`**，在弹出的 UAC 窗口点击「是」授予管理员权限，脚本会自动停止进程 → 备份原版 → 写入汉化 → 重启 LittleBigMouse。
4. 如需恢复英文原版，双击 **`一键还原.bat`** 即可。

---

## 自定义翻译与手动发版

- 所有简体中文词条集中在 [`translations.json`](translations.json)（UTF-8 编码），修改后重新双击 `一键汉化.bat` 即可生效（自动基于 `backup\` 中的原版 DLL 重新生成，支持反复执行）。
- 当上游更新触发了「新增未翻译词条」Issue 时，将新词条补充到 `translations.json` 并推送到 `main`，然后在 GitHub 的 **Actions → Sync Upstream LittleBigMouse → Run workflow** 勾选 `force_release` 即可重新发布完整汉化包。

---

## 仓库结构

```text
LittleBigMouse-zh-CN/
├── .github/workflows/
│   └── sync-upstream.yml           # 上游自动检测、兼容性测试、发 Release & 建 Issue 工作流
├── scripts/
│   ├── patch.ps1                   # 核心 IL 白名单汉化 / 还原脚本
│   ├── check-untranslated.ps1      # 上游新增未翻译 UI 词条扫描脚本
│   └── extract-strings.ps1         # 全量 UI 词条提取辅助脚本
├── translations.json               # 简体中文词典（按 DLL + 视图类分组）
├── 一键汉化.bat                     # 双击一键汉化入口（自动 UAC 提权）
├── 一键还原.bat                     # 双击一键还原入口（自动 UAC 提权）
├── LICENSE                         # MIT 许可证
├── THIRD-PARTY-NOTICES.md          # 上游 GPL-3.0 与 Mono.Cecil MIT 声明
└── README.md
```
