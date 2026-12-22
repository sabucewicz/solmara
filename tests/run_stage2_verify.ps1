param(
    [string]$CaptureDir = "screenshots/stage2",
    [string]$Preset = "high",
    [string]$GI = "sdfgi",
    [string]$Shots = "sunset,night,rain_night,beach_sunset,alley_detail,overview,night_hud",
    [switch]$BenchmarkAll,
    [switch]$ImportFirst
)

$ErrorActionPreference = "Stop"
$ws = "c:\Users\stana\Projects\gta_preview"
$godot = Join-Path $ws ".tools\godot\Godot_v4.8-stable_win64_console.exe"

if ($ImportFirst) {
    Write-Output "=== IMPORTING ASSETS HEADLESS (Godot 4.8) ==="
    & $godot --headless --path $ws --import --quit
    Write-Output "Import exit code: $LASTEXITCODE"
}

New-Item -ItemType Directory -Force -Path (Join-Path $ws "screenshots") | Out-Null

# Measure baseline NVIDIA VRAM before launch
$vramBefore = (nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits).Trim()
Write-Output "NVIDIA VRAM before launch: $vramBefore MiB"

# Use --fullscreen on native 1920x1080 display so captures & benchmarks run at exact 1920x1080!
$argsList = @("--path", $ws, "--fullscreen", "--resolution", "1920x1080", "--")
if ($BenchmarkAll) {
    $argsList += "--benchmark-dir=$CaptureDir"
    $argsList += "--preset=$Preset"
    $argsList += "--gi=$GI"
} else {
    $argsList += "--capture-dir=$CaptureDir"
    $argsList += "--preset=$Preset"
    $argsList += "--gi=$GI"
    $argsList += "--shots=$Shots"
}

Write-Output "Launching Godot 4.8: $godot $($argsList -join ' ')"
$proc = Start-Process -FilePath $godot -ArgumentList $argsList -PassThru -NoNewWindow -RedirectStandardOutput "$ws\screenshots\tmp_stdout.log" -RedirectStandardError "$ws\screenshots\tmp_stderr.log"

$peakVram = [int]$vramBefore
while (-not $proc.HasExited) {
    Start-Sleep -Milliseconds 350
    try {
        $cur = [int]((nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits).Trim())
        if ($cur -gt $peakVram) { $peakVram = $cur }
    } catch {}
}

Write-Output "Godot ExitCode: $($proc.ExitCode)"
Write-Output "NVIDIA Peak Total VRAM: $peakVram MiB (Delta over idle: $($peakVram - [int]$vramBefore) MiB)"
Write-Output "=== STDOUT ==="
if (Test-Path "$ws\screenshots\tmp_stdout.log") { Get-Content "$ws\screenshots\tmp_stdout.log" }
Write-Output "=== STDERR ==="
if (Test-Path "$ws\screenshots\tmp_stderr.log") { Get-Content "$ws\screenshots\tmp_stderr.log" }
