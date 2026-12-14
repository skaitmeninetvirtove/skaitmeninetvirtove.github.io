<#
.SYNOPSIS
    Atlieka tik skaitomą kompiuterio sveikatos patikrą.

.DESCRIPTION
    Skriptas nieko neįdiegia, neištrina ir nekeičia sistemos nustatymų.
    Jis parodo informaciją apie Windows, procesorių, atmintį, diskus,
    bateriją, galimas temperatūras ir svarbiausias pastarųjų 7 dienų klaidas.

    Šalia skripto sukuriamas teksto ataskaitos failas aplanke Ataskaitos.
    Ataskaitoje nėra kompiuterio pavadinimo, vartotojo vardo ar serijos numerių.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$script:Lines = New-Object System.Collections.Generic.List[string]
$script:Warnings = New-Object System.Collections.Generic.List[string]
$script:Problems = New-Object System.Collections.Generic.List[string]

function Add-Line {
    param(
        [string]$Text = '',
        [ConsoleColor]$Color = [ConsoleColor]::Gray
    )

    $script:Lines.Add($Text)
    Write-Host $Text -ForegroundColor $Color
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
    $script:Warnings.Add($Text)
    Add-Line "[DĖMESIO] $Text" Yellow
}

function Add-Problem {
    param([string]$Text)
    $script:Problems.Add($Text)
    Add-Line "[PROBLEMA] $Text" Red
}

function Format-GB {
    param([double]$Bytes)
    return '{0:N1} GB' -f ($Bytes / 1GB)
}

function Get-Percent {
    param(
        [double]$Part,
        [double]$Total
    )

    if ($Total -le 0) {
        return 0
    }

    return [math]::Round(($Part / $Total) * 100, 1)
}

Add-Line 'Kompiuterio sveikatos patikra' White
Add-Line 'Skriptas nieko neįdiegia, neištrina ir nekeičia.'
Add-Line "Patikros laikas: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

Add-Section '1. Windows ir veikimo laikas'

try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    $bootTime = $os.LastBootUpTime
    $uptime = (Get-Date) - $bootTime

    Add-Line "Windows: $($os.Caption)"
    Add-Line "Versija: $($os.Version), build $($os.BuildNumber)"
    Add-Line "Paskutinis paleidimas: $($bootTime.ToString('yyyy-MM-dd HH:mm'))"
    Add-Line ("Veikia be perkrovimo: {0} d. {1} val. {2} min." -f $uptime.Days, $uptime.Hours, $uptime.Minutes)

    if ($uptime.TotalDays -ge 14) {
        Add-Warning 'Kompiuteris neperkrautas 14 arba daugiau dienų. Perkrovimas gali padėti užbaigti atnaujinimus.'
    }
    elseif ($uptime.TotalDays -ge 7) {
        Add-Line 'Kompiuteris veikia savaitę ar ilgiau. Tai nebūtinai problema.'
    }
    else {
        Add-Ok 'Kompiuteris buvo perkrautas pakankamai neseniai.'
    }
}
catch {
    Add-Warning "Nepavyko gauti Windows informacijos: $($_.Exception.Message)"
}

Add-Section '2. Procesorius'

try {
    $processors = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)

    foreach ($processor in $processors) {
        Add-Line "Modelis: $($processor.Name.Trim())"
        Add-Line "Fiziniai branduoliai: $($processor.NumberOfCores)"
        Add-Line "Loginiai procesoriai: $($processor.NumberOfLogicalProcessors)"

        if ($null -ne $processor.LoadPercentage) {
            Add-Line "Dabartinė apkrova: $($processor.LoadPercentage) proc."

            if ($processor.LoadPercentage -ge 90) {
                Add-Warning 'Procesorius šiuo metu labai apkrautas. Jei taip yra nuolat, verta patikrinti veikiančias programas.'
            }
            elseif ($processor.LoadPercentage -ge 70) {
                Add-Line 'Procesoriaus apkrova šiuo metu padidėjusi, bet tai gali būti laikina.'
            }
            else {
                Add-Ok 'Procesoriaus apkrova šiuo metu normali.'
            }
        }
    }
}
catch {
    Add-Warning "Nepavyko gauti procesoriaus informacijos: $($_.Exception.Message)"
}

