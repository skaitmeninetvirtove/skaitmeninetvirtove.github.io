<#
.SYNOPSIS
    Patikrina, ar Windows, Google Chrome ir winget programoms nėra laukiančių atnaujinimų.

.DESCRIPTION
    Skriptas nieko neįdiegia ir nieko nekeičia. Jis tik patikrina:
    1. Windows Update laukiančius atnaujinimus.
    2. Ar kompiuteriui reikia perkrovimo.
    3. Įdiegtą Google Chrome versiją ir palygina ją su naujausia stabilia versija.
    4. Programų atnaujinimus, kuriuos mato winget.

    Microsoft Store programų atnaujinimų patikimai patikrinti šiuo būdu negalima,
    todėl juos vis tiek verta kartais patikrinti pačioje Microsoft Store programoje.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$problems = 0
$warnings = 0

function Write-Section {
    param([string]$Title)
    Write-Host ''
    Write-Host ('=' * 68) -ForegroundColor DarkCyan
    Write-Host $Title -ForegroundColor Cyan
    Write-Host ('=' * 68) -ForegroundColor DarkCyan
}

function Write-Ok {
    param([string]$Message)
    Write-Host "[GERAI] $Message" -ForegroundColor Green
}

function Write-WarningLine {
    param([string]$Message)
    Write-Host "[DĖMESIO] $Message" -ForegroundColor Yellow
}

function Write-ProblemLine {
    param([string]$Message)
    Write-Host "[REIKIA VEIKSMO] $Message" -ForegroundColor Red
}

Write-Host 'Atnaujinimų patikra' -ForegroundColor White
Write-Host 'Skriptas nieko neįdiegs. Jis tik parodys, kas dar laukia.'
Write-Host "Laikas: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

Write-Section '1. Windows Update'

try {
    $updateSession = New-Object -ComObject Microsoft.Update.Session
    $updateSearcher = $updateSession.CreateUpdateSearcher()
    $searchResult = $updateSearcher.Search('IsInstalled=0 and IsHidden=0')
    $pendingUpdates = @($searchResult.Updates)

    if ($pendingUpdates.Count -eq 0) {
        Write-Ok 'Laukiančių Windows atnaujinimų nerasta.'
    }
    else {
        $problems++
        Write-ProblemLine "Rasta laukiančių Windows atnaujinimų: $($pendingUpdates.Count)"

        foreach ($update in $pendingUpdates) {
            $kbList = @($update.KBArticleIDs) -join ', '
            if ([string]::IsNullOrWhiteSpace($kbList)) {
                $kbList = 'KB nenurodytas'
            }
            else {
                $kbList = "KB$kbList"
            }

            $downloadState = if ($update.IsDownloaded) { 'jau atsisiųstas' } else { 'dar neatsisiųstas' }
            Write-Host " - $($update.Title)"
            Write-Host "   $kbList, $downloadState"
        }

        Write-Host 'Atidarykite Parametrai, tada Windows Update ir įdiekite laukiančius atnaujinimus.'
    }
}
catch {
    $warnings++
    Write-WarningLine "Nepavyko patikrinti Windows Update: $($_.Exception.Message)"
    Write-Host 'Patikrinkite rankiniu būdu: Parametrai, tada Windows Update.'
}

Write-Section '2. Kompiuterio perkrovimas'

$rebootPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootInProgress',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\PostRebootReporting'
)

$rebootRequired = $false
foreach ($path in $rebootPaths) {
    if (Test-Path -LiteralPath $path) {
        $rebootRequired = $true
        break
    }
}

