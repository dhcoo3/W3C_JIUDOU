# Check completed, isolated QA runs, one per map. No game launch or edits.
param(
    [Parameter(Mandatory)][string]$LogDirectory,
    [ValidatePattern('^[A-Za-z0-9]{0,16}$')][string]$HeroSuffix='A',
    [ValidatePattern('^[A-Za-z0-9]{0,16}$')][string]$BossSuffix='B'
)
$ErrorActionPreference='Stop'
function Read-MechanicsRun([string]$Tag) {
    $lines=Get-Content -LiteralPath (Join-Path $LogDirectory "$Tag.log") -Encoding UTF8
    if ($lines[0] -ne "BOOT $Tag" -or @($lines -match '^BOOT ').Count -ne 1 -or
        @($lines -match '^END SCENARIO failures=0$').Count -ne 1 -or
        $lines -match '^(FAIL |.*\[ERROR\]|.*stack traceback:)') {
        throw "Invalid or incomplete QA run $Tag"
    }
    return $lines
}
$heroes=@{Monkey='H0W0';Bull='H0B0';Ice='H0E0'}
foreach ($kind in 'Monkey','Bull','Ice') {
    foreach ($branch in 1,2) {
        $tag="$kind$branch$HeroSuffix"
        $lines=Read-MechanicsRun $tag
        if ($lines -notcontains "QA forced hero=$($heroes[$kind]) branch=$branch" -or
            @($lines -match '^PASS branch fx=([2-9]|\d{2,})$').Count -ne 1 -or
            @($lines -match '^PASS awake fx=([3-9]|\d{2,})$').Count -ne 1) {throw "Invalid evolution $tag"}
        Write-Output "PASS $tag"
    }
}
$lines=Read-MechanicsRun "Disaster$BossSuffix"
$casts=@($lines -match '^PASS cast ')
if ($casts.Count -ne 9 -or $lines -notcontains 'PASS two seals -> remaining -> counter') {throw "Incomplete disaster sequence"}
foreach ($id in 1..9) {
    if ($casts[$id-1] -notmatch "^PASS cast $id fx=(\d+) zones=(\d+) marks=(\d+)$") {throw "Unexpected cast $id"}
    $zones=if ($id -eq 9) {2} elseif ($id -in 1,2,7,8) {1} else {0}
    $marks=if ($id -in 3,6) {1} else {0}
    if ([int]$Matches[2] -ne $zones -or [int]$Matches[3] -ne $marks) {throw "Missing warning $id"}
}
Write-Output 'PASS 9 casts and final seals'
