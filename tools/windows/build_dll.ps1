# Builds GMNFC.dll with CMake (Visual Studio 2022) and runs the test of the reader's worker.
#   powershell -File tools\windows\build_dll.ps1 [-Tools <folder with cmake\bin and ninja, when they are not in PATH>]
param([string]$Root = (Resolve-Path "$PSScriptRoot\..\..").Path, [string]$Tools = '')
$ErrorActionPreference = 'Continue'
if ($Tools) { $env:PATH = "$((Get-ChildItem $Tools -Directory -Filter 'cmake*' | Select-Object -Last 1).FullName)\bin;$Tools\ninja;$env:PATH" }
Set-Location "$Root\source\GMNFC_gml\extensions\GMNFC\source"
cmake --preset win-x64-release 2>&1 | Select-Object -Last 3
cmake --build --preset win-x64-release 2>&1 | Select-String -Pattern 'error|warning C|-> |FAILED' | Select-Object -First 60
Get-ChildItem ..\*.dll | Select-Object Name, Length | Format-Table -AutoSize | Out-String
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath
$t = "$Root\tests\native"
Set-Content "$t\t.cmd" -Encoding ascii -Value "@call `"$vs\VC\Auxiliary\Build\vcvars64.bat`" >nul`r`n@cd /d `"$t`"`r`n@cl /nologo /std:c++17 /EHsc /W4 /utf-8 /I `"$Root\source\GMNFC_gml\extensions\GMNFC\source\src\native`" test_reader.cpp `"$Root\source\GMNFC_gml\extensions\GMNFC\source\src\native\nfc_reader.cpp`" `"$Root\source\GMNFC_gml\extensions\GMNFC\source\src\native\nfc_pcsc.cpp`" /Fe:t.exe && t.exe"
cmd /c "$t\t.cmd"
