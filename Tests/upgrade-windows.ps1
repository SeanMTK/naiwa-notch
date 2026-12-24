$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne "true") { throw "Only run on disposable CI machines" }
$base="https://github.com/xuyanggao81-gif/naiwa-notch/releases/download"
$dir=Join-Path $env:LOCALAPPDATA 'Programs\Naifrog'
$exe=Join-Path $dir 'Naifrog.exe'
$old=Join-Path $env:RUNNER_TEMP 'old.exe'
Invoke-WebRequest "$base/v0.2.2/Naifrog-Windows-x64.exe" -OutFile $old
if ((Get-FileHash $old).Hash -ne 'fefddcefda70f19c7266f0406815a8c23fa0d2e3713845103bb856c47e380e14') { throw 'Wrong old installer' }
function Install-Naifrog($installer) {
    $p=Start-Process $installer -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru -Wait
    if ($p.ExitCode) { throw "Installer returned $($p.ExitCode)" }
}
Install-Naifrog $old
$data=Join-Path $env:LOCALAPPDATA 'Naifrog'
New-Item $data -ItemType Directory -Force | Out-Null
$settings=Join-Path $data 'settings.json'
'{"English":true,"Dark":true,"Auto":true,"Tasks":["Upgrade fixture"],"Focus":42,"Water":15}' | Set-Content -Encoding utf8NoBOM $settings
Add-Type @'
using System;
using System.Runtime.InteropServices;
public class Prompt {
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr FindWindow(string cls, string title);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window,out uint pid);
  [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr dlg,int id);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr window,uint message,IntPtr a,IntPtr b);
  public static bool Accept(uint source) {
    var dlg=FindWindow("#32770","Naifrog 0.2.3");
    if(dlg==IntPtr.Zero) return false;
    uint pid;GetWindowThreadProcessId(dlg,out pid);
    var yes=GetDlgItem(dlg,6);
    return pid==source && yes!=IntPtr.Zero && PostMessage(yes,0xF5,IntPtr.Zero,IntPtr.Zero);
  }
}
'@
$p=Start-Process $exe -PassThru
$accepted=$false
for ($i=0;$i -lt 100;$i++) {
    if ([Prompt]::Accept($p.Id)) { $accepted=$true;break }
    Start-Sleep -Seconds 1
}
if (!$accepted) { throw "Old app did not offer 0.2.3" }
Write-Output 'PASS published 0.2.2 detected 0.2.3 via automatic checks and accepted update'
if (!$p.WaitForExit(150000)) { throw "Old app did not hand off to setup" }
$package=Get-ChildItem "$env:TEMP\Naifrog-*\Naifrog-Setup.exe" -File | Select-Object -First 1
if (!$package) { throw 'No update download' }
$hash=(Get-FileHash $package.FullName).Hash
$sums=(Invoke-WebRequest "$base/v0.2.3/SHA256SUMS").Content
if ($sums -is [byte[]]) { $sums=[Text.Encoding]::UTF8.GetString($sums) }
if ($sums -notmatch "$hash\s+Naifrog-Windows-x64.exe") { throw 'Hash mismatch' }
Write-Output "PASS downloaded official installer $hash"
# Switch the interactive installer to unattended mode on this clean runner.
$setup=Get-Process -Name 'Naifrog-Setup' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $package.FullName }
if ($setup) {
    Write-Output 'PASS interactive installer launched'
    foreach ($proc in $setup) { taskkill /PID $proc.Id /T /F }
    Start-Sleep -Seconds 2
}
Install-Naifrog $package.FullName
if ((Get-Item $exe).VersionInfo.ProductVersion -notlike "0.2.3*") { throw 'Wrong new version' }
$new=Start-Process $exe -PassThru
Start-Sleep -Seconds 7
if ($new.HasExited) { throw 'New app exited' }
$state=Get-Content -Raw $settings | ConvertFrom-Json
if (!$state.Dark -or !$state.English -or $state.Focus -ne 42 -or $state.Water -ne 15 -or $state.Plans[0].Title -ne "Upgrade fixture") { throw 'State not preserved' }
Write-Output 'PASS installed 0.2.3, restarted, task migrated and preferences preserved'
