<#
.SYNOPSIS
    Sukuria pasirinktų aplankų atsargines kopijas kitame diske ar aplanke.

.DESCRIPTION
    Skriptas naudoja Windows robocopy įrankį.
    Jis kopijuoja naujus ir pasikeitusius failus, bet nieko neištrina
    nei iš originalios vietos, nei iš atsarginės kopijos.

    Pirmą kartą paleidus pasirenkami kopijuojami aplankai ir atsarginės
    kopijos vieta. Nustatymai išsaugomi faile Nustatymai.json šalia skripto.
    Vėliau tuos pačius nustatymus galima naudoti pakartotinai.

    Geriausia atsarginę kopiją laikyti išoriniame diske arba kitame
    fiziniame diske, o ne tame pačiame diske kaip originalus.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$configFile = Join-Path $PSScriptRoot 'Nustatymai.json'
$logFolder = Join-Path $PSScriptRoot 'Zurnalai'

function Format-Size {
    param([double]$Bytes)

    if ($Bytes -ge 1TB) {
        return '{0:N2} TB' -f ($Bytes / 1TB)
    }
    if ($Bytes -ge 1GB) {
        return '{0:N2} GB' -f ($Bytes / 1GB)
    }
    if ($Bytes -ge 1MB) {
        return '{0:N1} MB' -f ($Bytes / 1MB)
    }
    if ($Bytes -ge 1KB) {
        return '{0:N1} KB' -f ($Bytes / 1KB)
    }

    return "$Bytes B"
}

function Confirm-Action {
    param([string]$Question)

    while ($true) {
        $answer = Read-Host "$Question Įrašykite TAIP arba NE"
        if ($answer -match '^(?i)taip$') {
            return $true
        }
        if ($answer -match '^(?i)ne$') {
            return $false
        }
        Write-Host 'Prašau įrašyti TAIP arba NE.' -ForegroundColor Yellow
    }
}

