# Exports the demo for HTML5 with Igor, from a copy of the project.
#   powershell -File tools\web\build_html5.ps1 -Out <new work folder> [-Project <GMNFC.yyp>] [-Config Autotest]
# Result: <Out>\site, log: <Out>\build.log
param([Parameter(Mandatory = $true)][string]$Out, [string]$Project = '', [string]$Config = 'Default')
$ErrorActionPreference = 'Continue'
if (Test-Path "$Out\proj") { 'give a new folder'; exit 1 }   # a stale cache runs old GML
if (-not $Project) { $Project = (Resolve-Path "$PSScriptRoot\..\..\source\GMNFC_gml\GMNFC.yyp").Path }
$rt = (Get-ChildItem 'C:\ProgramData\GameMakerStudio2\Cache\runtimes' -Directory -Filter 'runtime-*' | Sort-Object { [version]($_.Name -replace 'runtime-', '') } -Descending | Select-Object -First 1).FullName
$uf = (Get-ChildItem "$env:APPDATA\GameMakerStudio2" -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'licence.plist') } | Select-Object -First 1).FullName
New-Item -ItemType Directory -Force "$Out\proj", "$Out\site", "$Out\zip" | Out-Null
robocopy (Split-Path $Project -Parent) "$Out\proj" /E /NFL /NDL /NJH /NJS /NP /XD out third_party | Out-Null
Push-Location $Out
& "$rt\bin\igor\windows\x64\Igor.exe" -j=4 "/uf=$uf" "/rp=$rt" "/project=$Out\proj\$(Split-Path $Project -Leaf)" "/cache=$Out\cache" "/temp=$Out\temp" "/of=$Out\zip\game.zip" "/tf=$Out\zip\game.zip" /runtime=VM "/config=$Config" -- HTML5 zip *> "$Out\build.log"
Pop-Location
# the zip has a folder of its own: Igor zips everything beside it, the open log too
if (Test-Path "$Out\zip\game.zip") { tar -xf "$Out\zip\game.zip" -C "$Out\site" }
if (-not (Test-Path "$Out\site\index.html")) { 'COMPILE FAILED'; Select-String -Path "$Out\build.log" -Pattern 'error' | ForEach-Object { $_.Line } | Select-Object -Unique -First 30; exit 1 }
'site ok'
