param(
    [ValidateSet("Apply", "Restore", "DryRun")]
    [string]$Mode = "Apply",
    [string]$LbmDir = "C:\Program Files\LittleBigMouse",
    [string]$OutputDir = "",
    [switch]$NoRestart
)

$ErrorActionPreference = "Stop"
$projRoot = Split-Path $PSScriptRoot -Parent
$cecilPath = Join-Path $projRoot "lib\Mono.Cecil.dll"
$dictPath = Join-Path $projRoot "translations.json"
$backupDir = Join-Path $projRoot "backup"

if (-not (Test-Path $LbmDir)) {
    throw "未找到 LittleBigMouse 安装目录：$LbmDir"
}

$jsonRaw = Get-Content $dictPath -Raw -Encoding UTF8
$jsonDoc = [System.Text.Json.JsonDocument]::Parse($jsonRaw)
$assembliesElem = $jsonDoc.RootElement.GetProperty("assemblies")
$targetDlls = @($assembliesElem.EnumerateObject() | ForEach-Object { $_.Name })

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = [Security.Principal.WindowsPrincipal]::new($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Stop-LittleBigMouse {
    $procs = Get-Process -Name "LittleBigMouse.Ui.Avalonia", "LittleBigMouse.Hook" -ErrorAction SilentlyContinue
    if ($procs) {
        Write-Host "正在停止运行中的 LittleBigMouse 进程..." -ForegroundColor Yellow
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 800
    }
}

function Start-LittleBigMouse {
    $exe = Join-Path $LbmDir "LittleBigMouse.Ui.Avalonia.exe"
    if (Test-Path $exe) {
        Write-Host "正在重新启动 LittleBigMouse..." -ForegroundColor Cyan
        Start-Process -FilePath $exe -WorkingDirectory $LbmDir
    }
}

if ($Mode -eq "Restore") {
    if (-not (Test-IsAdmin) -and -not $OutputDir) {
        throw "还原需要管理员权限，请右键以管理员身份运行或直接双击「一键还原.bat」。"
    }
    if (-not (Test-Path $backupDir)) {
        throw "未找到备份目录：$backupDir，无法还原。"
    }
    Stop-LittleBigMouse
    $restored = 0
    foreach ($dll in $targetDlls) {
        $bak = Join-Path $backupDir $dll
        $dst = Join-Path $LbmDir $dll
        if (Test-Path $bak) {
            Copy-Item -Path $bak -Destination $dst -Force
            Write-Host "  [已还原] $dll" -ForegroundColor Green
            $restored++
        }
    }
    Write-Host "`n还原完成，共恢复 $restored 个文件。" -ForegroundColor Green
    if (-not $NoRestart) { Start-LittleBigMouse }
    exit 0
}

# Apply or DryRun
if ($Mode -eq "Apply" -and -not $OutputDir -and -not (Test-IsAdmin)) {
    throw "写入 $LbmDir 需要管理员权限，请直接双击「一键汉化.bat」（会自动请求管理员权限）。"
}

if (-not (Test-Path $cecilPath)) {
    Write-Host "本地未找到 Mono.Cecil.dll，正在从 NuGet 自动下载 (MIT 开源库)..." -ForegroundColor Yellow
    $libDir = Split-Path $cecilPath -Parent
    if (-not (Test-Path $libDir)) { New-Item -ItemType Directory -Path $libDir -Force | Out-Null }
    $nupkg = Join-Path $libDir "mono.cecil.nupkg"
    Invoke-WebRequest -Uri "https://api.nuget.org/v3-flatcontainer/mono.cecil/0.11.6/mono.cecil.0.11.6.nupkg" -OutFile $nupkg -TimeoutSec 30
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($nupkg)
    $entry = $zip.Entries | Where-Object { $_.FullName -eq "lib/netstandard2.0/Mono.Cecil.dll" } | Select-Object -First 1
    if (-not $entry) { $zip.Dispose(); throw "无法在 NuGet 包中找到 Mono.Cecil.dll" }
    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $cecilPath, $true)
    $zip.Dispose()
    Remove-Item $nupkg -Force -ErrorAction SilentlyContinue
}

Add-Type -Path $cecilPath

# Ensure backup of clean original DLLs exists (only when targeting live install dir)
if ($Mode -eq "Apply" -and -not $OutputDir) {
    if (-not (Test-Path $backupDir)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }
    foreach ($dll in $targetDlls) {
        $bak = Join-Path $backupDir $dll
        $src = Join-Path $LbmDir $dll
        if (-not (Test-Path $bak)) {
            Copy-Item -Path $src -Destination $bak -Force
            Write-Host "  [已备份原版] $dll" -ForegroundColor DarkGray
        }
    }
}

if ($Mode -eq "Apply" -and -not $OutputDir) {
    Stop-LittleBigMouse
}

