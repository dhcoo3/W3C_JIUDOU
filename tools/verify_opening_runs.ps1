# Read single-run guest logs. Multiple BOOTs indicate an overlapping launch.
param(
    [Parameter(Mandatory)][string]$ThunderLog,
    [Parameter(Mandatory)][string]$FrostLog,
    [string]$ReviveLog,
    [string]$LoadLog
)
$ErrorActionPreference = 'Stop'
function Read-OpeningLog([string]$Path) {
    $lines = @(Get-Content -LiteralPath $Path -Encoding UTF8)
    if (@($lines -match '^BOOT ').Count -ne 1) { throw "Bad launch count in $Path" }
    if (@($lines -match '^END SCENARIO failures=0$').Count -ne 1 -or
        $lines -match '^(FAIL |.*\[ERROR\]|.*stack traceback:)') {
        throw "Incomplete or failed scenario in $Path"
    }
    return $lines
}

function Test-OpeningRoute([string]$Path, [string]$Route) {
    $lines = Read-OpeningLog $Path
    if (!($lines -match "^PASS seed .*/328732123 $Route$")) { throw "Wrong seed/route in $Path" }
    $block = if ($Route -eq 'ice') { 2 } else { 1 }
    $samples = @($lines -match '^SAMPLE ')
    if ($samples.Count -ne 25) { throw "Missing or duplicate sample in $Path" }
    foreach ($t in @(1) + @(15..360 | Where-Object { $_ % 15 -eq 0 })) {
        if (!($samples -match "^SAMPLE $t ")) { throw "Missing sample $t in $Path" }
    }
    if ($samples[-1] -notmatch "^SAMPLE 360 lv=([5-8]) .* $block(?:-|,)") { throw "Wrong level/first region in $Path" }
    $level = $Matches[1]
    if (($lines -match '^PASS first blessing ')[0] -notmatch '^PASS first blessing ([0-9.]+) ') {
        throw "Missing blessing in $Path"
    }
    $first = [double]$Matches[1]
    if ($first -lt 90 -or $first -gt 120) { throw "First blessing at $first in $Path" }
    foreach ($expected in '^PASS route procs [1-9]', '^PASS casts [1-9]', '^PASS equipment box [1-9]',
                          '^SALE [0-9.]+ I0K1 ', '^WARN ', '^BOSS KILL ', '^PASS wolf$', '^PASS evolution$', '^PASS second boss$') {
        if (!($lines -match $expected)) { throw "Missing $expected in $Path" }
    }
    $checkpoints = @($lines -match 'tick=(720|1440),.* uid=')
    if ($checkpoints.Count -ne 2 -or $checkpoints[0] -notmatch 'tick=720,.* uid=([1-9]\d*)/') {
        throw "Missing 3- or 6-minute inventory, export the full log from the guest: $Path"
    }
    $item = $Matches[1]
    if ($checkpoints[1] -notmatch "tick=1440,.* 0:$($block):0 .* uid=$item/") {
        throw "Wrong evolution branch or lost first-slot equipment in $Path"
    }
    [pscustomobject]@{
        Route=$Route
        FirstBlessingSeconds=$first
        LevelAtSixMinutes=$level
        Spells=@($lines -match '^CAST ').Count
        Purchases=@($lines -match '^SALE ').Count
        ZeroLifeSamples=@($samples -match ' hp=0 ').Count
        FirstSlot=$item
    }
}
Test-OpeningRoute $ThunderLog 'thunder'
Test-OpeningRoute $FrostLog 'ice'
if ($ReviveLog) {
    $lines = Read-OpeningLog $ReviveLog
    if (!($lines -match '^PASS REVIVED ')) { throw "Missing item retention test in $ReviveLog" }
    Write-Output ($lines -match '^PASS REVIVED ')
}
if ($LoadLog) {
    $lines = Read-OpeningLog $LoadLog
    $samples = @($lines -match '^SAMPLE ')
    if ($samples.Count -ne 28 -or !($lines -match '^PASS 300 special units and expiry$')) {
        throw "Incomplete stress run in $LoadLog"
    }
    $rates = foreach ($t in 1..28) {
        $line = $samples[$t-1]
        if ($line -notmatch "^SAMPLE $t frames=(\d+) seconds=([\d.]+) ") { throw "Invalid sample $t" }
        $frames = [int]$Matches[1]
        $seconds = [double]$Matches[2]
        if ($t -ge 5 -and $t -lt 25) {
            if ($line -notmatch ',special=300/300,') { throw "Special count dropped at $t" }
        } elseif ($line -notmatch ',special=0/0,') { throw "Unexpected specials at $t" }
        if ($t -ge 9 -and $t -le 21) {
            if ($seconds -le 0 -or $frames -le 0 -or $line -notmatch ',alive=450/27/0,') {
                throw "Invalid load or clock at $t"
            }
            $frames / $seconds
        }
    }
    $sorted = @($rates | Sort-Object)
    "PASS 300 specials, expired at 25s. Updates/s (9-21s): min {0:F1}, median {1:F1}" -f $sorted[0],$sorted[6]
}
