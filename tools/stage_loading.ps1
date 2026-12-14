# Optional manual staging for inspecting the resource tree. Normal builds use
# projects/JiuDou/assets/native_ui.lua and do not call this script.
param([string]$Mode = '-t!')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$target = @{ '-l'='_local'; '-t'='_test'; '-b'='_build'; '-d'='_dist'; '-r'='_release' }[$Mode.TrimEnd('!')]
if (!$target) { exit 0 }
$resource = Join-Path $root "Build/.tmp/$target/JiuDou/resource"
$source = Join-Path $root 'Build/projects/JiuDou/assets/ui'
$groups = Get-Content -LiteralPath "$source/native.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$model = [IO.File]::ReadAllBytes("$source/loading/LoadingScreen.mdx")
if (-not [Text.Encoding]::ASCII.GetString($model).Contains('map-loading-forest-v1.blp' + [char]0)) {
    throw 'The loading screen texture reference changed. Update the asset mapping.'
}
foreach ($group in $groups) {
    if ($group.from -notmatch '^[\w-]+$' -or $group.to -notmatch '^(\.|[\w-]+(/[\w-]+)*)$') {
        throw 'Invalid native UI directory'
    }
    $folder = Join-Path $resource $group.to
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    foreach ($name in $group.files) {
        if ($name -notmatch '^[\w-]+\.(blp|mdx)$') { throw "Invalid UI filename: $name" }
        $from = Join-Path $source "$($group.from)/$name"
        Copy-Item -LiteralPath $from -Destination (Join-Path $folder $name) -Force
    }
}
