param(
    [string]$LbmDir = "C:\Program Files\LittleBigMouse",
    [string]$ReportPath = ""
)

$ErrorActionPreference = "Stop"
$projRoot = Split-Path $PSScriptRoot -Parent
$cecilPath = Join-Path $projRoot "lib\Mono.Cecil.dll"
$dictPath = Join-Path $projRoot "translations.json"

if (-not (Test-Path $cecilPath)) {
    throw "Mono.Cecil.dll not found at $cecilPath"
}

Add-Type -Path $cecilPath

$jsonRaw = Get-Content $dictPath -Raw -Encoding UTF8
$jsonDoc = [System.Text.Json.JsonDocument]::Parse($jsonRaw)
$assembliesElem = $jsonDoc.RootElement.GetProperty("assemblies")

$uiCallPattern = 'set_Text|set_Content|set_Header|set_Title|SetTip|set_Watermark|set_PlaceholderText|set_Description|set_Label|set_Subtitle|AddViewModeButton|AddButton|AddMenu|AddItem|ShowFailureAsync|ShowAsync|ShowWarning|ShowError|ShowInfo|set_Message|PickerOptions::set_Title|set_Caption|set_ToolTip'
$ignoreValues = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
@(
    "NA", "N/A", "Null", "X", "x", " X ", "xx", "xxx", "XXX000", "X.0", "dpi", "DPI", "Hz", "mm", "%", " px",
    "pix.w", "pix.h", "bot.y", "right.x", "R", "G", "B", "...", "+", "−", "◀◀", "▶Ⅱ", "■", "▶▶",
    "Little Big Mouse", "LittleBigMouse", "Copyright (C) 2015 - 2024", "Mathieu GRENET", "Ko-fi", "ko-fi.com/mgth",
    "Hisense VIDAA", "PART_Description", "ApplyMode",
    "info", "about", "size", "location", "resistance", "wallpaper", "vcp",
    "KEY_MENU,700,KEY_DOWN,KEY_ENTER", "KEY_BRIGHTNESSUP,700,KEY_BRIGHTNESSDOWN",
    "changelaserluminance", "~/.config/LittleBigMouse/vidaa-client.p12",
    "Brightness candidates: KEY_BRIGHTNESSUP, KEY_BRIGHTNESSDOWN, KEY_BRIGHTNESS_CYCLE, KEY_BRIGHTNESS.",
    "Candidates: changelaserluminance, changelaserbrightness, changeluminance, changebacklight, setlaserlevel, setlaserbrightness."
) | ForEach-Object { [void]$ignoreValues.Add($_) }

function Get-AllTypes($module) {
    $list = [System.Collections.Generic.List[Mono.Cecil.TypeDefinition]]::new()
    function Visit($t) {
        $list.Add($t)
        foreach ($nt in $t.NestedTypes) { Visit $nt }
    }
    foreach ($t in $module.Types) { Visit $t }
    return $list
}

$missingByDll = [ordered]@{}
$totalMissing = 0

foreach ($dllProp in $assembliesElem.EnumerateObject()) {
    $dllName = $dllProp.Name
    $cfg = $dllProp.Value
    $dllPath = Join-Path $LbmDir $dllName
    if (-not (Test-Path $dllPath)) {
        Write-Warning "DLL not found: $dllPath"
        continue
    }

    # Collect all already-translated English keys for this DLL
    $known = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    [System.Text.Json.JsonElement]$rulesProp = [System.Text.Json.JsonElement]::new()
    if ($cfg.TryGetProperty("rules", [ref]$rulesProp)) {
        foreach ($rule in $rulesProp.EnumerateArray()) {
            foreach ($mp in $rule.GetProperty("map").EnumerateObject()) {
                [void]$known.Add($mp.Name)
            }
        }
    }

    $asm = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($dllPath)
    $allTypes = Get-AllTypes $asm.MainModule
    $missing = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)

    foreach ($t in $allTypes) {
        foreach ($m in $t.Methods) {
            if (-not $m.HasBody) { continue }
            $instrs = $m.Body.Instructions
            for ($i = 0; $i -lt $instrs.Count; $i++) {
                $ins = $instrs[$i]
                if ($ins.OpCode.Name -ne "ldstr") { continue }
                $val = [string]$ins.Operand
                if ([string]::IsNullOrWhiteSpace($val)) { continue }
                if ($val -match '[\u4e00-\u9fff]') { continue }
                if ($val.Length -lt 2 -or $val -notmatch '[A-Za-z]{2,}') { continue }
                if ($val -match '^(Icon/|icon/|avares://|http|M[0-9]|#|/|LBM_|KEY_|PART_|--)') { continue }
                if ($ignoreValues.Contains($val) -or $known.Contains($val)) { continue }

                $nextCall = ""
                for ($j = 1; $j -le 4 -and ($i + $j) -lt $instrs.Count; $j++) {
                    $ni = $instrs[$i + $j]
                    if ($ni.OpCode.Name -in @("call", "callvirt", "newobj")) {
                        $nextCall = [string]$ni.Operand
                        break
                    }
                }
                if ($nextCall -notmatch $uiCallPattern) { continue }

                $shortType = $t.FullName.Split('.')[-1]
                $entry = "- ``$shortType``: ``$($val -replace '`', "'")``"
                if ($seen.Add($entry)) {
                    $missing.Add($entry)
                }
            }
        }
    }
    $asm.Dispose()

    if ($missing.Count -gt 0) {
        $missingByDll[$dllName] = $missing
        $totalMissing += $missing.Count
    }
}

$lines = [System.Collections.Generic.List[string]]::new()
if ($totalMissing -eq 0) {
    $lines.Add("未检测到新增未翻译的 UI 词条。")
} else {
    $lines.Add("检测到 **$totalMissing** 条可能新增的未翻译 UI 词条，请按需补充到 ``translations.json``：")
    $lines.Add("")
    foreach ($kv in $missingByDll.GetEnumerator()) {
        $lines.Add("### ``$($kv.Key)`` ($($kv.Value.Count))")
        foreach ($item in $kv.Value) {
            $lines.Add($item)
        }
        $lines.Add("")
    }
}

$report = $lines -join "`n"
if ($ReportPath) {
    $report | Set-Content -Path $ReportPath -Encoding UTF8
}
Write-Host $report
Write-Host "MISSING_COUNT=$totalMissing"
