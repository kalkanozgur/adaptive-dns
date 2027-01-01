# Self-contained tests, no modules needed: powershell -File software\tests\run-tests.ps1
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\src\AdaptiveDns.psm1') -Force
$script:failed = 0
$script:passed = 0
function Test([string]$Name, [scriptblock]$Body) {
    try { & $Body; $script:passed++; "ok    $Name" } catch { $script:failed++; "FAIL  $Name - $($_.Exception.Message)" }
}
function Equal($Expected, $Actual) {
    $e = @($Expected) -join ','; $a = @($Actual) -join ','
    if ($e -ne $a) { throw "expected '$e', got '$a'" }
}

$home4 = '192.168.1.1'; $home6 = 'fe80::1%3'
function Get-Fake {
    # In-memory network and rule store; Calls records every write.
    param($Status = 'Ready', $Id = 'home', $Dns = @($home4, $home6), $Rule = @(), $Pins = @(), $Loss = @{}, $State = $null)
    $script:w = @{ Status = $Status; Id = $Id; Dns = $Dns; Rule = @($Rule); Pins = @($Pins); Loss = $Loss; State = $State; Calls = @(); OnMeasure = $null; Throw = 0; Servfail = $false; Local = '10.0.0.2'; Diverted = @() }
    @{
        GetContext = {
            if ($script:w.Throw -gt 0) { $script:w.Throw--; throw 'boom' }
            [pscustomobject]@{ Status = $script:w.Status; Id = $script:w.Id; DnsServers = @($script:w.Dns); LocalAddress = $script:w.Local }
        }
        GetRule    = { $script:w.Rule }
        SetRule    = { param($s) $script:w.Calls += "set:$($s -join '+')"; $script:w.Rule = @($s) }
        RemoveRule = { if ($script:w.Rule.Count) { $script:w.Calls += 'remove'; $script:w.Rule = @() } }
        Measure    = {
            param($s, $l)
            $null = $l
            if ($script:w.OnMeasure) { & $script:w.OnMeasure }
            $lost = if ($script:w.Servfail) { 12 } else { [int]$script:w.Loss[$s] }
            $replied = if ($script:w.Servfail) { 12 } else { 12 - $lost }
            [pscustomobject]@{ Server = $s; Sent = 12; Replied = $replied; Answered = 12 - $lost; MedianMs = if ($lost -lt 12) { 150 } else { $null } }
        }
        TestRoute  = { param($s, $l) $null = $l; $script:w.Diverted -notcontains $s }
        GetPins    = { $script:w.Pins }
        GetState   = { $script:w.State }
        SetState   = { param($s) $script:w.State = $s }
        Sleep      = { }
        Log        = { }
    }
}
$pin = [pscustomobject]@{ id = 'home'; servers = @($home4) }
$atHome = [pscustomobject]@{ networkId = 'home'; pinnedDown = $false }

# Pinned network: its speed must never depend on a measurement
Test 'pinned network with the right rule writes nothing' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome
    Equal 'Pinned' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
Test 'pinned network survives heavy packet loss' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome -Loss @{ $home4 = 11 }
    Equal 'Pinned' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