if ($OutputDir -and -not (Test-Path $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

function Get-AllTypes($module) {
    $list = [System.Collections.Generic.List[Mono.Cecil.TypeDefinition]]::new()
    function Visit($t) {
        $list.Add($t)
        foreach ($nt in $t.NestedTypes) { Visit $nt }
    }
    foreach ($t in $module.Types) { Visit $t }
    return $list
}

$unsafeNextCallPattern = 'set_Name|INameScope::Register|RaisePropertyChanged|RaiseAndSetIfChanged|NameScopeExtensions::Find|Expression::Parameter|set_GroupName'
$totalReplaced = 0

foreach ($dllProp in $assembliesElem.EnumerateObject()) {
    $dllName = $dllProp.Name
    $cfg = $dllProp.Value

    # Always read from clean backup if available, so repeated runs stay idempotent
    $bakFile = Join-Path $backupDir $dllName
    $srcPath = if (Test-Path $bakFile) { $bakFile } else { Join-Path $LbmDir $dllName }
    $dstPath = if ($OutputDir) { Join-Path $OutputDir $dllName } else { Join-Path $LbmDir $dllName }

    $resolver = [Mono.Cecil.DefaultAssemblyResolver]::new()
    $resolver.AddSearchDirectory($LbmDir)
    $readerParams = [Mono.Cecil.ReaderParameters]::new()
    $readerParams.AssemblyResolver = $resolver
    $readerParams.InMemory = $true

    $asm = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($srcPath, $readerParams)
    $allTypes = Get-AllTypes $asm.MainModule
    $dllCount = 0

    # 1. Surgical ListItem::.ctor(id, label, desc) rules — never touches arg1 (id)
    [System.Text.Json.JsonElement]$listItemRulesProp = [System.Text.Json.JsonElement]::new()
    if ($cfg.TryGetProperty("listItemRules", [ref]$listItemRulesProp)) {
        foreach ($lr in $listItemRulesProp.EnumerateArray()) {
            $typeContains = $lr.GetProperty("typeContains").GetString()
            $itemsElem = $lr.GetProperty("items")
            $matchedTypes = $allTypes | Where-Object { $_.FullName -like "*$typeContains*" }
            foreach ($t in $matchedTypes) {
                foreach ($m in $t.Methods) {
                    if (-not $m.HasBody) { continue }
                    $instrs = $m.Body.Instructions
                    for ($i = 3; $i -lt $instrs.Count; $i++) {
                        $ins = $instrs[$i]
                        if ($ins.OpCode.Name -eq "newobj" -and ([string]$ins.Operand) -match 'ListItem::\.ctor\(System\.String,System\.String,System\.String\)') {
                            $iId = $instrs[$i - 3]
                            $iLabel = $instrs[$i - 2]
                            $iDesc = $instrs[$i - 1]
                            if ($iId.OpCode.Name -eq "ldstr" -and $iLabel.OpCode.Name -eq "ldstr" -and $iDesc.OpCode.Name -eq "ldstr") {
                                $idVal = [string]$iId.Operand
                                [System.Text.Json.JsonElement]$itemCfg = [System.Text.Json.JsonElement]::new()
                                if ($itemsElem.TryGetProperty($idVal, [ref]$itemCfg)) {
                                    [System.Text.Json.JsonElement]$lblProp = [System.Text.Json.JsonElement]::new()
                                    if ($itemCfg.TryGetProperty("label", [ref]$lblProp)) {
                                        $iLabel.Operand = $lblProp.GetString()
                                        $dllCount++
                                    }
                                    [System.Text.Json.JsonElement]$descProp = [System.Text.Json.JsonElement]::new()
                                    if ($itemCfg.TryGetProperty("description", [ref]$descProp)) {
                                        $iDesc.Operand = $descProp.GetString()
                                        $dllCount++
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    # 2. Scoped UI string rules (case-sensitive Ordinal dictionary)
    [System.Text.Json.JsonElement]$rulesProp = [System.Text.Json.JsonElement]::new()
    if ($cfg.TryGetProperty("rules", [ref]$rulesProp)) {
        foreach ($rule in $rulesProp.EnumerateArray()) {
            $typeContains = $rule.GetProperty("typeContains").GetString()
            $matchedTypes = $allTypes | Where-Object { $_.FullName -like "*$typeContains*" }
            $map = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
            foreach ($mp in $rule.GetProperty("map").EnumerateObject()) {
                $map[$mp.Name] = $mp.Value.GetString()
            }
            foreach ($t in $matchedTypes) {
                foreach ($m in $t.Methods) {
                    if (-not $m.HasBody) { continue }
                    $instrs = $m.Body.Instructions
                    for ($i = 0; $i -lt $instrs.Count; $i++) {
                        $ins = $instrs[$i]
                        if ($ins.OpCode.Name -ne "ldstr") { continue }
                        $orig = [string]$ins.Operand
                        $zh = $null
                        if (-not $map.TryGetValue($orig, [ref]$zh)) { continue }

                        # Extra safety check: skip if immediately passed to element naming / property notification
                        $nextCall = ""
                        for ($j = 1; $j -le 3 -and ($i + $j) -lt $instrs.Count; $j++) {
                            $ni = $instrs[$i + $j]
                            if ($ni.OpCode.Name -in @("call", "callvirt", "newobj")) {
                                $nextCall = [string]$ni.Operand
                                break
                            }
                        }
                        if ($nextCall -match $unsafeNextCallPattern) { continue }

                        $ins.Operand = $zh
                        $dllCount++
                    }
                }
            }
        }
    }

    if ($Mode -eq "Apply") {
        $tmpOut = "$dstPath.zh.tmp"
        $asm.Write($tmpOut)
        $asm.Dispose()
        Move-Item -Path $tmpOut -Destination $dstPath -Force
        Write-Host "  [已汉化] $dllName -> 替换 $dllCount 处界面文案" -ForegroundColor Green
    } else {
        $asm.Dispose()
        Write-Host "  [预览] $dllName -> 将替换 $dllCount 处界面文案" -ForegroundColor Cyan
    }

    $totalReplaced += $dllCount
}

Write-Host "`n完成！共处理 $totalReplaced 处简体中文界面文案。" -ForegroundColor Green
if ($Mode -eq "Apply" -and -not $OutputDir) {
    Write-Host "原版备份位置：$backupDir（如需恢复英文版，双击「一键还原.bat」即可）" -ForegroundColor Gray
    if (-not $NoRestart) {
        Start-LittleBigMouse
    }
}
