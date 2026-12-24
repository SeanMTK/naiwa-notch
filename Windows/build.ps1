$ErrorActionPreference = 'Stop'
$version = [regex]::Match((Get-Content -Raw App/Info.plist), 'CFBundleShortVersionString</key>\s*<string>([\d.]+)').Groups[1].Value
if (!$version) { throw 'Missing app version' }
dotnet publish Windows/Naifrog.csproj -p:Version=$version -c Release -o build/win
if ($LASTEXITCODE) { throw 'Publish failed' }
& "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" /Qp /DAppVersion=$version Windows/Setup.iss
if ($LASTEXITCODE) { throw 'Packaging failed' }
if ((Get-Item build/dist/Naifrog-Windows-x64.exe).Length -gt 180000000) { throw "Installer exceeds the existing updater's download limit" }
$test = Join-Path $env:RUNNER_TEMP 'Installed'
if ($env:GITHUB_ACTIONS -eq 'true') {
    powershell.exe -NoProfile -NonInteractive -File Tests/launch-windows.ps1
    if ($LASTEXITCODE) { throw 'Launch test failed' }
} else {
    $p = Start-Process build/dist/Naifrog-Windows-x64.exe -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /DIR=`"$test`"" -PassThru -Wait
    if ($p.ExitCode -ne 0) { throw 'Installation failed' }
}
$shots = (New-Item -ItemType Directory -Force build/previews).FullName
$p = Start-Process "$test\Naifrog.exe" -ArgumentList '--test' -PassThru -Wait -WorkingDirectory $shots
if (Test-Path "$shots\failure.txt") { Get-Content "$shots\failure.txt" }

if ($p.ExitCode -ne 0) { throw "Smoke test failed $($p.ExitCode)" }
Write-Output 'PASS installed app, bilingual UI, themes, all animation frames and confirmations'
Write-Output 'PASS calendar, task reminders, forecast decode, windows, flow, sleep and idle animation'
