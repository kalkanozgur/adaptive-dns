# Adaptive DNS

Keeps Windows name lookups fast on every network. When one of the DNS servers a network hands out does not answer reliably, Windows can hang for about 11 seconds on a lookup, and downloads stall with it. Adaptive DNS measures the servers of the current network and makes Windows use only the healthy ones. When you switch networks, it adapts again.

Türkçe: [README.tr.md](README.tr.md)

| Field | Value |
|---|---|
| Status | Prototype |
| Platform | Windows 10/11, Windows PowerShell 5.1 or later |
| Dependencies | None |
| Started | 2027-01-01 |

## Is this your problem?

- Steam or other downloads jump between full speed and zero, while ping looks perfect.
- Websites sometimes take about 10 seconds to start loading.
- Your router announces itself as an IPv6 DNS server (`fe80::1`) and drops some of the queries.

Measure without installing anything or changing any setting:

```powershell
powershell -ExecutionPolicy Bypass -File software\src\adaptive-dns.ps1 check
```

A server marked `Bad` next to one marked `Good` is the case this tool fixes. If every server is `Good`, you do not need it. `Unsure` is a borderline result: it never changes the current state. `UsableInRule: False` means a rule cannot use that server: it is link-local, or a VPN route leads its address to another device.

## Install

Run from the repository folder in an elevated PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File software\scripts\install.ps1
```

To also pin the network you are on to a server you know is good:

```powershell
powershell -ExecutionPolicy Bypass -File software\scripts\install.ps1 -PinDnsServer 192.168.1.1
```

If you already made a DNS rule for all names (`.`) yourself, the installer can take it over by its comment: add `-AdoptRuleComment "<comment>"`. From then on the tool may change or remove it, and uninstalling removes it.

## What it does

| Situation | Behaviour |
|---|---|
| All DNS servers healthy | No rule; Windows works as usual |
| Some servers unreliable | Names go only to the healthy servers of this network |
| No server healthy | No rule; Windows decides |
| Pinned network | Your servers, at once, without waiting for a measurement. Writes nothing if the rule is already right |
| Pinned servers completely silent | Rule suspended, restored when they answer again |
| Disconnected | Rule kept, so returning to the same network needs no change |
| Another network | Old rule removed first, then measured |
| VPN carries the default route, or another program owns the `.` rule | Rule removed; the tool stays out of the way |
| Another adapter (VPN) carries the route to a DNS server | That server is not used in a rule, pinned or not |
| DNS rules managed by Group Policy | Our rule removed; the policy decides |

- It only uses DNS servers that your network provides or that you pin. It never switches you to a public DNS service.
- It only changes its own rule, or one you hand over with `-AdoptRuleComment`. Rules from Tailscale and other programs stay as they are.
- It runs as a scheduled task on network change, wake-up, startup and every 15 minutes. Nothing runs in between.
- Measuring sends 24 small queries to each of the network's servers, at most eight servers (12 to 36 to a pinned one), for common names and random names under `akamaized.net` and `cloudfront.net`. There is no telemetry.
- The network is recognised by a hash of the router's MAC address and the subnet. It is stored only on your computer.

It does not raise your line speed. It removes the stalls caused by unanswered DNS queries.

## Commands

Installed in `C:\Program Files\AdaptiveDns`. Windows blocks scripts by default, so run them like this:

```powershell
powershell -ExecutionPolicy Bypass -File "C:\Program Files\AdaptiveDns\adaptive-dns.ps1" status
```

| Command | Purpose | Elevated |
|---|---|---|
| `adaptive-dns.ps1 status` | Current network, pin and rule | No |
| `adaptive-dns.ps1 check` | Measure the DNS servers | No |
| `adaptive-dns.ps1 pin [-DnsServer <ip>]` | Pin this network; without an address, to its healthy servers | Yes |
| `adaptive-dns.ps1 unpin` | Remove the pin | Yes |
| `adaptive-dns.ps1 run` | Adapt now | Yes |
| `uninstall.ps1` | Remove the task, the rule and the files | Yes |

Each change of the result is logged in `adaptive-dns.log` in the same folder.

## Limits

- After you move to another network, the old rule can stay active for a few seconds until the task runs.
- A rule cannot hold link-local servers (`fe80::`). If only such a server is healthy, no rule is set.
- If a VPN such as Tailscale routes the same subnet as your network (often `192.168.1.0/24`), your router cannot be used in a rule. Change one of the two subnets.
- A new router means a new network: pin it again.
- With an external Hyper-V switch, the default route is on a virtual adapter, which is treated like a VPN.

## Development

```powershell
powershell -ExecutionPolicy Bypass -File software\tests\run-tests.ps1
```

The tests need no modules and do not touch system settings. CI also installs, runs and removes the tool on a clean Windows machine. Current state: `HANDOFF.md`. Rules: `AGENTS.md`.

## License

[MIT](LICENSE)
