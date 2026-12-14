<#
.SYNOPSIS
    Atlieka tik skaitomą Windows saugumo patikrą.

.DESCRIPTION
    Skriptas nieko neįdiegia, neištrina ir nekeičia nustatymų.
    Jis patikrina Windows Defender, ugniasienę, BitLocker, Secure Boot,
    TPM, UAC, nuotolinį darbalaukį, SMB1, laukiančius Windows atnaujinimus,
    automatiškai pasileidžiančias programas, suplanuotas užduotis ir paslaugas.

    Ataskaita išsaugoma aplanke Ataskaitos. Vartotojo profilis ir vardas
    ataskaitoje pakeičiami bendru užrašu, kad ją būtų saugiau parodyti kitiems.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$script:Lines = New-Object System.Collections.Generic.List[string]
$script:Warnings = New-Object System.Collections.Generic.List[string]
$script:Problems = New-Object System.Collections.Generic.List[string]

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

function Test-SuspiciousCommand {
    param([AllowNull()][string]$Command)

    if ([string]::IsNullOrWhiteSpace($Command)) {
        return $false
    }

    $patterns = @(
        '\\AppData\\',
        '\\Temp\\',
        '\\Downloads\\',
        '\\ProgramData\\[^\\]+\.(exe|dll|bat|cmd|ps1|vbs|js|hta)',
        'powershell(\.exe)?\s+.*(-enc|-encodedcommand|-windowstyle\s+hidden|-w\s+hidden)',
        '(wscript|cscript|mshta|rundll32)(\.exe)?\s+.*(http|https|appdata|temp|downloads)',
        'https?://',
        '\.(bat|cmd|ps1|vbs|js|jse|hta|scr)(\s|"|$)'
    )

    foreach ($pattern in $patterns) {
        if ($Command -match $pattern) {
            return $true
        }
    }

    return $false
}

Add-Line 'Windows saugumo patikra' White
Add-Line 'Skriptas nieko neįdiegia, neištrina ir nekeičia nustatymų.'
Add-Line "Patikros laikas: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

Add-Section '1. Windows Defender'

try {
    $defender = Get-MpComputerStatus -ErrorAction Stop

    Add-Line "Veikimo režimas: $($defender.AMRunningMode)"
    Add-Line "Antivirusinė apsauga: $($defender.AntivirusEnabled)"
    Add-Line "Apsauga realiuoju laiku: $($defender.RealTimeProtectionEnabled)"
    Add-Line "Elgesio stebėjimas: $($defender.BehaviorMonitorEnabled)"
    Add-Line "Atsisiunčiamų failų tikrinimas: $($defender.IoavProtectionEnabled)"
    Add-Line "Apsauga nuo nustatymų keitimo: $($defender.IsTamperProtected)"

    if ($defender.AntivirusSignatureLastUpdated) {
        $signatureAge = (Get-Date) - $defender.AntivirusSignatureLastUpdated
        Add-Line "Antivirusinės bazės atnaujintos: $($defender.AntivirusSignatureLastUpdated.ToString('yyyy-MM-dd HH:mm'))"
        Add-Line "Bazių amžius: $([math]::Round($signatureAge.TotalDays, 1)) d."

        if ($signatureAge.TotalDays -gt 7) {
            Add-Warning 'Antivirusinės bazės senesnės nei 7 dienos.'
        }
        elseif ($signatureAge.TotalDays -gt 3) {
            Add-Line 'Antivirusinės bazės senesnės nei 3 dienos. Verta patikrinti atnaujinimus.'
        }
    }

    if ($defender.QuickScanEndTime) {
        Add-Line "Paskutinis greitasis skenavimas: $($defender.QuickScanEndTime.ToString('yyyy-MM-dd HH:mm'))"
        if (((Get-Date) - $defender.QuickScanEndTime).TotalDays -gt 14) {
            Add-Warning 'Greitasis Defender skenavimas nebuvo atliktas ilgiau nei 14 dienų.'
        }
    }
    else {
        Add-Line 'Greitojo skenavimo pabaigos laikas nepateiktas.'
    }

    if (-not $defender.AntivirusEnabled) {
        Add-Problem 'Windows Defender antivirusinė apsauga išjungta arba ją pakeitė kita programa.'
    }
    elseif (-not $defender.RealTimeProtectionEnabled) {
        Add-Problem 'Windows Defender apsauga realiuoju laiku išjungta.'
    }
    else {
        Add-Ok 'Windows Defender veikia ir apsauga realiuoju laiku įjungta.'
    }

    if (-not $defender.IsTamperProtected) {
        Add-Warning 'Defender apsauga nuo nustatymų keitimo neįjungta arba jos būsena nepateikta.'
    }
}
catch {
    Add-Warning "Nepavyko gauti Windows Defender būsenos: $($_.Exception.Message)"
    Add-Line 'Tai gali reikšti, kad naudojama kita antivirusinė programa arba trūksta teisių.'
}

