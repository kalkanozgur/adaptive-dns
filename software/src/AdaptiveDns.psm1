Set-StrictMode -Version 2.0

$script:RuleComment = 'adaptive-dns'
$script:PolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient\DnsPolicyConfig'
# '{r}' becomes a random label, so the server has to do a real lookup instead of answering from cache.
$script:ProbeNames = @('www.microsoft.com', '{r}.akamaized.net', 'www.wikipedia.org', '{r}.cloudfront.net')

#region DNS probe

function New-DnsQuery {
    param([int]$Id, [string]$Name, [int]$Type = 1)
    $bytes = New-Object System.Collections.Generic.List[byte]
    $bytes.AddRange([byte[]](($Id -shr 8), ($Id -band 255), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0))
    foreach ($label in $Name.Split('.')) {
        $raw = [Text.Encoding]::ASCII.GetBytes($label)
        $bytes.Add([byte]$raw.Length)
        $bytes.AddRange([byte[]]$raw)
    }
    $bytes.AddRange([byte[]](0, 0, $Type, 0, 1))
    , $bytes.ToArray()
}

function Read-DnsReply {
    # Usable: NOERROR or NXDOMAIN. SERVFAIL and REFUSED only show that the server is alive.
    param([byte[]]$Data, [int]$Length)
    if ($Length -lt 12 -or -not ($Data[2] -band 0x80)) { return }
    [pscustomobject]@{ Id = ([int]$Data[0] -shl 8) -bor [int]$Data[1]; Usable = @(0, 3) -contains ($Data[3] -band 0x0F) }
}

function Measure-DnsServer {
    param(
        [Parameter(Mandatory)][string]$Server,
        [int]$Port = 53,
        [string]$LocalAddress,
        [int]$Count = 12,
        [int]$TimeoutMs = 1000,
        [int]$IntervalMs = 100
    )
    $ip = [Net.IPAddress]::Parse($Server)
    # One socket per query, like Windows: some networks drop every query of certain source ports.
    $open = New-Object Collections.ArrayList
    $pending = @{}
    $replied = 0
    $times = New-Object System.Collections.Generic.List[double]
    try {
        $buffer = New-Object byte[] 4096
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $sent = 0
        $deadline = ($Count - 1) * $IntervalMs + $TimeoutMs
        while ($clock.ElapsedMilliseconds -lt $deadline -and ($sent -lt $Count -or $pending.Count -gt 0)) {
            if ($sent -lt $Count -and $clock.ElapsedMilliseconds -ge $sent * $IntervalMs) {
                do { $id = Get-Random -Minimum 1 -Maximum 65535 } while ($pending.ContainsKey($id))
                $name = $script:ProbeNames[$sent % $script:ProbeNames.Count].Replace('{r}', 'p' + (Get-Random))
                # AAAA on every second pass over the names.
                $type = if ([Math]::Floor($sent / $script:ProbeNames.Count) % 2) { 28 } else { 1 }
                $sent++
                $socket = New-Object Net.Sockets.Socket($ip.AddressFamily, [Net.Sockets.SocketType]::Dgram, [Net.Sockets.ProtocolType]::Udp)
                [void]$open.Add($socket)
                if ($LocalAddress -and $ip.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork) {
                    $socket.Bind((New-Object Net.IPEndPoint([Net.IPAddress]::Parse($LocalAddress), 0)))
                }
                # A connected UDP socket only accepts datagrams from this server.
                $socket.Connect((New-Object Net.IPEndPoint($ip, $Port)))
                $pending[$id] = $clock.Elapsed.TotalMilliseconds
                try { [void]$socket.Send((New-DnsQuery -Id $id -Name $name -Type $type)) } catch [Net.Sockets.SocketException] { $null = $_ }
            }
            $ready = New-Object Collections.ArrayList(, $open)
            [Net.Sockets.Socket]::Select($ready, $null, $null, 5000)
            foreach ($socket in $ready) {
                try {
                    $length = $socket.Receive($buffer)
                    $reply = Read-DnsReply -Data $buffer -Length $length
                    if ($reply -and $pending.ContainsKey($reply.Id)) {
                        $elapsed = $clock.Elapsed.TotalMilliseconds - $pending[$reply.Id]
                        $pending.Remove($reply.Id)
                        $replied++
                        if ($reply.Usable -and $elapsed -le $TimeoutMs) { $times.Add($elapsed) }
                    }
                }
                catch [Net.Sockets.SocketException] { $null = $_ } # e.g. ICMP port unreachable
            }
        }
    }
    catch [Net.Sockets.SocketException] { $null = $_ } # unreachable: counts as no answers
    finally { $open | ForEach-Object { $_.Close() } }
    $median = $null
    if ($times.Count) { $median = [int](@($times | Sort-Object)[[Math]::Floor(($times.Count - 1) / 2)]) }
    [pscustomobject]@{ Server = $Server; Sent = $Count; Replied = $replied; Answered = $times.Count; MedianMs = $median }
}

