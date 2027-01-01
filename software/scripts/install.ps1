#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Installs Adaptive DNS. Needs an elevated PowerShell. Safe to run again to update.
.PARAMETER PinDnsServer
    Pins the current network to these DNS servers: no adaptation there, the rule stays fixed.
.PARAMETER AdoptRuleComment
    Takes over an existing "." DNS rule with this comment, without removing it first.
#>
[CmdletBinding()]
param([string[]]$PinDnsServer = @(), [string]$AdoptRuleComment)
$ErrorActionPreference = 'Stop'
$target = Join-Path $env:ProgramFiles 'AdaptiveDns'
$source = Join-Path $PSScriptRoot '..\src'
$taskName = 'AdaptiveDns'

Import-Module (Join-Path $source 'AdaptiveDns.psm1') -Force
$invalid = @($PinDnsServer | Where-Object { -not (Test-RuleAddress $_) })
if ($invalid.Count) { throw "Not usable in a DNS rule: $($invalid -join ', ')" }

$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$action = New-ScheduledTaskAction -Execute $powershell -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$target\adaptive-dns.ps1`" task"
$eventClass = Get-CimClass -Namespace 'Root/Microsoft/Windows/TaskScheduler' -ClassName 'MSFT_TaskEventTrigger'
function Get-EventTrigger([string]$Log, [string]$Filter) {
    $xml = "<QueryList><Query Id=`"0`" Path=`"$Log`"><Select Path=`"$Log`">*[System[$Filter]]</Select></Query></QueryList>"
    New-CimInstance -CimClass $eventClass -ClientOnly -Property @{ Enabled = $true; Subscription = $xml }
}
$triggers = @(
    Get-EventTrigger 'Microsoft-Windows-NetworkProfile/Operational' '(EventID=10000 or EventID=10001)'
    Get-EventTrigger 'System' 'Provider[@Name=''Microsoft-Windows-Power-Troubleshooter''] and (EventID=1)'
    New-ScheduledTaskTrigger -AtStartup
    New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 15)
)
$settings = New-ScheduledTaskSettingsSet -MultipleInstances Queue -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
$principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest

$installed = Get-ScheduledTask -TaskName $taskName -ErrorAction Ignore
$adopted = @()
try {
    if ($installed) {
        Disable-ScheduledTask -TaskName $taskName | Out-Null # a queued run must not start between the file copies
        Stop-ScheduledTask -TaskName $taskName
    }
    if ($AdoptRuleComment) {
        $adopted = @(Get-DnsClientNrptRule | Where-Object { $_.Comment -eq $AdoptRuleComment -and $_.Namespace -contains '.' })
        $adopted | ForEach-Object { Set-DnsClientNrptRule -Name $_.Name -Comment 'adaptive-dns' }
    }
    if ($PinDnsServer.Count) {
        $context = Get-NetworkContext
        if ($context.Status -ne 'Ready') { throw "Cannot pin: network status is $($context.Status)." }
        $diverted = @($PinDnsServer | Where-Object { -not (Test-ServerRoute $_ $context.LocalAddress) })
        if ($diverted.Count) { throw "Cannot pin: another adapter (VPN) carries the route to $($diverted -join ', ')." }
    }
    # Program Files is writable by administrators only, which matters because the task runs as SYSTEM.
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    foreach ($file in 'AdaptiveDns.psm1', 'adaptive-dns.ps1') { Copy-Item -LiteralPath (Join-Path $source $file) -Destination $target -Force }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'uninstall.ps1') -Destination $target -Force
    if ($PinDnsServer.Count) { Set-Pin -Path (Join-Path $target 'config.json') -Id $context.Id -Servers $PinDnsServer }
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $triggers -Settings $settings -Principal $principal -Force `
        -Description 'Adapts the Windows DNS rule to the current network.' | Out-Null
}
catch {
    # Without a working task nobody would manage an adopted rule, so hand it back.
    $adopted | ForEach-Object { Set-DnsClientNrptRule -Name $_.Name -Comment $AdoptRuleComment }
    if ($installed) { Enable-ScheduledTask -TaskName $taskName -ErrorAction Ignore | Out-Null }
    throw
}
Start-ScheduledTask -TaskName $taskName
"Installed to $target"
