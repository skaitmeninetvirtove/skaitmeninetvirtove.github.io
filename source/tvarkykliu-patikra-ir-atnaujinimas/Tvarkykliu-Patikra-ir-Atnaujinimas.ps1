<#
Tvarkyklių patikra ir atnaujinimas
Ši versija skirta įrankių lentynai. BIOS ir firmware atnaujinimai visiškai išimti.

Ką skriptas daro:
1. Parodo kompiuterio modelį, BIOS versiją ir Windows versiją.
2. Parodo įrenginius su klaidomis.
3. Parodo svarbiausias dabartines vaizdo, tinklo, garso ir Bluetooth tvarkykles.
4. Per Windows Update ieško paprastų tvarkyklių atnaujinimų.
5. BIOS ir firmware atnaujinimus praleidžia: jų nerodo ir neįrašo.
6. Įrašo tik tuos tvarkyklių atnaujinimus, kuriuos pats pasirenkate ir patvirtinate žodžiu TAIP.
7. Prieš įrašymą bando sukurti sistemos atkūrimo tašką.
8. Sukuria ataskaitą darbalaukyje ir automatiškai neperkrauna kompiuterio.

Ko skriptas nedaro:
- Neįrašo BIOS ar firmware atnaujinimų.
- Nenaudoja winget tvarkyklėms. Winget skirtas programoms.
- Nesiunčia tvarkyklių iš atsitiktinių svetainių ar Driver Booster tipo programų.
- Nieko neįrašo be jūsų pasirinkimo ir patvirtinimo.

Spalvos parinktos švelnios akims: šviesiai pilkas tekstas tamsiai pilkame fone.
Failą galima atidaryti ir taisyti su Notepad.
#>

param(
    [switch]$TikPatikrinti,
    [switch]$Nelaukti
)

$ErrorActionPreference = 'Continue'

# Švelni spalvų paletė. Reikšmes galima keisti Notepad programoje.
# Fonas #1E1E1E, pagrindinis tekstas #D6D6D6.
$script:Esc = [string][char]27
$script:SoftBackground = "$($script:Esc)[48;2;30;30;30m"
$script:SoftText = "$($script:Esc)[38;2;214;214;214m"
$script:SoftHeading = "$($script:Esc)[38;2;168;199;183m"
$script:SoftWarning = "$($script:Esc)[38;2;232;197;141m"
$script:SoftError = "$($script:Esc)[38;2;232;150;140m"

function Set-SoftConsole {
    try {
        $Host.UI.RawUI.BackgroundColor = 'Black'
        $Host.UI.RawUI.ForegroundColor = 'Gray'
    }
    catch {
        # Jei terminalas neleidžia keisti spalvų, skriptas vis tiek tęs darbą.
    }

    # ANSI spalvos Windows Terminal ir naujesniame CMD lange duoda tikslesnį atspalvį.
    [Console]::Write("$script:SoftBackground$script:SoftText$($script:Esc)[2J$($script:Esc)[H")
}

Set-SoftConsole

