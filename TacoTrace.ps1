<#
.SYNOPSIS
    TacoTrace - a small tool that traces where your connection breaks.

.DESCRIPTION
    Tests the gateway, internet access (ping and TCP 443) and each DNS server,
    then reports the likely cause of any problem. Results are saved to a log.

    Exit codes: 0 no problem found, 1 no default gateway, 2 local network,
    3 internet connection, 4 DNS, 5 HTTPS/web access.
.PARAMETER Extended
    Send 8 pings per target (instead of 1) and run the web page tests.
.PARAMETER PingCount
    Override the number of pings per target.
.PARAMETER TestIP
    IP address for the ping and TCP 443 tests.
.PARAMETER TestDomain
    Domain for the ping, TCP 443, DNS and web page tests.
.PARAMETER LogDirectory
    Folder for the log file. Created if missing. Falls back to %TEMP% if it can't be used.
.PARAMETER NoPause
    Don't wait for Enter at the end (useful for scheduled runs).
.PARAMETER Version
    Print the script version and author, then exit.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\TacoTrace.ps1
.EXAMPLE
    .\TacoTrace.ps1 -Extended -TestDomain contoso.com -LogDirectory C:\Temp

.NOTES
    Author:  @pin3c0n3 https://taco.solutions/
    Version: 1.0.0
#>
[CmdletBinding()]
param(
    [switch]$Extended,
    [ValidateRange(1, 100)]
    [int]$PingCount,
    [ValidateNotNullOrEmpty()]
    [string]$TestIP = '8.8.8.8',
    [ValidateNotNullOrEmpty()]
    [string]$TestDomain = 'google.com',
    [ValidateNotNullOrEmpty()]
    [string]$LogDirectory = 'C:\Admin',
    [switch]$NoPause,
    [switch]$Version
)

# Script identity - keep ScriptVersion in sync with the .NOTES block and README changelog.
$script:ScriptName    = 'TacoTrace'
$script:ScriptVersion = '1.0.0'
$script:ScriptTagline = 'a small tool that traces where your connection breaks'
$script:ScriptAuthor  = '@pin3c0n3'
$script:ScriptUrl     = 'https://taco.solutions/'

if ($Version) {
    Write-Host ("{0} v{1} by {2}" -f $script:ScriptName, $script:ScriptVersion, $script:ScriptAuthor)
    Write-Host $script:ScriptTagline
    Write-Host $script:ScriptUrl
    exit 0
}

$ProgressPreference = 'SilentlyContinue'   # the progress bar slows PowerShell 5.1

# Older Windows PowerShell setups don't enable TLS 1.2. Leave SystemDefault (0) alone.
if ([int][Net.ServicePointManager]::SecurityProtocol -ne 0) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
}

if (-not $PingCount) { $PingCount = if ($Extended) { 8 } else { 1 } }

$logName = '{0:yyyy-MM-dd_HH-mm-ss}-TacoTrace.log' -f (Get-Date)
$script:logging = $false
foreach ($folder in $LogDirectory, [IO.Path]::GetTempPath()) {
    try {
        $null = New-Item -Path $folder -ItemType Directory -Force -ErrorAction Stop
        $LogPath = Join-Path $folder $logName
        $null = New-Item -Path $LogPath -ItemType File -Force -ErrorAction Stop
        $script:logging = $true
        break
    } catch {
        Write-Warning "Cannot write a log in $folder."
    }
}

# Writes a line to the screen and the log
function Write-Line {
    param([string]$Text, [string]$Color)
    if ($Color) { Write-Host $Text -ForegroundColor $Color } else { Write-Host $Text }
    if ($script:logging) { Add-Content -Path $LogPath -Value $Text }
}

# UI helpers - every action the script takes is announced on screen
function Write-Step { param([string]$Message) Write-Line ''; Write-Line ">> $Message" 'Cyan' }
function Write-Info { param([string]$Message) Write-Line "   $Message" 'Gray' }
function Write-Good { param([string]$Message) Write-Line "   [OK] $Message" 'Green' }
function Write-Note { param([string]$Message) Write-Line "   [!]  $Message" 'Yellow' }
function Write-Bad  { param([string]$Message) Write-Line "   [X]  $Message" 'Red' }

