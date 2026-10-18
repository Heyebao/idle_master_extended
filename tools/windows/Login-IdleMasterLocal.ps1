[CmdletBinding()]
param([switch]$CheckOnly, [switch]$BuildUiOnly, [string]$ReadyFile, [switch]$FunctionsOnly)

$ErrorActionPreference = 'Stop'
$idleLocalExe = Join-Path $env:LOCALAPPDATA 'Programs\IdleMasterExtended\IdleMasterExtended.exe'
$idleLocalRoots = @((Join-Path $env:LOCALAPPDATA 'IdleMasterExtended'), (Join-Path $env:LOCALAPPDATA 'IdleMaster'))

function Get-IdleLocalConfigs {
    param([string]$ExePath, [string[]]$Roots)
    if (-not (Test-Path -LiteralPath $ExePath -PathType Leaf)) { return }
    $version = [System.Reflection.AssemblyName]::GetAssemblyName($ExePath).Version.ToString()
    foreach ($root in $Roots) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        foreach ($directory in @(Get-ChildItem -LiteralPath $root -Directory -Filter 'IdleMasterExtended.exe_*')) {
            $candidate = Join-Path $directory.FullName ($version + '\user.config')
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { $candidate }
        }
    }
}

function Get-IdleLocalMain {
    param([string]$ExePath)
    foreach ($process in @(Get-Process -Name 'IdleMasterExtended' -ErrorAction SilentlyContinue)) {
        try {
            if ([string]::Equals($process.Path, $ExePath, [StringComparison]::OrdinalIgnoreCase)) { $process }
        }
        catch { }
    }
}

function Get-IdleLocalSteamId {
    param([string]$LoginCookie)
    # Extract only the public account ID. Keep the original cookie encoding.
    $match = [regex]::Match($LoginCookie.Trim(), '^(\d{17})(?:%7[cC]%7[cC]|\|\|).+$')
    if (-not $match.Success -or $LoginCookie -match '[\s;\r\n]') {
        throw 'steamLoginSecure 格式不完整。请复制该 Cookie 的 Value，不要复制整行或名称。'
    }
    return $match.Groups[1].Value
}

function Test-IdleLocalPage {
    param([string]$Html, [string]$SteamId)
    $accountMenu = $Html -match 'id\s*=\s*["'']account_pulldown["'']'
    $ownAccount = $Html -match ('g_steamID\s*=\s*["'']' + [regex]::Escape($SteamId) + '["'']')
    return ($accountMenu -and $ownAccount)
}

function Test-IdleLocalDestination {
    param([Uri]$Address)
    return ($Address.Scheme -eq 'https' -and $Address.DnsSafeHost -eq 'steamcommunity.com' -and $Address.IsDefaultPort -and -not $Address.UserInfo)
}

function Test-IdleLocalSession {
    param([string]$Session, [string]$LoginCookie, [string]$Parental, [string]$SteamId)
    if ($Session -notmatch '^[A-Za-z0-9]{8,128}$') { throw 'sessionid 格式不完整。请复制该 Cookie 的 Value。' }
    if ($Parental -match '[\s;\r\n]') { throw '可选 Cookie 的格式不正确。' }

    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $cookies = New-Object Net.CookieContainer
    $cookies.Add((New-Object Net.Cookie('sessionid', $Session, '/', 'steamcommunity.com')))
    $cookies.Add((New-Object Net.Cookie('steamLoginSecure', $LoginCookie, '/', 'steamcommunity.com')))
    if ($Parental) { $cookies.Add((New-Object Net.Cookie('steamparental', $Parental, '/', 'steamcommunity.com'))) }
    $address = [Uri]'https://steamcommunity.com/my/badges/?l=english'
    $deadline = [DateTime]::UtcNow.AddSeconds(30)

    for ($redirect = 0; $redirect -lt 6; $redirect++) {
        if (-not (Test-IdleLocalDestination -Address $address) -or [DateTime]::UtcNow -ge $deadline) { return $false }
        $request = [Net.HttpWebRequest]::Create($address)
        $request.CookieContainer = $cookies
        $request.AllowAutoRedirect = $false
        $request.Timeout = [int][Math]::Max(1000, [Math]::Min(15000, ($deadline - [DateTime]::UtcNow).TotalMilliseconds))
        $request.ReadWriteTimeout = $request.Timeout
        $request.UserAgent = 'IdleMasterExtended-LocalLogin/1.0'
        $response = $null
        try {
            $response = $request.GetResponse()
            $status = [int]$response.StatusCode
            if ($status -in @(301,302,303,307,308)) {
                $next = $response.Headers['Location']
                if (-not $next) { return $false }
                $address = New-Object Uri($address, $next)
                continue
            }
            if ($status -ne 200) { return $false }
            $reader = New-Object IO.StreamReader($response.GetResponseStream(), [Text.Encoding]::UTF8)
            try { $html = $reader.ReadToEnd() } finally { $reader.Dispose() }
            return (Test-IdleLocalPage -Html $html -SteamId $SteamId)
        }
        catch { throw '无法完成 Steam 验证。请检查 Steam 社区是否能正常打开，再重试。' }
        finally { if ($null -ne $response) { $response.Close() } }
    }
    return $false
}