#endregion
#region Decisions (pure)

function Test-RuleAddress {
    # NRPT has no interface scope, so link-local and site-local servers cannot be used in a rule.
    param([string]$Address)
    $ip = $null
    if (-not [Net.IPAddress]::TryParse($Address, [ref]$ip)) { return $false }
    if ($ip.IsIPv6LinkLocal -or $ip.IsIPv6SiteLocal -or $ip.IsIPv6Multicast) { return $false }
    -not ([Net.IPAddress]::IsLoopback($ip) -or $ip.Equals([Net.IPAddress]::Any) -or $ip.Equals([Net.IPAddress]::IPv6Any))
}

function Get-ServerHealth {
    param($Measurement)
    $ratio = $Measurement.Answered / [double]$Measurement.Sent
    if ($ratio -le 0.85) { return 'Bad' }
    if ($Measurement.MedianMs -gt 500) { return 'Bad' }
    if ($ratio -ge 0.91) { return 'Good' }
    'Unsure'
}

function Select-RuleServer {
    # Returns the servers a rule should contain, or nothing when Windows does better on its own.
    param([object[]]$Measurements, [string[]]$CurrentServers = @())
    $good = @()
    $bad = 0
    foreach ($m in @($Measurements)) {
        $health = Get-ServerHealth $m
        if ($health -eq 'Unsure') {
            # Borderline results never change the current state.
            $health = if (@($CurrentServers).Count -and $CurrentServers -notcontains $m.Server) { 'Bad' } else { 'Good' }
        }
        if ($health -eq 'Good') { $good += $m.Server } else { $bad++ }
    }
    if (-not $bad) { return }
    $good | Where-Object { Test-RuleAddress $_ }
}

function Test-SameServer {
    param([string[]]$Left = @(), [string[]]$Right = @())
    (@($Left | Where-Object { $_ }) -join ',') -eq (@($Right | Where-Object { $_ }) -join ',')
}

function Get-NetworkId {
    param([string]$GatewayMac, [string]$Subnet)
    $mac = ($GatewayMac -replace '[^0-9A-Fa-f]', '').ToUpperInvariant()
    if ($mac.Length -ne 12 -or $mac -match '^0+$') { return }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = $sha.ComputeHash([Text.Encoding]::ASCII.GetBytes("$mac|$Subnet")) } finally { $sha.Dispose() }
    (($hash | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 24)
}

#endregion
#region Windows access

function Get-Subnet {
    param([string]$Address, [int]$PrefixLength)
    $bytes = [Net.IPAddress]::Parse($Address).GetAddressBytes()
    for ($i = 0; $i -lt 4; $i++) {
        $bits = [Math]::Max(0, [Math]::Min(8, $PrefixLength - 8 * $i))
        $bytes[$i] = $bytes[$i] -band (256 - [Math]::Pow(2, 8 - $bits))
    }
    "$(New-Object Net.IPAddress(, [byte[]]$bytes))/$PrefixLength"
}

function New-Context {
    param([string]$Status, [string]$Id, [string[]]$DnsServers = @(), [string]$LocalAddress)
    [pscustomobject]@{ Status = $Status; Id = $Id; DnsServers = @($DnsServers); LocalAddress = $LocalAddress }
}