Add-Section '3. Operatyvioji atmintis'

try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    $totalRam = [double]$os.TotalVisibleMemorySize * 1KB
    $freeRam = [double]$os.FreePhysicalMemory * 1KB
    $usedRam = $totalRam - $freeRam
    $usedPercent = Get-Percent -Part $usedRam -Total $totalRam

    Add-Line "Visa atmintis: $(Format-GB $totalRam)"
    Add-Line "Naudojama: $(Format-GB $usedRam) ($usedPercent proc.)"
    Add-Line "Laisva: $(Format-GB $freeRam)"

    if ($usedPercent -ge 92) {
        Add-Warning 'Atminties naudojama labai daug. Kompiuteris gali lėtėti.'
    }
    elseif ($usedPercent -ge 82) {
        Add-Line 'Atminties naudojama daug, bet Windows dalį jos gali atlaisvinti prireikus.'
    }
    else {
        Add-Ok 'Atminties naudojimas šiuo metu normalus.'
    }
}
catch {
    Add-Warning "Nepavyko gauti atminties informacijos: $($_.Exception.Message)"
}

Add-Section '4. Diskų vieta'

try {
    $volumes = @(Get-Volume -ErrorAction Stop |
        Where-Object { $_.DriveLetter -and $_.Size -gt 0 } |
        Sort-Object DriveLetter)

    if ($volumes.Count -eq 0) {
        Add-Warning 'Diskų su raidėmis nerasta.'
    }

    foreach ($volume in $volumes) {
        $freePercent = Get-Percent -Part $volume.SizeRemaining -Total $volume.Size
        $label = if ([string]::IsNullOrWhiteSpace($volume.FileSystemLabel)) { 'be pavadinimo' } else { $volume.FileSystemLabel }

        Add-Line "Diskas $($volume.DriveLetter): $label"
        Add-Line "  Dydis: $(Format-GB $volume.Size)"
        Add-Line "  Laisva: $(Format-GB $volume.SizeRemaining) ($freePercent proc.)"
        Add-Line "  Failų sistema: $($volume.FileSystem), būsena: $($volume.HealthStatus)"

        if ($volume.HealthStatus -and $volume.HealthStatus -ne 'Healthy') {
            Add-Problem "Disko $($volume.DriveLetter): būsena nėra Healthy."
        }

        if ($freePercent -lt 8 -or $volume.SizeRemaining -lt 10GB) {
            Add-Problem "Diske $($volume.DriveLetter): labai mažai laisvos vietos."
        }
        elseif ($freePercent -lt 15 -or $volume.SizeRemaining -lt 25GB) {
            Add-Warning "Diske $($volume.DriveLetter): laisvos vietos mažėja."
        }
        else {
            Add-Ok "Diske $($volume.DriveLetter): laisvos vietos pakanka."
        }
    }
}
catch {
    Add-Warning "Nepavyko gauti diskų vietos informacijos: $($_.Exception.Message)"
}

Add-Section '5. Fizinė diskų būsena'