function Write-IdleLocalConfig {
    param([string]$ConfigPath, [string]$ExpectedRoot, [hashtable]$Values)
    $fullPath = [IO.Path]::GetFullPath($ConfigPath)
    $rootPrefix = [IO.Path]::GetFullPath($ExpectedRoot).TrimEnd('\') + '\'
    if (-not $fullPath.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetFileName($fullPath) -ne 'user.config') {
        throw '配置文件不在指定的 Idle Master 配置目录内。'
    }
    $allowed = @('sessionid','steamLoginSecure','steamparental','myProfileURL','steamLogin','steamMachineAuth','steamRememberLogin')
    foreach ($key in $Values.Keys) {
        if ($key -notin $allowed) { throw '拒绝修改非登录设置。' }
    }

    $original = [IO.File]::ReadAllBytes($fullPath)
    $readerSettings = New-Object Xml.XmlReaderSettings
    $readerSettings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $readerSettings.XmlResolver = $null
    $inputStream = New-Object IO.MemoryStream(,$original)
    $reader = [Xml.XmlReader]::Create($inputStream, $readerSettings)
    $document = New-Object Xml.XmlDocument
    $document.PreserveWhitespace = $true
    $document.XmlResolver = $null
    try { $document.Load($reader) } finally { $reader.Dispose(); $inputStream.Dispose() }
    $section = $document.SelectSingleNode('/configuration/userSettings/IdleMasterExtended.Properties.Settings')
    if ($null -eq $section) { throw '未找到 Idle Master 的配置节，原文件没有被修改。' }

    foreach ($key in $Values.Keys) {
        $nodes = @($section.SelectNodes("setting[@name='$key']"))
        if ($nodes.Count -gt 1) { throw '配置含重复的登录字段，原文件没有被修改。' }
        if ($nodes.Count -eq 1) { $node = $nodes[0] }
        else {
            $node = $document.CreateElement('setting')
            $node.SetAttribute('name', $key)
            $node.SetAttribute('serializeAs', 'String')
            [void]$section.AppendChild($node)
        }
        $valueNode = $node.SelectSingleNode('value')
        if ($null -eq $valueNode) {
            $valueNode = $document.CreateElement('value')
            [void]$node.AppendChild($valueNode)
        }
        $valueNode.InnerText = [string]$Values[$key]
    }

    Add-Type -AssemblyName System.Security
    $entropy = [Text.Encoding]::UTF8.GetBytes('IdleMasterLocalConfigBackup-v1')
    $protectedBackup = [Security.Cryptography.ProtectedData]::Protect($original, $entropy, [Security.Cryptography.DataProtectionScope]::CurrentUser)
    $backupPath = $fullPath + '.before-login-' + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffffff') + '.dpapi'
    $tempPath = Join-Path ([IO.Path]::GetDirectoryName($fullPath)) ('idle-login-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllBytes($backupPath, $protectedBackup)
        $document.Save($tempPath)
        [IO.File]::Replace($tempPath, $fullPath, [NullString]::Value)
    }
    finally {
        if ([IO.File]::Exists($tempPath)) { [IO.File]::Delete($tempPath) }
    }
    # Return the encrypted backup's path, never settings or cookie values.
    return $backupPath
}

if ($FunctionsOnly) { return }
$idleLocalConfigs = @(Get-IdleLocalConfigs -ExePath $idleLocalExe -Roots $idleLocalRoots)
if ($CheckOnly) {
    Write-Host ('Installed executable: ' + (Test-Path -LiteralPath $idleLocalExe))
    Write-Host ('Matching configuration files: ' + $idleLocalConfigs.Count)
    Write-Host ('Idle Master processes: ' + @(Get-IdleLocalMain -ExePath $idleLocalExe).Count)
    Write-Host ('Steam processes: ' + @(Get-Process -Name 'steam' -ErrorAction SilentlyContinue).Count)
    Write-Host 'Check only: no credentials read, no network requests, no configuration writes.'
    return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$form = New-Object Windows.Forms.Form
$form.Text = 'Idle Master 本地登录'
$form.ClientSize = New-Object Drawing.Size(740, 465)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.Font = New-Object Drawing.Font('Microsoft YaHei UI', 9)

$intro = New-Object Windows.Forms.Label
$intro.SetBounds(18,15,704,62)
$intro.Text = "先在浏览器登录 steamcommunity.com，再复制该网站的 Cookie Value。`r`n填写下面的本地窗口后，点击 验证并保存。已有挂卡设置将保留。`r`n如果 Idle Master 正在运行，请先通过它的窗口正常退出。"
$form.Controls.Add($intro)

$openSteam = New-Object Windows.Forms.Button
$openSteam.Text = '打开 Steam 社区'
$openSteam.SetBounds(18,83,170,31)
$openSteam.Add_Click({ [void][Diagnostics.Process]::Start('https://steamcommunity.com/') })
$form.Controls.Add($openSteam)
$guide = New-Object Windows.Forms.Label
$guide.Text = '浏览器 F12 → Application / Storage → Cookies → steamcommunity.com'
$guide.SetBounds(199,90,522,24)
$form.Controls.Add($guide)

$fields = @{}
$fieldNames = @('sessionid','steamLoginSecure','steamparental（可选）')
for ($index = 0; $index -lt $fieldNames.Count; $index++) {
    $label = New-Object Windows.Forms.Label
    $label.Text = $fieldNames[$index]
    $label.SetBounds(18,(131 + $index * 44),190,26)
    $form.Controls.Add($label)
    $box = New-Object Windows.Forms.TextBox
    $box.SetBounds(213,(127 + $index * 44),507,28)
    $box.UseSystemPasswordChar = $true
    $box.MaxLength = 16384
    $form.Controls.Add($box)
    $fields[$index] = $box
}

$configLabel = New-Object Windows.Forms.Label
$configLabel.Text = 'Idle Master 配置'
$configLabel.SetBounds(18,270,190,25)
$form.Controls.Add($configLabel)
$configChoice = New-Object Windows.Forms.ComboBox
$configChoice.SetBounds(213,265,507,28)
$configChoice.DropDownStyle = 'DropDownList'
foreach ($candidate in $idleLocalConfigs) { [void]$configChoice.Items.Add($candidate) }
if ($idleLocalConfigs.Count -eq 1) { $configChoice.SelectedIndex = 0 }
$form.Controls.Add($configChoice)

$launchAfter = New-Object Windows.Forms.CheckBox
$launchAfter.Text = '保存成功后启动 Idle Master'
$launchAfter.Checked = $true
$launchAfter.SetBounds(213,304,330,28)
$form.Controls.Add($launchAfter)

$saveButton = New-Object Windows.Forms.Button
$saveButton.Text = '验证并保存'
$saveButton.SetBounds(213,341,170,36)
$form.Controls.Add($saveButton)
$cancelButton = New-Object Windows.Forms.Button
$cancelButton.Text = '关闭'
$cancelButton.SetBounds(400,341,110,36)
$cancelButton.Add_Click({ $form.Close() })
$form.Controls.Add($cancelButton)
$statusLabel = New-Object Windows.Forms.Label
$statusLabel.SetBounds(18,393,704,55)
$statusLabel.Text = '登录信息仅由本机程序处理；保存位置是 Idle Master 自己的配置文件。'
$form.Controls.Add($statusLabel)

if (-not (Test-Path -LiteralPath $idleLocalExe)) {
    $statusLabel.Text = '未找到 Idle Master 安装。请先安装程序。'
    $saveButton.Enabled = $false
}
elseif ($idleLocalConfigs.Count -eq 0) {
    $statusLabel.Text = '尚无此版本的配置。请启动并正常关闭 Idle Master，然后重新打开本窗口。'
    $saveButton.Enabled = $false
}
elseif ($idleLocalConfigs.Count -gt 1) {
    $statusLabel.Text = '找到多个配置目录，请选择本次安装对应的配置。'
}

$saveButton.Add_Click({
    $values = $null
    $saved = $false
    $saveButton.Enabled = $false
    $cancelButton.Enabled = $false
    try {
        if ($null -eq $configChoice.SelectedItem) { throw '请先选择 Idle Master 配置。' }
        if (@(Get-IdleLocalMain -ExePath $idleLocalExe).Count -gt 0) { throw '请先正常关闭 Idle Master，再点击验证并保存。' }
        $session = $fields[0].Text.Trim()
        $loginCookie = $fields[1].Text.Trim()
        $parental = $fields[2].Text.Trim()
        $steamId = Get-IdleLocalSteamId -LoginCookie $loginCookie
        $statusLabel.Text = '正在向 Steam 社区验证，请稍候……'
        $statusLabel.Refresh()
        if (-not (Test-IdleLocalSession -Session $session -LoginCookie $loginCookie -Parental $parental -SteamId $steamId)) {
            throw 'Steam 未确认当前会话。请在 Steam 社区重新登录，再复制新的 Cookie Value。原配置没有被修改。'
        }
        if (@(Get-IdleLocalMain -ExePath $idleLocalExe).Count -gt 0) { throw 'Idle Master 已开始运行。请先正常关闭它，再保存。' }
        $configPath = [string]$configChoice.SelectedItem
        $selectedRoot = @($idleLocalRoots | Where-Object { $configPath.StartsWith($_.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) })
        if ($selectedRoot.Count -ne 1) { throw '配置目录无法确定，未保存。' }
        $values = @{
            sessionid = $session
            steamLoginSecure = $loginCookie
            steamparental = $parental
            myProfileURL = 'https://steamcommunity.com/profiles/' + $steamId
            steamLogin = ''
            steamMachineAuth = ''
            steamRememberLogin = ''
        }
        [void](Write-IdleLocalConfig -ConfigPath $configPath -ExpectedRoot $selectedRoot[0] -Values $values)
        $saved = $true
        foreach ($box in $fields.Values) { $box.Clear() }
        $statusLabel.Text = 'Steam 已确认登录，配置已保存；原配置已在同目录加密备份。'
        if ($launchAfter.Checked) {
            try {
                Start-Process -FilePath $idleLocalExe -WorkingDirectory (Split-Path -Parent $idleLocalExe)
                $statusLabel.Text += "`r`nIdle Master 已启动，正在等待它读取徽章并开始挂卡。"
            }
            catch { $statusLabel.Text += "`r`n启动失败，请手动打开 Idle Master。登录配置已保存。" }
        }
    }
    catch {
        # Display only fixed messages. Never print an exception containing a cookie or response.
        if ($_.Exception.Message -match '^(steamLoginSecure|sessionid|可选 Cookie|无法完成 Steam|请先|Steam 未确认|Idle Master 已开始|配置目录无法确定|未找到 Idle Master|配置含重复)') {
            $statusLabel.Text = $_.Exception.Message
        }
        else { $statusLabel.Text = '验证或保存失败，请检查网络、配置目录及文件权限。未输出登录信息。' }
    }
    finally {
        $session = $null
        $loginCookie = $null
        $parental = $null
        if ($null -ne $values) { $values.Clear() }
        $saveButton.Enabled = -not $saved
        $cancelButton.Enabled = $true
    }
})

$form.Add_FormClosed({ foreach ($box in $fields.Values) { $box.Clear() } })
$form.Add_Shown({
    if ($ReadyFile) {
        $readyState = [pscustomobject]@{
            ProcessId = $PID
            WindowVisible = $form.Visible
            HandleCreated = $form.IsHandleCreated
            State = 'ReadyForLocalInput'
        }
        try { [IO.File]::WriteAllText($ReadyFile, ($readyState | ConvertTo-Json), [Text.Encoding]::UTF8) }
        catch { }
    }
})
if ($BuildUiOnly) {
    Write-Host ('UI build: PASS; masked fields: ' + @($fields.Values | Where-Object { $_.UseSystemPasswordChar }).Count)
    $form.Dispose()
    return
}
[void]$form.ShowDialog()
$form.Dispose()
