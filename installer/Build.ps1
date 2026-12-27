param([switch]$Offline)
$ErrorActionPreference='Stop'
Push-Location "$PSScriptRoot\.."
try {
    $compiler = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (!$compiler) { throw 'Install Inno Setup 6 first.' }
    $payload = Join-Path $PWD ("dist\payload-" + [guid]::NewGuid().ToString('N'))
    $options = @()
    if ($Offline) { $options += '--no-restore' }
    dotnet publish desktop -c Release -r win-x64 --self-contained true -p:DebugType=None -p:DebugSymbols=false -p:Version=1.2.2 -o $payload @options
    if ($LASTEXITCODE) { throw 'Publishing failed.' }
    foreach ($file in 'ScreenTracker.exe','coreclr.dll','PresentationFramework.dll','e_sqlite3.dll','hostfxr.dll') {
        if (!(Test-Path "$payload\$file")) { throw "Missing $file" }
    }
    $pack = "$HOME\.nuget\packages\microsoft.netcore.app.runtime.win-x64\11.0.0"
    Copy-Item "$pack\LICENSE.txt","$pack\THIRD-PARTY-NOTICES.TXT" $payload
    & $compiler /Qp "/DPayload=$payload" installer\ScreenTracker.iss
    if ($LASTEXITCODE) { throw 'Setup compilation failed.' }
    Get-FileHash dist\Setup.exe
} finally { Pop-Location }