function Write-Result {
    param([string]$Label, [bool]$Passed, [string]$Detail)
    if ($Detail) { $Label += " ($Detail)" }
    if ($Passed) { Write-Good $Label } else { Write-Bad $Label }
}

function Test-Ping {
    param([string]$Label, [string]$Target)
    $replies = 0
    for ($i = 0; $i -lt $PingCount; $i++) {
        if (Test-Connection -ComputerName $Target -Count 1 -Quiet -ErrorAction SilentlyContinue) { $replies++ }
    }
    Write-Result "Ping to $Label $Target" ($replies -gt 0) "$replies/$PingCount replies"
    return ($replies -gt 0)
}

function Test-Port443 {
    param([string]$Target)
    $client = New-Object System.Net.Sockets.TcpClient
    try     { $open = $client.ConnectAsync($Target, 443).Wait(3000) -and $client.Connected }
    catch   { $open = $false }
    finally { $client.Close() }
    Write-Result "TCP 443 to $Target" $open
    return $open
}

function Test-Web {
    param([string]$Label, [string]$Uri)
    $request = @{ Uri = $Uri; TimeoutSec = 5; UseBasicParsing = $true; ErrorAction = 'Stop' }
    try {
        $null = Invoke-WebRequest @request
        Write-Result $Label $true
        return $true
    } catch {
        # An HTTP error status (401, 403...) still means the server answered
        $response = $_.Exception.Response
        if ($response) {
            Write-Result $Label $true "HTTP $([int]$response.StatusCode)"
            return $true
        }
        Write-Result $Label $false $_.Exception.Message
        return $false
    }
}

# Uses .NET directly so a self-signed certificate is accepted for this one
# connection only, in both PowerShell 5.1 and 7
function Test-GatewayWeb {
    param([string]$Address)
    $label = 'Web page of the gateway'
    $client = New-Object System.Net.Sockets.TcpClient
    $stream = $null
    try {
        if (-not $client.ConnectAsync($Address, 443).Wait(3000)) { throw 'Connection timed out' }
        $client.ReceiveTimeout = 5000
        $client.SendTimeout = 5000
        $acceptAny = [System.Net.Security.RemoteCertificateValidationCallback] { $true }
        $stream = New-Object System.Net.Security.SslStream($client.GetStream(), $false, $acceptAny)
        if ($PSVersionTable.PSVersion.Major -lt 6) {
            $stream.AuthenticateAsClient($Address, $null, [System.Security.Authentication.SslProtocols]::Tls12, $false)
        } else {
            $stream.AuthenticateAsClient($Address)
        }
        $bytes = [Text.Encoding]::ASCII.GetBytes("GET / HTTP/1.1`r`nHost: $Address`r`nConnection: close`r`n`r`n")
        $stream.Write($bytes, 0, $bytes.Length)
        $status = (New-Object System.IO.StreamReader($stream)).ReadLine()
        if ($status -notmatch '^HTTP/\S+ (\d{3})') { throw 'No HTTP response' }
        Write-Result $label $true "HTTP $($Matches[1])"
    } catch {
        Write-Result $label $false $_.Exception.GetBaseException().Message
    } finally {
        if ($stream) { $stream.Dispose() }
        $client.Close()
    }
}

function Exit-WithSummary {
    param([int]$Code, [string]$Message, [string[]]$Warnings)
    Write-Line ''
    Write-Line '=============================================' 'Cyan'
    Write-Line '   SUMMARY' 'Cyan'
    Write-Line '=============================================' 'Cyan'
    if ($Code -eq 0) { Write-Good $Message } else { Write-Bad $Message }
    foreach ($warning in $Warnings) { Write-Note $warning }
    if ($script:logging) {
        Write-Host ''
        Write-Host "   Full log saved to: $LogPath" -ForegroundColor Gray
    }
    if (-not $NoPause) {
        Write-Host ''
        Read-Host 'Press Enter to close' | Out-Null
    }
    exit $Code
}

