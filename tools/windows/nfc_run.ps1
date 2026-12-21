# Builds the GMNFC demo with Igor and runs its autotest (GMNFC_AUTOTEST=1). Must run in the desktop session
# (see nfc_task.ps1). Usage: nfc_run.ps1 -Root <repo folder> -Work <scratch folder>
param([string]$Root = (Resolve-Path "$PSScriptRoot\..\..").Path, [string]$Work = "$env:TEMP\GMNFC\work")
$ErrorActionPreference = 'Continue'
$proj = "$Root\source\GMNFC_gml\GMNFC.yyp"
$out = "$Work\out"
New-Item -ItemType Directory -Force $Work, $out | Out-Null
Get-ChildItem $out -File | Remove-Item -Force
$rtRoot = 'C:\ProgramData\GameMakerStudio2\Cache\runtimes'
$rt = (Get-ChildItem $rtRoot -Directory -Filter 'runtime-*' | Sort-Object { [version]($_.Name -replace 'runtime-', '') } -Descending | Select-Object -First 1).FullName
$igor = Join-Path $rt 'bin\igor\windows\x64\Igor.exe'
$runner = Join-Path $rt 'windows\x64\Runner.exe'
$uf = Get-ChildItem "$env:APPDATA\GameMakerStudio2" -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'licence.plist') } | Select-Object -First 1
"runtime: $rt"
# a stale Igor cache runs old GML: always start clean
Remove-Item -Recurse -Force "$Work\cache", "$Work\temp", "$Work\game.zip" -ErrorAction SilentlyContinue
$bin = "$Work\bin"
Remove-Item -Recurse -Force $bin -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $bin | Out-Null
Push-Location $Work
& $igor -j=4 "--project=$proj" "--rp=$rt" "--uf=$($uf.FullName)" "--cache=$Work\cache" "--temp=$Work\temp" "--of=$bin\game.win" "--tf=$Work\game.zip" -r=VM -- windows PackageZip *> "$out\igor.log"
Pop-Location
if (-not (Test-Path "$Work\game.zip")) {
    'COMPILE FAILED'
    Select-String -Path "$out\igor.log" -Pattern 'error|Error' | ForEach-Object { $_.Line } | Select-Object -Unique -First 40
    Get-Content "$out\igor.log" -Tail 25
    exit 1
}
'build ok'
Expand-Archive "$Work\game.zip" -DestinationPath $bin -Force
Get-ChildItem $bin -Filter *.dll | ForEach-Object { "  bin: $($_.Name) $($_.Length)" }
$save = Join-Path $env:LOCALAPPDATA 'GMNFC'
Get-ChildItem $save -Filter 'gmnfc_autotest_*' -ErrorAction SilentlyContinue | Remove-Item -Force
$env:GMNFC_AUTOTEST = '1'
$p = Start-Process -FilePath $runner -ArgumentList "-game `"$bin\data.win`" -debugoutput `"$out\runner.log`"" -WorkingDirectory $bin -PassThru
# What a player sees: screen_save misses the last drawing events on Windows, so the window itself is copied twice a second
Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Drawing; using System.Runtime.InteropServices;
public static class Win {
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr w, IntPtr dc, uint flags);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr w, out Rectangle r);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); // else a scaled screen cuts the picture
    public static void Save(IntPtr w, string file) {
        Rectangle r; GetClientRect(w, out r); if (r.Width < 10) return;
        using (var b = new Bitmap(r.Width, r.Height)) { using (var g = Graphics.FromImage(b)) { var dc = g.GetHdc(); PrintWindow(w, dc, 3); g.ReleaseHdc(dc); } b.Save(file); }
    }
}
'@
[Win]::SetProcessDPIAware() | Out-Null
$n = 0; $end = (Get-Date).AddSeconds(240)
while (-not $p.HasExited -and (Get-Date) -lt $end) {
    $p.Refresh()
    if ($p.MainWindowHandle -ne 0) { $n++; try { [Win]::Save($p.MainWindowHandle, ("$out\gmnfc_autotest_window_{0:000}.png" -f $n)) } catch { } }
    Start-Sleep -Milliseconds 500
}
if (-not $p.HasExited) { $p.Kill(); 'TIMEOUT' }
"exit code: $($p.ExitCode)"
Get-ChildItem $save -Filter 'gmnfc_autotest_*' -ErrorAction SilentlyContinue | Copy-Item -Destination $out
if (Test-Path "$out\gmnfc_autotest_log.txt") { Get-Content "$out\gmnfc_autotest_log.txt" } else { 'NO gmnfc_autotest_log.txt' }
Select-String -Path "$out\runner.log" -Pattern 'ERROR|exception|Exception|not found|failed to load' | ForEach-Object { $_.Line } | Select-Object -First 30