Add-Section '2. Ugniasienė'

try {
    $profiles = @(Get-NetFirewallProfile -ErrorAction Stop)

    foreach ($profile in $profiles) {
        Add-Line "$($profile.Name) profilis: įjungtas $($profile.Enabled), įeinantys ryšiai pagal numatymą $($profile.DefaultInboundAction)"

        if (-not $profile.Enabled) {
            Add-Problem "Ugniasienės $($profile.Name) profilis išjungtas."
        }
    }

    if (@($profiles | Where-Object { -not $_.Enabled }).Count -eq 0) {
        Add-Ok 'Visi ugniasienės profiliai įjungti.'
    }
}
catch {
    Add-Warning "Nepavyko gauti ugniasienės būsenos: $($_.Exception.Message)"
}

Add-Section '3. BitLocker disko šifravimas'

try {
    $systemDrive = $env:SystemDrive
    $bitLocker = Get-BitLockerVolume -MountPoint $systemDrive -ErrorAction Stop

    Add-Line "Sisteminis diskas: $systemDrive"
    Add-Line "Šifravimo būsena: $($bitLocker.VolumeStatus)"
    Add-Line "Apsaugos būsena: $($bitLocker.ProtectionStatus)"
    Add-Line "Užšifruota: $($bitLocker.EncryptionPercentage) proc."

    if ($bitLocker.ProtectionStatus -eq 'On') {
        Add-Ok 'BitLocker apsauga įjungta.'
    }
    elseif ($bitLocker.VolumeStatus -eq 'FullyEncrypted') {
        Add-Warning 'Diskas užšifruotas, bet BitLocker apsauga šiuo metu išjungta arba sustabdyta.'
    }
    else {
        Add-Warning 'Sisteminis diskas nėra apsaugotas BitLocker šifravimu.'
        Add-Line 'Tai ypač svarbu nešiojamam kompiuteriui, jei jis būtų pavogtas ar pamestas.'
    }
}
catch {
    Add-Warning "Nepavyko gauti BitLocker būsenos: $($_.Exception.Message)"
    Add-Line 'Kai kuriuose Windows leidimuose arba be administratoriaus teisių ši informacija nepateikiama.'
}

Add-Section '4. Secure Boot ir TPM'

try {
    $secureBoot = Confirm-SecureBootUEFI -ErrorAction Stop
    if ($secureBoot) {
        Add-Ok 'Secure Boot įjungtas.'
    }
    else {
        Add-Warning 'Secure Boot išjungtas.'
    }
}
catch {
    Add-Line 'Secure Boot būsenos patikrinti nepavyko.'
    Add-Line 'Kompiuteris gali naudoti senesnį BIOS režimą arba trūkti administratoriaus teisių.'
}

try {
    $tpm = Get-Tpm -ErrorAction Stop
    Add-Line "TPM yra: $($tpm.TpmPresent)"
    Add-Line "TPM paruoštas: $($tpm.TpmReady)"
    Add-Line "TPM įjungtas: $($tpm.TpmEnabled)"
    Add-Line "TPM aktyvuotas: $($tpm.TpmActivated)"

    if ($tpm.TpmPresent -and $tpm.TpmReady) {
        Add-Ok 'TPM yra ir paruoštas darbui.'
    }
    elseif ($tpm.TpmPresent) {
        Add-Warning 'TPM yra, bet nėra visiškai paruoštas.'
    }
    else {
        Add-Warning 'TPM nerastas arba išjungtas BIOS ar UEFI nustatymuose.'
    }
}
catch {
    Add-Warning "Nepavyko gauti TPM būsenos: $($_.Exception.Message)"
}

