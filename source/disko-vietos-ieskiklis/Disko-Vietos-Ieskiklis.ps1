<#
.SYNOPSIS
    Suranda, kas užima daugiausia vietos diske.

.DESCRIPTION
    Skriptas tik skaito failų dydžius. Jis nieko neištrina, neperkelia
    ir nekeičia.

    Galima pasirinkti greitą vartotojo aplankų patikrą arba visą sisteminį diską.
    Viso disko patikra gali užtrukti ilgiau, ypač jei yra labai daug failų.

    Ataskaita išsaugoma aplanke Ataskaitos. Vartotojo vardas ir profilis
    paslepiami, tačiau ataskaitoje matomi failų pavadinimai, todėl prieš
    siunčiant ją kitiems verta peržiūrėti.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$script:Lines = New-Object System.Collections.Generic.List[string]
$script:LargestFiles = New-Object System.Collections.Generic.List[object]
$script:FolderTotals = @{}
$script:ExtensionTotals = @{}
$script:TotalScannedBytes = [int64]0
$script:TotalScannedFiles = [int64]0
$script:InaccessibleFolders = [int64]0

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

function Add-LargestFile {
    param(
        [string]$Path,
        [int64]$Size
    )

    $script:LargestFiles.Add([PSCustomObject]@{
        Path = $Path
        Size = $Size
    })

    if ($script:LargestFiles.Count -gt 200) {
        $kept = @($script:LargestFiles | Sort-Object Size -Descending | Select-Object -First 100)
        $script:LargestFiles.Clear()
        foreach ($item in $kept) {
            $script:LargestFiles.Add($item)
        }
    }
}