Test 'losing the connection keeps the rule' {
    $io = Get-Fake -Status 'Offline' -Rule $home4 -Pins $pin -State $atHome
    Equal 'Offline' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
Test 'a passing error at home keeps the rule' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome; $w.Throw = 4
    Equal 'Error' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
Test 'slow DHCP at home keeps the rule' {
    $io = Get-Fake -Status 'Unidentified' -Dns @() -Rule $home4 -Pins $pin -State $atHome
    $io.Sleep = { $script:w.Status = 'Ready'; $script:w.Dns = @('192.168.1.1') }
    Equal 'Pinned' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
Test 'dead pinned server suspends the rule, then restores it' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome -Loss @{ $home4 = 12 }
    Equal 'PinnedDown' (Invoke-DnsAdaptation $io); Equal 'remove' $w.Calls
    Equal 'PinnedDown' (Invoke-DnsAdaptation $io); Equal 'remove' $w.Calls
    $w.Loss = @{}
    Equal 'Pinned' (Invoke-DnsAdaptation $io); Equal @('remove', "set:$home4") $w.Calls
}

Test 'a pinned server that dies again during the check does not keep its rule' {
    $io = Get-Fake -Pins $pin -State ([pscustomobject]@{ networkId = 'home'; pinnedDown = $true })
    $w.Measured = 0
    $w.OnMeasure = {
        $script:w.Measured++
        if ($script:w.Measured -eq 2) { $script:w.Local = '10.0.0.3' }
        if ($script:w.Measured -eq 3) { $script:w.Loss = @{ '192.168.1.1' = 12 } }
    }
    Equal 'PinnedDown' (Invoke-DnsAdaptation $io); Equal @("set:$home4", 'remove') $w.Calls
}
Test 'a pinned server gets three rounds to answer' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome -Loss @{ $home4 = 12 }
    $w.Measured = 0; $w.OnMeasure = { if (++$script:w.Measured -eq 3) { $script:w.Loss = @{} } }
    Equal 'Pinned' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
Test 'internet outage with a live router keeps the rule' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome; $w.Servfail = $true
    Equal 'Pinned' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
Test 'moving from Wi-Fi to cable at home keeps the rule' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome -Loss @{ $home4 = 12 }
    $io.Sleep = { $script:w.Local = '10.0.0.3' }
    $w.OnMeasure = { if ($script:w.Local -eq '10.0.0.3' -and $script:w.Measured++ -ge 2) { $script:w.Loss = @{} } }; $w.Measured = 0
    Equal 'Pinned' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}

Test 'a lasting read error keeps the rule' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome; $w.Throw = 99
    Equal 'Error' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}

