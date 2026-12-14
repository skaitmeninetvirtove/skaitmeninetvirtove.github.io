<#
.SYNOPSIS
    Atlieka tik skaitomą interneto ryšio diagnostiką.

.DESCRIPTION
    Skriptas nieko nekeičia: nevalo DNS talpyklos, neperkrauna adapterių
    ir nekeičia tinklo nustatymų.

    Jis patikrina tinklo adapterius, Wi-Fi signalą, maršrutizatorių,
    DNS serverius, ryšį su internetu ir HTTPS svetainės pasiekiamumą.
    Pabaigoje pateikia paprastą išvadą, kurioje vietoje ryšys stringa.

    Ataskaitoje paslepiami Wi-Fi pavadinimas, MAC adresai, vartotojo vardas
    ir kompiuterio pavadinimas.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$script:Lines = New-Object System.Collections.Generic.List[string]
$script:Warnings = New-Object System.Collections.Generic.List[string]
$script:Problems = New-Object System.Collections.Generic.List[string]
$script:GatewayOk = $false
$script:PublicIpOk = $false
$script:DnsOk = $false
$script:HttpsOk = $false
$script:HasGateway = $false
$script:HasUsableIp = $false
$script:WifiSignal = $null

function Protect-Text {
    param([AllowNull()][string]$Text)

    if ([string]::IsNullOrEmpty($Text)) {
        return ''
    }

    $safe = $Text
    if ($env:USERPROFILE) {
        $safe = $safe.Replace($env:USERPROFILE, '%USERPROFILE%')
    }
    if ($env:USERNAME) {
        $safe = $safe -replace [regex]::Escape($env:USERNAME), '<vartotojas>'
    }
    if ($env:COMPUTERNAME) {
        $safe = $safe -replace [regex]::Escape($env:COMPUTERNAME), '<kompiuteris>'
    }

    $safe = $safe -replace '\b([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b', '<MAC adresas paslėptas>'
    return $safe
}

function Add-Line {
    param(
        [string]$Text = '',
        [ConsoleColor]$Color = [ConsoleColor]::Gray
    )

    $safeText = Protect-Text $Text
    $script:Lines.Add($safeText)
    Write-Host $safeText -ForegroundColor $Color
}

function Add-Section {
    param([string]$Title)

    Add-Line ''
    Add-Line ('=' * 72) DarkCyan
    Add-Line $Title Cyan
    Add-Line ('=' * 72) DarkCyan
}

function Add-Ok {
    param([string]$Text)
    Add-Line "[GERAI] $Text" Green
}

function Add-Warning {
    param([string]$Text)
    $script:Warnings.Add((Protect-Text $Text))
    Add-Line "[DĖMESIO] $Text" Yellow
}

function Add-Problem {
    param([string]$Text)
    $script:Problems.Add((Protect-Text $Text))
    Add-Line "[PROBLEMA] $Text" Red
}

function Test-PingTarget {
    param(
        [string]$Name,
        [string]$Target,
        [int]$Count = 4
    )

    Add-Line "Tikrinama: $Name ($Target)"

    try {
        $results = @(Test-Connection -ComputerName $Target -Count $Count -ErrorAction SilentlyContinue)
    }
    catch {
        $results = @()
    }

    if ($results.Count -eq 0) {
        Add-Line "  Atsakymų negauta: 0 iš $Count"
        return [PSCustomObject]@{
            Success = $false
            Received = 0
            Sent = $Count
            LossPercent = 100
            AverageMs = $null
            MinimumMs = $null
            MaximumMs = $null
        }
    }

    $times = @()
    foreach ($result in $results) {
        if ($null -ne $result.ResponseTime) {
            $times += [double]$result.ResponseTime
        }
        elseif ($null -ne $result.Latency) {
            $times += [double]$result.Latency
        }
    }

    $loss = [math]::Round((($Count - $results.Count) / $Count) * 100, 0)
    $average = if ($times.Count -gt 0) { [math]::Round(($times | Measure-Object -Average).Average, 1) } else { $null }
    $minimum = if ($times.Count -gt 0) { ($times | Measure-Object -Minimum).Minimum } else { $null }
    $maximum = if ($times.Count -gt 0) { ($times | Measure-Object -Maximum).Maximum } else { $null }

    Add-Line "  Atsakymai: $($results.Count) iš $Count, prarasta $loss proc."
    if ($null -ne $average) {
        Add-Line "  Vėlavimas: vidutiniškai $average ms, mažiausias $minimum ms, didžiausias $maximum ms"
    }

    return [PSCustomObject]@{
        Success = ($results.Count -gt 0)
        Received = $results.Count
        Sent = $Count
        LossPercent = $loss
        AverageMs = $average
        MinimumMs = $minimum
        MaximumMs = $maximum
    }
}