function Get-FolderSize {
    param([string]$Path)

    [int64]$size = 0
    [int64]$files = 0
    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push([IO.Path]::GetFullPath($Path))

    while ($stack.Count -gt 0) {
        $current = $stack.Pop()

        try {
            foreach ($filePath in [IO.Directory]::EnumerateFiles($current)) {
                try {
                    $size += [int64](New-Object IO.FileInfo($filePath)).Length
                    $files++
                }
                catch {
                }
            }
        }
        catch {
        }

        try {
            foreach ($directoryPath in [IO.Directory]::EnumerateDirectories($current)) {
                try {
                    $attributes = [IO.File]::GetAttributes($directoryPath)
                    if (($attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) {
                        $stack.Push($directoryPath)
                    }
                }
                catch {
                }
            }
        }
        catch {
        }
    }

    return [PSCustomObject]@{
        Size = $size
        Files = $files
    }
}

function New-BackupSettings {
    Write-Host ''
    Write-Host 'Atsarginės kopijos nustatymai' -ForegroundColor Cyan
    Write-Host 'Numatytieji aplankai: Dokumentai, Nuotraukos ir Darbalaukis.'

    $sources = @()
    $defaultSources = @(
        @{ Name = 'Dokumentai'; Path = (Join-Path $env:USERPROFILE 'Documents') },
        @{ Name = 'Nuotraukos'; Path = (Join-Path $env:USERPROFILE 'Pictures') },
        @{ Name = 'Darbalaukis'; Path = (Join-Path $env:USERPROFILE 'Desktop') }
    )

    foreach ($source in $defaultSources) {
        if (Test-Path -LiteralPath $source.Path) {
            if (Confirm-Action "Ar kopijuoti aplanką $($source.Name)?") {
                $sources += $source.Path
            }
        }
    }

    while (Confirm-Action 'Ar pridėti dar vieną aplanką?') {
        $customPath = Read-Host 'Įrašykite arba įklijuokite aplanko kelią'
        $customPath = $customPath.Trim().Trim('"')

        if ([string]::IsNullOrWhiteSpace($customPath)) {
            Write-Host 'Kelias neįrašytas.' -ForegroundColor Yellow
            continue
        }

        if (-not (Test-Path -LiteralPath $customPath -PathType Container)) {
            Write-Host 'Toks aplankas nerastas.' -ForegroundColor Yellow
            continue
        }

        $fullPath = [IO.Path]::GetFullPath($customPath)
        if ($fullPath -notin $sources) {
            $sources += $fullPath
            Write-Host "Pridėta: $fullPath" -ForegroundColor Green
        }
        else {
            Write-Host 'Šis aplankas jau pasirinktas.' -ForegroundColor Yellow
        }
    }

    if ($sources.Count -eq 0) {
        throw 'Nepasirinktas nė vienas kopijuojamas aplankas.'
    }

    Write-Host ''
    Write-Host 'Kur laikyti atsarginę kopiją?' -ForegroundColor Cyan
    Write-Host 'Pavyzdys: E:\Atsargines-Kopijos'
    Write-Host 'Geriausia pasirinkti išorinį diską arba kitą fizinį diską.'

    while ($true) {
        $destination = Read-Host 'Įrašykite atsarginės kopijos aplanko kelią'
        $destination = $destination.Trim().Trim('"')

        if ([string]::IsNullOrWhiteSpace($destination)) {
            Write-Host 'Kelias neįrašytas.' -ForegroundColor Yellow
            continue
        }

        try {
            $destination = [IO.Path]::GetFullPath($destination)
        }
        catch {
            Write-Host 'Kelias neteisingas.' -ForegroundColor Yellow
            continue
        }

        $insideSource = $false
        foreach ($source in $sources) {
            $sourceFull = [IO.Path]::GetFullPath($source).TrimEnd('\') + '\'
            if (($destination.TrimEnd('\') + '\').StartsWith($sourceFull, [StringComparison]::OrdinalIgnoreCase)) {
                $insideSource = $true
            }
        }

        if ($insideSource) {
            Write-Host 'Atsarginės kopijos negalima laikyti kopijuojamo aplanko viduje.' -ForegroundColor Red
            continue
        }

        $destinationRoot = [IO.Path]::GetPathRoot($destination)
        if (-not (Test-Path -LiteralPath $destinationRoot)) {
            Write-Host "Diskas $destinationRoot nerastas. Patikrinkite, ar išorinis diskas prijungtas." -ForegroundColor Yellow
            continue
        }

        break
    }

    return [PSCustomObject]@{
        Sources = @($sources)
        Destination = $destination
    }
}

Write-Host 'Atsarginių kopijų skriptas' -ForegroundColor White
Write-Host 'Skriptas kopijuoja naujus ir pasikeitusius failus, bet nieko neištrina.'
Write-Host ''

$settings = $null

if (Test-Path -LiteralPath $configFile) {
    try {
        $settings = Get-Content -LiteralPath $configFile -Raw -Encoding UTF8 | ConvertFrom-Json

        Write-Host 'Rasti ankstesni nustatymai:' -ForegroundColor Cyan
        Write-Host 'Kopijuojami aplankai:'
        foreach ($source in @($settings.Sources)) {
            Write-Host " - $source"
        }
        Write-Host "Atsarginės kopijos vieta: $($settings.Destination)"
        Write-Host ''

        if (-not (Confirm-Action 'Ar naudoti šiuos nustatymus?')) {
            $settings = $null
        }
    }
    catch {
        Write-Host 'Ankstesnių nustatymų perskaityti nepavyko. Sukursime naujus.' -ForegroundColor Yellow
        $settings = $null
    }
}

if ($null -eq $settings) {
    try {
        $settings = New-BackupSettings
        $settings | ConvertTo-Json -Depth 4 | Out-File -LiteralPath $configFile -Encoding UTF8
        Write-Host ''
        Write-Host "Nustatymai išsaugoti: $configFile" -ForegroundColor Green
    }
    catch {
        Write-Host $_.Exception.Message -ForegroundColor Red
        Read-Host 'Paspauskite Enter, kad uždarytumėte'
        exit 1
    }
}

$sources = @($settings.Sources)
$destination = [string]$settings.Destination

$missingSources = @($sources | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Container) })
if ($missingSources.Count -gt 0) {
    Write-Host 'Šie kopijuojami aplankai nerasti:' -ForegroundColor Red
    foreach ($missing in $missingSources) {
        Write-Host " - $missing"
    }
    Read-Host 'Paspauskite Enter, kad uždarytumėte'
    exit 1
}

$destinationRoot = [IO.Path]::GetPathRoot($destination)
if (-not (Test-Path -LiteralPath $destinationRoot)) {
    Write-Host "Atsarginės kopijos diskas $destinationRoot nerastas." -ForegroundColor Red
    Write-Host 'Prijunkite išorinį diską ir paleiskite skriptą dar kartą.'
    Read-Host 'Paspauskite Enter, kad uždarytumėte'
    exit 1
}

try {
    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    New-Item -ItemType Directory -Path $logFolder -Force | Out-Null
}
catch {
    Write-Host "Nepavyko sukurti atsarginės kopijos aplanko: $($_.Exception.Message)" -ForegroundColor Red
    Read-Host 'Paspauskite Enter, kad uždarytumėte'
    exit 1
}

Write-Host ''
Write-Host 'Skaičiuojamas kopijuojamų aplankų dydis.' -ForegroundColor Cyan

[int64]$totalSourceSize = 0
[int64]$totalSourceFiles = 0
$sourceInfo = @()

foreach ($source in $sources) {
    $info = Get-FolderSize -Path $source
    $totalSourceSize += $info.Size
    $totalSourceFiles += $info.Files
    $sourceInfo += [PSCustomObject]@{
        Path = $source
        Size = $info.Size
        Files = $info.Files
    }
    Write-Host "$source : $(Format-Size $info.Size), failų $($info.Files)"
}

Write-Host ''
Write-Host "Viso originalių duomenų: $(Format-Size $totalSourceSize), failų $totalSourceFiles"

try {
    $driveLetter = $destinationRoot.TrimEnd(':\')
    $volume = Get-Volume -DriveLetter $driveLetter -ErrorAction Stop
    Write-Host "Atsarginės kopijos diske laisva: $(Format-Size $volume.SizeRemaining)"

    if ($volume.SizeRemaining -lt $totalSourceSize) {
        Write-Host 'Dėmesio: laisvos vietos mažiau nei visų originalių duomenų.' -ForegroundColor Yellow
        Write-Host 'Jei atsarginė kopija jau buvo daryta, gali reikėti tik pasikeitusių failų vietos.'
    }
}
catch {
    Write-Host 'Atsarginės kopijos disko laisvos vietos patikrinti nepavyko.' -ForegroundColor Yellow
}

Write-Host ''
Write-Host "Atsarginė kopija bus laikoma: $destination"
Write-Host 'Failai, ištrinti iš originalios vietos, atsarginėje kopijoje nebus ištrinti.'
Write-Host 'Pasikeitę failai atsarginėje kopijoje bus pakeisti naujesne versija.'

if (-not (Confirm-Action 'Ar pradėti kopijavimą?')) {
    Write-Host 'Kopijavimas atšauktas. Nieko nebuvo pakeista.'
    Read-Host 'Paspauskite Enter, kad uždarytumėte'
    exit 0
}

$logFile = Join-Path $logFolder ("atsargine-kopija-{0}.log" -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
$usedDestinationNames = @{}
$hadErrors = $false
$copiedFolders = 0

foreach ($info in $sourceInfo) {
    $source = $info.Path
    $leaf = Split-Path -Path $source -Leaf
    if ([string]::IsNullOrWhiteSpace($leaf)) {
        $leaf = 'Aplankas'
    }

    $destinationName = $leaf
    $counter = 2
    while ($usedDestinationNames.ContainsKey($destinationName.ToLowerInvariant())) {
        $destinationName = "$leaf-$counter"
        $counter++
    }
    $usedDestinationNames[$destinationName.ToLowerInvariant()] = $true

    $target = Join-Path $destination $destinationName
    New-Item -ItemType Directory -Path $target -Force | Out-Null

    Write-Host ''
    Write-Host "Kopijuojama: $source" -ForegroundColor Cyan
    Write-Host "Į: $target"

    $robocopyArguments = @(
        $source,
        $target,
        '/E',
        '/COPY:DAT',
        '/DCOPY:DAT',
        '/R:1',
        '/W:1',
        '/XJ',
        '/NP',
        '/TEE',
        "/LOG+:$logFile"
    )

    & robocopy.exe @robocopyArguments
    $robocopyExitCode = $LASTEXITCODE

    if ($robocopyExitCode -lt 8) {
        $copiedFolders++
        Write-Host "Aplankas apdorotas. Robocopy kodas: $robocopyExitCode" -ForegroundColor Green
    }
    else {
        $hadErrors = $true
        Write-Host "Kopijuojant įvyko klaidų. Robocopy kodas: $robocopyExitCode" -ForegroundColor Red
    }
}

Write-Host ''
if ($hadErrors) {
    Write-Host 'Atsarginė kopija baigta su klaidomis. Peržiūrėkite žurnalą.' -ForegroundColor Yellow
}
else {
    Write-Host 'Atsarginė kopija sėkmingai baigta.' -ForegroundColor Green
}

Write-Host "Apdorota aplankų: $copiedFolders iš $($sourceInfo.Count)"
Write-Host "Atsarginės kopijos vieta: $destination"
Write-Host "Žurnalas: $logFile"
Write-Host ''
Write-Host 'Patarimas: kartais atidarykite kelis failus iš atsarginės kopijos ir patikrinkite, ar jie veikia.'

Read-Host 'Paspauskite Enter, kad uždarytumėte'
