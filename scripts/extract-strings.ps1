param(
    [string]$LbmDir = "C:\Program Files\LittleBigMouse",
    [string]$OutFile = (Join-Path (Split-Path $PSScriptRoot -Parent) "extracted-strings.json")
)

$ErrorActionPreference = "Stop"
$cecilPath = Join-Path (Split-Path $PSScriptRoot -Parent) "lib\Mono.Cecil.dll"
Add-Type -Path $cecilPath

$targets = @(
    "LittleBigMouse.Ui.Avalonia.dll",
    "LittleBigMouse.Plugin.Layout.Avalonia.dll",
    "LittleBigMouse.Plugin.Vcp.Avalonia.dll",
    "LittleBigMouse.Plugin.Wallpaper.Avalonia.dll"
)

$all = [ordered]@{}

function Walk-Type($type, $entries) {
    foreach ($m in $type.Methods) {
        if (-not $m.HasBody) { continue }
        $instrs = $m.Body.Instructions
        for ($i = 0; $i -lt $instrs.Count; $i++) {
            $ins = $instrs[$i]
            if ($ins.OpCode.Name -eq "ldstr") {
                $val = [string]$ins.Operand
                if ([string]::IsNullOrWhiteSpace($val)) { continue }
                # Peek up to 4 instructions ahead for a method call to understand context
                $nextCall = ""
                for ($j = 1; $j -le 4 -and ($i + $j) -lt $instrs.Count; $j++) {
                    $ni = $instrs[$i + $j]
                    if ($ni.OpCode.Name -in @("call", "callvirt", "newobj")) {
                        $nextCall = [string]$ni.Operand
                        break
                    }
                }
                $entries.Add([ordered]@{
                    type     = $type.FullName
                    method   = $m.Name
                    nextCall = $nextCall
                    text     = $val
                })
            }
        }
    }
    foreach ($nt in $type.NestedTypes) {
        Walk-Type $nt $entries
    }
}

foreach ($dll in $targets) {
    $path = Join-Path $LbmDir $dll
    $asm = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($path)
    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($t in $asm.MainModule.Types) {
        Walk-Type $t $entries
    }
    $asm.Dispose()
    $all[$dll] = $entries
    Write-Host "$dll : $($entries.Count) ldstr instructions"
}

$all | ConvertTo-Json -Depth 4 | Set-Content -Path $OutFile -Encoding UTF8
Write-Host "Saved to $OutFile"
