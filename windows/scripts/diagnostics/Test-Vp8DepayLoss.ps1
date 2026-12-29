#requires -Version 7.0
# Lab for docs/windows-media-failures.md: one VP8 RTP stream with packet loss, decoded by one depayloader per variant; runs in the image under test.
[CmdletBinding()]
param([string]$Nonce = '')
$ErrorActionPreference = 'Stop'

$logDir = 'C:\probe\depay-loss'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
# rtpvp8depay2:7 logs every packet and frame the Rust depayloader handles; the C one logs at 5.
$debug = '1,rtpbasedepay2:4,rtpvp8depay2:7,rtpvp8depay:5,rtpjitterbuffer:4,vp8dec:3'
$variants = [ordered]@{
    'rust-default'  = @('rtpvp8depay2')
    'rust-reqkey'   = @('rtpvp8depay2', 'request-keyframe=true')
    'c-default'     = @('rtpvp8depay')
}
$markers = [ordered]@{
    waiting     = 'Waiting for start of picture'
    seqgap      = 'Got seqnum'
    discont     = 'Got discontinuity|Discontinuity, flushing'
    lostEvent   = 'RTPPacketLost|lost event'
    keyreq      = 'Requesting keyframe'
    finishKey   = 'Finishing keyframe'
    finishDelta = 'Finishing delta-frame'
}

function Invoke-LossRun([string]$Name, [string[]]$Depay, [double]$Drop, [string]$Decoder, [int]$Run) {
    $base = Join-Path $logDir ("$($Name)-$Decoder-drop$([int]($Drop * 100))-run$Run")
    # webrtcsrc autoplugs the depayloader through decodebin3; the lab reproduces that when asked.
    $decodeChain = if ($Decoder -eq 'decodebin3') { @('decodebin3', '!', 'videoconvert', '!', 'video/x-raw,format=I420') } else { @('vp8dec') }
    $dropArg = 'drop-probability=' + $Drop.ToString([Globalization.CultureInfo]::InvariantCulture)
    # Packets are dropped before the jitter buffer, which then emits GstRTPPacketLost like webrtcbin does.
    $pipeline = @('videotestsrc', 'is-live=true', 'num-buffers=300', '!', 'video/x-raw,width=320,height=240,framerate=30/1', '!',
        'vp8enc', 'deadline=1', 'keyframe-max-dist=100000', '!', 'rtpvp8pay', 'mtu=1200', '!',
        'identity', $dropArg, '!', 'rtpjitterbuffer', 'do-lost=true', 'latency=100', '!') +
        $Depay + @('!') + $decodeChain + @('!', 'filesink', ('location=' + ("$base.yuv" -replace '\\', '/')))
    $env:GST_DEBUG = $debug
    try {
        $proc = Start-Process -FilePath 'gst-launch-1.0' -ArgumentList $pipeline -NoNewWindow -PassThru `
            -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err"
        $finished = $proc.WaitForExit(90000)
        if (-not $finished) { $proc.Kill($true) }
    } finally {
        Remove-Item Env:GST_DEBUG -ErrorAction SilentlyContinue
    }
    $text = (Get-Content -LiteralPath "$base.err" -Raw -ErrorAction SilentlyContinue)
    # I420 at 320x240 is 115200 bytes a frame; the decoder's output is what the file holds.
    $bytes = if (Test-Path -LiteralPath "$base.yuv") { (Get-Item -LiteralPath "$base.yuv").Length } else { 0 }
    $frames = [math]::Floor($bytes / 115200)
    $counts = foreach ($key in $markers.Keys) { "$key=$(@([regex]::Matches($text, $markers[$key])).Count)" }
    $errors = @(Get-Content -LiteralPath "$base.err" -ErrorAction SilentlyContinue | Where-Object { $_ -match 'ERROR:|panicked|assertion|Failed to decode' })
    $exit = if ($finished) { $proc.ExitCode } else { 'timeout' }
    Write-Output "[diag] $Name $Decoder drop=$Drop run ${Run}: frames=$frames bytes=$bytes exit=$exit $($counts -join ' ') errors=$($errors.Count)"
    foreach ($line in @($errors | Select-Object -First 2)) { Write-Output "[diag] $Name error| $($line.Trim())" }
}

foreach ($drop in 0.02, 0.10) {
    foreach ($name in $variants.Keys) {
        foreach ($run in 1..2) { Invoke-LossRun -Name $name -Depay $variants[$name] -Drop $drop -Decoder 'decodebin3' -Run $run }
    }
}
