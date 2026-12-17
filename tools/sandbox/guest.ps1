# Guest side only, invoked with wsb exec under ExistingLogin.
$ErrorActionPreference = 'Stop'
if ([Environment]::UserName -ne 'WDAGUtilityAccount' -or $PSScriptRoot -ine 'C:\JDInput' -or
    !(Test-Path 'C:\JDStage\War3\war3.exe') -or !(Test-Path 'C:\JDResults')) { throw 'Windows Sandbox only' }
Set-Location C:\JDResults
function Write-GuestLog($text) {
    "$(Get-Date -Format HH:mm:ss.fff) $text" | Add-Content C:\JDResults\guest.log -Encoding UTF8
}
function Initialize-Guest {
    foreach ($name in 'War3','KKWE') {
        Copy-Item -LiteralPath "C:\JDStage\$name" -Destination "C:\$name" -Recurse
    }
    New-Item C:\War3\Maps\Test,C:\War3\Logs,C:\KKWE\logs -ItemType Directory -Force | Out-Null
    $cfg = 'C:\KKWE\bin\EverConfig.cfg'
    $text = [IO.File]::ReadAllText($cfg).Replace('LaunchFastLoad = 0','LaunchFastLoad = 1')
    [IO.File]::WriteAllText($cfg,$text,[Text.Encoding]::ASCII)
    $reg = 'HKCU:\Software\Blizzard Entertainment\Warcraft III'
    foreach ($path in $reg,'HKLM:\Software\WOW6432Node\Blizzard Entertainment\Warcraft III') {
        New-Item -Path $path -Force | Out-Null
        foreach ($key in 'InstallPath','InstallPathX','War3Path') {
            $value = if ($key -eq 'War3Path') {'C:\War3\War3.exe'} else {'C:\War3'}
            New-ItemProperty -Path $path -Name $key -PropertyType String -Value $value -Force | Out-Null
        }
    }
    New-Item -Path "$reg\Video" -Force | Out-Null
    foreach ($kv in @{reswidth=1280;resheight=720;texquality=2;modeldetail=2;colordepth=32;cinematicoverrides=0;fullscreen=0}.GetEnumerator()) {
        New-ItemProperty -Path "$reg\Video" -Name $kv.Key -PropertyType Dword -Value $kv.Value -Force | Out-Null
    }
}

function Resize-VerifiedGame($game, [int]$width, [int]$height) {
    $game.Refresh()
    $hwnd = $game.MainWindowHandle
    [uint32]$owner = 0
    if ($hwnd -eq 0 -or ![JiuDouFrame]::GetWindowThreadProcessId($hwnd,[ref]$owner) -or $owner -ne $game.Id) {return $false}
    $client = New-Object JiuDouFrame+Rect
    $outer = New-Object JiuDouFrame+Rect
    if ([JiuDouFrame]::IsZoomed($hwnd)) { [JiuDouFrame]::ShowWindow($hwnd,9) | Out-Null }
    if (![JiuDouFrame]::GetClientRect($hwnd,[ref]$client) -or ![JiuDouFrame]::GetWindowRect($hwnd,[ref]$outer)) { return $false }
    $w = $width + ($outer.right - $outer.left) - $client.right
    $h = $height + ($outer.bottom - $outer.top) - $client.bottom
    if (![JiuDouFrame]::SetWindowPos($hwnd,[IntPtr]::Zero,24,24,$w,$h,0x14)) { return $false }
    if (![JiuDouFrame]::GetClientRect($hwnd,[ref]$client) -or $client.right -ne $width -or $client.bottom -ne $height) {return $false}
    Write-GuestLog ("Checked client size {0}x{1}" -f $width,$height)
    return $true
}