# Jei paleista be administratoriaus teisių, paprašome jų per UAC.
$currentUser = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($currentUser)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host ("$script:SoftBackground$script:SoftWarning" + 'Tvarkyklių patikrai reikia administratoriaus teisių.' + "$script:SoftBackground$script:SoftText")
    Write-Host 'Atsidarys Windows patvirtinimo langas.'
    try {
        $arguments = @(
            '-NoProfile'
            '-ExecutionPolicy', 'Bypass'
            '-File', "`"$PSCommandPath`""
        )
        if ($TikPatikrinti) { $arguments += '-TikPatikrinti' }
        if ($Nelaukti) { $arguments += '-Nelaukti' }

        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $arguments
    }
    catch {
        Write-Host ("$script:SoftBackground$script:SoftError" + 'Administratoriaus teisės nebuvo suteiktos. Skriptas sustabdytas.' + "$script:SoftBackground$script:SoftText")
        if (-not $Nelaukti) { Read-Host 'Paspauskite Enter, kad uždarytumėte' | Out-Null }
    }
    exit
}

$desktop = [Environment]::GetFolderPath('Desktop')
$timeStamp = Get-Date -Format 'yyyy-MM-dd_HH-mm'
$script:LogPath = Join-Path $desktop "Tvarkykliu-ataskaita-$timeStamp.txt"
$script:RebootRequired = $false

function Add-Line {
    param(
        [AllowEmptyString()][string]$Text = '',
        [string]$Color = ''
    )

    if ([string]::IsNullOrWhiteSpace($Color)) {
        if ($Text -match 'KLAIDA|nebuvo suteiktos') {
            $Color = $script:SoftError
        }
        elseif ($Text -match 'DĖMESIO|nepavyko|Nepavyko|sustabdytas|atšauktas') {
            $Color = $script:SoftWarning
        }
        elseif ($Text -match 'Pavyko|atkūrimo taškas sukurtas|klaidomis nerasta|nepasiūlo') {
            $Color = $script:SoftHeading
        }
        else {
            $Color = $script:SoftText
        }
    }

    # Spalvų kodai rodomi tik ekrane. Į ataskaitos failą rašomas paprastas tekstas.
    Write-Host "$script:SoftBackground$Color$Text$script:SoftBackground$script:SoftText"
    Add-Content -LiteralPath $script:LogPath -Value $Text -Encoding UTF8
}

function Add-Section {
    param([string]$Title)
    Add-Line ''
    Add-Line ('=' * 72) -Color $script:SoftHeading
    Add-Line $Title -Color $script:SoftHeading
    Add-Line ('=' * 72) -Color $script:SoftHeading
}

function ConvertTo-DateText {
    param($Value)
    if (-not $Value) { return '' }
    try { return ([datetime]$Value).ToString('yyyy-MM-dd') }
    catch { return [string]$Value }
}

function Get-ResultText {
    param($Code)
    switch ([int]$Code) {
        0 { 'Nepaleista' }
        1 { 'Vykdoma' }
        2 { 'Pavyko' }
        3 { 'Pavyko su klaidomis' }
        4 { 'Nepavyko' }
        5 { 'Atšaukta' }
        default { "Kodas $Code" }
    }
}

function Get-UpdateProperty {
    param($Update, [string]$Name)
    try { return $Update.$Name }
    catch { return '' }
}

Set-Content -LiteralPath $script:LogPath -Value 'Tvarkyklių patikros ataskaita' -Encoding UTF8
Add-Line "Data: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Add-Line 'BIOS ir firmware atnaujinimai šiame skripte visiškai išimti.'
Add-Line "Ataskaita išsaugota: $script:LogPath"

try {
    $batteries = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    foreach ($battery in $batteries) {
        if ($battery.BatteryStatus -eq 1 -and $battery.EstimatedChargeRemaining -lt 40) {
            Add-Line "DĖMESIO: kompiuteris veikia iš baterijos, įkrova $($battery.EstimatedChargeRemaining) proc."
            Add-Line 'Prieš įrašant tvarkykles, o ypač firmware, prijunkite maitinimo laidą.'
        }
    }

    Add-Section '1. Kompiuteris'

    $computer = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    $board = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
    $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue

    Add-Line "Gamintojas: $($computer.Manufacturer)"
    Add-Line "Modelis: $($computer.Model)"
    Add-Line "Pagrindinė plokštę: $($board.Manufacturer) $($board.Product)"
    Add-Line "BIOS: $($bios.SMBIOSBIOSVersion), data: $(ConvertTo-DateText $bios.ReleaseDate)"
    Add-Line "Windows: $($os.Caption), versija $($os.Version), build $($os.BuildNumber)"

    Add-Section '2. Įrenginiai su klaidomis'

    $problemDevices = @(
        Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue |
            Where-Object {
                $_.ConfigManagerErrorCode -ne 0 -and
                $_.ConfigManagerErrorCode -ne 45
            } |
            Select-Object Name, PNPClass, Status, ConfigManagerErrorCode
    )

    if ($problemDevices.Count -eq 0) {
        Add-Line 'Įrenginių su klaidomis nerasta.'
    }
    else {
        $text = $problemDevices |
            Format-Table -AutoSize |
            Out-String -Width 220
        Add-Line $text.TrimEnd()
        Add-Line 'Klaidos kodas 28 dažniausiai reiškia, kad tvarkyklė neįrašyta.'
    }

    Add-Section '3. Svarbiausios dabartinės tvarkyklės'
    Add-Line 'Sena tvarkyklės data dar nereiškia, kad ją būtina atnaujinti.'
    Add-Line 'Jei įrenginys veikia gerai, naujesnė tvarkyklė ne visada duoda naudos.'

    $importantClasses = @('DISPLAY', 'NET', 'MEDIA', 'BLUETOOTH')
    $drivers = @(
        Get-CimInstance Win32_PnPSignedDriver -ErrorAction SilentlyContinue |
            Where-Object {
                $_.DeviceClass -in $importantClasses -and
                -not [string]::IsNullOrWhiteSpace($_.DeviceName)
            } |
            Sort-Object DeviceClass, DeviceName, DriverVersion -Unique |
            ForEach-Object {
                [pscustomobject]@{
                    Klasė       = $_.DeviceClass
                    Įrenginys   = $_.DeviceName
                    Versija     = $_.DriverVersion
                    Data        = ConvertTo-DateText $_.DriverDate
                    Gamintojas  = $_.Manufacturer
                    Pasirašyta   = $_.IsSigned
                }
            }
    )

    if ($drivers.Count -eq 0) {
        Add-Line 'Svarbiausių tvarkyklių sąrašo gauti nepavyko.'
    }
    else {
        $text = $drivers |
            Format-Table -AutoSize |
            Out-String -Width 240
        Add-Line $text.TrimEnd()
    }

    Add-Section '4. Windows Update tvarkyklių paieška'
    Add-Line 'Ieškoma tik Windows Update siūlomų tvarkyklių. Tai gali užtrukti kelias minutes...'
    Add-Line 'Winget čia nenaudojamas, nes jis atnaujina programas, o ne tvarkykles.'

    $session = New-Object -ComObject Microsoft.Update.Session
    $session.ClientApplicationID = 'Edgaro tvarkyklių patikra'
    $searcher = $session.CreateUpdateSearcher()

    # Ieškomi neįrašyti ir nepaslėpti tvarkyklių atnaujinimai.
    # I sąrašą gali patekti ir pasirenkami (optional) atnaujinimai.
    $searchResult = $searcher.Search("IsInstalled=0 and IsHidden=0 and Type='Driver'")
    $foundUpdates = @()
    $excludedFirmwareCount = 0

    for ($i = 0; $i -lt $searchResult.Updates.Count; $i++) {
        $update = $searchResult.Updates.Item($i)
        $driverClass = [string](Get-UpdateProperty $update 'DriverClass')

        # BIOS ir firmware visiškai išimami: jie nepatenka į sąrašą ir negali būti pasirinkti.
        $isFirmware = ($driverClass -match 'firmware') -or ($update.Title -match 'firmware|\bBIOS\b|\bUEFI\b')
        if ($isFirmware) {
            $excludedFirmwareCount++
            continue
        }

        $foundUpdates += $update
    }

    Add-Line 'BIOS ir firmware atnaujinimai praleidžiami: jie nerodomi ir neįrašomi.'
    if ($excludedFirmwareCount -gt 0) {
        Add-Line "Praleista BIOS/firmware atnaujinimų: $excludedFirmwareCount"
    }

    if ($foundUpdates.Count -eq 0) {
        Add-Line 'Windows Update paprastų tvarkyklių atnaujinimų nepasiūlo.'
        Add-Line 'Tai nereiškia, kad gamintojo svetainėje nėra naujesnės tvarkyklės.'
        Add-Line 'Tačiau jei viskas veikia, vien dėl naujesnės versijos keisti dažniausiai neverta.'
    }
    else {
        Add-Line "Rasta tvarkyklių atnaujinimų: $($foundUpdates.Count)"
        Add-Line 'Atidžiai perskaitykite pavadinimus ir rinkitės tik suprantamus atnaujinimus.'

        for ($i = 0; $i -lt $foundUpdates.Count; $i++) {
            $update = $foundUpdates[$i]
            $optional = Get-UpdateProperty $update 'BrowseOnly'
            $kind = if ($optional) { 'pasirenkamas' } else { 'rekomenduojamas' }

            Add-Line ''
            Add-Line "[$($i + 1)] $($update.Title)"
            Add-Line "    Rūšis: $kind"
            Add-Line "    Gamintojas: $(Get-UpdateProperty $update 'DriverManufacturer')"
            Add-Line "    Modelis: $(Get-UpdateProperty $update 'DriverModel')"
            Add-Line "    Klasė: $(Get-UpdateProperty $update 'DriverClass')"
            Add-Line "    Tvarkyklės data: $(ConvertTo-DateText (Get-UpdateProperty $update 'DriverVerDate'))"
            Add-Line "    Jau atsisiųsta: $($update.IsDownloaded)"
        }

        if ($TikPatikrinti) {
            Add-Line ''
            Add-Line 'Pasirinktas tik patikrinimo režimas, todėl niekas neįrašoma.'
        }
        else {
            Add-Line ''
            Add-Line 'Įrašykite norimų atnaujinimų numerius, atskirtus kableliais.'
            Add-Line 'Pavyzdžiai: 1   arba   1,3   arba   VISI'
            $choice = Read-Host 'Jūsų pasirinkimas (Enter = nieko neįrašyti)'

            $selectedIndexes = @()
            if ($choice.Trim().ToUpperInvariant() -eq 'VISI') {
                $selectedIndexes = @(0..($foundUpdates.Count - 1))
            }
            elseif (-not [string]::IsNullOrWhiteSpace($choice)) {
                foreach ($part in ($choice -split ',')) {
                    $number = 0
                    if ([int]::TryParse($part.Trim(), [ref]$number)) {
                        if ($number -ge 1 -and $number -le $foundUpdates.Count) {
                            $selectedIndexes += ($number - 1)
                        }
                    }
                }
                $selectedIndexes = @($selectedIndexes | Sort-Object -Unique)
            }

            if ($selectedIndexes.Count -eq 0) {
                Add-Line 'Nieko nepasirinkta. Tvarkyklės nekeičiamos.'
            }
            else {
                Add-Line ''
                Add-Line 'Pasirinkta įrašyti:'
                foreach ($index in $selectedIndexes) {
                    Add-Line " - $($foundUpdates[$index].Title)"
                }

                $confirm = Read-Host 'Ar tikrai atsisiųsti ir įrašyti pasirinktus atnaujinimus? Įrašykite TAIP'
                if ($confirm.Trim().ToUpperInvariant() -ne 'TAIP') {
                    Add-Line 'Įrašymas atšauktas.'
                }
                else {
                    Add-Line 'Bandoma sukurti sistemos atkūrimo tašką...'
                    $restorePointOk = $false
                    try {
                        Checkpoint-Computer `
                            -Description 'Prieš tvarkyklių atnaujinimą' `
                            -RestorePointType 'MODIFY_SETTINGS' `
                            -ErrorAction Stop
                        $restorePointOk = $true
                        Add-Line 'Atkūrimo taškas sukurtas.'
                    }
                    catch {
                        Add-Line "Atkūrimo taško sukurti nepavyko: $($_.Exception.Message)"
                        Add-Line 'Priežastis gali būti išjungta sistemos apsauga arba neseniai jau sukurtas taškas.'
                    }

                    $continueInstall = $restorePointOk
                    if (-not $restorePointOk) {
                        $answer = Read-Host 'Ar tęsti be naujo atkūrimo taško? Įrašykite TAIP, jei tęsti'
                        $continueInstall = ($answer.Trim().ToUpperInvariant() -eq 'TAIP')
                    }

                    if (-not $continueInstall) {
                        Add-Line 'Įrašymas sustabdytas.'
                    }
                    else {
                        $collection = New-Object -ComObject Microsoft.Update.UpdateColl
                        foreach ($index in $selectedIndexes) {
                            $update = $foundUpdates[$index]
                            if (-not $update.EulaAccepted) {
                                $update.AcceptEula()
                            }
                            [void]$collection.Add($update)
                        }

                        Add-Line 'Atsisiunčiami pasirinkti atnaujinimai...'
                        $downloader = $session.CreateUpdateDownloader()
                        $downloader.Updates = $collection
                        $downloadResult = $downloader.Download()
                        Add-Line "Atsisiuntimo rezultatas: $(Get-ResultText $downloadResult.ResultCode)"

                        $readyCollection = New-Object -ComObject Microsoft.Update.UpdateColl
                        for ($i = 0; $i -lt $collection.Count; $i++) {
                            $update = $collection.Item($i)
                            if ($update.IsDownloaded) {
                                [void]$readyCollection.Add($update)
                            }
                            else {
                                Add-Line "Nepavyko atsisiųsti: $($update.Title)"
                            }
                        }

                        if ($readyCollection.Count -eq 0) {
                            Add-Line 'Nėra ką įrašyti, nes atsisiuntimas nepavyko.'
                        }
                        else {
                            Add-Line 'Įrašomi pasirinkti atnaujinimai. Neišjunkite kompiuterio...'
                            $installer = $session.CreateUpdateInstaller()
                            $installer.Updates = $readyCollection
                            $installer.AllowSourcePrompts = $false
                            $installer.ForceQuiet = $true
                            $installResult = $installer.Install()

                            Add-Line "Įrašymo rezultatas: $(Get-ResultText $installResult.ResultCode)"
                            for ($i = 0; $i -lt $readyCollection.Count; $i++) {
                                $oneResult = $installResult.GetUpdateResult($i)
                                Add-Line " - $($readyCollection.Item($i).Title): $(Get-ResultText $oneResult.ResultCode), HResult=$($oneResult.HResult)"
                            }

                            $script:RebootRequired = [bool]$installResult.RebootRequired
                            if ($script:RebootRequired) {
                                Add-Line 'Windows prašo perkrauti kompiuterį.'
                            }
                            else {
                                Add-Line 'Perkrauti pagal Windows nereikia, bet po tvarkyklių keitimo perkrovimas vis tiek naudingas.'
                            }
                        }
                    }
                }
            }
        }
    }

    Add-Section '5. Gamintojo tvarkyklės'
    $manufacturerText = "$($computer.Manufacturer) $($board.Manufacturer)"

    if ($manufacturerText -match 'Dell') {
        Add-Line 'Dell kompiuteriui papildomai galima naudoti oficialų Dell Command Update.'
    }
    elseif ($manufacturerText -match 'Lenovo') {
        Add-Line 'Lenovo kompiuteriui papildomai galima naudoti oficialų Lenovo Vantage arba System Update.'
    }
    elseif ($manufacturerText -match 'HP|Hewlett') {
        Add-Line 'HP kompiuteriui papildomai galima naudoti oficialų HP Support Assistant.'
    }
    elseif ($manufacturerText -match 'Gigabyte|ASUSTeK|ASUS|MSI|Micro-Star|ASRock') {
        Add-Line 'Tai pagrindinės plokštės gamintojo tvarkyklės: chipset, LAN ir garso.'
        Add-Line "Jas imkite tik iš gamintojo svetainės pagal tikslų plokštės modelį: $($board.Product)"
        Add-Line 'Vaizdo plokštės tvarkyklė, jei reikia, imkite iš NVIDIA, AMD arba Intel, pagal savo vaizdo plokštę.'
    }
    else {
        Add-Line 'Jei Windows Update nieko nepasiūlo, o įrenginys neveikia, tvarkyklės ieškokite tik įrenginio arba kompiuterio gamintojo svetainėje.'
    }

    Add-Line 'Nenaudokite Driver Booster, DriverPack ir panašių programų.'
}
catch {
    Add-Line ''
    Add-Line "KLAIDA: $($_.Exception.Message)"
    Add-Line 'Skriptas sustabdytas. Ataskaita išsaugota darbalaukyje.'
}
finally {
    Add-Line ''
    Add-Line "Ataskaita: $script:LogPath"
}

if ($script:RebootRequired) {
    $restart = Read-Host 'Ar perkrauti kompiuterį dabar? Įrašykite TAIP, jei taip'
    if ($restart.Trim().ToUpperInvariant() -eq 'TAIP') {
        Restart-Computer -Force
        exit
    }
}

if (-not $Nelaukti) {
    Read-Host 'Paspauskite Enter, kad uždarytumėte' | Out-Null
}