try {
    $physicalDisks = @(Get-PhysicalDisk -ErrorAction Stop)

    if ($physicalDisks.Count -eq 0) {
        Add-Warning 'Fizinių diskų informacijos Windows nepateikė.'
    }

    foreach ($disk in $physicalDisks) {
        Add-Line "Diskas: $($disk.FriendlyName)"
        Add-Line "  Tipas: $($disk.MediaType), dydis: $(Format-GB $disk.Size)"
        Add-Line "  Sveikata: $($disk.HealthStatus), būsena: $($disk.OperationalStatus -join ', ')"

        if ($disk.HealthStatus -eq 'Healthy') {
            Add-Ok 'Windows šį diską laiko sveiku.'
        }
        elseif ($disk.HealthStatus -eq 'Warning') {
            Add-Warning 'Windows rodo disko įspėjimą. Svarbius failus verta nedelsiant nukopijuoti kitur.'
        }
        else {
            Add-Problem 'Windows rodo rimtą disko būsenos problemą. Pirmiausia išsaugokite svarbius failus kitur.'
        }

        try {
            $reliability = Get-StorageReliabilityCounter -PhysicalDisk $disk -ErrorAction Stop

            if ($null -ne $reliability.Temperature) {
                Add-Line "  Disko temperatūra: $($reliability.Temperature) °C"
                if ($reliability.Temperature -ge 65) {
                    Add-Warning 'Diskas gana karštas.'
                }
            }

            if ($null -ne $reliability.Wear) {
                Add-Line "  SSD susidėvėjimo rodiklis: $($reliability.Wear) proc."
                if ($reliability.Wear -ge 90) {
                    Add-Warning 'SSD susidėvėjimo rodiklis aukštas.'
                }
            }

            if ($null -ne $reliability.PowerOnHours) {
                Add-Line "  Veikimo valandos: $($reliability.PowerOnHours)"
            }

            if ($reliability.ReadErrorsTotal -gt 0 -or $reliability.WriteErrorsTotal -gt 0) {
                Add-Warning "Diskas turi skaitymo arba rašymo klaidų. Skaitymo: $($reliability.ReadErrorsTotal), rašymo: $($reliability.WriteErrorsTotal)."
            }
        }
        catch {
            Add-Line '  Papildomų disko patikimumo duomenų šis diskas nepateikė.'
        }
    }
}
catch {
    Add-Warning "Nepavyko gauti fizinių diskų būsenos: $($_.Exception.Message)"
}