function Save-GuestFrame($game, $name) {
    $game.Refresh()
    $hwnd = $game.MainWindowHandle
    # Path was checked on the launched process. Check HWND ownership per frame
    # without reloading the process's main module during OpenGL initialization.
    [uint32]$owner = 0
    if ($hwnd -eq 0 -or ![JiuDouFrame]::GetWindowThreadProcessId($hwnd,[ref]$owner) -or $owner -ne $game.Id) { return }
    $r = New-Object JiuDouFrame+Rect
    $pt = New-Object JiuDouFrame+Point
    if (![JiuDouFrame]::GetClientRect($hwnd,[ref]$r) -or ![JiuDouFrame]::ClientToScreen($hwnd,[ref]$pt)) {return}
    if ($r.right -lt 320 -or $r.bottom -lt 200) { return }
    $img = New-Object Drawing.Bitmap $r.right,$r.bottom
    $g = [Drawing.Graphics]::FromImage($img)
    try {
        $g.CopyFromScreen($pt.x,$pt.y,0,0,$img.Size)
        if ($uiProbe -or $portraitProbe) {
            $buffer = New-Object IO.MemoryStream
            try {
                $img.Save($buffer,[Drawing.Imaging.ImageFormat]::Jpeg)
                [IO.File]::WriteAllBytes("C:\JDResults\$name.jpg",$buffer.ToArray())
            } finally { $buffer.Dispose() }
        } else {
            $img.Save("C:\JDResults\$name.jpg",[Drawing.Imaging.ImageFormat]::Jpeg)
        }
    } finally { $g.Dispose(); $img.Dispose() }
}

