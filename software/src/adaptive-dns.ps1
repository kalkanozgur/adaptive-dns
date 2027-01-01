<#
.SYNOPSIS
    Adaptive DNS: status, measurements and pins.
.EXAMPLE
    adaptive-dns.ps1 status
.EXAMPLE
    adaptive-dns.ps1 pin -DnsServer 192.168.1.1
#>
[CmdletBinding()]
param(
    [ValidateSet('status', 'check', 'pin', 'unpin', 'run', 'task')][string]$Action = 'status',
    [string[]]$DnsServer = @()
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'AdaptiveDns.psm1') -Force
$io = New-WindowsIo -Root $PSScriptRoot
$configPath = Join-Path $PSScriptRoot 'config.json'

function Assert-Admin {
    $user = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $user.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw "'$Action' needs an elevated PowerShell." }
}
function Get-ReadyContext {
    $context = Get-NetworkContext
    if ($context.Status -ne 'Ready') { throw "This network cannot be identified now (status: $($context.Status))." }
    $context
}

switch ($Action) {
    'status' {
        $context = Get-NetworkContext
        [pscustomobject]@{
            Network    = $context.Status
            NetworkId  = $context.Id
            Pinned     = [bool]@(Get-Pin $configPath | Where-Object { $_.id -eq $context.Id }).Count
            NetworkDns = $context.DnsServers -join ', '
            ActiveRule = @(& $io.GetRule) -join ', '
        }
    }
    'check' {
        $context = Get-ReadyContext
        Measure-Network $io $context | Select-Object Server, Sent, Answered, MedianMs, @{ n = 'Health'; e = { Get-ServerHealth $_ } },
        @{ n = 'UsableInRule'; e = { (Test-RuleAddress $_.Server) -and (Test-ServerRoute $_.Server $context.LocalAddress) } }
    }
    'pin' {
        Assert-Admin
        $context = Get-ReadyContext
        if (-not $DnsServer.Count) {
            $DnsServer = @(Measure-Network $io $context | Where-Object { (Get-ServerHealth $_) -eq 'Good' -and (Test-RuleAddress $_.Server) -and (Test-ServerRoute $_.Server $context.LocalAddress) } | ForEach-Object { $_.Server })
        }
        if (-not $DnsServer.Count) { throw 'No healthy DNS server found. Name one with -DnsServer.' }
        $invalid = @($DnsServer | Where-Object { -not (Test-RuleAddress $_) })
        if ($invalid.Count) { throw "Not usable in a DNS rule: $($invalid -join ', ')" }
        $diverted = @($DnsServer | Where-Object { -not (Test-ServerRoute $_ $context.LocalAddress) })
        if ($diverted.Count) { throw "Another adapter (VPN) carries the route to: $($diverted -join ', ')" }
        Set-Pin -Path $configPath -Id $context.Id -Servers $DnsServer
        Start-ScheduledTask -TaskName 'AdaptiveDns'
        "Pinned this network to $($DnsServer -join ', ')."
    }
    'unpin' {
        Assert-Admin
        Set-Pin -Path $configPath -Id (Get-ReadyContext).Id
        Start-ScheduledTask -TaskName 'AdaptiveDns'
        'Unpinned this network.'
    }
    'run' { Assert-Admin; Start-ScheduledTask -TaskName 'AdaptiveDns'; 'Started.' }
    'task' {
        # Entry point of the scheduled task, the only writer of the DNS rule.
        Assert-Admin
        $result = Invoke-DnsAdaptation -Io $io
        $last = Join-Path $PSScriptRoot 'last-result.txt'
        $previous = if (Test-Path -LiteralPath $last) { [IO.File]::ReadAllText($last) } else { '' }
        if ($previous -ne $result) {
            [IO.File]::WriteAllText($last, $result)
            & $io.Log "$result; rule: $(@(& $io.GetRule) -join ', ')"
        }
        if ($result -eq 'Error') { exit 1 }
    }
}
