# Idle Master Extended — Heyebao 本地修复版

基于上游 **v1.10.0**（提交 `0d2800e9955d99ba6fd0a8ac56d8ea12cc5859bc`）。

- 修复隐藏的 `steam-idle` 辅助窗口同步下载游戏封面的问题，使挂卡启动不依赖装饰图片的 CDN 请求。
- 保存 Windows 安全启动、状态检查、独立本地登录辅助工具及合成数据测试。
- [中文使用、隐私和验证说明](tools/windows/README.zh-CN.md)

此分支保存已在本地做过的修改，不代表上游最新版本。完整上游源码、历史和许可证保留在仓库中。

---

[![Build status](https://ci.appveyor.com/api/projects/status/96wf12emnlbmo4sj?svg=true)](https://ci.appveyor.com/project/JonasNilson/idle-master-extended)
![Github All Releases](https://img.shields.io/github/downloads/JonasNilson/idle_master_extended/total.svg)

# 🚀 Idle Master Extended

Get your [Steam Trading Cards](https://steamcommunity.com/tradingcards/) the quickest possible way.


## ❓ But what is Idle Master Extended?

🔧 This is a fork of the **discontinued** [Idle Master](https://github.com/jshackles/idle_master) project by [jshackles](https://github.com/jshackles) (also known for [Enhanced Steam](https://github.com/jshackles/Enhanced_Steam)):

> This program will determine which of your Steam games still have Steam Trading Card drops remaining, and will go through each application to simulate you being “in-game” so that cards will drop. It will check periodically to see if the game you’re idling has card drops remaining. When only one drop remains, it will start checking more frequently. When the game you’re idling has no more cards, it’ll move on to the next game. When no more cards are available, the program will terminate. 
> 
> This application requires Steam to be open and for you to be logged in.  This program is now being developed exclusively for Microsoft Windows. Non-Windows versions are available in the [Python repository](https://github.com/jshackles/idle_master_py) but may be deprecated or feature incomplete.
> 
> Source: [`jshackles/idle_master`](https://github.com/jshackles/idle_master) 


## 🔽 Download

- https://github.com/JonasNilson/idle_master_extended/releases


## 💭 [Idle Master Extended Wiki](https://github.com/JonasNilson/idle_master_extended/wiki)

- 🧰 [Get started](https://github.com/JonasNilson/idle_master_extended/wiki/Get-started)
- ✨ [Features](https://github.com/JonasNilson/idle_master_extended/wiki/Features)
- 🔄 [FAQ](https://github.com/JonasNilson/idle_master_extended/wiki/FAQ)
- 🔨 [Troubleshooting](https://github.com/JonasNilson/idle_master_extended/wiki/Troubleshooting-and-common-solutions)
- 🎨 [Contribute](https://github.com/JonasNilson/idle_master_extended/wiki/Contribute)
- 🎁 [Donate](https://github.com/JonasNilson/idle_master_extended/wiki/Donate)


## Credits

Idle Master was created by [jshackles](https://github.com/jshackles), based on the original code created by Stumpokapow.

Idle Master was written in `C#` using `Steamworks.NET` and [`CSteamworks`](https://github.com/rlabrecque/CSteamworks), and using open source icons from [Open Iconic](https://github.com/iconic/open-iconic).
