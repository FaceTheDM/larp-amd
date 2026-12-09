[CmdletBinding()]
param([ValidateSet('release', 'diag', 'tracy')][string]$Profile = 'release')
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
Push-Location $repo
try {
    $toolchain = '+1.98.1-x86_64-pc-windows-msvc'
    $buildArgs = @($toolchain, 'build', '--locked', '--profile', $Profile, '-p', 'larp')
    if ($Profile -eq 'diag') { $buildArgs += @('--features', 'diagnostics') }
    if ($Profile -eq 'tracy') { $buildArgs += @('--features', 'tracy') }
    & rtk cargo @buildArgs
    if ($LASTEXITCODE -ne 0) { throw "Build failed with exit code $LASTEXITCODE" }
    Write-Output "Built $repo\target\$Profile\larp.exe; replacement shaders: $repo\target\shader-replace"
} finally {
    Pop-Location
}
