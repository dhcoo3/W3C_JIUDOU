param([string]$Map='outputs/JiuDou-Visual-V1/JiuDou-Visual-V1.w3x', [switch]$Stress)
$ErrorActionPreference='Stop'
Push-Location (Join-Path $PSScriptRoot '../..')
try {
    $route = if ($Stress) { 'LoadRun' } else { 'Visual' }
    $suffix = Get-Date -Format 'yyMMddHHmmssfff'
    $original = (Get-FileHash -LiteralPath $Map).Hash
    New-Item -ItemType Directory -Path '.codex_tmp/opening-tests' -Force | Out-Null
    & '.\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe' tools/build_opening_test.lua $Map $route $suffix
    if ($LASTEXITCODE -ne 0) { throw 'QA copy failed' }
    if ((Get-FileHash -LiteralPath $Map).Hash -ne $original) { throw 'Source changed' }
    $qa = ".codex_tmp/opening-tests/$route$suffix.w3x"
    Copy-Item -LiteralPath $qa -Destination (Split-Path -Parent $Map)
} finally { Pop-Location }