if (-not $rebootRequired) {
    try {
        $pendingFileRename = Get-ItemProperty `
            -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' `
            -Name PendingFileRenameOperations `
            -ErrorAction Stop

        if ($pendingFileRename.PendingFileRenameOperations) {
            $rebootRequired = $true
        }
    }
    catch {
        # Šio įrašo nebuvimas yra įprasta būsena.
    }
}

if ($rebootRequired) {
    $problems++
    Write-ProblemLine 'Kompiuteriui reikia perkrovimo, kad atnaujinimai būtų užbaigti.'
}
else {
    Write-Ok 'Požymių, kad kompiuteriui reikia perkrovimo, nerasta.'
}

Write-Section '3. Google Chrome'

$chromePaths = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
)

$chromePath = $chromePaths | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1

if (-not $chromePath) {
    $warnings++
    Write-WarningLine 'Google Chrome šiame kompiuteryje nerasta įprastose vietose.'
}
else {
    try {
        $installedChromeVersion = [version](Get-Item -LiteralPath $chromePath).VersionInfo.ProductVersion
        Write-Host "Įdiegta Chrome versija: $installedChromeVersion"

        $chromeApi = 'https://versionhistory.googleapis.com/v1/chrome/platforms/win64/channels/stable/versions?pageSize=1'
        $chromeResponse = Invoke-RestMethod -Uri $chromeApi -Method Get -TimeoutSec 20
        $latestChromeVersion = [version]$chromeResponse.versions[0].version

        Write-Host "Naujausia stabili Chrome versija: $latestChromeVersion"

        if ($installedChromeVersion -ge $latestChromeVersion) {
            Write-Ok 'Google Chrome yra atnaujinta.'
        }
        else {
            $problems++
            Write-ProblemLine 'Google Chrome reikia atnaujinti.'
            Write-Host 'Atidarykite Chrome, tada chrome://settings/help ir palaukite, kol atnaujinimas bus įdiegtas.'
            Write-Host 'Po atnaujinimo Chrome gali paprašyti paleisti naršyklę iš naujo.'
        }
    }
    catch {
        $warnings++
        Write-WarningLine "Nepavyko palyginti Chrome versijos: $($_.Exception.Message)"
        Write-Host 'Patikrinkite rankiniu būdu adresu chrome://settings/help'
    }
}

Write-Section '4. Programos per winget'

$wingetCommand = Get-Command winget.exe -ErrorAction SilentlyContinue

if (-not $wingetCommand) {
    $warnings++
    Write-WarningLine 'winget šiame kompiuteryje nerastas, todėl programų atnaujinimai nepatikrinti.'
}
else {
    try {
        $wingetOutput = & $wingetCommand.Source upgrade --accept-source-agreements 2>&1
        $wingetText = ($wingetOutput | Out-String).Trim()

        if ([string]::IsNullOrWhiteSpace($wingetText)) {
            $warnings++
            Write-WarningLine 'winget nepateikė atsakymo.'
        }
        elseif ($wingetText -match 'No available upgrade|No installed package found|Nėra galimų|nerasta') {
            Write-Ok 'winget laukiančių programų atnaujinimų nerado.'
        }
        else {
            $warnings++
            Write-WarningLine 'winget rado galimų programų atnaujinimų arba informacijos, kurią reikia peržiūrėti.'
            Write-Host ''
            Write-Host $wingetText
            Write-Host ''
            Write-Host 'Skriptas programų automatiškai neatnaujino.'
        }
    }
    catch {
        $warnings++
        Write-WarningLine "Nepavyko patikrinti programų per winget: $($_.Exception.Message)"
    }
}

Write-Section 'Išvada'

if ($problems -eq 0 -and $warnings -eq 0) {
    Write-Ok 'Viskas atrodo atnaujinta: Windows, Chrome ir winget programos.'
}
elseif ($problems -eq 0) {
    Write-WarningLine 'Aiškių laukiančių atnaujinimų nerasta, bet kai kurių patikrų nepavyko užbaigti.'
}
else {
    Write-ProblemLine "Rasta dalykų, kuriems reikia veiksmo: $problems"
    if ($warnings -gt 0) {
        Write-WarningLine "Papildomų patikros įspėjimų: $warnings"
    }
}

Write-Host ''
Write-Host 'Pastaba: Microsoft Store programų atnaujinimus kartais patikrinkite pačioje Microsoft Store programoje.'

if ($problems -gt 0) {
    exit 1
}

exit 0
