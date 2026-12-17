# From project root: powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File tools\sandbox\verify_visual.ps1
[CmdletBinding()]
param(
    [string]$Stage='.codex_tmp\pve-c\stage',
    [string]$Map='outputs\JiuDou-Visual-V1\JiuDou-Visual-V1-Quicklook.w3x',
    [switch]$EffectProbe,
    [switch]$ActorProbe,
    [switch]$UiProbe,
    [switch]$PortraitProbe,
    [switch]$PrepareOnly
)
$ErrorActionPreference='Stop'
if (([int]$ActorProbe.IsPresent + [int]$EffectProbe.IsPresent + [int]$UiProbe.IsPresent + [int]$PortraitProbe.IsPresent) -gt 1) {
    throw 'Select one probe per sandbox run'
}
Set-StrictMode -Version 2
Push-Location (Join-Path $PSScriptRoot '..\..')
try {
    $stagePath=(Resolve-Path -LiteralPath $Stage).Path
    foreach ($file in 'War3\war3.exe','War3\Game.dll','KKWE\bin\YDWEConfig.exe') {
        if (!(Test-Path -LiteralPath (Join-Path $stagePath $file) -PathType Leaf)) { throw "Missing runtime $file" }
    }
    if ((Get-Item -LiteralPath $Map).Extension -ne '.w3x') { throw 'Expected a Visual QA map' }
    $run = [guid]::NewGuid().ToString('N').Substring(0,12)
    $inputDir = (New-Item -Path ".codex_tmp\visual-sandbox\$run\in" -ItemType Directory).FullName
    $outputDir = (New-Item -Path "outputs\Visual-Sandbox\$run" -ItemType Directory).FullName
    Write-Output "RUN $run   $outputDir"
    foreach ($name in 'ready.ps1','guest.ps1') {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $inputDir
    }
    Copy-Item -LiteralPath $Map -Destination "$inputDir\Visual.w3x"
    & '.\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe' tools/sandbox/check_route.lua ".codex_tmp/visual-sandbox/$run/in/Visual.w3x"
    if ($LASTEXITCODE -ne 0) { throw 'Expected a non-saving Visual QA copy' }
    $hash = (Get-FileHash -LiteralPath $Map).Hash
    if ((Get-FileHash -LiteralPath "$inputDir\Visual.w3x").Hash -ne $hash) {throw 'Map changed during preparation'}
    if ($EffectProbe) {
        & '.\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe' tools/sandbox/effect_probe.lua ".codex_tmp/visual-sandbox/$run/in/Visual.w3x"
        if ($LASTEXITCODE -ne 0) {throw 'Failed to prepare probe'}
    }
    if ($UiProbe) {
        & '.\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe' tools/sandbox/ui_probe.lua ".codex_tmp/visual-sandbox/$run/in/Visual.w3x"
        if ($LASTEXITCODE -ne 0) {throw 'Failed to prepare UI probe'}
        'UI' | Set-Content "$inputDir\ui.txt" -Encoding ASCII
    }
    if ($ActorProbe) {
        & '.\Build\vendor\w3x2lni\bin\w3x2lni-lua.exe' tools/sandbox/actor_probe.lua ".codex_tmp/visual-sandbox/$run/in/Visual.w3x"
        if ($LASTEXITCODE -ne 0) {throw 'Failed to stage actor probe'}
        'ACTOR' | Set-Content "$inputDir\actor.txt" -Encoding ASCII
    }
    if ($PortraitProbe) {
        'PORTRAIT' | Set-Content "$inputDir\portrait.txt" -Encoding ASCII
    }
    $runHash=(Get-FileHash -LiteralPath "$inputDir\Visual.w3x").Hash
    $runHash | Set-Content "$inputDir\expected.txt" -Encoding ASCII
    function New-ReadMapping($path,$drive,$readOnly) {
        $encoded = [Security.SecurityElement]::Escape($path)
        return "<MappedFolder><HostFolder>$encoded</HostFolder><SandboxFolder>C:\$drive</SandboxFolder><ReadOnly>$readOnly</ReadOnly></MappedFolder>"
    }
    $xml = '<Configuration><Networking>Disable</Networking><ClipboardRedirection>Disable</ClipboardRedirection><AudioInput>Disable</AudioInput><VideoInput>Disable</VideoInput><VGpu>Disable</VGpu><MemoryInMB>4096</MemoryInMB><MappedFolders>'
    $xml += New-ReadMapping $stagePath 'JDStage' 'true'
    $xml += New-ReadMapping $inputDir 'JDInput' 'true'
    $xml += New-ReadMapping $outputDir 'JDResults' 'false'
    $xml += '</MappedFolders><LogonCommand><Command>powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File C:\JDInput\ready.ps1</Command></LogonCommand></Configuration>'
    $xml | Set-Content "$inputDir\..\session.xml" -Encoding UTF8
    if ($PrepareOnly) { Write-Output "Prepared $hash"; return }
    Write-Output "Input SHA256 $hash"
    $cli=Join-Path (Get-AppxPackage -Name MicrosoftWindows.WindowsSandbox).InstallLocation 'wsb.exe'
    if (-not ('JiuDouSandboxSession' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'SandboxDesktop.cs') }
    function Invoke-GuestCli {
        $reply=& $cli @args --raw
        if ($LASTEXITCODE -ne 0) {throw "wsb $($args[0]) returned $LASTEXITCODE $reply"}
        return ($reply -join ' ')
    }
    $active = Invoke-GuestCli list
    if ($active -match '[0-9a-f]{8}-[0-9a-f]{4}-') {throw 'Other Windows Sandbox session present. No connection made.'}
    $response=Invoke-GuestCli start --config $xml
    $response | Set-Content "$inputDir\..\start.log"
    $parsed = [regex]::Matches($response,'(?i)[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}')
    if ($parsed.Count -ne 1) {throw "Unexpected wsb response: $response"}
    $session=[guid]$parsed[0].Value
    try {
        Write-Output "Background session $session"
        $code=[JiuDouSandboxSession]::Connect($cli,$session)
        if ($code -notin 0,259) {throw "Sandbox display unavailable $code"}
        for ($i=0; $i -lt 65 -and !(Test-Path "$outputDir\ready.txt"); $i++) { Start-Sleep 1 }
        if (!(Test-Path "$outputDir\ready.txt")) {throw 'ExistingLogin not ready'}
        $command='powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File C:\JDInput\guest.ps1'
        $ack=Invoke-GuestCli exec --id $session --run-as ExistingLogin --command $command
        Write-Output "Guest command dispatched $ack"
        for ($i=0; $i -lt 230 -and !(Test-Path "$outputDir\result.txt"); $i++) { Start-Sleep 1 }
        if (Test-Path "$outputDir\guest.log") { Get-Content "$outputDir\guest.log" }
        if (!(Test-Path "$outputDir\result.txt") -or (Get-Content "$outputDir\result.txt" -First 1) -ne 'DONE') { throw 'Sandbox QA failed or timed out' }
    } finally {
        $null=Invoke-GuestCli stop --id $session
        Write-Output "Stopped $session"
    }
    if ((Get-FileHash -LiteralPath $Map).Hash -ne $hash) {throw 'Source changed during run'}
    $log=Get-Content "$outputDir\guest.log" -Raw
    if ($log -notmatch $runHash) { throw 'Guest loaded a different map' }
    $trace=Get-Content "$outputDir\game.log" -Encoding UTF8 -Raw
    if ($trace -notmatch '(?m)^BOOT Visual\w*' -or $trace -match 'VISUAL FAIL|\[ERROR\]|stack traceback:' -or [regex]::Matches($trace,'(?m)^VISUAL ').Count -ne 6) {throw 'Invalid guest log'}
    if ($EffectProbe -and [regex]::Matches($trace,'(?m)^FX_SAMPLE ').Count -ne 9) {throw 'Incomplete effect probe'}
    if ($UiProbe -and $trace -notmatch '(?s)UI_SAMPLE mode.*UI_SAMPLE select.*UI_SAMPLE attributes.*UI_SAMPLE battle') {
        throw 'Incomplete UI probe'
    }
    if ($ActorProbe) {
        $before=[regex]::Match($trace,'(?m)^ACTOR MOVE_X_(-?\d+) ')
        $after=[regex]::Match($trace,'(?m)^ACTOR MOVED_X_(-?\d+) ')
        if (!$before.Success -or !$after.Success -or $before.Groups[1].Value -eq $after.Groups[1].Value) {throw 'Wolf did not move'}
        if ($trace -notmatch '(?ms)^ACTOR ZONE_true .*^ACTOR ZONE_false ') {throw 'Incomplete charge warning'}
        foreach ($cue in 'HERO_MOVE','MOVE_true','ATTACK_START','Q_ORDER_true','Q_EFFECT','WOLF_MOVE','WALK_true','ACTOR_DONE') {
            if ($trace -notmatch "(?m)^ACTOR $cue ") {throw "Missing actor event $cue"}
        }
    }
    if ($PortraitProbe) {
        Add-Type -AssemblyName System.Drawing
        foreach ($size in '1024x768','1600x900') {
            $img=[Drawing.Image]::FromFile("$outputDir\seal6-$size.jpg")
            try {
                if ("$($img.Width)x$($img.Height)" -ne $size) {throw "Incorrect capture dimensions for $size"}
            } finally { $img.Dispose() }
        }
        foreach ($marker in 'SEAL6_PORTRAIT_OK 4:3 ','SEAL6_PORTRAIT_OK 16:9 ','SEAL6_NAV_REWARD_OK','GM_ROUTE_PASS') {
            if (!$trace.Contains($marker)) {throw "Missing GM probe marker $marker"}
        }
    } else {
        foreach ($phase in 1..5) {
            if (!(Get-ChildItem -Path "$outputDir\p$phase-*.jpg")) { throw "No frames in phase $phase" }
        }
    }
    $frames=@(Get-ChildItem "$outputDir\*.jpg").Count
    Write-Output "SCRIPT PASS $run. Review $frames client frames separately."
} finally { Pop-Location }
