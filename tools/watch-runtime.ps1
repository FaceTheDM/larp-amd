[CmdletBinding()]
param(
    [string]$RuntimeDirectory = 'D:\GTA6\runtime\amd-4.6.1',
    [string]$OutputDirectory,
    [ValidateRange(10, 86400)][int]$DurationSeconds = 21600,
    [switch]$Background
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$RuntimeDirectory = (Resolve-Path -LiteralPath $RuntimeDirectory).Path
$gameExe = Join-Path $RuntimeDirectory 'bin\larp.exe'
if (-not (Test-Path -LiteralPath $gameExe)) { throw "Missing runtime: $gameExe" }
if (-not $OutputDirectory) {
    $OutputDirectory = Join-Path (Split-Path (Split-Path $RuntimeDirectory)) ('diagnostics\watch-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
}
$null = New-Item -ItemType Directory -Path $OutputDirectory -Force
$OutputDirectory = (Resolve-Path -LiteralPath $OutputDirectory).Path
if ($Background) {
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -RuntimeDirectory "{1}" -OutputDirectory "{2}" -DurationSeconds {3}' -f $PSCommandPath, $RuntimeDirectory, $OutputDirectory, $DurationSeconds
    $worker = Start-Process powershell.exe -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $OutputDirectory 'worker.stdout.txt') -RedirectStandardError (Join-Path $OutputDirectory 'worker.stderr.txt')
    Write-Output "Watchdog PID: $($worker.Id)"
    Write-Output "Capture: $OutputDirectory"
    Write-Output "Stop: create an empty file named STOP in that capture folder."
    return
}

function Write-Record([string]$FileName, $Record) {
    $Record | ConvertTo-Json -Depth 6 -Compress | Add-Content -LiteralPath (Join-Path $OutputDirectory $FileName) -Encoding UTF8
}
function Copy-Evidence([string]$Destination) {
    $null = New-Item -ItemType Directory -Path $Destination -Force
    $files = @(Get-ChildItem -LiteralPath (Join-Path $RuntimeDirectory 'logs') -File -ErrorAction SilentlyContinue)
    foreach ($relative in @('options.ini', 'launcher.ini', 'BUILD.txt', 'data\7952987A\settings.ini', 'data\7952987A\crashes.log')) {
        $file = Get-Item -LiteralPath (Join-Path $RuntimeDirectory $relative) -ErrorAction SilentlyContinue
        if ($file) { $files += $file }
    }
    foreach ($file in $files) {
        try { Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $Destination $file.Name) -Force }
        catch { Write-Record 'errors.jsonl' @{utc=[DateTime]::UtcNow.ToString('o'); operation='snapshot'; message=$_.Exception.Message} }
    }
}
$eventIds = @{}
function Copy-Events([datetime]$Since) {
    foreach ($logName in @('System', 'Application')) {
        $filter = @{LogName=$logName; StartTime=$Since}
        if ($logName -eq 'System') { $filter.Level = @(1,2,3) }
        else { $filter.Id = @(1000,1001,1002) }
        foreach ($event in @(Get-WinEvent -FilterHashtable $filter -MaxEvents 200 -ErrorAction SilentlyContinue)) {
            $key = "$logName/$($event.RecordId)"
            if (-not $eventIds.ContainsKey($key)) {
                $eventIds[$key] = $true
                Write-Record 'windows-events.jsonl' @{utc=$event.TimeCreated.ToUniversalTime().ToString('o'); log=$logName; id=$event.Id; provider=$event.ProviderName; recordId=$event.RecordId; message=$event.Message}
            }
        }
    }
}

