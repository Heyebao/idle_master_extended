[CmdletBinding()]
param([Alias('CheckOnly')][switch]$CompileOnly, [switch]$ProbeOnly, [Alias('ReadyFile')][string]$BrowserReadyFile)
$ErrorActionPreference = 'Stop'

# Compilation needs functions only; do not inspect an installed application or config.
if ($CompileOnly) {
    . (Join-Path $PSScriptRoot 'Login-IdleMasterLocal.ps1') -FunctionsOnly
}
else {
    . (Join-Path $PSScriptRoot 'Login-IdleMasterLocal.ps1') -CheckOnly
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$dependencyDir = Join-Path $PSScriptRoot 'webview2'
$coreDll = Join-Path $dependencyDir 'Microsoft.Web.WebView2.Core.dll'
$formsDll = Join-Path $dependencyDir 'Microsoft.Web.WebView2.WinForms.dll'
foreach ($library in @($coreDll,$formsDll,(Join-Path $dependencyDir 'WebView2Loader.dll'))) {
    if (-not (Test-Path -LiteralPath $library)) { throw '微软浏览器组件不完整，请保留工具旁的 webview2 文件夹。' }
}
[void][Reflection.Assembly]::LoadFrom($coreDll)
[void][Reflection.Assembly]::LoadFrom($formsDll)
Add-Type -Path (Join-Path $PSScriptRoot 'IdleMasterBrowserLogin.cs') -ReferencedAssemblies @('System.dll','System.Core.dll','System.Drawing.dll','System.Windows.Forms.dll',$coreDll,$formsDll)
if (-not [IdleMasterLocalBrowser.NativeLoader]::Load((Join-Path $dependencyDir 'WebView2Loader.dll'))) {
    throw '微软浏览器组件无法加载。此启动器需要 64 位 Windows PowerShell。'
}
$browserVersion = [Microsoft.Web.WebView2.Core.CoreWebView2Environment]::GetAvailableBrowserVersionString()
if ($CompileOnly) {
    Write-Host ('WebView2 runtime: ' + $browserVersion)
    Write-Host 'Browser login compilation: PASS. No browser profile opened and no credentials read.'
    return
}

if ($idleLocalConfigs.Count -ne 1) {
    [void][Windows.Forms.MessageBox]::Show('需要唯一的当前版本配置。请先启动并正常关闭 Idle Master，或使用手动配置窗口选择目录。','Idle Master')
    return
}
if (@(Get-IdleLocalMain -ExePath $idleLocalExe).Count -gt 0) {
    [void][Windows.Forms.MessageBox]::Show('请先通过 Idle Master 自己的窗口正常退出，再打开本工具。','Idle Master')
    return
}
[Windows.Forms.Application]::EnableVisualStyles()
$profileFolder = Join-Path $env:LOCALAPPDATA 'IdleMasterLocalLogin\BrowserProfile'
if ($ProbeOnly) { $profileFolder = Join-Path (Split-Path -Parent $PSScriptRoot) ('work\browser-probe-' + [Guid]::NewGuid().ToString('N')) }
$browserForm = New-Object IdleMasterLocalBrowser.LoginForm($profileFolder, $BrowserReadyFile, [bool]$ProbeOnly)
$values = $null
try {
    $dialog = $browserForm.ShowDialog()
    if ($dialog -ne [Windows.Forms.DialogResult]::OK -or $null -eq $browserForm.Session) { return }
    $localSession = $browserForm.Session
    if (-not (Test-IdleLocalSession -Session $localSession.SessionId -LoginCookie $localSession.LoginCookie -Parental $localSession.Parental -SteamId $localSession.SteamId)) {
        [void][Windows.Forms.MessageBox]::Show('Steam 没有确认会话有效。原配置未修改，请重新打开本工具登录。','Idle Master')
        return
    }
    if (@(Get-IdleLocalMain -ExePath $idleLocalExe).Count -gt 0) {
        [void][Windows.Forms.MessageBox]::Show('Idle Master 已开始运行，请先正常关闭它再重新接入。原配置未修改。','Idle Master')
        return
    }
    $configPath = $idleLocalConfigs[0]
    $selectedRoot = @($idleLocalRoots | Where-Object { $configPath.StartsWith($_.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) })
    if ($selectedRoot.Count -ne 1) { throw '配置目录无法确定。' }
    $values = @{
        sessionid = $localSession.SessionId
        steamLoginSecure = $localSession.LoginCookie
        steamparental = $localSession.Parental
        myProfileURL = 'https://steamcommunity.com/profiles/' + $localSession.SteamId
        steamLogin = ''
        steamMachineAuth = ''
        steamRememberLogin = ''
    }
    [void](Write-IdleLocalConfig -ConfigPath $configPath -ExpectedRoot $selectedRoot[0] -Values $values)
    Start-Process -FilePath $idleLocalExe -WorkingDirectory (Split-Path -Parent $idleLocalExe)
    if ($BrowserReadyFile) {
        [IO.File]::WriteAllText($BrowserReadyFile, ('{"ProcessId":' + $PID + ',"Stage":"ConfigurationSavedAndIdleMasterStarted"}'), [Text.Encoding]::UTF8)
    }
}
catch {
    [void][Windows.Forms.MessageBox]::Show('自动接入未完成。请检查 Steam 社区连接、配置目录权限，并确认 Idle Master 已正常关闭。未输出会话内容。','Idle Master')
}
finally {
    if ($null -ne $values) { $values.Clear() }
    if ($null -ne $browserForm.Session) { $browserForm.Session.Clear() }
    $browserForm.Dispose()
}
