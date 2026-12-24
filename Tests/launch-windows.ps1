# Run in Windows PowerShell for the .NET Framework UI Automation assemblies.
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Only run on a disposable Windows runner' }
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class SetupWizard {
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr FindWindow(string cls, string title);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr window);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr window, uint msg, IntPtr w, IntPtr l);
    public static void Advance() {
        var wizard = FindWindow("TWizardForm", null);
        if (wizard == IntPtr.Zero) return;
        foreach (string caption in new[] { "&Next >", "&Install", "&Finish" }) {
            var button = FindWindowEx(wizard, IntPtr.Zero, "TNewButton", caption);
            if (button != IntPtr.Zero && IsWindowVisible(button) && IsWindowEnabled(button))
                PostMessage(button, 0xF5, IntPtr.Zero, IntPtr.Zero);
        }
    }
}
'@
$dir = Join-Path $env:RUNNER_TEMP 'Installed'
$exe = Join-Path $dir 'Naifrog.exe'
$log = Join-Path $env:RUNNER_TEMP 'install.log'
$setup = Start-Process build/dist/Naifrog-Windows-x64.exe -ArgumentList "/SP- /NORESTART /DIR=`"$dir`" /LOG=`"$log`"" -PassThru
for ($i=0; $i -lt 240 -and !$setup.HasExited; $i++) {
    [SetupWizard]::Advance()
    Start-Sleep -Milliseconds 500
}
if (!$setup.HasExited -or $setup.ExitCode -ne 0) {
    Get-Content $log -Tail 15
    throw 'Interactive setup did not finish'
}
function Get-InstalledApp {
    Get-Process -Name Naifrog -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe }
}
function Wait-Room($visible) {
    for ($i=0; $i -lt 80; $i++) {
        $app = Get-InstalledApp
        if ($app -and $app.Id -ne $script:originalId) { throw 'Original process replaced' }
        if ($app -and $app.MainWindowHandle -ne 0) {
            $window = [Windows.Automation.AutomationElement]::FromHandle($app.MainWindowHandle)
            if ($visible -and $window.Current.BoundingRectangle.Height -ge 180) {
                $filter = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::NameProperty, '收起小屋')
                $button = $window.FindFirst([Windows.Automation.TreeScope]::Descendants, $filter)
                if ($button) { return $button }
            }
        } elseif ($app -and !$visible) { return }
        Start-Sleep -Milliseconds 250
    }
    throw "Expected room visibility $visible"
}
try {
    Start-Sleep -Seconds 5
    $originalId = (Get-InstalledApp).Id
    if (!$originalId) { throw 'Setup did not launch Naifrog' }
    $close = Wait-Room $true
    Write-Output 'PASS interactive setup automatically opened the room and it stayed visible'
    $shell = New-Object -ComObject WScript.Shell
    $desktop = Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) '奶蛙 Naifrog.lnk'
    $start = Join-Path ([Environment]::GetFolderPath('Programs')) 'Naifrog.lnk'
    foreach ($link in @($desktop, $start)) {
        if (!(Test-Path $link) -or $shell.CreateShortcut($link).TargetPath -ne $exe) { throw "Bad shortcut $link" }
        $close.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
        Wait-Room $false
        Start-Process -FilePath $link
        Start-Sleep -Seconds 2
        $close = Wait-Room $true
        if (@(Get-InstalledApp).Count -ne 1) { throw 'Duplicate process' }
        Write-Output "PASS $link reopened the existing room in process $originalId"
    }
} finally {
    Get-InstalledApp | Stop-Process -Force
}