function Get-NetworkContext {
    if (@(Get-ChildItem -LiteralPath $script:PolicyKey -ErrorAction Ignore).Count) { return New-Context 'PolicyManaged' }
    $foreign = @(Get-DnsClientNrptRule -ErrorAction Stop | Where-Object { $_.Namespace -contains '.' -and $_.Comment -ne $script:RuleComment })
    if ($foreign.Count) { return New-Context 'ForeignRule' }

    $up = @{}
    Get-NetAdapter -IncludeHidden -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' } | ForEach-Object { $up[[int]$_.ifIndex] = $_ }
    $metric = @{}
    Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop | ForEach-Object { $metric[[int]$_.ifIndex] = [int]$_.InterfaceMetric }
    $routes = @(Get-NetRoute -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $up.ContainsKey([int]$_.ifIndex) })

    # Many VPN clients cover the default route with two /1 routes instead of replacing it.
    if (@($routes | Where-Object { $_.DestinationPrefix -in '0.0.0.0/1', '128.0.0.0/1' }).Count) { return New-Context 'Vpn' }
    $default = @($routes | Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' } |
            Sort-Object { [int]$_.RouteMetric + $metric[[int]$_.ifIndex] })
    if (-not $default.Count) {
        if (@(Get-NetRoute -DestinationPrefix '::/0' -ErrorAction Ignore | Where-Object { $up.ContainsKey([int]$_.ifIndex) }).Count) { return New-Context 'Unidentified' }
        return New-Context 'Offline'
    }
    $index = [int]$default[0].ifIndex
    if (-not $up[$index].HardwareInterface) { return New-Context 'Vpn' }

    $gateway = $default[0].NextHop
    $address = Get-NetIPAddress -InterfaceIndex $index -AddressFamily IPv4 -ErrorAction Ignore | Where-Object { $_.AddressState -eq 'Preferred' } | Select-Object -First 1
    $dns = @(Get-DnsClientServerAddress -InterfaceIndex $index -ErrorAction Stop | ForEach-Object { $_.ServerAddresses } | ForEach-Object {
            $ip = [Net.IPAddress]::Parse($_)
            if ($ip.IsIPv6LinkLocal) { $ip.ScopeId = $index }
            if (-not $ip.IsIPv6SiteLocal) { $ip.ToString() }
        } | Select-Object -Unique | Select-Object -First 8) # a longer list could outlast the task's 5 minutes
    if (-not $address -or -not $dns.Count) { return New-Context 'Unidentified' -DnsServers $dns }

    $ping = New-Object Net.NetworkInformation.Ping # fills the neighbour table
    try { [void]$ping.Send($gateway, 1000) } catch { $null = $_ } finally { $ping.Dispose() }
    $mac = Get-NetNeighbor -InterfaceIndex $index -IPAddress $gateway -ErrorAction Ignore | Select-Object -First 1 -ExpandProperty LinkLayerAddress
    $id = Get-NetworkId -GatewayMac $mac -Subnet (Get-Subnet $address.IPAddress $address.PrefixLength)
    $status = if ($id) { 'Ready' } else { 'Unidentified' }
    New-Context $status -Id $id -DnsServers $dns -LocalAddress $address.IPAddress
}

function Test-ServerRoute {
    # Rule queries follow the routing table, but measurements are bound to this network's adapter. A VPN route
    # to the same subnet sends them to another device. Without any route nothing is diverted.
    param([string]$Server, [string]$LocalAddress)
    $index = (Get-NetIPAddress -IPAddress $LocalAddress -ErrorAction Stop | Select-Object -First 1).InterfaceIndex
    $route = @(Find-NetRoute -RemoteIPAddress $Server -ErrorAction Ignore)
    -not $route.Count -or $route[0].InterfaceIndex -eq $index
}

function Get-OwnRule {
    @(Get-DnsClientNrptRule -ErrorAction Stop | Where-Object { $_.Comment -eq $script:RuleComment })
}

function Set-OwnRule {
    param([string[]]$Servers)
    $invalid = @($Servers | Where-Object { -not (Test-RuleAddress $_) })
    if ($invalid.Count) { throw "Not usable in a DNS rule: $($invalid -join ', ')" }
    $rules = @(Get-OwnRule)
    if ($rules.Count) {
        # Updating in place leaves no moment without a rule.
        Set-DnsClientNrptRule -Name $rules[0].Name -NameServers $Servers -ErrorAction Stop
        $rules | Select-Object -Skip 1 | ForEach-Object { Remove-DnsClientNrptRule -Name $_.Name -Force -ErrorAction Stop }
    }
    else { Add-DnsClientNrptRule -Namespace '.' -NameServers $Servers -Comment $script:RuleComment -ErrorAction Stop }
    Clear-DnsClientCache
}

function Remove-OwnRule {
    $rules = @(Get-OwnRule)
    if (-not $rules.Count) { return }
    $rules | ForEach-Object { Remove-DnsClientNrptRule -Name $_.Name -Force -ErrorAction Stop }
    Clear-DnsClientCache
}

