<#
.SYNOPSIS
    Sukuria tvarkingą kompiuterio ir programų aprašą.

.DESCRIPTION
    Skriptas nieko neįdiegia, neištrina ir nekeičia nustatymų.
    Jis sukuria teksto ir HTML ataskaitas aplanke Ataskaitos.

    Ataskaitoje nėra kompiuterio pavadinimo, vartotojo vardo, serijos numerių,
    MAC adresų ar IP adresų, kad ją būtų saugiau parodyti pagalbos teikėjui.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$script:TextLines = New-Object System.Collections.Generic.List[string]
$script:HtmlParts = New-Object System.Collections.Generic.List[string]

function Protect-Text {
    param([AllowNull()][object]$Value)

    if ($null -eq $Value) {
        return ''
    }

    $safe = [string]$Value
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
    return $safe.Trim()
}

function ConvertTo-HtmlSafe {
    param([AllowNull()][object]$Value)
    return [Net.WebUtility]::HtmlEncode((Protect-Text $Value))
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

function Add-Heading {
    param([string]$Title)

    $script:TextLines.Add('')
    $script:TextLines.Add(('=' * 72))
    $script:TextLines.Add($Title)
    $script:TextLines.Add(('=' * 72))

    $script:HtmlParts.Add("<h2>$(ConvertTo-HtmlSafe $Title)</h2>")
    Write-Host $Title -ForegroundColor Cyan
}

function Add-Paragraph {
    param([string]$Text)

    $safe = Protect-Text $Text
    $script:TextLines.Add($safe)
    $script:HtmlParts.Add("<p>$(ConvertTo-HtmlSafe $safe)</p>")
}

function Add-KeyValueTable {
    param([array]$Rows)

    foreach ($row in $Rows) {
        $script:TextLines.Add("$($row.Name): $($row.Value)")
    }

    $script:HtmlParts.Add('<table class="keyvalue">')
    foreach ($row in $Rows) {
        $script:HtmlParts.Add(
            "<tr><th>$(ConvertTo-HtmlSafe $row.Name)</th><td>$(ConvertTo-HtmlSafe $row.Value)</td></tr>"
        )
    }
    $script:HtmlParts.Add('</table>')
}

function Add-DataTable {
    param(
        [string[]]$Columns,
        [array]$Rows
    )

    if ($Rows.Count -eq 0) {
        Add-Paragraph 'Duomenų nerasta.'
        return
    }

    foreach ($row in $Rows) {
        $values = foreach ($column in $Columns) {
            "$column`: $($row.$column)"
        }
        $script:TextLines.Add(($values -join ' | '))
    }

    $script:HtmlParts.Add('<div class="tablewrap"><table>')
    $script:HtmlParts.Add('<thead><tr>')
    foreach ($column in $Columns) {
        $script:HtmlParts.Add("<th>$(ConvertTo-HtmlSafe $column)</th>")
    }
    $script:HtmlParts.Add('</tr></thead><tbody>')

    foreach ($row in $Rows) {
        $script:HtmlParts.Add('<tr>')
        foreach ($column in $Columns) {
            $script:HtmlParts.Add("<td>$(ConvertTo-HtmlSafe $row.$column)</td>")
        }
        $script:HtmlParts.Add('</tr>')
    }

    $script:HtmlParts.Add('</tbody></table></div>')
}

Write-Host 'Kompiuterio aprašas' -ForegroundColor White
Write-Host 'Skriptas nieko nekeičia. Jis tik surenka informaciją ir sukuria ataskaitą.'
Write-Host ''

$reportTime = Get-Date
$script:TextLines.Add('Kompiuterio aprašas')
$script:TextLines.Add("Sukurta: $($reportTime.ToString('yyyy-MM-dd HH:mm:ss'))")
$script:TextLines.Add('Serijos numeriai, vartotojo vardas, kompiuterio pavadinimas, MAC ir IP adresai paslėpti.')

Add-Heading '1. Kompiuteris ir Windows'

$summaryRows = @()

try {
    $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
    $summaryRows += [PSCustomObject]@{ Name = 'Gamintojas'; Value = Protect-Text $computer.Manufacturer }
    $summaryRows += [PSCustomObject]@{ Name = 'Modelis'; Value = Protect-Text $computer.Model }
    $summaryRows += [PSCustomObject]@{ Name = 'Kompiuterio tipas'; Value = Protect-Text $computer.PCSystemTypeEx }
    $summaryRows += [PSCustomObject]@{ Name = 'Visa atmintis'; Value = Format-Size $computer.TotalPhysicalMemory }
}
catch {
    $summaryRows += [PSCustomObject]@{ Name = 'Kompiuteris'; Value = 'Informacijos gauti nepavyko' }
}

try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    $summaryRows += [PSCustomObject]@{ Name = 'Windows'; Value = Protect-Text $os.Caption }
    $summaryRows += [PSCustomObject]@{ Name = 'Windows versija'; Value = "$($os.Version), build $($os.BuildNumber)" }
    $summaryRows += [PSCustomObject]@{ Name = 'Architektūra'; Value = Protect-Text $os.OSArchitecture }
    $summaryRows += [PSCustomObject]@{ Name = 'Windows įdiegta'; Value = $os.InstallDate.ToString('yyyy-MM-dd') }
    $summaryRows += [PSCustomObject]@{ Name = 'Paskutinis paleidimas'; Value = $os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm') }
}
catch {
    $summaryRows += [PSCustomObject]@{ Name = 'Windows'; Value = 'Informacijos gauti nepavyko' }
}

try {
    $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
    $summaryRows += [PSCustomObject]@{ Name = 'BIOS gamintojas'; Value = Protect-Text $bios.Manufacturer }
    $summaryRows += [PSCustomObject]@{ Name = 'BIOS versija'; Value = Protect-Text $bios.SMBIOSBIOSVersion }
    if ($bios.ReleaseDate) {
        $summaryRows += [PSCustomObject]@{ Name = 'BIOS data'; Value = $bios.ReleaseDate.ToString('yyyy-MM-dd') }
    }
}
catch {
}

try {
    $board = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction Stop
    $summaryRows += [PSCustomObject]@{ Name = 'Pagrindinė plokštė'; Value = Protect-Text "$($board.Manufacturer) $($board.Product)" }
}
catch {
}

Add-KeyValueTable $summaryRows

Add-Heading '2. Procesorius ir atmintis'

$cpuRows = @()
try {
    foreach ($cpu in @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)) {
        $cpuRows += [PSCustomObject]@{
            'Procesorius' = Protect-Text $cpu.Name
            'Branduoliai' = $cpu.NumberOfCores
            'Loginiai procesoriai' = $cpu.NumberOfLogicalProcessors
            'Didžiausias dažnis' = "$($cpu.MaxClockSpeed) MHz"
        }
    }
}
catch {
}
Add-DataTable -Columns @('Procesorius', 'Branduoliai', 'Loginiai procesoriai', 'Didžiausias dažnis') -Rows $cpuRows