try {
    $smartStatuses = @(Get-CimInstance `
        -Namespace 'root\wmi' `
        -ClassName MSStorageDriver_FailurePredictStatus `
        -ErrorAction Stop)

    foreach ($smart in $smartStatuses) {
        if ($smart.PredictFailure) {
            Add-Problem 'SMART sistema prognozuoja galimą disko gedimą. Nedelsdami išsaugokite svarbius failus kitur.'
        }
        else {
            Add-Ok 'SMART sistema artimo disko gedimo neprognozuoja.'
        }
    }
}
catch {
    Add-Line 'SMART prognozės duomenų gauti nepavyko. Kai kurie SSD ir USB diskai jų nepateikia.'
}

Add-Section '6. Baterija'

try {
    $batteries = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop)

    if ($batteries.Count -eq 0) {
        Add-Line 'Baterija nerasta. Tai normalu stacionariam kompiuteriui.'
    }
    else {
        foreach ($battery in $batteries) {
            if ($null -ne $battery.EstimatedChargeRemaining) {
                Add-Line "Dabartinė įkrova: $($battery.EstimatedChargeRemaining) proc."
            }

            $statusText = switch ([int]$battery.BatteryStatus) {
                1 { 'veikia iš baterijos' }
                2 { 'prijungta prie elektros tinklo' }
                3 { 'visiškai įkrauta' }
                4 { 'įkrova maža' }
                5 { 'įkrova kritiškai maža' }
                6 { 'kraunama' }
                7 { 'kraunama, įkrova didelė' }
                8 { 'kraunama, įkrova maža' }
                9 { 'kraunama, įkrova kritiškai maža' }
                default { 'būsena nežinoma' }
            }

            Add-Line "Būsena: $statusText"

            if ($battery.EstimatedRunTime -and $battery.EstimatedRunTime -lt 100000) {
                Add-Line "Numatomas veikimo laikas: $($battery.EstimatedRunTime) min."
            }
        }

        try {
            $staticData = @(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryStaticData -ErrorAction Stop)
            $fullData = @(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryFullChargedCapacity -ErrorAction Stop)
            $cycleData = @(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryCycleCount -ErrorAction SilentlyContinue)

            if ($staticData.Count -gt 0 -and $fullData.Count -gt 0) {
                $designCapacity = [double]$staticData[0].DesignedCapacity
                $fullCapacity = [double]$fullData[0].FullChargedCapacity

                if ($designCapacity -gt 0 -and $fullCapacity -gt 0) {
                    $healthPercent = [math]::Round(($fullCapacity / $designCapacity) * 100, 1)
                    Add-Line "Baterijos sveikata pagal talpą: $healthPercent proc."
                    Add-Line "Pradinė talpa: $designCapacity mWh, dabartinė pilna talpa: $fullCapacity mWh"

                    if ($healthPercent -lt 60) {
                        Add-Warning 'Baterija gerokai susidėvėjusi.'
                    }
                    elseif ($healthPercent -lt 80) {
                        Add-Line 'Baterija jau pastebimai susidėvėjusi, bet dar gali būti naudojama.'
                    }
                    else {
                        Add-Ok 'Baterijos talpa vis dar gera.'
                    }
                }
            }

            if ($cycleData.Count -gt 0 -and $null -ne $cycleData[0].CycleCount) {
                Add-Line "Įkrovimo ciklai: $($cycleData[0].CycleCount)"
            }
        }
        catch {
            Add-Line 'Baterijos talpos ir susidėvėjimo duomenų šis kompiuteris nepateikė.'
        }
    }
}
catch {
    Add-Line 'Baterijos informacijos gauti nepavyko. Stacionariam kompiuteriui tai normalu.'
}

Add-Section '7. Temperatūros'

$temperatureFound = $false

try {
    $thermalZones = @(Get-CimInstance `
        -Namespace 'root\wmi' `
        -ClassName MSAcpi_ThermalZoneTemperature `
        -ErrorAction Stop)

    foreach ($zone in $thermalZones) {
        if ($zone.CurrentTemperature -gt 0) {
            $celsius = [math]::Round(($zone.CurrentTemperature / 10) - 273.15, 1)

            if ($celsius -gt 0 -and $celsius -lt 130) {
                $temperatureFound = $true
                Add-Line "Sistemos temperatūros jutiklis: $celsius °C"

                if ($celsius -ge 90) {
                    Add-Warning 'Temperatūros jutiklis rodo labai aukštą temperatūrą.'
                }
                elseif ($celsius -ge 80) {
                    Add-Line 'Temperatūra aukšta, bet tai gali būti normalu esant didelei apkrovai.'
                }
            }
        }
    }
}
catch {
    # Daugelis kompiuterių šių duomenų per Windows nepateikia.
}

$nvidiaSmi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
if ($nvidiaSmi) {
    try {
        $gpuTemperature = & $nvidiaSmi.Source `
            --query-gpu=temperature.gpu `
            --format=csv,noheader,nounits 2>$null |
            Select-Object -First 1

        if ($gpuTemperature -match '^\d+$') {
            $temperatureFound = $true
            Add-Line "NVIDIA vaizdo plokštės temperatūra: $gpuTemperature °C"

            if ([int]$gpuTemperature -ge 90) {
                Add-Warning 'Vaizdo plokštė labai karšta.'
            }
        }
    }
    catch {
        # Vaizdo plokštės temperatūra nėra būtina patikros dalis.
    }
}

if (-not $temperatureFound) {
    Add-Line 'Windows patikimų procesoriaus temperatūros duomenų nepateikė.'
    Add-Line 'Tai įprasta. Tiksliai temperatūrai paprastai reikia gamintojo programos arba specialaus jutiklių įrankio.'
}