Add-Line 'Interneto diagnostika' White
Add-Line 'Skriptas nieko nekeičia, tik patikrina ryšį.'
Add-Line "Patikros laikas: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Add-Line 'Patikra gali užtrukti apie minutę.'

Add-Section '1. Tinklo adapteriai'

$gatewayAddresses = @()
$dnsServers = @()

try {
    $configurations = @(Get-NetIPConfiguration -ErrorAction Stop |
        Where-Object { $_.NetAdapter.Status -eq 'Up' })

    if ($configurations.Count -eq 0) {
        Add-Problem 'Nerasta veikiančių tinklo adapterių.'
    }

    foreach ($configuration in $configurations) {
        $adapter = $configuration.NetAdapter
        Add-Line "Adapteris: $($adapter.Name)"
        Add-Line "  Aprašymas: $($adapter.InterfaceDescription)"
        Add-Line "  Būsena: $($adapter.Status), ryšio greitis: $($adapter.LinkSpeed)"

        $ipv4Addresses = @($configuration.IPv4Address | ForEach-Object { $_.IPAddress })
        if ($ipv4Addresses.Count -gt 0) {
            Add-Line "  IPv4 adresas: $($ipv4Addresses -join ', ')"

            foreach ($address in $ipv4Addresses) {
                if ($address -like '169.254.*') {
                    Add-Problem 'Kompiuteris gavo laikiną 169.254 adresą. Tai reiškia, kad maršrutizatorius nesuteikė normalaus IP adreso.'
                }
                elseif ($address -ne '0.0.0.0') {
                    $script:HasUsableIp = $true
                }
            }
        }
        else {
            Add-Line '  IPv4 adresas nepateiktas.'
        }

        $gateways = @($configuration.IPv4DefaultGateway | ForEach-Object { $_.NextHop })
        if ($gateways.Count -gt 0) {
            $script:HasGateway = $true
            $gatewayAddresses += $gateways
            Add-Line "  Maršrutizatorius: $($gateways -join ', ')"
        }

        $dns = @($configuration.DNSServer |
            Where-Object { $_.AddressFamily -eq 2 } |
            ForEach-Object { $_.ServerAddresses } |
            Where-Object { $_ })

        if ($dns.Count -gt 0) {
            $dnsServers += $dns
            Add-Line "  DNS serveriai: $($dns -join ', ')"
        }

        Add-Line ''
    }

    $gatewayAddresses = @($gatewayAddresses | Select-Object -Unique)
    $dnsServers = @($dnsServers | Select-Object -Unique)

    if ($script:HasUsableIp -and $script:HasGateway) {
        Add-Ok 'Kompiuteris turi IP adresą ir mato maršrutizatorių.'
    }
    elseif (-not $script:HasGateway) {
        Add-Problem 'Maršrutizatoriaus adresas nerastas.'
    }
}
catch {
    Add-Warning "Nepavyko gauti tinklo adapterių informacijos: $($_.Exception.Message)"
}

Add-Section '2. Wi-Fi signalas'

try {
    $wifiOutput = @(netsh.exe wlan show interfaces 2>$null)
    $wifiText = $wifiOutput -join "`n"

    if ($wifiText -match 'There is no wireless interface|nėra belaidžio|interface on the system') {
        Add-Line 'Wi-Fi adapteris nerastas arba jis išjungtas.'
    }
    elseif ($wifiOutput.Count -eq 0) {
        Add-Line 'Wi-Fi informacijos gauti nepavyko.'
    }
    else {
        $signalMatch = [regex]::Match($wifiText, '(\d{1,3})\s*%')
        if ($signalMatch.Success) {
            $script:WifiSignal = [int]$signalMatch.Groups[1].Value
            Add-Line "Wi-Fi signalas: $($script:WifiSignal) proc."

            if ($script:WifiSignal -ge 75) {
                Add-Ok 'Wi-Fi signalas stiprus.'
            }
            elseif ($script:WifiSignal -ge 55) {
                Add-Line 'Wi-Fi signalas vidutinis.'
            }
            elseif ($script:WifiSignal -ge 35) {
                Add-Warning 'Wi-Fi signalas silpnas. Ryšys gali strigti.'
            }
            else {
                Add-Problem 'Wi-Fi signalas labai silpnas.'
            }
        }
        else {
            Add-Line 'Wi-Fi signalo stiprumo nustatyti nepavyko.'
            Add-Line 'Gali būti, kad kompiuteris prijungtas laidu arba Wi-Fi šiuo metu neprijungtas.'
        }

        foreach ($line in $wifiOutput) {
            if ($line -match 'Radio type|Channel|Receive rate|Transmit rate|Signal|State|Authentication|Cipher') {
                if ($line -notmatch 'SSID|BSSID|Physical address|MAC') {
                    Add-Line ($line.Trim())
                }
            }
        }

        Add-Line 'Wi-Fi pavadinimas ir MAC adresai ataskaitoje paslėpti.'
    }
}
catch {
    Add-Line 'Wi-Fi informacijos gauti nepavyko.'
}

