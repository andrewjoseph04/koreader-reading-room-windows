$ErrorActionPreference = 'Stop'
$ScriptPath = Join-Path $PSScriptRoot 'Sync-KOReaderStats.ps1'
if (-not (Test-Path -LiteralPath $ScriptPath)) { throw "Sync script not found: $ScriptPath" }
$WrapperPath = Join-Path $PSScriptRoot 'Run-Hidden.vbs'
if (-not (Test-Path -LiteralPath $WrapperPath)) { throw "Hidden launcher not found: $WrapperPath" }

$TaskName = 'KOReader Statistics Sync'
$PrincipalUser = [Security.SecurityElement]::Escape("$env:USERDOMAIN\$env:USERNAME")
$EscapedScriptPath = [Security.SecurityElement]::Escape($ScriptPath)
$EscapedWrapperPath = [Security.SecurityElement]::Escape($WrapperPath)
$StartBoundary = (Get-Date -Hour 0 -Minute 0 -Second 0).ToString('yyyy-MM-ddTHH:mm:sszzz')
$TaskXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Finds the Kindle on the local network, verifies its saved WinSCP identity, and downloads KOReader reading statistics every 30 minutes.</Description>
    <URI>\KOReader Statistics Sync</URI>
  </RegistrationInfo>
  <Principals>
    <Principal id="Author">
      <UserId>$PrincipalUser</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT10M</ExecutionTimeLimit>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <StartWhenAvailable>false</StartWhenAvailable>
    <IdleSettings>
      <Duration>PT10M</Duration>
      <WaitTimeout>PT1H</WaitTimeout>
      <StopOnIdleEnd>true</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <UseUnifiedSchedulingEngine>true</UseUnifiedSchedulingEngine>
  </Settings>
  <Triggers>
    <CalendarTrigger>
      <StartBoundary>$StartBoundary</StartBoundary>
      <Enabled>true</Enabled>
      <Repetition>
        <Interval>PT30M</Interval>
        <Duration>P1D</Duration>
        <StopAtDurationEnd>true</StopAtDurationEnd>
      </Repetition>
      <ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay>
    </CalendarTrigger>
  </Triggers>
  <Actions Context="Author">
    <Exec>
      <Command>wscript.exe</Command>
      <Arguments>//B //NoLogo &quot;$EscapedWrapperPath&quot; &quot;$EscapedScriptPath&quot;</Arguments>
    </Exec>
  </Actions>
</Task>
"@

Register-ScheduledTask -TaskName $TaskName -Xml $TaskXml -Force | Out-Null
Write-Host "Installed '$TaskName'. It runs every 30 minutes while you are signed in."
