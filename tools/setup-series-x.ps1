# Reproduce the pinned runtime beside, never inside, the source checkout.
[CmdletBinding()]
param(
    [string]$Workspace,
    [string]$GameDirectory
)
$ErrorActionPreference = 'Stop'
if (-not $Workspace) { $Workspace = Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }
$version = 'amd-4.6.1'
$file = 'larp-amd-4.6.1.zip'
$sha256 = '6038e5e303c7c490bf4d4977410b5cc571e04837583ec04da2988203399d797d'
$Workspace = [IO.Path]::GetFullPath($Workspace)
$source = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)).TrimEnd('\')
if ($Workspace -eq $source -or $Workspace.StartsWith($source + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The runtime, game files, caches and saves must be outside the source checkout.'
}
if ($GameDirectory) {
    $GameDirectory = (Resolve-Path -LiteralPath $GameDirectory).Path
    for ($ancestor = [IO.DirectoryInfo]$GameDirectory; $ancestor; $ancestor = $ancestor.Parent) {
        if (Test-Path -LiteralPath (Join-Path $ancestor.FullName '.larp-root')) {
            throw 'Game files must be outside the source checkout.'
        }
    }
    foreach ($required in @('game_scarlett_master.exe', 'appdata0.rpf', 'common.rpf', 'levels.rpf', 'data\ttdb\graphics\ttdb_graphics.ttpf')) {
        if (-not (Test-Path -LiteralPath (Join-Path $GameDirectory $required) -PathType Leaf)) {
            throw "Missing game file: $required"
        }
    }
    if ((Get-Item -LiteralPath (Join-Path $GameDirectory 'data\ttdb\graphics\ttdb_graphics.ttpf')).Length -ne 34411776) {
        throw 'ttdb_graphics.ttpf does not match the documented 34,411,776-byte size.'
    }
}
$downloads = Join-Path $Workspace 'downloads'
$runtime = Join-Path $Workspace "runtime\$version"
New-Item -ItemType Directory -Force $downloads | Out-Null
$archive = Join-Path $downloads $file
if (-not (Test-Path -LiteralPath $archive)) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest "https://github.com/iceboerg00/larp-amd/releases/download/$version/$file" -OutFile $archive -UseBasicParsing
}
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -ne $sha256) {
    throw 'Release checksum mismatch. The archive was not extracted.'
}
if (-not (Test-Path -LiteralPath $runtime)) {
    Expand-Archive -LiteralPath $archive -DestinationPath $runtime
}
foreach ($required in @('launcher.cmd', 'series-x.cmd', 'options.ini', 'BUILD.txt', 'bin\larp.exe', 'bin\launch.ps1', 'bin\SDL3.dll', 'bin\dlss\nvngx_dlss.dll', 'bin\dlss\nvngx_dlssg.dll', 'bin\D3D12\D3D12Core.dll')) {
    if (-not (Test-Path -LiteralPath (Join-Path $runtime $required) -PathType Leaf)) {
        throw "Incomplete runtime: $required. Extract into a new folder; existing files were preserved."
    }
}
if (-not (Get-Content -LiteralPath (Join-Path $runtime 'BUILD.txt') -Raw).Contains('tag amd-4.6.1, commit 42f2cf5')) {
    throw 'The existing runtime has an unexpected build identity.'
}
if (-not (Get-ChildItem -LiteralPath (Join-Path $runtime 'bin\shader-replace') -Filter '*.dxil' -ErrorAction SilentlyContinue)) {
    throw 'Replacement shaders are missing.'
}
foreach ($dir in @('cache', 'data\7952987A', 'logs')) {
    New-Item -ItemType Directory -Force (Join-Path $runtime $dir) | Out-Null
}
# Pin the requested console. Existing graphics settings are deliberately preserved.
Set-Content -LiteralPath (Join-Path $runtime 'launcher.ini') -Value 'x' -Encoding ascii
$settings = Join-Path $runtime 'data\7952987A\settings.ini'
if (-not (Test-Path -LiteralPath $settings)) {
    $preset = @'
[picture]
resolution = default
frame_rate = 60
upscaler = dlss
upscaler_mode = balanced
frame_generation = 2x
frame_generator = dlss
reflex = on
texture_detail = full
language = en
'@
    [IO.File]::WriteAllText($settings, $preset + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
}
if ($GameDirectory) {
    Set-Content -LiteralPath (Join-Path $runtime 'game-dir.txt') -Value $GameDirectory -Encoding utf8
}
Write-Output "Release archive verified: $sha256"
Write-Output "Runtime ready: $runtime"
Write-Output 'Console: Xbox Series X. Initial graphics preset: NVIDIA DLSS Balanced, DLSS 2x, Reflex, 60 fps cap.'
Write-Output 'Existing graphics settings, saves and cache are preserved.'
if (-not (Test-Path -LiteralPath (Join-Path $runtime 'game-dir.txt'))) {
    Write-Output 'Game folder pending: select it with launcher.cmd Browse, or rerun with -GameDirectory.'
}
Write-Output 'NVIDIA: run bin\larp.exe nv-profile --mb 2048 in Administrator PowerShell, then verify with nv-profile.'
