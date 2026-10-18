param([Parameter(Mandatory=$true)][string]$BinaryPath, [switch]$EntryOnly)

$ErrorActionPreference = 'Stop'
$taskInstall = Join-Path $env:LOCALAPPDATA 'Programs\IdleMasterExtended'
$taskFullPath = [IO.Path]::GetFullPath($BinaryPath)
if ([IO.Path]::GetDirectoryName($taskFullPath) -ne $taskInstall -or
    [IO.Path]::GetFileName($taskFullPath) -notmatch '^(IdleMasterExtended\.exe|steam-idle\.exe(?:\.backup-\d{8}-\d{6})?)$') {
    throw 'Only the installed executables and dated helper backups can be inspected.'
}

# Metadata inspection only: never execute an entry point, instantiate a form,
# inspect settings, or query running helpers' arguments.
[AppDomain]::CurrentDomain.add_ReflectionOnlyAssemblyResolve([ResolveEventHandler]{
    param($sender, $eventArgs)
    try { return [Reflection.Assembly]::ReflectionOnlyLoad($eventArgs.Name) }
    catch {
        $taskDependency = Join-Path $taskInstall (([Reflection.AssemblyName]$eventArgs.Name).Name + '.dll')
        if (Test-Path -LiteralPath $taskDependency) {
            return [Reflection.Assembly]::ReflectionOnlyLoadFrom($taskDependency)
        }
        throw
    }
})

$taskOpcodes = @{}
foreach ($taskField in [Reflection.Emit.OpCodes].GetFields([Reflection.BindingFlags]'Public,Static')) {
    $taskOpcode = $taskField.GetValue($null)
    $taskOpcodes[([int]$taskOpcode.Value -band 65535)] = $taskOpcode
}

function Read-TaskMethodIL([Reflection.MethodBase]$Method) {
    $taskBody = $Method.GetMethodBody()
    if ($null -eq $taskBody) { return }
    $taskBytes = $taskBody.GetILAsByteArray()
    $taskCursor = 0
    while ($taskCursor -lt $taskBytes.Length) {
        $taskOffset = $taskCursor
        $taskCode = [int]$taskBytes[$taskCursor++]
        if ($taskCode -eq 254) { $taskCode = 65024 + [int]$taskBytes[$taskCursor++] }
        $taskOpcode = $taskOpcodes[$taskCode]
        if ($null -eq $taskOpcode) { throw ('Unknown opcode at {0}' -f $taskOffset) }
        $taskOperand = ''
        switch ($taskOpcode.OperandType.ToString()) {
            'InlineNone' { }
            'ShortInlineI' { $taskOperand = [int]$taskBytes[$taskCursor]; $taskCursor++ }
            'InlineI' { $taskOperand = [BitConverter]::ToInt32($taskBytes,$taskCursor); $taskCursor += 4 }
            'InlineI8' { $taskOperand = [BitConverter]::ToInt64($taskBytes,$taskCursor); $taskCursor += 8 }
            'ShortInlineR' { $taskOperand = [BitConverter]::ToSingle($taskBytes,$taskCursor); $taskCursor += 4 }
            'InlineR' { $taskOperand = [BitConverter]::ToDouble($taskBytes,$taskCursor); $taskCursor += 8 }
            'ShortInlineVar' { $taskOperand = [int]$taskBytes[$taskCursor]; $taskCursor++ }
            'InlineVar' { $taskOperand = [BitConverter]::ToUInt16($taskBytes,$taskCursor); $taskCursor += 2 }
            'ShortInlineBrTarget' {
                $taskDistance = [int]$taskBytes[$taskCursor++]
                if ($taskDistance -gt 127) { $taskDistance -= 256 }
                $taskOperand = 'IL_{0:X4}' -f ($taskCursor + $taskDistance)
            }
            'InlineBrTarget' {
                $taskDistance = [BitConverter]::ToInt32($taskBytes,$taskCursor); $taskCursor += 4
                $taskOperand = 'IL_{0:X4}' -f ($taskCursor + $taskDistance)
            }
            'InlineSwitch' {
                $taskCount = [BitConverter]::ToInt32($taskBytes,$taskCursor); $taskCursor += 4
                $taskEnd = $taskCursor + 4 * $taskCount
                $taskTargets = for ($taskIndex=0; $taskIndex -lt $taskCount; $taskIndex++) {
                    'IL_{0:X4}' -f ($taskEnd + [BitConverter]::ToInt32($taskBytes,$taskCursor + 4*$taskIndex))
                }
                $taskOperand = $taskTargets -join ', '
                $taskCursor = $taskEnd
            }
            default {
                $taskToken = [BitConverter]::ToInt32($taskBytes,$taskCursor); $taskCursor += 4
                try {
                    if ($taskOpcode.OperandType.ToString() -eq 'InlineString') {
                        $taskOperand = '"' + $Method.Module.ResolveString($taskToken) + '"'
                    } elseif ($taskOpcode.OperandType.ToString() -eq 'InlineSig') {
                        $taskOperand = 'signature 0x{0:X8}' -f $taskToken
                    } else {
                        $taskMember = $Method.Module.ResolveMember($taskToken)
                        $taskOperand = '{0}::{1}' -f $taskMember.DeclaringType.FullName, $taskMember.ToString()
                    }
                } catch { $taskOperand = 'unresolved token 0x{0:X8}' -f $taskToken }
            }
        }
        [pscustomobject]@{ Offset=$taskOffset; Text=('IL_{0:X4}: {1} {2}' -f $taskOffset,$taskOpcode.Name,$taskOperand) }
    }
}

