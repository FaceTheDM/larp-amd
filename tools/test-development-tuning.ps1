# Tests the actual launch-time parser without starting a game or changing settings.
$ErrorActionPreference = 'Stop'
$helper = Join-Path $PSScriptRoot 'development-tuning.ps1'
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('larp-dev-check-' + [guid]::NewGuid().ToString('N'))
$saved = @{}
foreach ($entry in Get-ChildItem env:LARP_*) { $saved[$entry.Name] = $entry.Value }
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
    $here = $scratch
    Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
    . $helper
    if ($env:LARP_ROOT_SIGNATURE_CACHE -ne '1' -or $env:LARP_WORKER_BUDGET -ne 'balanced') {
        throw 'Default development settings did not apply.'
    }
    @'
root_signature_cache = off
worker_budget = off
pipeline_play_workers = 3
storage_play_workers = 6
'@ | Set-Content -LiteralPath (Join-Path $scratch 'development.ini') -Encoding ascii
    . $helper
    if ($env:LARP_ROOT_SIGNATURE_CACHE -ne '0' -or $env:LARP_WORKER_BUDGET -ne 'off' -or
        $env:LARP_PIPELINE_PLAY_WORKERS -ne '3' -or $env:LARP_DSTORAGE_PLAY_WORKERS -ne '6') {
        throw 'Rollback switches or explicit concurrency settings did not apply.'
    }
    foreach ($bad in @('pipeline_play_workers = 99', 'unknown = on', 'root_signature_cache = maybe')) {
        Set-Content -LiteralPath (Join-Path $scratch 'development.ini') -Value $bad -Encoding ascii
        $rejected = $false
        try { . $helper } catch { $rejected = $true }
        if (-not $rejected) { throw "Invalid development setting was accepted: $bad" }
    }
    Set-Content -LiteralPath (Join-Path $scratch 'development.ini') -Value 'frame_pacing = uncap' -Encoding ascii
    . $helper
    if ($env:LARP_FRAME_RATE -ne 'uncap') { throw 'Uncapped frame pacing did not apply.' }
    Write-Output 'Development tuning: defaults, rollback, explicit limits and invalid settings passed.'
} finally {
    # Delete only the single test-owned file, then its empty directory.
    $file = Join-Path $scratch 'development.ini'
    if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
    Remove-Item -LiteralPath $scratch
    Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
    foreach ($key in $saved.Keys) { Set-Item "env:$key" $saved[$key] }
}
