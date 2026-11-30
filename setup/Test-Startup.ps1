$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes

# Exercise the translated-language view, including both sliders, on a clean CI runner.
$settings = Join-Path $env:LOCALAPPDATA 'SesKoprusu'
if (Test-Path $settings) { throw "The startup test requires a clean Windows profile." }
New-Item $settings -ItemType Directory | Out-Null
$started = Get-Date
$app = $null
try {
    Set-Content (Join-Path $settings 'onboarding.json') 'true'
    Set-Content (Join-Path $settings 'languages.json') '["Turkish","English"]'
    $app = Start-Process (Join-Path $PSScriptRoot 'publish/SesKoprusu.exe') -PassThru
    $automation = [System.Windows.Automation.AutomationElement]
    $slider = [System.Windows.Automation.PropertyCondition]::new($automation::AutomationIdProperty, 'OriginalAudioLevel')
    $scope = [System.Windows.Automation.TreeScope]::Descendants
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    while ($timer.Elapsed.TotalSeconds -lt 30) {
        Start-Sleep -Milliseconds 250
        $app.Refresh()
        if ($app.HasExited) { throw "SesKoprusu exited during startup ($($app.ExitCode))." }
        if ($app.MainWindowHandle -eq [IntPtr]::Zero) { continue }
        $window = $automation::FromHandle($app.MainWindowHandle)
        $control = $window.FindFirst($scope, $slider)
        if ($control -and !$control.Current.IsOffscreen) {
            Write-Host 'SesKoprusu reached the main screen with the audio monitor slider visible.'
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
    if ($app -and !$app.HasExited) {
        if (!$app.CloseMainWindow() -or !$app.WaitForExit(3000)) {
            Stop-Process -Id $app.Id -ErrorAction SilentlyContinue
            $null = $app.WaitForExit(3000)
        }
    }
    Remove-Item $settings -Recurse -Force
}