try {
    Write-GuestLog "ExistingLogin $([Environment]::UserName) session $([Diagnostics.Process]::GetCurrentProcess().SessionId)"
    Initialize-Guest
    Add-Type -AssemblyName System.Drawing
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class JiuDouFrame {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint processId);
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int left,top,right,bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct Point { public int x,y; }
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out Rect r);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out Rect r);
    [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int how);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int height, uint flags);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref Point p);
}
'@
    [JiuDouFrame]::SetProcessDPIAware() | Out-Null
    $uiProbe = Test-Path -LiteralPath 'C:\JDInput\ui.txt'
    $portraitProbe = Test-Path -LiteralPath 'C:\JDInput\portrait.txt'
    if ($uiProbe -or $portraitProbe) {
        # Warm up the JPEG encoder in the guest, before the brief menu scenes.
        $warm = New-Object Drawing.Bitmap 16,16
        $warmBuffer = New-Object IO.MemoryStream
        try { $warm.Save($warmBuffer,[Drawing.Imaging.ImageFormat]::Jpeg) } finally { $warmBuffer.Dispose(); $warm.Dispose() }
    }
    $map = 'C:\War3\Maps\Test\Visual.w3x'
    if ($portraitProbe) { 'READY' | Set-Content C:\JDResults\seal6-capture.txt }
    Copy-Item -LiteralPath C:\JDInput\Visual.w3x -Destination $map
    $hash = (Get-FileHash -LiteralPath $map).Hash
    if ($hash -ne (Get-Content C:\JDInput\expected.txt -First 1)) { throw 'Map SHA256 mismatch' }
    Write-GuestLog "War3 $((Get-Item C:\War3\Game.dll).VersionInfo.FileVersion) SHA256 $hash"
    if (Get-Process War3 -ErrorAction SilentlyContinue) { throw 'Guest already running a game' }
    if (Get-ChildItem -Path 'C:\War3\Logs\RunVisual*.txt') { throw 'Stale test log in stage' }
    $start = Start-Process -FilePath C:\KKWE\bin\YDWEConfig.exe -WorkingDirectory C:\War3 -ArgumentList '-launchwar3','-loadfile',$map,'-window','-nowfpause','-nosound','-opengl' -WindowStyle Hidden -PassThru
    if (!$start.WaitForExit(20000)) {throw 'Launcher timeout'}
    $game = Get-Process -Id $start.ExitCode -ErrorAction Stop
    if ($game.Path -ine 'C:\War3\war3.exe') { throw 'Unexpected guest process' }
    Write-GuestLog "Guest PID $($game.Id) OpenGL"
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $seq = 0
    $phase = 0
    $sampleCount = 0
    $actors = Test-Path -LiteralPath 'C:\JDInput\actor.txt'
    $portraitStage = 0
    $events = 0
    $last = -1
    $src = $null
    $timeout = if ($portraitProbe) {205} else {135}
    while ($clock.Elapsed.TotalSeconds -lt $timeout) {
        if ($game.HasExited) { throw "Guest process exited: $($game.ExitCode)" }
        if ($portraitProbe -and $portraitStage -eq 0 -and (Resize-VerifiedGame $game 1024 768)) {$portraitStage=1}
        if (!$src) {
            $files = @(Get-ChildItem -Path 'C:\War3\Logs\RunVisual*.txt')
            if ($files.Count -gt 1) {throw 'Multiple QA logs'}
            if ($files.Count -eq 1) { $src=$files[0].FullName; Write-GuestLog $src }
        }
        if ($src -and (Get-Item $src).Length -ne $last) {
            $last=(Get-Item $src).Length
            $message=[IO.File]::ReadAllText($src)
            [IO.File]::WriteAllText('C:\JDResults\game.log',$message)
            if ($portraitProbe -and $portraitStage -eq 1 -and $message.Contains('SEAL6_PORTRAIT_OK 4:3 ')) {
                Start-Sleep -Milliseconds 350
                Save-GuestFrame $game 'seal6-1024x768'
                if (!(Test-Path C:\JDResults\seal6-1024x768.jpg)) {throw 'Missing 4:3 capture'}
                if (!(Resize-VerifiedGame $game 1600 900)) {throw 'Could not switch the guest to widescreen'}
                'DONE' | Set-Content C:\JDResults\seal6-4x3.ack
                $portraitStage=2
            }
            if ($portraitProbe -and $portraitStage -eq 2 -and $message.Contains('SEAL6_PORTRAIT_OK 16:9 ')) {
                Start-Sleep -Milliseconds 350
                Save-GuestFrame $game 'seal6-1600x900'
                if (!(Test-Path C:\JDResults\seal6-1600x900.jpg)) {throw 'Missing widescreen capture'}
                'DONE' | Set-Content C:\JDResults\seal6-16x9.ack
                $portraitStage=3
            }
            $samples=[regex]::Matches($message,'(?m)^FX_SAMPLE \w+')
            if ($samples.Count -gt $sampleCount) {
                $sampleCount=$samples.Count
                Write-GuestLog "$($samples[$sampleCount-1].Value) at frame $seq"
            }
            if ($actors -or $uiProbe) {
                $lines=[regex]::Matches($message,'(?m)^(ACTOR|UI_SAMPLE) [^\r\n]+')
                while ($events -lt $lines.Count) {
                    Write-GuestLog "$($lines[$events].Value) at frame $seq"
                    $events++
                }
            }
            $count=[regex]::Matches($message,'(?m)^VISUAL ').Count
            if ($count -ne $phase) { $phase=$count; Write-GuestLog "Phase $phase at frame $seq" }
            if ($message -match 'VISUAL FAIL|\[ERROR\]|stack traceback:') {throw 'Lua error, inspect game.log'}
        }
        $tag='p{0}-{1:D4}' -f $phase,$seq
        $begin=$clock.ElapsedMilliseconds
        if (!$portraitProbe) { Save-GuestFrame $game $tag }
        if ($uiProbe -and ($clock.ElapsedMilliseconds - $begin) -gt 1500) {
            Write-GuestLog "Slow capture $tag $($clock.ElapsedMilliseconds - $begin) ms"
        }
        $seq++
        if ($phase -ge 6) { break }
        Start-Sleep -Milliseconds $(if ($phase -eq 0 -and !$uiProbe) {450} elseif ($actors) {25} else {125})
    }
    if ($phase -ne 6 -or $message -notmatch '(?m)^BOOT Visual\w*') { throw "Incomplete QA sequence: $phase" }
    if ($portraitProbe -and $portraitStage -ne 3) { throw "Incomplete two-size capture: $portraitStage" }
    Write-GuestLog 'End of automated route'
    'DONE' | Set-Content C:\JDResults\result.txt
} catch {
    Write-GuestLog "$_ $($_.ScriptStackTrace)"
    if ($game -and !$game.HasExited) {try { Save-GuestFrame $game 'error' } catch {}}
    'FAILED' | Set-Content C:\JDResults\result.txt
    exit 1
}
