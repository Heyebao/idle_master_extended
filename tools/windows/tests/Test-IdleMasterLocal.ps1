[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $taskRoot 'Login-IdleMasterLocal.ps1') -FunctionsOnly

function Assert-IdleTest {
    param([bool]$Condition, [string]$Label)
    if (-not $Condition) { throw ('FAIL: ' + $Label) }
    Write-Host ('PASS: ' + $Label)
}

$sampleId = '76561198000000000'
$sampleCookie = $sampleId + '%7C%7Cnot-a-real-cookie'
Assert-IdleTest ((Get-IdleLocalSteamId $sampleCookie) -eq $sampleId) 'Encoded cookie account ID'
Assert-IdleTest ((Get-IdleLocalSteamId ($sampleId + '||not-a-real-cookie')) -eq $sampleId) 'Decoded cookie account ID'
$rejected = $false
try { [void](Get-IdleLocalSteamId 'steamLoginSecure=not-a-real-cookie') } catch { $rejected = $true }
Assert-IdleTest $rejected 'Cookie name or incomplete row rejected'

Assert-IdleTest (Test-IdleLocalDestination ([Uri]'https://steamcommunity.com/my/badges/')) 'Official HTTPS destination allowed'
foreach ($url in @('http://steamcommunity.com/','https://steamcommunity.com.example.invalid/','https://login.steampowered.com/','https://steamcommunity.com:444/','https://someone@steamcommunity.com/')) {
    Assert-IdleTest (-not (Test-IdleLocalDestination ([Uri]$url))) 'Other host, protocol, port or embedded identity rejected'
}
$sampleHtml = '<a id="account_pulldown">Account</a><script>g_steamID = "' + $sampleId + '";</script>'
Assert-IdleTest (Test-IdleLocalPage $sampleHtml $sampleId) 'Signed-in page for the expected account accepted'
Assert-IdleTest (-not (Test-IdleLocalPage $sampleHtml '76561198000000001')) 'Wrong account rejected'
Assert-IdleTest (-not (Test-IdleLocalPage '<a>Sign in</a>' $sampleId)) 'Signed-out page rejected'

$testRoot = Join-Path $PSScriptRoot ('work/idle-login-test-' + [Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($testRoot)
$fixture = Join-Path $testRoot 'user.config'
# This fixture is created here. No installed user.config is opened by this test.
$fixtureXml = @'
<?xml version="1.0" encoding="utf-8"?>
<configuration><userSettings><IdleMasterExtended.Properties.Settings>
<setting name="sessionid" serializeAs="String"><value>synthetic-before</value></setting>
<setting name="steamLoginSecure" serializeAs="String"><value>synthetic-before</value></setting>
<setting name="steamparental" serializeAs="String"><value /></setting>
<setting name="myProfileURL" serializeAs="String"><value /></setting>
<setting name="steamLogin" serializeAs="String"><value /></setting>
<setting name="steamMachineAuth" serializeAs="String"><value /></setting>
<setting name="steamRememberLogin" serializeAs="String"><value /></setting>
<setting name="fastMode" serializeAs="String"><value>True</value></setting>
<setting name="OneThenMany" serializeAs="String"><value>False</value></setting>
<setting name="customTheme" serializeAs="String"><value>True</value></setting>
<setting name="blacklist" serializeAs="Xml"><value><ArrayOfString><string>123456</string></ArrayOfString></value></setting>
</IdleMasterExtended.Properties.Settings></userSettings></configuration>
'@
[IO.File]::WriteAllText($fixture, $fixtureXml, [Text.Encoding]::UTF8)
$before = [IO.File]::ReadAllBytes($fixture)
$newValues = @{
    sessionid = '0123456789abcdef01234567'
    steamLoginSecure = $sampleCookie
    steamparental = ''
    myProfileURL = 'https://steamcommunity.com/profiles/' + $sampleId
    steamLogin = ''
    steamMachineAuth = ''
    steamRememberLogin = ''
}
$backup = Write-IdleLocalConfig -ConfigPath $fixture -ExpectedRoot $testRoot -Values $newValues
[xml]$updated = [IO.File]::ReadAllText($fixture)
Assert-IdleTest ($updated.SelectSingleNode("//setting[@name='sessionid']/value").InnerText -eq $newValues.sessionid) 'Login values updated in synthetic config'
foreach ($expected in @(@('fastMode','True'),@('OneThenMany','False'),@('customTheme','True'))) {
    Assert-IdleTest ($updated.SelectSingleNode("//setting[@name='$($expected[0])']/value").InnerText -eq $expected[1]) 'Existing non-login setting preserved'
}
Assert-IdleTest ($updated.SelectSingleNode("//setting[@name='blacklist']/value/ArrayOfString/string").InnerText -eq '123456') 'Blacklist XML preserved'
$entropy = [Text.Encoding]::UTF8.GetBytes('IdleMasterLocalConfigBackup-v1')
$restored = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($backup), $entropy, [Security.Cryptography.DataProtectionScope]::CurrentUser)
Assert-IdleTest ([Convert]::ToBase64String($restored) -eq [Convert]::ToBase64String($before)) 'Encrypted backup restores the original bytes'

$stable = [IO.File]::ReadAllBytes($fixture)
$rejected = $false
try { [void](Write-IdleLocalConfig $fixture $testRoot @{fastMode='False'}) } catch { $rejected = $true }
Assert-IdleTest $rejected 'Non-login setting writes rejected'
Assert-IdleTest ([Convert]::ToBase64String([IO.File]::ReadAllBytes($fixture)) -eq [Convert]::ToBase64String($stable)) 'Rejected change leaves the file unchanged'
$rejected = $false
try { [void](Write-IdleLocalConfig $fixture (Join-Path $testRoot 'other') $newValues) } catch { $rejected = $true }
Assert-IdleTest $rejected 'Out-of-scope config path rejected'
Write-Host 'All tests used synthetic credentials and a workspace fixture. No real login or network request was performed.'