function Read-JsonFile {
    param([string]$Path, $Default)
    if (-not (Test-Path -LiteralPath $Path)) { return $Default }
    # A locked file must fail: read as empty, it would drop the pins.
    $json = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction Stop
    try { ConvertFrom-Json $json } catch { $Default }
}

function Write-JsonFile {
    param([string]$Path, $Value)
    $temp = "$Path.tmp"
    [IO.File]::WriteAllText($temp, (ConvertTo-Json -InputObject $Value -Depth 5))
    Move-Item -LiteralPath $temp -Destination $Path -Force
}

function Get-Pin {
    param([string]$Path)
    $config = Read-JsonFile $Path $null
    if ($config -and $config.PSObject.Properties['pins']) { @($config.pins) }
}

function Set-Pin {
    # An empty server list removes the pin.
    param([string]$Path, [string]$Id, [string[]]$Servers = @())
    $pins = @(Get-Pin $Path | Where-Object { $_.id -ne $Id })
    # Windows returns rule servers in standard form, so another spelling would never match the rule.
    $standard = @($Servers | ForEach-Object { [Net.IPAddress]::Parse($_).ToString() })
    if ($standard.Count) { $pins += [pscustomobject]@{ id = $Id; servers = $standard } }
    Write-JsonFile $Path ([pscustomobject]@{ pins = @($pins) })
}

function New-WindowsIo {
    param([string]$Root)
    $script:LogPath = Join-Path $Root 'adaptive-dns.log'
    $script:StatePath = Join-Path $Root 'state.json'
    $script:ConfigPath = Join-Path $Root 'config.json'
    @{
        GetContext = { Get-NetworkContext }
        GetRule    = { Get-OwnRule | ForEach-Object { $_.NameServers } | ForEach-Object { "$_" } }
        SetRule    = { param($servers) Set-OwnRule -Servers $servers }
        RemoveRule = { Remove-OwnRule }
        Measure    = { param($server, $local) Measure-DnsServer -Server $server -LocalAddress $local }
        TestRoute  = { param($server, $local) Test-ServerRoute -Server $server -LocalAddress $local }
        GetPins    = { Get-Pin $script:ConfigPath }
        GetState   = { Read-JsonFile $script:StatePath $null }
        SetState   = { param($state) Write-JsonFile $script:StatePath $state }
        Sleep      = { param($seconds) Start-Sleep -Seconds $seconds }
        Log        = {
            param($text)
            # A log that cannot be written must not stop a rule change.
            try {
                if ((Test-Path -LiteralPath $script:LogPath) -and (Get-Item -LiteralPath $script:LogPath).Length -gt 256KB) { Move-Item -LiteralPath $script:LogPath -Destination "$script:LogPath.old" -Force -ErrorAction Stop }
                Add-Content -LiteralPath $script:LogPath -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $text) -Encoding UTF8 -ErrorAction Stop
            }
            catch { $null = $_ }
        }
    }
}

#endregion
#region Engine

function Measure-Network {
    # Two rounds, added together: one round of 12 is too few to tell 10% loss from 30%.
    param($Io, $Context)
    foreach ($server in $Context.DnsServers) {
        $rounds = @(1..2 | ForEach-Object { & $Io.Measure $server $Context.LocalAddress })
        $medians = @($rounds | Where-Object { $null -ne $_.MedianMs } | ForEach-Object { $_.MedianMs })
        [pscustomobject]@{
            Server   = $server
            Sent     = ($rounds | Measure-Object Sent -Sum).Sum
            Answered = ($rounds | Measure-Object Answered -Sum).Sum
            MedianMs = if ($medians.Count) { ($medians | Measure-Object -Maximum).Maximum } else { $null }
        }
    }
}

function Test-SameNetwork {
    param($Io, $Context)
    $now = & $Io.GetContext
    # A new local address (Wi-Fi to cable) also makes the measurement void.
    $now.Status -eq 'Ready' -and $now.Id -eq $Context.Id -and $now.LocalAddress -eq $Context.LocalAddress
}

function Test-AnyAnswer {
    # Alive means any reply: during an internet outage a good router still answers SERVFAIL.
    param($Io, $Context, [string[]]$Servers, [int]$Rounds)
    for ($i = 1; $i -le $Rounds; $i++) {
        foreach ($server in $Servers) { if ((& $Io.Measure $server $Context.LocalAddress).Replied -gt 0) { return $true } }
        if ($i -lt $Rounds) { & $Io.Sleep 5 }
    }
    $false
}