try {
    $tpmInfo = Get-CimInstance `
        -Namespace 'root\cimv2\Security\MicrosoftTpm' `
        -ClassName Win32_Tpm `
        -ErrorAction Stop

    if ($tpmInfo.SpecVersion) {
        Add-Line "TPM versija: $($tpmInfo.SpecVersion)"
    }
}
catch {
    # TPM versija nėra būtina.
}

Add-Section '5. Kiti svarbūs nustatymai'

try {
    $uac = Get-ItemProperty `
        -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' `
        -ErrorAction Stop

    if ($uac.EnableLUA -eq 1) {
        Add-Ok 'Vartotojo paskyros valdymas, UAC, įjungtas.'
    }
    else {
        Add-Problem 'Vartotojo paskyros valdymas, UAC, išjungtas.'
    }
}
catch {
    Add-Warning "Nepavyko patikrinti UAC: $($_.Exception.Message)"
}

try {
    $rdp = Get-ItemProperty `
        -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' `
        -Name fDenyTSConnections `
        -ErrorAction Stop

    if ($rdp.fDenyTSConnections -eq 0) {
        Add-Warning 'Nuotolinis darbalaukis įjungtas. Jei jo nenaudojate, saugiau jį išjungti.'
    }
    else {
        Add-Ok 'Nuotolinis darbalaukis išjungtas.'
    }
}
catch {
    Add-Line 'Nuotolinio darbalaukio būsenos patikrinti nepavyko.'
}

try {
    $smb = Get-SmbServerConfiguration -ErrorAction Stop
    if ($smb.EnableSMB1Protocol) {
        Add-Warning 'Senasis SMB1 protokolas įjungtas. Jei jo nereikia seniems įrenginiams, saugiau jį išjungti.'
    }
    else {
        Add-Ok 'Senasis SMB1 protokolas išjungtas.'
    }
}
catch {
    Add-Line 'SMB1 būsenos patikrinti nepavyko.'
}

try {
    $guest = Get-LocalUser -Name 'Guest' -ErrorAction Stop
    if ($guest.Enabled) {
        Add-Warning 'Svečio paskyra įjungta.'
    }
    else {
        Add-Ok 'Svečio paskyra išjungta.'
    }
}
catch {
    Add-Line 'Svečio paskyros būsenos patikrinti nepavyko.'
}

Add-Section '6. Laukiantys Windows atnaujinimai'

try {
    $updateSession = New-Object -ComObject Microsoft.Update.Session
    $updateSearcher = $updateSession.CreateUpdateSearcher()
    $searchResult = $updateSearcher.Search('IsInstalled=0 and IsHidden=0')
    $pendingCount = @($searchResult.Updates).Count

    if ($pendingCount -eq 0) {
        Add-Ok 'Laukiančių Windows atnaujinimų nerasta.'
    }
    else {
        Add-Warning "Rasta laukiančių Windows atnaujinimų: $pendingCount"
    }
}
catch {
    Add-Warning "Nepavyko patikrinti Windows atnaujinimų: $($_.Exception.Message)"
}

Add-Section '7. Automatiškai pasileidžiančios programos'

try {
    $startupItems = @(Get-CimInstance -ClassName Win32_StartupCommand -ErrorAction Stop)
    Add-Line "Viso automatiškai pasileidžiančių įrašų: $($startupItems.Count)"

    $suspiciousStartup = @($startupItems | Where-Object { Test-SuspiciousCommand $_.Command })

    if ($suspiciousStartup.Count -eq 0) {
        Add-Ok 'Akivaizdžiai įtartinų automatinio paleidimo įrašų nerasta.'
    }
    else {
        Add-Warning "Įrašų, kuriuos verta peržiūrėti: $($suspiciousStartup.Count)"
        Add-Line 'Tai dar nereiškia, kad jie kenkėjiški. Kai kurios teisėtos programos taip pat paleidžiamos iš vartotojo aplanko.'

        foreach ($item in $suspiciousStartup) {
            Add-Line " - $($item.Name)"
            Add-Line "   Komanda: $($item.Command)"
            Add-Line "   Vieta: $($item.Location)"
        }
    }

    Add-Line ''
    Add-Line 'Visi automatinio paleidimo įrašai:'
    foreach ($item in ($startupItems | Sort-Object Name)) {
        Add-Line " - $($item.Name): $($item.Command)"
    }
}
catch {
    Add-Warning "Nepavyko gauti automatinio paleidimo įrašų: $($_.Exception.Message)"
}

Add-Section '8. Suplanuotos užduotys'

try {
    $tasks = @(Get-ScheduledTask -ErrorAction Stop |
        Where-Object { $_.TaskPath -notlike '\Microsoft\*' })

    Add-Line "Ne Microsoft suplanuotų užduočių: $($tasks.Count)"

    $suspiciousTasks = @()
    foreach ($task in $tasks) {
        foreach ($action in @($task.Actions)) {
            $command = "$($action.Execute) $($action.Arguments)"
            if (Test-SuspiciousCommand $command) {
                $suspiciousTasks += [PSCustomObject]@{
                    Name = $task.TaskName
                    Path = $task.TaskPath
                    State = $task.State
                    Command = $command.Trim()
                }
            }
        }
    }

    if ($suspiciousTasks.Count -eq 0) {
        Add-Ok 'Akivaizdžiai įtartinų suplanuotų užduočių nerasta.'
    }
    else {
        Add-Warning "Suplanuotų užduočių, kurias verta peržiūrėti: $($suspiciousTasks.Count)"
        foreach ($task in $suspiciousTasks) {
            Add-Line " - $($task.Name), būsena $($task.State)"
            Add-Line "   Kelias: $($task.Path)"
            Add-Line "   Komanda: $($task.Command)"
        }
    }
}
catch {
    Add-Warning "Nepavyko patikrinti suplanuotų užduočių: $($_.Exception.Message)"
}

Add-Section '9. Automatiškai veikiančios paslaugos'

try {
    $services = @(Get-CimInstance -ClassName Win32_Service -ErrorAction Stop |
        Where-Object { $_.StartMode -eq 'Auto' -and $_.State -eq 'Running' })

    Add-Line "Automatiškai paleidžiamų ir dabar veikiančių paslaugų: $($services.Count)"

    $suspiciousServices = @($services | Where-Object { Test-SuspiciousCommand $_.PathName })

    if ($suspiciousServices.Count -eq 0) {
        Add-Ok 'Akivaizdžiai įtartinų paslaugų nerasta.'
    }
    else {
        Add-Warning "Paslaugų, kurias verta peržiūrėti: $($suspiciousServices.Count)"
        foreach ($service in $suspiciousServices) {
            Add-Line " - $($service.DisplayName) ($($service.Name))"
            Add-Line "   Komanda: $($service.PathName)"
        }
    }
}
catch {
    Add-Warning "Nepavyko patikrinti paslaugų: $($_.Exception.Message)"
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
    Add-Ok 'Pagal šią patikrą pagrindiniai saugumo nustatymai atrodo geri.'
}
elseif ($script:Problems.Count -eq 0) {
    Add-Line 'Rimtų problemų nerasta, bet yra dalykų, kuriuos verta peržiūrėti.'
}

Add-Line ''
Add-Line 'Svarbu: ši patikra nėra antivirusinis skenavimas ir negali garantuoti, kad kompiuteryje nėra kenkėjiškų programų.'

$reportFolder = Join-Path $PSScriptRoot 'Ataskaitos'
try {
    New-Item -ItemType Directory -Path $reportFolder -Force | Out-Null
    $reportFile = Join-Path $reportFolder ("saugumas-{0}.txt" -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
    $script:Lines | Out-File -LiteralPath $reportFile -Encoding UTF8
    Add-Line "Ataskaita išsaugota: $reportFile"
}
catch {
    Add-Line "Ataskaitos failo išsaugoti nepavyko: $($_.Exception.Message)" Yellow
}
