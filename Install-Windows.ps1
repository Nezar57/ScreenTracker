$ErrorActionPreference='Stop'
$folder=Join-Path $env:LOCALAPPDATA 'ScreenTracker\App'
$exe=Join-Path $folder 'ScreenTracker.exe'
if(Get-Process ScreenTracker -ErrorAction SilentlyContinue){throw 'Exit ScreenTracker from the tray before updating.'}
New-Item -ItemType Directory -Force -Path $folder | Out-Null
Copy-Item "$PSScriptRoot\dist\windows\*" $folder -Recurse -Force
$registry='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
Set-ItemProperty $registry -Name ScreenTracker -Value ('"'+$exe+'" --tray')
$shell=New-Object -ComObject WScript.Shell
$link=$shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Programs')) 'ScreenTracker.lnk'))
$link.TargetPath=$exe
$link.Save()
Start-Process -FilePath $exe -ArgumentList '--tray' -WindowStyle Hidden
Write-Host "Installed $exe"