function Add-FolderTotal {
    param(
        [string]$RootPath,
        [string]$FilePath,
        [int64]$Size
    )

    try {
        $relative = $FilePath.Substring($RootPath.Length).TrimStart('\')
        $parts = @($relative -split '\\')

        if ($parts.Count -ge 3) {
            $key = Join-Path $RootPath (Join-Path $parts[0] $parts[1])
        }
        elseif ($parts.Count -eq 2) {
            $key = Join-Path $RootPath $parts[0]
        }
        else {
            $key = $RootPath
        }
    }
    catch {
        $key = $RootPath
    }

    if (-not $script:FolderTotals.ContainsKey($key)) {
        $script:FolderTotals[$key] = [int64]0
    }

    $script:FolderTotals[$key] += $Size
}

function Scan-Folder {
    param(
        [string]$RootPath,
        [string]$DisplayName
    )

    if (-not (Test-Path -LiteralPath $RootPath)) {
        return [PSCustomObject]@{
            Name = $DisplayName
            Path = $RootPath
            Size = [int64]0
            Files = [int64]0
            Exists = $false
        }
    }

    Write-Host "Tikrinama: $DisplayName" -ForegroundColor Cyan

    $rootFullPath = [IO.Path]::GetFullPath($RootPath).TrimEnd('\')
    if ($rootFullPath.Length -eq 2 -and $rootFullPath[1] -eq ':') {
        $rootFullPath += '\'
    }

    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push($rootFullPath)

    [int64]$folderSize = 0
    [int64]$folderFiles = 0
    [int64]$lastProgress = 0

    while ($stack.Count -gt 0) {
        $current = $stack.Pop()

        try {
            $files = [IO.Directory]::EnumerateFiles($current)
            foreach ($filePath in $files) {
                try {
                    $fileInfo = New-Object IO.FileInfo($filePath)
                    $size = [int64]$fileInfo.Length

                    $folderSize += $size
                    $folderFiles++
                    $script:TotalScannedBytes += $size
                    $script:TotalScannedFiles++

                    Add-FolderTotal -RootPath $rootFullPath -FilePath $filePath -Size $size

                    $extension = $fileInfo.Extension.ToLowerInvariant()
                    if ([string]::IsNullOrWhiteSpace($extension)) {
                        $extension = '(be plėtinio)'
                    }

                    if (-not $script:ExtensionTotals.ContainsKey($extension)) {
                        $script:ExtensionTotals[$extension] = [int64]0
                    }
                    $script:ExtensionTotals[$extension] += $size

                    if ($size -ge 50MB) {
                        Add-LargestFile -Path $filePath -Size $size
                    }

                    if (($script:TotalScannedFiles - $lastProgress) -ge 10000) {
                        $lastProgress = $script:TotalScannedFiles
                        Write-Host "  Jau patikrinta failų: $($script:TotalScannedFiles), rasta duomenų: $(Format-Size $script:TotalScannedBytes)"
                    }
                }
                catch {
                    # Failas galėjo būti ištrintas arba neprieinamas patikros metu.
                }
            }
        }
        catch {
            $script:InaccessibleFolders++
        }

        try {
            $directories = [IO.Directory]::EnumerateDirectories($current)
            foreach ($directoryPath in $directories) {
                try {
                    $attributes = [IO.File]::GetAttributes($directoryPath)
                    if (($attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) {
                        $stack.Push($directoryPath)
                    }
                }
                catch {
                    $script:InaccessibleFolders++
                }
            }
        }
        catch {
            $script:InaccessibleFolders++
        }
    }

    return [PSCustomObject]@{
        Name = $DisplayName
        Path = $RootPath
        Size = $folderSize
        Files = $folderFiles
        Exists = $true
    }
}

function Get-SimpleFolderSize {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }

    [int64]$size = 0
    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push([IO.Path]::GetFullPath($Path))

    while ($stack.Count -gt 0) {
        $current = $stack.Pop()

        try {
            foreach ($filePath in [IO.Directory]::EnumerateFiles($current)) {
                try {
                    $size += [int64](New-Object IO.FileInfo($filePath)).Length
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

    return $size
}

Add-Line 'Disko vietos ieškiklis' White
Add-Line 'Skriptas tik patikrina failų dydžius. Nieko neištrina ir neperkelia.'
Add-Line "Patikros laikas: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

Add-Section 'Diskų laisva vieta'

try {
    $volumes = @(Get-Volume -ErrorAction Stop |
        Where-Object { $_.DriveLetter -and $_.Size -gt 0 } |
        Sort-Object DriveLetter)

    foreach ($volume in $volumes) {
        $freePercent = [math]::Round(($volume.SizeRemaining / $volume.Size) * 100, 1)
        Add-Line "Diskas $($volume.DriveLetter): dydis $(Format-Size $volume.Size), laisva $(Format-Size $volume.SizeRemaining) ($freePercent proc.)"

        if ($freePercent -lt 8) {
            Add-Line '  Laisvos vietos labai mažai.' Red
        }
        elseif ($freePercent -lt 15) {
            Add-Line '  Laisvos vietos mažėja.' Yellow
        }
    }
}
catch {
    Add-Line "Diskų informacijos gauti nepavyko: $($_.Exception.Message)" Yellow
}

Write-Host ''
Write-Host 'Pasirinkite patikros būdą:' -ForegroundColor Cyan
Write-Host '1. Greita patikra: vartotojo aplankai ir dažniausios vietos'
Write-Host '2. Visa sisteminio disko patikra: tiksliau, bet gali užtrukti ilgiau'
$choice = Read-Host 'Įrašykite 1 arba 2. Paspaudus Enter bus pasirinkta greita patikra'

$scanResults = @()

if ($choice -eq '2') {
    Add-Section 'Viso sisteminio disko patikra'
    Add-Line 'Tai gali užtrukti kelias minutes. Langą galima palikti veikti.'
    $scanResults += Scan-Folder -RootPath "$env:SystemDrive\" -DisplayName "Visas diskas $env:SystemDrive"
}
else {
    Add-Section 'Greita patikra'

    $knownFolders = @(
        @{ Name = 'Atsisiuntimai'; Path = (Join-Path $env:USERPROFILE 'Downloads') },
        @{ Name = 'Darbalaukis'; Path = (Join-Path $env:USERPROFILE 'Desktop') },
        @{ Name = 'Dokumentai'; Path = (Join-Path $env:USERPROFILE 'Documents') },
        @{ Name = 'Nuotraukos'; Path = (Join-Path $env:USERPROFILE 'Pictures') },
        @{ Name = 'Vaizdo įrašai'; Path = (Join-Path $env:USERPROFILE 'Videos') },
        @{ Name = 'Muzika'; Path = (Join-Path $env:USERPROFILE 'Music') },
        @{ Name = 'Vartotojo programų duomenys'; Path = (Join-Path $env:USERPROFILE 'AppData') },
        @{ Name = 'Programos'; Path = $env:ProgramFiles },
        @{ Name = 'Programos 32 bitų'; Path = ${env:ProgramFiles(x86)} },
        @{ Name = 'Bendri programų duomenys'; Path = $env:ProgramData },
        @{ Name = 'Windows'; Path = $env:WINDIR }
    )

    foreach ($folder in $knownFolders) {
        if ($folder.Path) {
            $scanResults += Scan-Folder -RootPath $folder.Path -DisplayName $folder.Name
        }
    }
}

Add-Section 'Patikrintų vietų dydžiai'

foreach ($result in ($scanResults | Where-Object Exists | Sort-Object Size -Descending)) {
    Add-Line "$($result.Name): $(Format-Size $result.Size), failų $($result.Files)"
    Add-Line "  $($result.Path)"
}

Add-Line ''
Add-Line "Viso patikrinta failų: $($script:TotalScannedFiles)"
Add-Line "Viso rastų duomenų: $(Format-Size $script:TotalScannedBytes)"

if ($script:InaccessibleFolders -gt 0) {
    Add-Line "Neprieinamų aplankų praleista: $($script:InaccessibleFolders)"
    Add-Line 'Tai dažniausiai yra apsaugoti Windows aplankai.'
}

Add-Section 'Didžiausi aplankai'

$topFolders = @($script:FolderTotals.GetEnumerator() |
    Sort-Object Value -Descending |
    Select-Object -First 30)

if ($topFolders.Count -eq 0) {
    Add-Line 'Aplankų dydžių nustatyti nepavyko.'
}
else {
    $number = 1
    foreach ($folder in $topFolders) {
        Add-Line "$number. $(Format-Size $folder.Value)"
        Add-Line "   $($folder.Key)"
        $number++
    }
}

Add-Section 'Didžiausi failai'

$topFiles = @($script:LargestFiles |
    Sort-Object Size -Descending |
    Select-Object -First 30)

if ($topFiles.Count -eq 0) {
    Add-Line 'Failų, didesnių nei 50 MB, nerasta.'
}
else {
    $number = 1
    foreach ($file in $topFiles) {
        Add-Line "$number. $(Format-Size $file.Size)"
        Add-Line "   $($file.Path)"
        $number++
    }
}

Add-Section 'Daugiausia vietos užimantys failų tipai'

$topExtensions = @($script:ExtensionTotals.GetEnumerator() |
    Sort-Object Value -Descending |
    Select-Object -First 20)

foreach ($extension in $topExtensions) {
    Add-Line "$($extension.Key): $(Format-Size $extension.Value)"
}

Add-Section 'Galimi valymo kandidatai'

$candidates = @(
    @{ Name = 'Vartotojo laikinieji failai'; Path = $env:TEMP },
    @{ Name = 'Windows laikinieji failai'; Path = (Join-Path $env:WINDIR 'Temp') },
    @{ Name = 'Windows Update atsisiuntimai'; Path = (Join-Path $env:WINDIR 'SoftwareDistribution\Download') },
    @{ Name = 'Delivery Optimization talpykla'; Path = (Join-Path $env:WINDIR 'SoftwareDistribution\DeliveryOptimization') },
    @{ Name = 'Šiukšlinė sisteminiame diske'; Path = (Join-Path "$env:SystemDrive\" '$Recycle.Bin') }
)

foreach ($candidate in $candidates) {
    $size = Get-SimpleFolderSize -Path $candidate.Path
    if ($null -eq $size) {
        Add-Line "$($candidate.Name): aplankas nerastas arba neprieinamas"
    }
    else {
        Add-Line "$($candidate.Name): $(Format-Size $size)"
    }
}

foreach ($systemFile in @('hiberfil.sys', 'pagefile.sys', 'swapfile.sys')) {
    $path = Join-Path "$env:SystemDrive\" $systemFile
    if (Test-Path -LiteralPath $path) {
        try {
            $size = (Get-Item -LiteralPath $path -Force -ErrorAction Stop).Length
            Add-Line "Sisteminis failas $systemFile`: $(Format-Size $size)"
        }
        catch {
            Add-Line "Sisteminis failas $systemFile yra, bet dydžio gauti nepavyko."
        }
    }
}

Add-Line ''
Add-Line 'Sisteminių failų rankiniu būdu netrinkite. Jei reikia atlaisvinti vietos, naudokite Windows nustatymus: Sistema, tada Saugykla, tada Valymo rekomendacijos.'

Add-Section 'Išvada'

if ($topFolders.Count -gt 0) {
    Add-Line "Didžiausias rastas aplankas: $($topFolders[0].Key)"
    Add-Line "Jo dydis: $(Format-Size $topFolders[0].Value)"
}

if ($topFiles.Count -gt 0) {
    Add-Line "Didžiausias rastas failas: $($topFiles[0].Path)"
    Add-Line "Jo dydis: $(Format-Size $topFiles[0].Size)"
}

Add-Line 'Skriptas nieko neištrynė. Prieš trindami didelius failus patikrinkite, ar jie tikrai nebereikalingi ir ar turite svarbių duomenų kopiją.'

$reportFolder = Join-Path $PSScriptRoot 'Ataskaitos'
try {
    New-Item -ItemType Directory -Path $reportFolder -Force | Out-Null
    $reportFile = Join-Path $reportFolder ("disko-vieta-{0}.txt" -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
    $script:Lines | Out-File -LiteralPath $reportFile -Encoding UTF8
    Add-Line ''
    Add-Line "Ataskaita išsaugota: $reportFile"
    Add-Line 'Ataskaitoje matomi failų pavadinimai, todėl prieš siunčiant ją kitiems peržiūrėkite.'
}
catch {
    Add-Line ''
    Add-Line "Ataskaitos failo išsaugoti nepavyko: $($_.Exception.Message)" Yellow
}
