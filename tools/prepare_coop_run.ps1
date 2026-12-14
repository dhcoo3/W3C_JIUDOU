# Run on both test machines before a match. Does not launch Warcraft.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$GameRoot,
    [Parameter(Mandatory)][string]$Map,
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_.-]{1,64}$')][string]$RunId
)
$ErrorActionPreference='Stop'
$root=(Get-Item -LiteralPath $GameRoot).FullName
if (!(Test-Path -LiteralPath (Join-Path $root 'War3.exe') -PathType Leaf)) {throw 'GameRoot must contain War3.exe'}
$file=Get-Item -LiteralPath $Map
if($file.Extension -ne '.w3x' -or $file.PSIsContainer) {throw 'Expected a .w3x map'}
$sha=(Get-FileHash -Algorithm SHA256 -LiteralPath $file.FullName).Hash
$logs=Join-Path $root 'Logs'
[IO.Directory]::CreateDirectory($logs) | Out-Null
$path=Join-Path $logs 'JD-Coop.txt'
if(Test-Path -LiteralPath $path) {
    $old=[IO.File]::ReadAllText($path).Trim()
    if($old -cnotmatch '^[a-zA-Z0-9_.-]{1,64} [0-9a-fA-F]{64}$') {throw 'Unexpected existing JD-Coop.txt'}
    if($old.Split(' ')[0] -eq $RunId -and $old -ne "$RunId $sha") {throw 'Run ID already bound to a different map'}
}
[IO.File]::WriteAllText($path,"$RunId $sha",[Text.Encoding]::ASCII)
Write-Output "$path  $RunId  $sha"