$memoryRows = @()
try {
    foreach ($memory in @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)) {
        $memoryRows += [PSCustomObject]@{
            'Lizdas' = Protect-Text $memory.DeviceLocator
            'Talpa' = Format-Size $memory.Capacity
            'Greitis' = if ($memory.Speed) { "$($memory.Speed) MHz" } else { '' }
            'Gamintojas' = Protect-Text $memory.Manufacturer
            'Modelis' = Protect-Text $memory.PartNumber
        }
    }
}
catch {
}
Add-DataTable -Columns @('Lizdas', 'Talpa', 'Greitis', 'Gamintojas', 'Modelis') -Rows $memoryRows

Add-Heading '3. Vaizdo plokštės ir ekranai'

$gpuRows = @()
try {
    foreach ($gpu in @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)) {
        $gpuRows += [PSCustomObject]@{
            'Vaizdo plokštė' = Protect-Text $gpu.Name
            'Tvarkyklės versija' = Protect-Text $gpu.DriverVersion
            'Tvarkyklės data' = if ($gpu.DriverDate) { $gpu.DriverDate.ToString('yyyy-MM-dd') } else { '' }
            'Dabartinė raiška' = if ($gpu.CurrentHorizontalResolution) {
                "$($gpu.CurrentHorizontalResolution) x $($gpu.CurrentVerticalResolution), $($gpu.CurrentRefreshRate) Hz"
            } else { '' }
        }
    }
}
catch {
}
Add-DataTable -Columns @('Vaizdo plokštė', 'Tvarkyklės versija', 'Tvarkyklės data', 'Dabartinė raiška') -Rows $gpuRows