Add-Section '3. Ryšys su maršrutizatoriumi'

if ($gatewayAddresses.Count -eq 0) {
    Add-Problem 'Nėra maršrutizatoriaus adreso, todėl ryšio su juo patikrinti negalima.'
}
else {
    foreach ($gateway in $gatewayAddresses) {
        $gatewayResult = Test-PingTarget -Name 'Maršrutizatorius' -Target $gateway

        if ($gatewayResult.Success) {
            $script:GatewayOk = $true

            if ($gatewayResult.LossPercent -gt 0) {
                Add-Warning 'Ryšys su maršrutizatoriumi nestabilus, dalis atsakymų prarasta.'
            }
            elseif ($gatewayResult.AverageMs -gt 50) {
                Add-Warning 'Ryšys su maršrutizatoriumi lėtas. Tai dažnai rodo silpną Wi-Fi arba perkrautą maršrutizatorių.'
            }
            else {
                Add-Ok 'Ryšys su maršrutizatoriumi geras.'
            }
        }
        else {
            Add-Problem 'Maršrutizatorius neatsako.'
            Add-Line 'Patikrinkite, ar maršrutizatorius įjungtas, ar laidas prijungtas ir ar pasirinktas tinkamas Wi-Fi.'
        }
    }
}

Add-Section '4. DNS serveriai'

if ($dnsServers.Count -eq 0) {
    Add-Warning 'DNS serveriai nerasti.'
}
else {
    foreach ($dnsServer in $dnsServers) {
        $dnsPing = Test-PingTarget -Name 'DNS serveris' -Target $dnsServer -Count 2
        if (-not $dnsPing.Success) {
            Add-Line 'DNS serveris neatsakė į ping, bet tai dar nereiškia, kad DNS neveikia. Kai kurie serveriai ping užklausas ignoruoja.'
        }
    }
}

foreach ($domain in @('www.microsoft.com', 'www.google.com')) {
    try {
        $stopwatch = [Diagnostics.Stopwatch]::StartNew()
        $resolved = @(Resolve-DnsName -Name $domain -Type A -ErrorAction Stop |
            Where-Object { $_.IPAddress })
        $stopwatch.Stop()

        if ($resolved.Count -gt 0) {
            $script:DnsOk = $true
            Add-Ok "$domain vardas išverstas į IP adresą per $($stopwatch.ElapsedMilliseconds) ms."
        }
        else {
            Add-Warning "$domain vardui IP adresas negautas."
        }
    }
    catch {
        Add-Warning "Nepavyko išversti $domain vardo: $($_.Exception.Message)"
    }
}

if (-not $script:DnsOk) {
    Add-Problem 'DNS vardų vertimas neveikia.'
}

Add-Section '5. Ryšys su internetu'

$publicResults = @()
foreach ($target in @('1.1.1.1', '8.8.8.8')) {
    $result = Test-PingTarget -Name 'Interneto serveris' -Target $target
    $publicResults += $result

    if ($result.Success) {
        $script:PublicIpOk = $true
    }
}

if ($script:PublicIpOk) {
    $bestPublic = $publicResults |
        Where-Object { $_.Success -and $null -ne $_.AverageMs } |
        Sort-Object AverageMs |
        Select-Object -First 1

    if ($bestPublic -and $bestPublic.AverageMs -gt 150) {
        Add-Warning 'Interneto vėlavimas didelis. Puslapiai ir vaizdo skambučiai gali strigti.'
    }
    elseif ($bestPublic -and $bestPublic.AverageMs -gt 80) {
        Add-Line 'Interneto vėlavimas padidėjęs, bet naršymui paprastai pakanka.'
    }
    else {
        Add-Ok 'Ryšys su internetu pasiekiamas.'
    }

    if (@($publicResults | Where-Object { $_.LossPercent -gt 0 }).Count -gt 0) {
        Add-Warning 'Dalis interneto patikros atsakymų prarasta. Ryšys gali būti nestabilus.'
    }
}
else {
    Add-Problem 'Interneto serveriai neatsako.'
}

