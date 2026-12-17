# Run the validated GM map, never the unmodified xlik test package.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$build = Join-Path $root 'Build'
$config = Get-Content -LiteralPath (Join-Path $build 'env.yaml') -Encoding UTF8 -Raw
function Get-JiuDouPath([string]$key) {
    if ($config -notmatch ("(?m)^" + $key + ':[ \t]*("[^"]+"|''[^'']+''|[^#\r\n]+)')) {
        throw "Missing $key in Build/env.yaml"
    }
    $path = $Matches[1].Trim().Trim('"',"'")
    if (![IO.Path]::IsPathRooted($path)) { $path = Join-Path $build $path }
    return (Resolve-Path -LiteralPath $path).Path
}

$game = Get-JiuDouPath 'war3'
$launcher = Get-JiuDouPath 'weConfig'
if (!(Test-Path -LiteralPath (Join-Path $game 'war3.exe') -PathType Leaf)) {
    throw "Check war3 in Build/env.yaml: $game\war3.exe not found"
}
if (Get-Process -Name war3 -ErrorAction SilentlyContinue) {
    throw 'War3 is already running. Close the current game, then run tools\gm\launch.ps1 to retry without rebuilding.'
}
$source = Join-Path $root 'outputs\JiuDou-GM\JiuDou-GM.w3x'
$folder = Join-Path $game 'Maps\Test'
New-Item -ItemType Directory -Path $folder -Force | Out-Null
$map = Join-Path $folder 'JiuDou-GM.w3x'
Copy-Item -LiteralPath $source -Destination $map
function Get-JiuDouHash([string]$path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $stream = [IO.File]::OpenRead($path)
    try { return [Convert]::ToBase64String($sha.ComputeHash($stream)) }
    finally { $stream.Dispose(); $sha.Dispose() }
}
if ((Get-JiuDouHash $map) -ne (Get-JiuDouHash $source)) {
    throw 'GM map copy failed verification'
}

Write-Host "[GM] Launching War3 with $map"
$launch = Start-Process -FilePath $launcher -WorkingDirectory $game -WindowStyle Hidden -PassThru -ArgumentList '-launchwar3','-loadfile',('"' + $map + '"'),'-window','-nowfpause'
if (!$launch.WaitForExit(20000)) { throw 'KKWE launch timed out' }
# KKWE returns the War3 process ID on success.
$client = Get-Process -Id $launch.ExitCode -ErrorAction SilentlyContinue
if (!$client -or $client.ProcessName -ne 'war3') {
    throw "KKWE did not start War3 (return value $($launch.ExitCode)). Check Build/env.yaml and KKWE."
}
Write-Host "[GM] War3 started (PID $($client.Id))."