Add-Heading '4. Diskai'

$diskRows = @()
try {
    foreach ($disk in @(Get-PhysicalDisk -ErrorAction Stop)) {
        $diskRows += [PSCustomObject]@{
            'Diskas' = Protect-Text $disk.FriendlyName
            'Tipas' = Protect-Text $disk.MediaType
            'Jungtis' = Protect-Text $disk.BusType
            'Dydis' = Format-Size $disk.Size
            'Sveikata' = Protect-Text $disk.HealthStatus
        }
    }
}
catch {
}
Add-DataTable -Columns @('Diskas', 'Tipas', 'Jungtis', 'Dydis', 'Sveikata') -Rows $diskRows

$volumeRows = @()
try {
    foreach ($volume in @(Get-Volume -ErrorAction Stop | Where-Object DriveLetter | Sort-Object DriveLetter)) {
        $volumeRows += [PSCustomObject]@{
            'Diskas' = "$($volume.DriveLetter):"
            'Pavadinimas' = Protect-Text $volume.FileSystemLabel
            'Failų sistema' = Protect-Text $volume.FileSystem
            'Dydis' = Format-Size $volume.Size
            'Laisva' = Format-Size $volume.SizeRemaining
            'Būsena' = Protect-Text $volume.HealthStatus
        }
    }
}
catch {
}
Add-DataTable -Columns @('Diskas', 'Pavadinimas', 'Failų sistema', 'Dydis', 'Laisva', 'Būsena') -Rows $volumeRows

Add-Heading '5. Tinklo adapteriai'

$networkRows = @()
try {
    foreach ($adapter in @(Get-NetAdapter -ErrorAction Stop | Sort-Object Name)) {
        $networkRows += [PSCustomObject]@{
            'Adapteris' = Protect-Text $adapter.Name
            'Aprašymas' = Protect-Text $adapter.InterfaceDescription
            'Būsena' = Protect-Text $adapter.Status
            'Ryšio greitis' = Protect-Text $adapter.LinkSpeed
        }
    }
}
catch {
}
Add-DataTable -Columns @('Adapteris', 'Aprašymas', 'Būsena', 'Ryšio greitis') -Rows $networkRows

Add-Heading '6. Baterija'

$batteryRows = @()
try {
    foreach ($battery in @(Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop)) {
        $batteryRows += [PSCustomObject]@{
            'Baterija' = Protect-Text $battery.Name
            'Įkrova' = if ($null -ne $battery.EstimatedChargeRemaining) { "$($battery.EstimatedChargeRemaining) proc." } else { '' }
            'Būsena' = Protect-Text $battery.Status
        }
    }
}
catch {
}

if ($batteryRows.Count -eq 0) {
    Add-Paragraph 'Baterija nerasta. Tai normalu stacionariam kompiuteriui.'
}
else {
    Add-DataTable -Columns @('Baterija', 'Įkrova', 'Būsena') -Rows $batteryRows
}

Add-Heading '7. Įdiegtos programos'

$programPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

$programs = @()
foreach ($path in $programPaths) {
    try {
        $programs += Get-ItemProperty -Path $path -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -and -not $_.SystemComponent } |
            ForEach-Object {
                [PSCustomObject]@{
                    'Programa' = Protect-Text $_.DisplayName
                    'Versija' = Protect-Text $_.DisplayVersion
                    'Leidėjas' = Protect-Text $_.Publisher
                    'Įdiegta' = Protect-Text $_.InstallDate
                }
            }
    }
    catch {
    }
}

$programs = @($programs |
    Sort-Object Programa, Versija -Unique)

