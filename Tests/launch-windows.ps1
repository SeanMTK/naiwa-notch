# Run in Windows PowerShell for the .NET Framework UI Automation assemblies.
param([int]$UpgradeSetupId)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Only run on a disposable Windows runner' }
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class SetupWizard {
    // WPF windows hidden from the taskbar can have an owner and no MainWindowHandle.
    delegate bool Visit(IntPtr window, IntPtr data);
    struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern bool EnumWindows(Visit visit, IntPtr data);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out Rect rect);
    public static IntPtr ExpandedRoom(uint pid) {
        IntPtr result = IntPtr.Zero;
        EnumWindows(delegate(IntPtr window, IntPtr data) {
            uint owner;
            Rect r;
            GetWindowThreadProcessId(window, out owner);
            if (owner != pid || !IsWindowVisible(window) || !GetWindowRect(window, out r)
                || r.Right-r.Left < 400 || r.Bottom-r.Top < 180) return true;
            result = window;
            return false;
        }, IntPtr.Zero);
        return result;
    }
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
if ($UpgradeSetupId) {
    $dir = Join-Path $env:LOCALAPPDATA 'Programs\Naifrog'
    $setup = Get-Process -Id $UpgradeSetupId
    # Retain the process handle so we can also check its exit code after setup closes.
    $null = $setup.Handle
    $label = 'Close room'
} else {
    $label = '收起小屋'
    $dir = Join-Path $env:RUNNER_TEMP 'Installed'
    $log = Join-Path $env:RUNNER_TEMP 'install.log'
    $setup = Start-Process build/dist/Naifrog-Windows-x64.exe -ArgumentList "/SP- /NORESTART /DIR=`"$dir`" /LOG=`"$log`"" -PassThru
}
$exe = Join-Path $dir 'Naifrog.exe'
for ($i=0; $i -lt 240 -and !$setup.HasExited; $i++) {
    [SetupWizard]::Advance()
    Start-Sleep -Milliseconds 500
}
if (!$setup.HasExited -or $setup.ExitCode -ne 0) {
    if (!$UpgradeSetupId) { Get-Content $log -Tail 15 }
    throw 'Interactive setup did not finish'
}
function Get-InstalledApp {
    Get-Process -Name Naifrog -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe }
}
function Wait-Room($visible) {
    for ($i=0; $i -lt 80; $i++) {
        $app = Get-InstalledApp
        if ($app -and $app.Id -ne $script:originalId) { throw 'Original process replaced' }
        $handle = [SetupWizard]::ExpandedRoom($script:originalId)
        if ($app -and $handle -ne [IntPtr]::Zero -and $visible) {
            $window = [Windows.Automation.AutomationElement]::FromHandle($handle)
            $filter = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty, $label)
            $button = $window.FindFirst([Windows.Automation.TreeScope]::Descendants, $filter)
            if ($button) { return $button }
        } elseif ($app -and $handle -eq [IntPtr]::Zero -and !$visible) { return }
        Start-Sleep -Milliseconds 250
    }
    throw "Expected room visibility $visible (process $script:originalId, window $handle, control $label)"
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
