param([switch]$Seed,[switch]$Restore)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$root=(Resolve-Path "$PSScriptRoot\..\..\..").Path
$sdk="$env:LOCALAPPDATA\Android\Sdk"
$adb="$sdk\platform-tools\adb.exe"
$env:JAVA_HOME="C:\Program Files\Android\Android Studio\jbr"
$j="$env:JAVA_HOME\bin"
$build="$sdk\build-tools\36.0.0"
$jar="$sdk\platforms\android-37.0\android.jar"
$testDir="$env:TEMP\ScreenTrackerApkTest"
New-Item -ItemType Directory -Path $testDir -Force |Out-Null
Push-Location $testDir
try {
$target=@('-s','emulator-5554')
if((& $adb @target shell getprop ro.kernel.qemu) -ne '1'){throw 'Requires test emulator'}
if($Seed){
 & $adb @target install -r "$root\dist\ScreenTracker.apk"
 & $adb @target install -r "$root\mobile\build\app\outputs\flutter-apk\app-release.apk"
}
& "$j\javac.exe" -source 17 -target 17 -classpath $jar -d . "$PSScriptRoot\Smoke.java"
& "$build\d8.bat" --lib $jar --min-api 24 --output . dev\screentracker\smoke\Smoke.class
& "$build\aapt.exe" package -f -M "$PSScriptRoot\AndroidManifest.xml" -I $jar -F test.apk
& "$build\aapt.exe" add test.apk classes.dex
& "$build\zipalign.exe" -f 4 test.apk aligned.apk
& "$build\apksigner.bat" sign --ks "$HOME\.android\debug.keystore" --ks-pass pass:android --out smoke.apk aligned.apk
& $adb @target install -r smoke.apk
if($Seed){
 $env:ST_SMOKE=[Guid]::NewGuid().ToString('N')
 $env:ST_TEST_PASSWORD=[Guid]::NewGuid().ToString('N')
 $day=(& $adb @target shell date +%Y-%m-%d).Trim()
 dotnet run --project "$root\tests" --no-restore -- https://nextsteppt.online/screentracker/index.php android-smoke $day
 "$env:ST_SMOKE $env:ST_TEST_PASSWORD"|ConvertTo-SecureString -AsPlainText -Force|ConvertFrom-SecureString|Set-Content identity
}
$pair=([System.Net.NetworkCredential]::new('',(Get-Content identity | ConvertTo-SecureString))).Password.Split(' ')
$fields=@('-e','email',($pair[0]+'@example.org'),'-e','password',$pair[1])
if($Restore){$fields=@('-e','restore','true')}
& $adb @target shell am instrument -w @fields dev.screentracker.smoke/dev.screentracker.smoke.Smoke
}finally{Pop-Location}
