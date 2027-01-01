#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Removes the scheduled task, the DNS rule and the installed files. Needs an elevated PowerShell.
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$target = Join-Path $env:ProgramFiles 'AdaptiveDns'
if (Get-ScheduledTask -TaskName 'AdaptiveDns' -ErrorAction Ignore) {
    Disable-ScheduledTask -TaskName 'AdaptiveDns' | Out-Null # a queued run must not start now
    Stop-ScheduledTask -TaskName 'AdaptiveDns'
    Unregister-ScheduledTask -TaskName 'AdaptiveDns' -Confirm:$false
}
Get-DnsClientNrptRule | Where-Object { $_.Comment -eq 'adaptive-dns' } | ForEach-Object { Remove-DnsClientNrptRule -Name $_.Name -Force }
Clear-DnsClientCache
# Windows cannot delete the folder this script was started from while it is the current one.
Set-Location -LiteralPath $env:SystemRoot
[Environment]::CurrentDirectory = $env:SystemRoot
if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
'Removed Adaptive DNS. Windows uses its own DNS order again.'
