# Loaded by the development launch script AFTER it clears inherited LARP_*.
$devFile = Join-Path $here 'development.ini'
$dev = @{ root_signature_cache = 'on'; worker_budget = 'balanced'; pipeline_play_workers = 'auto'; storage_play_workers = 'auto'; frame_pacing = 'title' }
if (Test-Path -LiteralPath $devFile) {
    foreach ($line in Get-Content -LiteralPath $devFile) {
        $text = ($line -replace '[;#].*$', '').Trim()
        if (-not $text) { continue }
        $key, $value = $text -split '=', 2 | ForEach-Object { $_.Trim().ToLowerInvariant() }
        if ($null -eq $value -or -not $dev.ContainsKey($key)) { throw "Invalid development setting: $line" }
        $dev[$key] = $value
    }
}
if ($dev.root_signature_cache -notin 'on', 'off') { throw 'root_signature_cache is on or off' }
if ($dev.worker_budget -notin 'balanced', 'off') { throw 'worker_budget is balanced or off' }
if ($dev.frame_pacing -notin 'title', 'uncap') { throw 'frame_pacing is title or uncap' }
if ($dev.frame_pacing -eq 'uncap') {
    $env:LARP_FRAME_RATE = 'uncap'
    Write-Host 'Development: uncapped frame pacing (options.ini frame_rate must be default)'
}
foreach ($key in 'pipeline_play_workers', 'storage_play_workers') {
    if ($dev[$key] -notmatch '^(auto|[1-9]|[12][0-9]|3[0-2])$') { throw "$key is auto or 1..32" }
}
if ($env:LARPDEV_FOUR_WORKERS -eq '1') {
    # One-run comparison against the normal balanced profile on the 13900K.
    $dev.worker_budget = 'balanced'
    $dev.pipeline_play_workers = '4'
}
$env:LARP_ROOT_SIGNATURE_CACHE = if ($dev.root_signature_cache -eq 'on') { '1' } else { '0' }
$env:LARP_WORKER_BUDGET = $dev.worker_budget
if ($dev.pipeline_play_workers -ne 'auto') { $env:LARP_PIPELINE_PLAY_WORKERS = $dev.pipeline_play_workers }
if ($dev.storage_play_workers -ne 'auto') { $env:LARP_DSTORAGE_PLAY_WORKERS = $dev.storage_play_workers }
Write-Host "Development: root cache $($dev.root_signature_cache); worker budget $($dev.worker_budget); gameplay pipeline/storage workers $($dev.pipeline_play_workers)/$($dev.storage_play_workers)"