$started = Get-Date
$deadline = $started.AddSeconds($DurationSeconds)
$stateFile = Join-Path $OutputDirectory 'status.json'
$stopFile = Join-Path $OutputDirectory 'STOP'
$smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
$tracked = @{}
$lastCpu = @{}
$capture = Join-Path $OutputDirectory 'before-watch'
Copy-Evidence $capture
Copy-Events $started.AddHours(-2)
@{
    startedUtc=$started.ToUniversalTime().ToString('o'); runtime=$RuntimeDirectory; watchdogPid=$PID
    intervalSeconds=5; durationSeconds=$DurationSeconds
    notes='Five-second resource samples and existing runtime frame/pipeline logs; not per-frame ETW. Does not change settings, restart the game, or collect saves. STOP ends capture. Process exit alone is not classified as a crash.'
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $OutputDirectory 'capture.json') -Encoding UTF8
try {
    Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion | ConvertTo-Json | Set-Content (Join-Path $OutputDirectory 'gpu-info.json') -Encoding UTF8
    $nextEvents = Get-Date
    while ((Get-Date) -lt $deadline -and -not (Test-Path -LiteralPath $stopFile)) {
        $now = Get-Date
        $processes = @(Get-Process -Name larp -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $gameExe })
        $live = @{}
        foreach ($game in $processes) {
            $key = "$($game.Id)-$($game.StartTime.Ticks)"
            $live[$key] = $true
            if (-not $tracked.ContainsKey($key)) {
                $capture = Join-Path $OutputDirectory ('run-' + $game.Id + '-' + $game.StartTime.ToString('yyyyMMdd-HHmmss'))
                $tracked[$key] = @{process=$game; folder=$capture}
                # Hold a process handle so its exit code remains available after termination.
                $null = $game.Handle
                Write-Record 'process-events.jsonl' @{utc=$now.ToUniversalTime().ToString('o'); event='observed'; pid=$game.Id; startUtc=$game.StartTime.ToUniversalTime().ToString('o'); path=$game.Path}
            }
            $cpu = $game.TotalProcessorTime.TotalSeconds
            $oneCorePercent = $null
            if ($lastCpu.ContainsKey($key)) {
                $delta = ($now - $lastCpu[$key].time).TotalSeconds
                if ($delta -gt 0) { $oneCorePercent = [Math]::Round(100 * ($cpu - $lastCpu[$key].cpu) / $delta, 2) }
            }
            $lastCpu[$key] = @{time=$now; cpu=$cpu}
            Write-Record 'process-samples.jsonl' @{utc=$now.ToUniversalTime().ToString('o'); pid=$game.Id; cpuPercentOneCore=$oneCorePercent; workingSetBytes=$game.WorkingSet64; privateBytes=$game.PrivateMemorySize64; handles=$game.HandleCount; threads=$game.Threads.Count}
            Copy-Evidence $tracked[$key].folder
        }
        foreach ($key in @($tracked.Keys)) {
            if (-not $live.ContainsKey($key)) {
                $entry = $tracked[$key]
                $exitCode = $null
                try { $entry.process.Refresh(); if ($entry.process.HasExited) { $exitCode=$entry.process.ExitCode } } catch { }
                Copy-Evidence $entry.folder
                Write-Record 'process-events.jsonl' @{utc=[DateTime]::UtcNow.ToString('o'); event='exited'; pid=$entry.process.Id; exitCode=$exitCode}
                $entry.process.Dispose()
                $tracked.Remove($key)
                $lastCpu.Remove($key)
            }
        }
        try {
            $memory = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
            $cpuLoad = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'"
            $disk = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'"
            Write-Record 'system-samples.jsonl' @{utc=[DateTime]::UtcNow.ToString('o'); cpuPercent=$cpuLoad.PercentProcessorTime; availableMB=$memory.AvailableMBytes; committedBytes=$memory.CommittedBytes; commitLimit=$memory.CommitLimit; pagesInputPerSecond=$memory.PagesInputPersec; diskReadBytesPerSecond=$disk.DiskReadBytesPersec; diskWriteBytesPerSecond=$disk.DiskWriteBytesPersec; diskQueue=$disk.CurrentDiskQueueLength}
        } catch { Write-Record 'errors.jsonl' @{utc=[DateTime]::UtcNow.ToString('o'); operation='system-sample'; message=$_.Exception.Message} }
        if ($smi -and $processes.Count -gt 0) {
            $gpuRows = @(& $smi.Source '--query-gpu=index,utilization.gpu,utilization.memory,memory.used,memory.total,temperature.gpu,power.draw,clocks.gr,clocks.mem,pstate' '--format=csv,noheader,nounits' 2>&1 | ForEach-Object { "$_" })
            Write-Record 'gpu-samples.jsonl' @{utc=[DateTime]::UtcNow.ToString('o'); fields='index,gpuPercent,memoryControllerPercent,vramUsedMiB,vramTotalMiB,temperatureC,powerW,graphicsMHz,memoryMHz,pstate'; exitCode=$LASTEXITCODE; rows=$gpuRows}
        }
        if ($now -ge $nextEvents) { Copy-Events $now.AddMinutes(-2); $nextEvents=$now.AddSeconds(60) }
        @{state='watching'; heartbeatUtc=[DateTime]::UtcNow.ToString('o'); watchdogPid=$PID; gamePids=@($processes | ForEach-Object {$_.Id}); latestCapture=$capture} | ConvertTo-Json | Set-Content -LiteralPath $stateFile -Encoding UTF8
        Start-Sleep -Seconds 5
    }
} finally {
    foreach ($entry in $tracked.Values) { Copy-Evidence $entry.folder; $entry.process.Dispose() }
    Copy-Events $started.AddMinutes(-1)
    @{state='stopped'; heartbeatUtc=[DateTime]::UtcNow.ToString('o'); watchdogPid=$PID} | ConvertTo-Json | Set-Content -LiteralPath $stateFile -Encoding UTF8
}