Write-Line '=============================================' 'Cyan'
Write-Line "   $script:ScriptName" 'Cyan'
Write-Line "   $script:ScriptTagline" 'Cyan'
Write-Line "   v$script:ScriptVersion  |  by $script:ScriptAuthor  |  $script:ScriptUrl" 'DarkCyan'
Write-Line '=============================================' 'Cyan'
if ($script:logging) { Write-Info "Logging to: $LogPath" }

Write-Step 'Finding the active connection...'

# Use the default route with the lowest total metric (the one Windows prefers)
$route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
    Where-Object { $_.NextHop -ne '0.0.0.0' } |
    Sort-Object { $_.RouteMetric + (Get-NetIPInterface -InterfaceIndex $_.InterfaceIndex -AddressFamily IPv4).InterfaceMetric } |
    Select-Object -First 1

if (-not $route) {
    Exit-WithSummary 1 'No default gateway found. Check your cable or Wi-Fi, then restart the adapter.'
}

$gateway = $route.NextHop
$ip = (Get-NetIPAddress -InterfaceIndex $route.InterfaceIndex -AddressFamily IPv4 |
       Where-Object { $_.IPAddress -notlike '169.254.*' }).IPAddress

Write-Info "Name:    $($route.InterfaceAlias)"
Write-Info "IP:      $($ip -join ', ')"
Write-Info "Gateway: $gateway"

Write-Step 'Testing connectivity...'
$gatewayPing = Test-Ping 'gateway' $gateway
$ipPing      = Test-Ping 'well known IP' $TestIP
$domainPing  = Test-Ping 'well known domain' $TestDomain
$ipTcp       = Test-Port443 $TestIP
$domainTcp   = Test-Port443 $TestDomain

Write-Step 'Testing DNS servers...'
$dnsServers = @((Get-DnsClientServerAddress -InterfaceIndex $route.InterfaceIndex).ServerAddresses)
$dnsPassed = 0
foreach ($server in $dnsServers) {
    try {
        $records = Resolve-DnsName -Name $TestDomain -Server $server -DnsOnly -ErrorAction Stop
        $addresses = ($records | Where-Object { $_.IPAddress }).IPAddress -join ', '
        if ($addresses) { $dnsPassed++ }
        Write-Result "DNS server $server resolving $TestDomain" ([bool]$addresses) $addresses
    } catch {
        Write-Result "DNS server $server resolving $TestDomain" $false $_.Exception.Message
    }
}

$webPassed = $true
if ($Extended) {
    Write-Step 'Testing web pages...'
    $webPassed = Test-Web "Web page of $TestDomain" "https://$TestDomain"

    # Informational only: many gateways have no web page
    Test-GatewayWeb $gateway
}

# Work outward from the computer to find the first thing that is broken
if (-not ($ipPing -or $ipTcp -or $domainPing -or $domainTcp)) {
    if (-not $gatewayPing) {
        Exit-WithSummary 2 'Cannot reach the gateway or internet. Check your cable or Wi-Fi and restart your router.'
    }
    Exit-WithSummary 3 'The gateway answers but the internet does not. Restart your router or modem, or contact your ISP.'
}
if ($dnsPassed -eq 0) {
    Exit-WithSummary 4 'The internet is reachable but DNS is failing. Check your DNS settings.'
}
if (-not ($domainPing -or $domainTcp)) {
    Exit-WithSummary 5 "Cannot reach $TestDomain. A firewall or content filter may be blocking it, or the site is down."
}
if (-not $webPassed) {
    Exit-WithSummary 5 "Could not load https://$TestDomain. Check proxy, firewall and date/time settings."
}

$warnings = @()
if ($dnsPassed -lt $dnsServers.Count) { $warnings += 'At least one DNS server failed.' }
if (-not ($ipTcp -or $domainTcp))     { $warnings += 'TCP 443 failed. A firewall or proxy may be in use.' }
if (-not ($gatewayPing -and $ipPing -and $domainPing)) { $warnings += 'Some pings failed, but ping is often blocked.' }
Exit-WithSummary 0 'No connection problem found.' $warnings