$taskAssembly = [Reflection.Assembly]::ReflectionOnlyLoadFrom($taskFullPath)
'Binary: ' + $taskFullPath
'SHA256: ' + (Get-FileHash -LiteralPath $taskFullPath -Algorithm SHA256).Hash
'Assembly: ' + $taskAssembly.FullName
if ($EntryOnly) {
    'Entry point: ' + $taskAssembly.EntryPoint.ToString()
    Read-TaskMethodIL $taskAssembly.EntryPoint | ForEach-Object Text
    exit 0
}
$taskFlags = [Reflection.BindingFlags]'Public,NonPublic,Static,Instance,DeclaredOnly'
$taskTypes = $taskAssembly.GetTypes()
'Types: ' + (($taskTypes | ForEach-Object FullName) -join ', ')
foreach ($taskType in $taskTypes) {
    if ($taskType.FullName -notmatch 'frmMain$') { continue }
    $taskMethods = @($taskType.GetConstructors($taskFlags)) + @($taskType.GetMethods($taskFlags))
    foreach ($taskMethod in $taskMethods) {
        $taskIL = @(Read-TaskMethodIL $taskMethod)
        $taskImageIL = @($taskIL | Where-Object Text -Match 'header_292x136|steamstatic|akamai|PictureBox::(Void Load|Void set_ImageLocation|Void set_Image|Void CancelAsync)|WebRequest|HttpClient')
        $taskHelperConstructor = ([IO.Path]::GetFileName($taskFullPath) -like 'steam-idle*' -and $taskMethod.IsConstructor)
        if ($taskImageIL.Count -eq 0 -and -not $taskHelperConstructor) { continue }
        ''
        'Method: ' + $taskType.FullName + '::' + $taskMethod.ToString()
        foreach ($taskClause in $taskMethod.GetMethodBody().ExceptionHandlingClauses) {
            'Exception handler: {0} Try IL_{1:X4}..IL_{2:X4}; Handler IL_{3:X4}..IL_{4:X4}' -f $taskClause.Flags,$taskClause.TryOffset,($taskClause.TryOffset+$taskClause.TryLength),$taskClause.HandlerOffset,($taskClause.HandlerOffset+$taskClause.HandlerLength)
        }
        if ($taskHelperConstructor) {
            $taskIL | ForEach-Object Text
        } else {
            $taskSelected = @{}
            foreach ($taskHit in $taskImageIL) {
                $taskHitIndex = [Array]::IndexOf($taskIL,$taskHit)
                for ($taskIndex=[Math]::Max(0,$taskHitIndex-5); $taskIndex -le [Math]::Min($taskIL.Length-1,$taskHitIndex+6); $taskIndex++) {
                    $taskSelected[$taskIndex] = $true
                }
            }
            foreach ($taskIndex in ($taskSelected.Keys | Sort-Object)) { $taskIL[$taskIndex].Text }
        }
    }
}
