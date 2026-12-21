# Starts a headless Edge with DevTools on a port, in the desktop session of the logged-in user: one started from SSH gets no
# graphics card. Waits until it is closed (tools/web/nfc_cdp.mjs closes it), at most -Limit seconds. -ProfileDir: a new folder.
param([Parameter(Mandatory = $true)][int]$Port, [Parameter(Mandatory = $true)][string]$ProfileDir, [int]$Limit = 300)
$task = "gmnfc_edge_$Port"; $exe = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
$a = New-ScheduledTaskAction -Execute $exe -Argument "--headless=new --remote-debugging-port=$Port --user-data-dir=$ProfileDir --no-first-run --mute-audio --window-size=1280,720 about:blank"
Register-ScheduledTask -TaskName $task -Action $a -Principal (New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive) -Force | Out-Null
Start-ScheduledTask -TaskName $task
function Get-OwnEdge { Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -like "*$ProfileDir*" } }
$t0 = Get-Date; Start-Sleep -Seconds 8
while ((Get-OwnEdge) -and ((Get-Date) - $t0).TotalSeconds -lt $Limit) { Start-Sleep -Seconds 2 }
Get-OwnEdge | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }   # only those with this profile
Unregister-ScheduledTask -TaskName $task -Confirm:$false
'edge closed'