Add-Paragraph "Rasta programų: $($programs.Count)"
Add-DataTable -Columns @('Programa', 'Versija', 'Leidėjas', 'Įdiegta') -Rows $programs

Add-Heading '8. Automatiškai pasileidžiančios programos'

$startupRows = @()
try {
    foreach ($item in @(Get-CimInstance -ClassName Win32_StartupCommand -ErrorAction Stop | Sort-Object Name)) {
        $startupRows += [PSCustomObject]@{
            'Pavadinimas' = Protect-Text $item.Name
            'Komanda' = Protect-Text $item.Command
            'Vieta' = Protect-Text $item.Location
        }
    }
}
catch {
}
Add-DataTable -Columns @('Pavadinimas', 'Komanda', 'Vieta') -Rows $startupRows

Add-Heading '9. Spausdintuvai'

$printerRows = @()
try {
    foreach ($printer in @(Get-Printer -ErrorAction Stop | Sort-Object Name)) {
        $printerRows += [PSCustomObject]@{
            'Spausdintuvas' = Protect-Text $printer.Name
            'Tvarkyklė' = Protect-Text $printer.DriverName
            'Prievadas' = Protect-Text $printer.PortName
            'Būsena' = Protect-Text $printer.PrinterStatus
        }
    }
}
catch {
}
Add-DataTable -Columns @('Spausdintuvas', 'Tvarkyklė', 'Prievadas', 'Būsena') -Rows $printerRows

$reportFolder = Join-Path $PSScriptRoot 'Ataskaitos'
New-Item -ItemType Directory -Path $reportFolder -Force | Out-Null

$stamp = $reportTime.ToString('yyyy-MM-dd-HHmmss')
$textFile = Join-Path $reportFolder "kompiuterio-aprasas-$stamp.txt"
$htmlFile = Join-Path $reportFolder "kompiuterio-aprasas-$stamp.html"

$script:TextLines | Out-File -LiteralPath $textFile -Encoding UTF8

$html = @"
<!DOCTYPE html>
<html lang="lt">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Kompiuterio aprašas</title>
<style>
body { font-family: Segoe UI, Arial, sans-serif; margin: 24px; color: #1f2937; background: #f3f4f6; }
main { max-width: 1100px; margin: auto; background: white; padding: 28px; border-radius: 14px; box-shadow: 0 4px 24px rgba(0,0,0,.08); }
h1 { margin-top: 0; color: #14532d; }
h2 { margin-top: 34px; color: #166534; border-bottom: 2px solid #bbf7d0; padding-bottom: 6px; }
p { line-height: 1.5; }
.tablewrap { overflow-x: auto; }
table { border-collapse: collapse; width: 100%; margin: 12px 0 20px; font-size: 14px; }
th, td { border: 1px solid #d1d5db; padding: 8px 10px; text-align: left; vertical-align: top; }
thead th { background: #dcfce7; }
tbody tr:nth-child(even) { background: #f9fafb; }
table.keyvalue th { width: 260px; background: #f0fdf4; }
.note { background: #ecfdf5; border-left: 5px solid #22c55e; padding: 12px 16px; border-radius: 8px; }
@media print { body { background: white; margin: 0; } main { box-shadow: none; max-width: none; } }
</style>
</head>
<body>
<main>
<h1>Kompiuterio aprašas</h1>
<p>Sukurta: $($reportTime.ToString('yyyy-MM-dd HH:mm:ss'))</p>
<p class="note">Serijos numeriai, vartotojo vardas, kompiuterio pavadinimas, MAC ir IP adresai šioje ataskaitoje paslėpti.</p>
$($script:HtmlParts -join "`n")
</main>
</body>
</html>
"@

$html | Out-File -LiteralPath $htmlFile -Encoding UTF8

Write-Host ''
Write-Host 'Ataskaita sukurta.' -ForegroundColor Green
Write-Host "HTML ataskaita: $htmlFile"
Write-Host "Teksto ataskaita: $textFile"

$answer = Read-Host 'Ar atidaryti HTML ataskaitą naršyklėje? Įrašykite TAIP arba NE'
if ($answer -match '^(?i)taip$') {
    Start-Process -FilePath $htmlFile
}