# Other networks
Test 'leaving home while its server is checked removes the rule' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome
    $w.OnMeasure = { $script:w.Id = 'cafe'; $script:w.Dns = @('10.0.0.1') }
    Equal 'SystemDefault' (Invoke-DnsAdaptation $io); Equal 'remove' $w.Calls
}
Test 'slow DHCP away from home is retried' {
    $io = Get-Fake -Status 'Offline' -Id 'cafe' -Dns '10.0.0.1' -Rule $home4 -State $atHome
    $io.Sleep = { $script:w.Status = 'Ready' }
    Equal 'SystemDefault' (Invoke-DnsAdaptation $io); Equal 'remove' $w.Calls
}
Test 'home, away, home again' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome
    $w.Id = 'cafe'; $w.Dns = @('10.0.0.1')
    Equal 'SystemDefault' (Invoke-DnsAdaptation $io); Equal 'remove' $w.Calls
    $w.Id = 'home'; $w.Dns = @($home4, $home6)
    Equal 'Pinned' (Invoke-DnsAdaptation $io); Equal @('remove', "set:$home4") $w.Calls
}
Test 'stale rule goes before the first measurement' {
    $io = Get-Fake -Id 'cafe' -Dns '10.0.0.1' -Rule $home4 -State $atHome
    $w.OnMeasure = { if ($script:w.Rule.Count) { throw 'measured with a stale rule' } }
    Equal 'SystemDefault' (Invoke-DnsAdaptation $io)
}
Test 'unidentified network drops a foreign server in the end' {
    $io = Get-Fake -Status 'Unidentified' -Dns '10.0.0.1' -Rule $home4 -Pins $pin -State $atHome
    Equal 'Unidentified' (Invoke-DnsAdaptation $io); Equal 'remove' $w.Calls
}
Test 'partly broken DNS: only healthy servers are used' {
    $io = Get-Fake -Loss @{ $home6 = 4 }
    Equal 'Adapted' (Invoke-DnsAdaptation $io); Equal "set:$home4" $w.Calls
    Equal 'Adapted' (Invoke-DnsAdaptation $io); Equal "set:$home4" $w.Calls
}
Test 'a healthy server behind a VPN route is not used' {
    $io = Get-Fake -Loss @{ $home6 = 4 }; $w.Diverted = @($home4)
    Equal 'SystemDefault' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
Test 'a VPN route to the pinned server removes the rule until it is gone' {
    $io = Get-Fake -Rule $home4 -Pins $pin -State $atHome; $w.Diverted = @($home4)
    Equal 'Vpn' (Invoke-DnsAdaptation $io); Equal 'remove' $w.Calls
    $w.Diverted = @()
    Equal 'Pinned' (Invoke-DnsAdaptation $io); Equal @('remove', "set:$home4") $w.Calls
}
Test 'all DNS dead: no rule' {
    $io = Get-Fake -Loss @{ $home4 = 12; $home6 = 12 }
    Equal 'SystemDefault' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
Test 'only a link-local server is healthy: no rule' {
    $io = Get-Fake -Loss @{ $home4 = 12 }
    Equal 'SystemDefault' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
Test 'borderline loss never flips the state' {
    $unsure = @($home4, $home6 | ForEach-Object { [pscustomobject]@{ Server = $_; Sent = 24; Answered = 21; MedianMs = 20 } })
    Equal 'Unsure' (Get-ServerHealth $unsure[0])
    Equal $null (Select-RuleServer -Measurements $unsure)
    Equal $home4 (Select-RuleServer -Measurements $unsure -CurrentServers $home4)
}
Test 'a measurement is never applied to another network' {
    $io = Get-Fake -Id 'cafe' -Dns @('10.0.0.1', '10.0.0.2') -Loss @{ '10.0.0.2' = 12 }
    $w.OnMeasure = { $script:w.Id = 'hotel'; $script:w.Dns = @('10.9.9.9') }
    Equal 'SystemDefault' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
}
foreach ($status in 'Vpn', 'ForeignRule', 'PolicyManaged') {
    Test "$status removes our rule" {
        $io = Get-Fake -Status $status -Rule $home4 -Pins $pin
        Equal $status (Invoke-DnsAdaptation $io); Equal 'remove' $w.Calls
    }
}
Test 'error on an unknown network removes the rule' {
    $io = Get-Fake -Id 'cafe' -Rule $home4 -State ([pscustomobject]@{ networkId = 'cafe'; pinnedDown = $false })
    $io.Measure = { throw 'boom' }
    Equal 'Error' (Invoke-DnsAdaptation $io); Equal 'remove' $w.Calls
}

# Helpers
Test 'health limits' {
    $health = foreach ($case in @(91, 20), @(90, 20), @(86, 20), @(85, 20), @(100, 500), @(100, 501)) {
        Get-ServerHealth ([pscustomobject]@{ Sent = 100; Answered = $case[0]; MedianMs = $case[1] })
    }
    Equal @('Good', 'Unsure', 'Unsure', 'Bad', 'Good', 'Bad') $health
}
Test 'every server gets 24 queries' {
    $io = Get-Fake
    Equal @(24, 24) @(Measure-Network $io (& $io.GetContext) | ForEach-Object { $_.Sent })
}
Test 'rule addresses' {
    $seen = '192.168.1.1', '2001:db8::1', 'fe80::1%3', 'fec0::1', '127.0.0.1', '0.0.0.0', 'x;y' | ForEach-Object { Test-RuleAddress $_ }
    Equal @($true, $true, $false, $false, $false, $false, $false) $seen
}
Test 'server route' { Equal $true (Test-ServerRoute '127.0.0.1' '127.0.0.1') }
Test 'network id' {
    Equal (Get-NetworkId 'AA-BB-CC-DD-EE-FF' '10.0.0.0/24') (Get-NetworkId 'aa:bb:cc:dd:ee:ff' '10.0.0.0/24')
    Equal $null (Get-NetworkId '00-00-00-00-00-00' '10.0.0.0/24'); Equal $null (Get-NetworkId $null 'x')
    Equal '10.1.16.0/20' (Get-Subnet '10.1.30.7' 20)
}
Test 'pins file' {
    $file = Join-Path ([IO.Path]::GetTempPath()) "adaptive-dns-$([guid]::NewGuid()).json"
    try {
        Set-Pin $file 'a' @('10.0.0.1'); Set-Pin $file 'b' @('10.0.0.2', '10.0.0.3'); Set-Pin $file 'a' @('10.0.0.9')
        Equal @('b:10.0.0.2+10.0.0.3', 'a:10.0.0.9') (Get-Pin $file | ForEach-Object { "$($_.id):$($_.servers -join '+')" })
        Set-Pin $file 'b' '2001:DB8:0:0::1'; Equal '2001:db8::1' (Get-Pin $file | Where-Object { $_.id -eq 'b' }).servers
        Set-Pin $file 'a'; Set-Pin $file 'b'; Equal 0 @(Get-Pin $file).Count
        [IO.File]::WriteAllText($file, '{broken'); Equal 0 @(Get-Pin $file).Count
    }
    finally { Remove-Item -LiteralPath $file -ErrorAction Ignore }
}
Test 'a locked pins file keeps the rule' {
    $script:locked = Join-Path ([IO.Path]::GetTempPath()) "adaptive-dns-$([guid]::NewGuid()).json"
    Set-Pin $script:locked 'home' $home4
    $stream = [IO.File]::Open($script:locked, 'Open', 'Read', 'None')
    try {
        $io = Get-Fake -Rule $home4 -State $atHome -Loss @{ $home6 = 4 }
        $w.Rule = @('10.0.0.9'); $io.GetPins = { Get-Pin $script:locked }
        Equal 'Error' (Invoke-DnsAdaptation $io); Equal '' $w.Calls
    }
    finally { $stream.Close(); Remove-Item -LiteralPath $script:locked -ErrorAction Ignore }
}
Test 'a log that cannot be written is no error' {
    $io = New-WindowsIo -Root (Join-Path ([IO.Path]::GetTempPath()) "adaptive-dns-$([guid]::NewGuid())")
    & $io.Log 'text'
}
Test 'bad DNS replies are ignored' {
    $nxdomain = Read-DnsReply ([byte[]](1, 2, 0x81, 0x83, 0, 0, 0, 0, 0, 0, 0, 0)) 12
    Equal @(258, $true) @($nxdomain.Id, $nxdomain.Usable)
    Equal $false (Read-DnsReply ([byte[]](1, 2, 0x81, 0x82, 0, 0, 0, 0, 0, 0, 0, 0)) 12).Usable # SERVFAIL
    Equal $null (Read-DnsReply ([byte[]](1, 2, 0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0)) 12)            # a query
    Equal $null (Read-DnsReply ([byte[]](1, 2, 0x81)) 3)
}

# Real UDP sockets against a local server that drops every n-th query
function Use-DnsServer([int]$DropEvery, [scriptblock]$Body) {
    $script:ports = [hashtable]::Synchronized(@{})
    $udp = New-Object Net.Sockets.UdpClient((New-Object Net.IPEndPoint([Net.IPAddress]::Loopback, 0)))
    $ps = [PowerShell]::Create().AddScript({
            param($udp, $dropEvery, $ports)
            $n = 0
            while ($true) {
                $from = New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0)
                try { $d = $udp.Receive([ref]$from) } catch { return }
                $n++
                $ports[$from.Port] = $true
                if ($dropEvery -and $n % $dropEvery -eq 0) { continue }
                $d[2] = 0x81; $d[3] = 0x83
                [void]$udp.Send($d, $d.Length, $from)
            }
        }).AddArgument($udp).AddArgument($DropEvery).AddArgument($script:ports)
    $null = $ps.BeginInvoke()
    try { & $Body $udp.Client.LocalEndPoint.Port } finally { $udp.Close(); $ps.Stop(); $ps.Dispose() }
}
Test 'socket: healthy server' {
    Use-DnsServer 0 { param($port) Equal 12 (Measure-DnsServer '127.0.0.1' -Port $port -LocalAddress '127.0.0.1' -IntervalMs 10 -TimeoutMs 800).Answered }
}
Test 'socket: every query has its own source port' {
    Use-DnsServer 0 { param($port) $null = Measure-DnsServer '127.0.0.1' -Port $port -IntervalMs 10 -TimeoutMs 800; Equal 12 $script:ports.Count }
}
Test 'socket: one in three lost is Bad' {
    Use-DnsServer 3 {
        param($port)
        $m = Measure-DnsServer '127.0.0.1' -Port $port -IntervalMs 10 -TimeoutMs 800
        Equal 8 $m.Answered; Equal 'Bad' (Get-ServerHealth $m)
    }
}
Test 'socket: closed port' { Equal 0 (Measure-DnsServer '127.0.0.1' -Port 9 -IntervalMs 10 -TimeoutMs 300).Answered }

# Windows access, with the Windows cmdlets replaced inside the module. Keep these last.
$module = Get-Module AdaptiveDns
Test 'a server behind another adapter is diverted' {
    & $module {
        function script:Get-NetIPAddress { [pscustomobject]@{ InterfaceIndex = 3 } }
        function script:Find-NetRoute { [pscustomobject]@{ InterfaceIndex = 9 } }
    }
    Equal $false (Test-ServerRoute '192.168.1.1' '192.168.1.5')
}
Test 'rules of other programs are not ours' {
    & $module {
        function script:Get-DnsClientNrptRule {
            [pscustomobject]@{ Name = 'own'; Comment = 'adaptive-dns'; Namespace = '.' }
            [pscustomobject]@{ Name = 'foreign'; Comment = 'other'; Namespace = '.example.test' }
        }
    }
    Equal 'own' (Get-OwnRule | ForEach-Object { $_.Name })
}
Test 'two /1 routes are a VPN' {
    & $module {
        function script:Get-DnsClientNrptRule { }
        function script:Get-NetAdapter { [pscustomobject]@{ Status = 'Up'; ifIndex = 3; HardwareInterface = $true } }
        function script:Get-NetIPInterface { [pscustomobject]@{ ifIndex = 3; InterfaceMetric = 1 } }
        function script:Get-NetRoute { '0.0.0.0/1', '128.0.0.0/1' | ForEach-Object { [pscustomobject]@{ ifIndex = 3; DestinationPrefix = $_; RouteMetric = 0; NextHop = '0.0.0.0' } } }
    }
    Equal 'Vpn' (Get-NetworkContext).Status
}
Test 'at most eight DNS servers are measured' {
    & $module {
        function script:Get-NetRoute { [pscustomobject]@{ ifIndex = 3; DestinationPrefix = '0.0.0.0/0'; RouteMetric = 0; NextHop = '127.0.0.1' } }
        function script:Get-NetIPAddress { [pscustomobject]@{ IPAddress = '10.0.0.2'; PrefixLength = 24; AddressState = 'Preferred' } }
        function script:Get-NetNeighbor { [pscustomobject]@{ LinkLayerAddress = 'AA-BB-CC-DD-EE-FF' } }
        function script:Get-DnsClientServerAddress { [pscustomobject]@{ ServerAddresses = @('10.0.0.1') + @(1..12 | ForEach-Object { "10.0.0.$_" }) } }
    }
    $context = Get-NetworkContext
    Equal 'Ready' $context.Status; Equal @(1..8 | ForEach-Object { "10.0.0.$_" }) $context.DnsServers
}

"`n$script:passed passed, $script:failed failed (PowerShell $($PSVersionTable.PSVersion))"
if ($script:failed) { exit 1 }