function Invoke-Pass {
    # One pass. Returns what was done; 'Retry' means the network changed while measuring.
    param($Io, [switch]$Final)
    $context = & $Io.GetContext
    $rule = @(& $Io.GetRule)
    $state = & $Io.GetState
    $lastId = if ($state) { $state.networkId } else { $null }
    $wasDown = [bool]($state -and $state.pinnedDown)

    switch ($context.Status) {
        'Offline' { return 'Offline' } # keep the rule, so that coming home needs no change
        { $_ -in 'Vpn', 'ForeignRule', 'PolicyManaged' } {
            if ($rule.Count) { & $Io.RemoveRule }
            return $context.Status
        }
        'Unidentified' {
            # Usually DHCP is still busy, so only the last attempt may drop the rule.
            if ($Final -and $rule.Count -and @($rule | Where-Object { $context.DnsServers -notcontains $_ }).Count) { & $Io.RemoveRule }
            return 'Unidentified'
        }
    }

    $pin = @(& $Io.GetPins | Where-Object { $_.id -eq $context.Id })
    if ($pin.Count) {
        $target = @($pin[0].servers | Where-Object { & $Io.TestRoute $_ $context.LocalAddress })
        if (-not $target.Count) {
            if ($rule.Count) { & $Io.RemoveRule }
            return 'Vpn'
        }
        if ($wasDown -and $lastId -eq $context.Id -and -not (Test-AnyAnswer $Io $context $target 1)) { return 'PinnedDown' }
        # Saved before the rule is written: 'pinnedDown' must never be true while a rule exists.
        if ($lastId -ne $context.Id -or $wasDown) { & $Io.SetState ([pscustomobject]@{ networkId = $context.Id; pinnedDown = $false }) }
        if (-not (Test-SameServer $rule $target)) { & $Io.SetRule $target }
        $alive = Test-AnyAnswer $Io $context $target 3
        if (-not (Test-SameNetwork $Io $context)) { return 'Retry' }
        if ($alive) { return 'Pinned' }
        & $Io.RemoveRule
        & $Io.SetState ([pscustomobject]@{ networkId = $context.Id; pinnedDown = $true })
        return 'PinnedDown'
    }

    if ($lastId -ne $context.Id) {
        # A rule from another network may point nowhere here. Drop it before measuring.
        if ($rule.Count) { & $Io.RemoveRule; $rule = @() }
        & $Io.SetState ([pscustomobject]@{ networkId = $context.Id; pinnedDown = $false })
    }
    $measured = @(Measure-Network $Io $context)
    $target = @(Select-RuleServer -Measurements $measured -CurrentServers $rule | Where-Object { & $Io.TestRoute $_ $context.LocalAddress })
    if (-not (Test-SameNetwork $Io $context)) { return 'Retry' }
    if (-not (Test-SameServer $rule $target)) {
        & $Io.Log ('measured: ' + (@($measured | ForEach-Object { "$($_.Server) $($_.Answered)/$($_.Sent) $($_.MedianMs)ms" }) -join '; '))
        if ($target.Count) { & $Io.SetRule $target } else { & $Io.RemoveRule }
    }
    if ($target.Count) { 'Adapted' } else { 'SystemDefault' }
}

function Invoke-DnsAdaptation {
    param([Parameter(Mandatory)]$Io)
    $failure = $null
    $result = 'Retry'
    for ($attempt = 1; $attempt -le 4 -and $result -in 'Retry', 'Unidentified', 'Offline'; $attempt++) {
        if ($attempt -gt 1) { & $Io.Sleep 3 }
        $failure = $null
        try { $result = Invoke-Pass $Io -Final:($attempt -eq 4) } catch { $failure = $_; $result = 'Retry' }
    }
    if ($failure) {
        $result = 'Error'
        & $Io.Log "error: $($failure.Exception.Message)"
        # Fall back to plain Windows behaviour, but only when this is certainly not a pinned network.
        try {
            $context = & $Io.GetContext
            $pinned = @(& $Io.GetPins | Where-Object { $_.id -eq $context.Id }).Count -gt 0
            if ($context.Status -notin 'Offline', 'Unidentified' -and -not $pinned) { & $Io.RemoveRule }
        }
        catch { & $Io.Log "rule left as it is: $($_.Exception.Message)" }
    }
    $result
}

#endregion

Export-ModuleMember -Function *-*
