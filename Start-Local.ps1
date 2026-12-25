param([switch]$Test,[switch]$Background)
$ErrorActionPreference='Stop'
$bin='C:\xampp\mysql\bin'
$dir=Join-Path $env:LOCALAPPDATA 'ScreenTracker\development'
$port=33871
$apiPort=8787
if($Test){$dir=Join-Path $env:TEMP ("st-test-"+[guid]::NewGuid());$port=33872;$apiPort=8788}
if(Test-Path "$dir\running"){
 $existing=Get-Process -Id (Get-Content "$dir\running") -ErrorAction SilentlyContinue
 if($existing.ProcessName -eq "php"){throw "Local server already running"}
}
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$env:ST_USER='root'
$key=Join-Path $dir 'db.key'
if(!(Test-Path $key)){
 $secret=[guid]::NewGuid().ToString('N')
 & "$bin\mysql_install_db.exe" "--datadir=$dir\data" "--port=$port" "--password=$secret"
 if($LASTEXITCODE){throw 'Local database initialization failed'}
 Set-Content $key $secret
}
$env:ST_PASS=(Get-Content $key -Raw).Trim()
$env:ST_DSN="mysql:host=127.0.0.1;port=$port;dbname=screentracker;charset=utf8mb4"
$server=Start-Process "$bin\mysqld.exe" -ArgumentList "--no-defaults --datadir=`"$dir\data`" --bind-address=127.0.0.1 --port=$port --console" -WindowStyle Hidden -RedirectStandardError "$dir\mysql.log" -PassThru
try {
 $env:MYSQL_PWD=$env:ST_PASS
 $params=@('--no-defaults','-h127.0.0.1',"-P$port",'-uroot')
 for($i=0;$i -lt 40;$i++){
 Start-Sleep -Milliseconds 300
 if($server.HasExited){throw "See $dir\mysql.log"}
 & "$bin\mysqladmin.exe" @params ping 2>$null | Out-Null
 if(!$LASTEXITCODE){break}
 }
 if($LASTEXITCODE){throw 'Database unavailable'}
 Get-Content "$PSScriptRoot\backend\schema.sql" -Raw | ForEach-Object {"CREATE DATABASE IF NOT EXISTS screentracker CHARACTER SET utf8mb4; USE screentracker; "+$_.Replace('CREATE TABLE ','CREATE TABLE IF NOT EXISTS ')} | & "$bin\mysql.exe" @params
 if($LASTEXITCODE){throw 'Schema setup failed'}
 $api=Start-Process 'C:\xampp\php\php.exe' -ArgumentList "-S 127.0.0.1:$apiPort -t `"$PSScriptRoot\backend`"" -WindowStyle Hidden -PassThru -RedirectStandardError "$dir\php.log"
 Start-Sleep -Seconds 1
 if($api.HasExited){throw "See $dir\php.log"}
 $url="http://127.0.0.1:$apiPort/index.php"
 if($Test){
 dotnet run --project "$PSScriptRoot\tests" -- $url
 if($LASTEXITCODE){throw 'Integration tests failed'}
 dotnet run --project "$PSScriptRoot\desktop-tests" -- $url
 if($LASTEXITCODE){throw 'Desktop UI tests failed'}
 }else{Write-Host "Local API $url"; if($Background){
 Set-Content "$dir\running" $api.Id
 while((Test-Path "$dir\running") -and !$api.HasExited -and !$server.HasExited){Start-Sleep -Seconds 2}
 }else{Read-Host "Press Enter to stop"}}
}finally{
 if($Background -and (Test-Path "$dir\running")){Remove-Item -LiteralPath "$dir\running"}
 if($api -and !$api.HasExited){Stop-Process -Id $api.Id}
 if(!$server.HasExited){& "$bin\mysqladmin.exe" @params shutdown}
 Remove-Item Env:MYSQL_PWD,Env:ST_PASS -ErrorAction SilentlyContinue
}