Add-Section '6. Svetainės atidarymas per HTTPS'

try {
    $stopwatch = [Diagnostics.Stopwatch]::StartNew()
    $response = Invoke-WebRequest `
        -Uri 'https://www.microsoft.com' `
        -Method Head `
        -UseBasicParsing `
        -TimeoutSec 15 `
        -ErrorAction Stop
    $stopwatch.Stop()

    $script:HttpsOk = $true
    Add-Ok "Microsoft svetainė pasiekta per $($stopwatch.ElapsedMilliseconds) ms. HTTP būsena: $($response.StatusCode)"
}
catch {
    Add-Warning "HTTPS svetainės pasiekti nepavyko: $($_.Exception.Message)"
}

try {
    $proxy = Get-ItemProperty `
        -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' `
        -ErrorAction Stop

    if ($proxy.ProxyEnable -eq 1) {
        Add-Warning 'Windows įjungtas tarpinis serveris, proxy. Jei jo nenaudojate, jis gali trukdyti internetui.'
    }
    else {
        Add-Ok 'Windows tarpinis serveris, proxy, išjungtas.'
    }
}
catch {
    Add-Line 'Proxy nustatymų patikrinti nepavyko.'
}

Add-Section 'Išvada'

if (-not $script:HasUsableIp -or -not $script:HasGateway) {
    Add-Line 'Problema greičiausiai yra tarp kompiuterio ir maršrutizatoriaus.' Red
    Add-Line 'Patikrinkite Wi-Fi arba laidą, maršrutizatoriaus maitinimą ir pabandykite perkrauti maršrutizatorių.'
}
elseif (-not $script:GatewayOk) {
    Add-Line 'Kompiuteris turi tinklo adresą, bet maršrutizatorius neatsako.' Red
    Add-Line 'Problema greičiausiai yra Wi-Fi, laide arba pačiame maršrutizatoriuje.'
}
elseif (-not $script:PublicIpOk) {
    Add-Line 'Maršrutizatorius pasiekiamas, bet internetas už jo neveikia.' Red
    Add-Line 'Problema greičiausiai yra maršrutizatoriaus interneto ryšyje arba pas interneto tiekėją.'
}
elseif (-not $script:DnsOk) {
    Add-Line 'Internetas pasiekiamas, bet neveikia DNS vardų vertimas.' Red
    Add-Line 'Dėl to svetainės gali neatsidaryti, nors pats ryšys yra.'
}
elseif (-not $script:HttpsOk) {
    Add-Line 'Internetas ir DNS veikia, bet HTTPS svetainė neatsidarė.' Yellow
    Add-Line 'Gali trukdyti proxy, ugniasienė, antivirusinė programa arba laikina svetainės problema.'
}
else {
    Add-Line 'Pagrindinė ryšio grandinė veikia: kompiuteris, maršrutizatorius, DNS ir internetas pasiekiami.' Green

    if ($null -ne $script:WifiSignal -and $script:WifiSignal -lt 55) {
        Add-Line 'Jei ryšys vis tiek stringa, pirmiausia įtarkite silpną Wi-Fi signalą.'
    }
    elseif ($script:Warnings.Count -gt 0) {
        Add-Line 'Jei ryšys stringa, atkreipkite dėmesį į aukščiau pateiktus įspėjimus.'
    }
    else {
        Add-Line 'Jei problema kartojasi tik kartais, diagnostiką paleiskite tuo metu, kai internetas stringa.'
    }
}

if ($script:Problems.Count -gt 0) {
    Add-Line ''
    Add-Line "Rimtų problemų: $($script:Problems.Count)" Red
    foreach ($problem in $script:Problems) {
        Add-Line " - $problem" Red
    }
}

if ($script:Warnings.Count -gt 0) {
    Add-Line ''
    Add-Line "Įspėjimų: $($script:Warnings.Count)" Yellow
    foreach ($warning in $script:Warnings) {
        Add-Line " - $warning" Yellow
    }
}

$reportFolder = Join-Path $PSScriptRoot 'Ataskaitos'
try {
    New-Item -ItemType Directory -Path $reportFolder -Force | Out-Null
    $reportFile = Join-Path $reportFolder ("internetas-{0}.txt" -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
    $script:Lines | Out-File -LiteralPath $reportFile -Encoding UTF8
    Add-Line ''
    Add-Line "Ataskaita išsaugota: $reportFile"
}
catch {
    Add-Line ''
    Add-Line "Ataskaitos failo išsaugoti nepavyko: $($_.Exception.Message)" Yellow
}
