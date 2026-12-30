# Makes DeskMeter-Manual.pdf from Manual.html with Edge or Brave. Run it again after a change.
param($Out = (Join-Path (Split-Path $PSScriptRoot) 'DeskMeter-Manual.pdf'))
$browser = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\BraveSoftware\Brave-Browser\Application\brave.exe" | Where-Object { Test-Path $_ } | Select-Object -First 1
$temp = Join-Path $env:TEMP "DeskMeterManual$PID"
$url = 'file:///' + "$PSScriptRoot\Manual.html".Replace('\', '/').Replace(' ', '%20')
$p = Start-Process $browser -PassThru -ArgumentList '--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=`"$temp`"", '--no-pdf-header-footer', '--generate-pdf-document-outline', "--print-to-pdf=`"$Out`"", "`"$url`""
if (-not $p.WaitForExit(60000)) { Stop-Process -Id $p.Id -Force; throw 'The browser did not finish' }
Get-Item $Out | Select-Object Name, Length
