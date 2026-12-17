# Run from PowerShell. No game, GUI, configuration generation or packaging.
param([string]$LogDirectory = 'outputs/pve-regression', [string]$Map)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    $lua = '.\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe'
    $logs = New-Item -ItemType Directory -Path $LogDirectory -Force
    if ($Map) {
        $prefix = (Resolve-Path 'Build').Path + '\'
        $list = Join-Path $logs.FullName 'scripts.txt'
        $paths = Get-ChildItem 'Build/projects/JiuDou/scripts/globals/jiudou','Build/projects/JiuDou/scripts/globals/config' -Recurse -File -Filter '*.lua' |
            ForEach-Object { $_.FullName.Substring($prefix.Length) } | Sort-Object
        [IO.File]::WriteAllLines($list, [string[]]$paths, [Text.UTF8Encoding]::new($false))
        & $lua tools/check_opening_package.lua $Map $list *> (Join-Path $logs.FullName 'package.log')
        if ($LASTEXITCODE -ne 0) {
            Get-Content (Join-Path $logs.FullName 'package.log') -Tail 12
            throw "Package validation failed"
        }
        Write-Output "PASS $Map"
    }
    foreach ($name in 'domains','adventure','talent_relic','warnings','boss','campaign','breakthrough','drop','evolution','match','economy','experience','pve','raid',
            'archive','archive_backend','account_archive','item_mastery','achievements','seal','event','bonus_boss','meta_campaign','seal_panel','gm','contribution','result_panel','permanent_stats','meta_panel','forest_hud','hud_layout','ui_focus','kk','kk_layout','stage_balance','hero_balance','equipment_balance','balance') {
        $file = "tools/test_$name.lua"
        $log = Join-Path $logs.FullName "test_$name.log"
        & $lua $file *> $log
        if ($LASTEXITCODE -ne 0) {
            Get-Content -LiteralPath $log -Tail 15
            throw "Failed: $file"
        }
        Write-Output "PASS $file"
    }
    $rosterLog = Join-Path $logs.FullName "test_roster.log"
    & $lua tools/test_pve.lua roster *> $rosterLog
    if ($LASTEXITCODE -ne 0) {
        Get-Content -LiteralPath $rosterLog -Tail 15
        throw "Failed: hero roster simulations"
    }
    Write-Output "PASS four hero simulations"
    $log = Join-Path $logs.FullName "test_paired.log"
    & $lua tools/test_pve.lua coop *> $log
    if ($LASTEXITCODE -ne 0) {
        Get-Content -LiteralPath $log -Tail 15
        throw "Failed: paired PVE simulations"
    }
    Write-Output "PASS paired PVE simulations"
} finally {
    Pop-Location
}