Add-Section '8. Svarbiausios Windows klaidos per 7 dienas'

$startTime = (Get-Date).AddDays(-7)
$allErrors = @()

foreach ($logName in @('System', 'Application')) {
    try {
        $events = @(Get-WinEvent -FilterHashtable @{
            LogName = $logName
            Level = @(1, 2)
            StartTime = $startTime
        } -ErrorAction Stop)

        $allErrors += $events
        Add-Line "$logName žurnale kritinių klaidų ir klaidų: $($events.Count)"
    }
    catch {
        if ($_.Exception.Message -match 'No events were found|įvykių nerasta') {
            Add-Line "$logName žurnale kritinių klaidų ir klaidų nerasta."
        }
        else {
            Add-Warning "Nepavyko perskaityti $logName žurnalo: $($_.Exception.Message)"
        }
    }
}

if ($allErrors.Count -gt 0) {
    Add-Line ''
    Add-Line 'Dažniausios klaidos:'

    $groups = $allErrors |
        Group-Object -Property ProviderName, Id |
        Sort-Object Count -Descending |
        Select-Object -First 10

    foreach ($group in $groups) {
        $first = $group.Group[0]
        Add-Line " - $($group.Count) kart.: $($first.ProviderName), įvykio kodas $($first.Id)"
    }

    $unexpectedShutdowns = @($allErrors | Where-Object { $_.Id -in @(41, 6008) })
    if ($unexpectedShutdowns.Count -gt 0) {
        Add-Warning "Rasta netikėto išsijungimo ar perkrovimo požymių: $($unexpectedShutdowns.Count)"
    }

    $diskErrors = @($allErrors | Where-Object {
        $_.ProviderName -match 'disk|Ntfs|stornvme|storahci' -or $_.Id -in @(7, 51, 55, 129, 153)
    })
    if ($diskErrors.Count -gt 0) {
        Add-Warning "Rasta galimų disko klaidų: $($diskErrors.Count). Svarbius failus verta turėti ir kitur."
    }

    $hardwareErrors = @($allErrors | Where-Object {
        $_.ProviderName -match 'WHEA' -or $_.Id -in @(18, 19)
    })
    if ($hardwareErrors.Count -gt 0) {
        Add-Warning "Rasta galimų aparatūros klaidų: $($hardwareErrors.Count)"
    }
}
else {
    Add-Ok 'Per pastarąsias 7 dienas kritinių Windows klaidų nerasta.'
}

Add-Section 'Išvada'

if ($script:Problems.Count -gt 0) {
    Add-Line "Rasta rimtų problemų: $($script:Problems.Count)" Red
    foreach ($problem in $script:Problems) {
        Add-Line " - $problem" Red
    }
}

if ($script:Warnings.Count -gt 0) {
    Add-Line "Įspėjimų: $($script:Warnings.Count)" Yellow
    foreach ($warning in $script:Warnings) {
        Add-Line " - $warning" Yellow
    }
}

if ($script:Problems.Count -eq 0 -and $script:Warnings.Count -eq 0) {
    Add-Ok 'Kompiuterio būklė pagal šią patikrą atrodo gera.'
}
elseif ($script:Problems.Count -eq 0) {
    Add-Line 'Rimtų problemų nerasta, bet yra dalykų, į kuriuos verta atkreipti dėmesį.'
}

$reportFolder = Join-Path $PSScriptRoot 'Ataskaitos'
try {
    New-Item -ItemType Directory -Path $reportFolder -Force | Out-Null
    $reportFile = Join-Path $reportFolder ("sveikata-{0}.txt" -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
    $script:Lines | Out-File -LiteralPath $reportFile -Encoding UTF8
    Add-Line ''
    Add-Line "Ataskaita išsaugota: $reportFile"
}
catch {
    Add-Line ''
    Add-Line "Ataskaitos failo išsaugoti nepavyko: $($_.Exception.Message)" Yellow
}
