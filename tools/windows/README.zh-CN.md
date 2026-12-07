# Windows 本地辅助工具

本目录保存原有本地工具的可复用源码；不包含个人配置、登录数据、浏览器 profile 或运行记录。

## 使用

需要 Windows、Steam、Idle Master Extended v1.10.0，以及系统自带的 64 位 Windows PowerShell 5.1。默认安装路径是 `%LOCALAPPDATA%\Programs\IdleMasterExtended\IdleMasterExtended.exe`。

| 入口 | 用途 |
| --- | --- |
| `Start-IdleMaster.cmd` | 检查 Steam、避免重复启动 Idle Master，等待所属辅助进程稳定运行 15 秒 |
| `Check-IdleMaster.cmd` | 只读检查进程响应、窗口及全部/所属辅助进程数量 |
| `Launch-IdleMasterLocal.cmd` | 在独立 WebView2 窗口中，由本人完成 Steam 网页登录，然后更新本地 Idle Master 登录配置 |
| `Launch-IdleMasterManual.cmd` | 备用本地遮罩输入窗口，手动选择配置和输入登录字段 |

先通过 Idle Master 自己的窗口正常退出，再使用登录工具。工具不会代填密码、验证码或 Steam Guard。首次使用前需先启动并关闭一次 Idle Master，让它生成配置。状态检查无法判断真实登录状态、剩余卡牌数或是否实际掉卡，需要查看 Idle Master 或 Steam。

## 本地会话与配置

浏览器工具只使用自己创建的 `%LOCALAPPDATA%\IdleMasterLocalLogin\BrowserProfile`；此目录会持久保存登录状态。它不读取 Chrome、Edge 或 Steam 客户端的登录数据库。网页导航限制到 Steam 官方域名；会话核验只发送到 HTTPS `steamcommunity.com`。

登录数据会按 Idle Master 原有格式写入本机 `user.config`，不要分享该文件。更新仅允许七个登录字段，保留挂卡模式和黑名单等其他设置；写入前生成 Windows 当前用户 DPAPI 加密备份，再原子替换。备份文件为 `user.config.before-login-<UTC>.dpapi`，同一 Windows 用户可用 UTF-8 entropy `IdleMasterLocalConfigBackup-v1` 还原。

启动与检查脚本不读取辅助进程参数，不修改 Steam 在线状态、代理、隐私或挂卡设置。`.cmd` 的执行策略参数只作用于其 PowerShell 子进程。

## WebView2

浏览器登录需要安装 Microsoft Edge WebView2 Runtime。`webview2/` 随附 Microsoft.Web.WebView2 SDK **1.0.4258.31** 中的 .NET Framework Core/WinForms DLL 和 x64 loader，保留 Microsoft 的 `LICENSE.txt`。它们来自该版本官方 NuGet 包；不是个人浏览器数据。

## 源码修复

封面修复已移植到 `steam-idle Source/steam-idle/FormSteamIdle.cs`。隐藏窗口初始化时会跳过图片请求，使缺图、网关错误或网络超时不会阻塞辅助程序启动。

开发分支需要 x64 Windows 和 .NET Framework 4.8。用支持 .NET Framework 4.8 的 Visual Studio MSBuild 构建 `Source/IdleMasterExtended.sln`，选择 `Release | x64`。构建会同时编译辅助程序，并把它、Steam 运行库和 `Languages/` 放到 `Source/IdleMasterExtended/bin/x64/Release/`。Windows 启动和登录工具的既有验证针对已安装的 v1.10.0。

## v1.10.0 工具验证（2026-10-18）

- 修复后的 `steam-idle` Release/x86 构建通过。本机 MSBuild 回退到工具集 4.0，提示缺少 .NET 4.0 参考程序集并使用已安装程序集；这不是干净的旧版 SDK 构建环境。
- 登录工具的 21 项合成数据断言通过，覆盖配置写入、原设置保留、加密备份还原和范围限制。
- 本目录五个 PowerShell 文件的语法检查通过；浏览器组件在 WebView2 Runtime 155.0.4283.62 下编译通过，未打开浏览器 profile。
- 本次上传没有运行真实登录、读取真实会话、修改已安装程序或进行挂卡实测。

运行合成测试：`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\windows\tests\Test-IdleMasterLocal.ps1`。测试自己在已忽略的 `tests/work/` 下生成假配置，验证域名限制、账号匹配、非登录字段保留、DPAPI 备份还原及路径范围。测试通过 `-FunctionsOnly` 加载函数，不扫描已安装程序或个人配置；DPAPI 测试需要正常的 Windows 当前用户环境。

只编译浏览器组件：`powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\tools\windows\Login-IdleMasterBrowser.ps1 -CompileOnly`。此模式不会打开浏览器 profile 或读取会话。
