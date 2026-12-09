[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$workspace = Split-Path -Parent $repo
if ((Split-Path -Leaf $workspace) -ne 'larp-amd-development') {
    throw 'This deployment helper only writes into the isolated larp-amd-development workspace.'
}
$runtime = Join-Path $workspace 'runtime\amd-4.6.1'
$binary = Join-Path $repo 'target\release\larp.exe'
$shaders = Join-Path $repo 'target\shader-replace'
if (-not (Test-Path -LiteralPath $binary) -or -not (Get-ChildItem -LiteralPath $shaders -Filter '*.dxil')) {
    throw 'Build the release executable and replacement shaders before deploying.'
}
$launch = Join-Path $runtime 'bin\launch.ps1'
$text = [IO.File]::ReadAllText($launch)
$marker = '# Development tuning (isolated workspace only).'
if (-not $text.Contains($marker)) {
    $anchor = 'Get-ChildItem env:LARP_* | ForEach-Object { Remove-Item "env:$($_.Name)" }'
    if (-not $text.Contains($anchor)) { throw 'Unexpected launcher: inherited-environment cleanup was not found.' }
    $text = $text.Replace($anchor, $anchor + "`r`n" + $marker + "`r`n" + '. (Join-Path $bin ''development-tuning.ps1'')')
}
$tokens = $null
$parseErrors = $null
$null = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
Copy-Item -LiteralPath $binary -Destination (Join-Path $runtime 'bin\larp.exe') -Force
Copy-Item -Path (Join-Path $shaders '*') -Destination (Join-Path $runtime 'bin\shader-replace') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'development-tuning.ps1') -Destination (Join-Path $runtime 'bin\development-tuning.ps1') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'series-x-four-workers.cmd') -Destination $runtime -Force
[IO.File]::WriteAllText($launch, $text, (New-Object System.Text.UTF8Encoding($false)))
$ini = Join-Path $runtime 'development.ini'
if (-not (Test-Path -LiteralPath $ini)) {
    @'
; Development switches. Restart the game after changes.
; on/off: share identical root signatures; off restores uncached creation.
root_signature_cache = on
; balanced/off: limit gameplay workers; full pools remain available during loading.
worker_budget = balanced
; auto = logical processors / 4, capped at 8 per pool. Or 1..32.
pipeline_play_workers = auto
storage_play_workers = auto
'@ | Set-Content -LiteralPath $ini -Encoding ascii
}
Push-Location $repo
try {
    $commit = & rtk proxy git rev-parse HEAD
    if ($LASTEXITCODE -ne 0) { throw 'Cannot identify source commit.' }
    $version = & $binary --version
    if ($LASTEXITCODE -ne 0) { throw 'Deployed executable did not report its version.' }
    @(
        'Local Series X development build (not the upstream release executable).'
        "Version: $version"
        "Source checkout commit at deployment: $commit"
        'If the checkout has uncommitted changes, the commit alone does not identify the build.'
        ('Executable SHA256: ' + (Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash)
        'Matching replacement shaders copied from this checkout target\shader-replace.'
        'Test instructions: repo\plan\TESTING.md in the development workspace.'
    ) | Set-Content -LiteralPath (Join-Path $runtime 'BUILD.txt') -Encoding utf8
} finally { Pop-Location }
Write-Output "Deployed only into $runtime"
