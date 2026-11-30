$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes

$started = Get-Date
$exe = Join-Path $PSScriptRoot '../hotfix-source/setup/publish/SesKoprusu.exe'
$app = Start-Process $exe -PassThru
try {
    $automation = [System.Windows.Automation.AutomationElement]
    $scope = [System.Windows.Automation.TreeScope]::Descendants
    $navigation = [System.Windows.Automation.PropertyCondition]::new($automation::AutomationIdProperty, 'Nav')
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    while ($timer.Elapsed.TotalSeconds -lt 30) {
        Start-Sleep -Milliseconds 250
        $app.Refresh()
        if ($app.HasExited) { throw "SesKoprusu exited during startup ($($app.ExitCode))." }
        if ($app.MainWindowHandle -eq [IntPtr]::Zero) { continue }
        $window = $automation::FromHandle($app.MainWindowHandle)
        $control = $window.FindFirst($scope, $navigation)
        if ($control -and !$control.Current.IsOffscreen) {
            Write-Host 'SesKoprusu displayed the main navigation after the splash screen.'
            return
        }
    }
    throw 'SesKoprusu did not reach its main screen within 30 seconds.'
}
catch {
    Get-WinEvent -FilterHashtable @{
        LogName = 'Application'
        StartTime = $started
        ProviderName = '.NET Runtime', 'Application Error'
    } -ErrorAction SilentlyContinue |
        Where-Object Message -Match 'SesKoprusu' |
        Select-Object TimeCreated, Message | Format-List | Out-Host
    throw
}
finally {
    if (!$app.HasExited -and (!$app.CloseMainWindow() -or !$app.WaitForExit(3000))) {
        Stop-Process -Id $app.Id -ErrorAction SilentlyContinue
    }
}
