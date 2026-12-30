# Builds DeskMeter.exe, DeskMeterDesigner.exe and DeskMeterSensor.exe.    .\Build.ps1 -PureBasic "D:\PB"   if PureBasic is not found by itself
param([string]$PureBasic)
$compiler = @($PureBasic, $env:PUREBASIC_HOME, "$env:LOCALAPPDATA\Programs\PureBasic", "$env:ProgramFiles\PureBasic") | Where-Object { $_ } |
    ForEach-Object { Join-Path $_ "Compilers\pbcompiler.exe" } | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $compiler) { Write-Host "PureBasic was not found. Use -PureBasic with its folder."; exit 1 }
foreach ($name in "DeskMeter", "DeskMeterDesigner", "DeskMeterSensor") {
    & $compiler "$PSScriptRoot\$name.pb" /THREAD /DPIAWARE /XP /QUIET /OUTPUT "$PSScriptRoot\$name.exe"
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
exit 0
