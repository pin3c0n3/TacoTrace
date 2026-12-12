# TacoTrace

*A small tool that traces where your connection breaks.*

**Version:** 1.0.0  
**Author:** @pin3c0n3 - https://taco.solutions/

Checks a Windows network connection step by step, from your gateway out to the internet. At the end it prints a summary of the likely cause of any problem and saves a log.

## Requirements

- Windows 10, Windows 11 or Windows Server.
- Windows PowerShell 5.1 or PowerShell 7+.
- Administrator rights are not required for the tests.

## Quick start

Open PowerShell in the folder containing the script and run:

```powershell
powershell -ExecutionPolicy Bypass -File .\TacoTrace.ps1
```

## What it does

1. Finds the active connection and shows its name, IP and gateway.
2. Pings the gateway, the test IP and the test domain.
3. Tests TCP 443 to the test IP and domain.
4. Tests each DNS server on the active adapter.
5. With `-Extended`, loads the web page of the test domain and the gateway.
6. Prints a summary with the likely cause and saves a log.

## Parameters

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-Extended` | switch | off | Send 8 pings per target and run the web page tests. |
| `-PingCount` | int | 1 (8 with `-Extended`) | Pings per target, 1 to 100. |
| `-TestIP` | string | `8.8.8.8` | IP for the ping and TCP 443 tests. |
| `-TestDomain` | string | `google.com` | Domain for the ping, TCP 443, DNS and web page tests. |
| `-LogDirectory` | string | `C:\Admin` | Folder for the log file. Created if missing. Falls back to `%TEMP%` if it can't be used. |
| `-NoPause` | switch | off | Don't wait for Enter at the end. Use for scheduled or unattended runs. |
| `-Version` | switch | off | Print the script version and author, then exit. |

## Usage examples

**Quick check:**
```powershell
.\TacoTrace.ps1
```

**Thorough check:**
```powershell
.\TacoTrace.ps1 -Extended
```

**Test different targets:**
```powershell
.\TacoTrace.ps1 -TestIP 1.1.1.1 -TestDomain contoso.com
```

**Unattended run with logs somewhere else:**
```powershell
.\TacoTrace.ps1 -NoPause -LogDirectory 'D:\Logs\network'
```

## Logging

Each run writes its results to:

```
C:\Admin\yyyy-MM-dd_HH-mm-ss-TacoTrace.log
```

Logs contain your adapter name, internal IP addresses and DNS servers. Review them before sharing.

## Exit codes

| Code | Meaning |
|---|---|
| `0` | No problem found (there may be warnings). |
| `1` | No default gateway. |
| `2` | Cannot reach the gateway or internet. |
| `3` | Gateway answers, internet does not. |
| `4` | DNS failure. |
| `5` | HTTPS or web access failure. |

## Notes and limitations

- Some networks and devices block ping. A failed ping alone is reported as a warning.
- Many gateways have no web page, so that test doesn't affect the result.
- A VPN route with no next-hop address is not tested.
- This script hasn't been run on a live Windows machine, so test it once before relying on it.

## Versioning

This project uses [Semantic Versioning](https://semver.org/): `MAJOR.MINOR.PATCH`.

When releasing a new version, update it in three places: the `Version:` line in the script's `.NOTES` block, the `$script:ScriptVersion` variable, and the header and changelog in this README.

## Changelog

### 1.0.0
- Initial release.

## Author

@pin3c0n3 - [https://taco.solutions/](https://taco.solutions/)
