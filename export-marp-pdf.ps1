<#
.SYNOPSIS
Converte in PDF, accanto al file.

.DESCRIPTION
Senza argomenti converte lezione.md della cartella corrente (slide Marp).
Uno o piu file nello stesso comando: slide, Markdown, Word, Excel,
PowerPoint oppure un diagramma PlantUML (.puml).
Una cartella, o -All, esporta solo i deck Marp.

.EXAMPLE
pdf

.EXAMPLE
pdf .\esercizi.md .\scheda.docx

.EXAMPLE
pdf .\diagramma.puml
pdf .\*.puml
#>
param(
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [string[]] $Target,
    [switch] $All,
    [Alias('h', '?')]
    [switch] $Help,
    [int] $Pagine = 0,
    [switch] $ScaricaPlantUml
)

function Show-PdfHelp {
    @"
pdf — PDF accanto al file

  pdf                         lezione.md in questa cartella (slide Marp)
  pdf -?                      questo testo
  pdf <file> [<file> ...]     uno o più file, anche mischiati
  pdf <file> -Pagine <N>      quel documento sta in al massimo N pagine
  pdf <cartella>              solo i deck Marp nella cartella
  pdf -All                    tutti i deck Marp del repository

-Pagine riguarda i documenti, non le slide e non i diagrammi. Il Markdown si rimpagina
(testo più piccolo, stessa colonna). Word, Excel e PowerPoint, se sforano,
vengono ridotti e accorpati sulle N pagine. Se il file sta già in meno
pagine, non viene ingrandito. Ogni file ha il suo limite.

Un .md con marp: true diventa una presentazione.
Un altro .md diventa un documento A4.
Word, Excel e PowerPoint passano da LibreOffice:
  .doc .docx .docm .rtf .odt
  .xls .xlsx .xlsm .ods
  .ppt .pptx .pptm .odp
Un .puml diventa un PDF di una pagina (diagramma PlantUML).
Serve Java 11 o successivo. Senza Graphviz il layout è quello interno.

  pdf .\esercizi.md -Pagine 1
  pdf .\esercizi.md .\scheda.docx -Pagine 2
  pdf .\*.docx
  pdf .\diagramma.puml
  pdf .\*.puml

Una cartella e -All non convertono esercizi, soluzioni, note e diagrammi.
pdf *.md e pdf *.puml invece sì, perché i nomi sono espliciti.
pdf -All percorre la knowledge base. In una copia della cartella indica i file.
"@
}

if ($Help -or ($Target.Count -eq 1 -and $Target[0] -in @('help', '-h', '--help', '-?', '/?'))) {
    Show-PdfHelp
    return
}

$ErrorActionPreference = 'Stop'

if ($Pagine -lt 0 -or ($PSBoundParameters.ContainsKey('Pagine') -and $Pagine -lt 1)) {
    Write-Error '-Pagine vuole un intero da 1 in su. Esempio: pdf .\esercizi.md -Pagine 1'
}

if ($All -and $Target) {
    Write-Error '-All non si combina con i nomi dei file.'
}

$startDir = (Get-Location).Path
$theme = Join-Path $PSScriptRoot 'theme\scalfaro-marp.css'
$docCss = Join-Path $PSScriptRoot 'theme\scalfaro-doc.css'
$candidateRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..'))
$expectedDir = Join-Path $candidateRoot 'operativo\_tools\presentazioni'
$root = $null
if ((Test-Path -LiteralPath $expectedDir) -and ([System.IO.Path]::GetFullPath($expectedDir).TrimEnd('\') -ieq [System.IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\'))) {
    $root = $candidateRoot
}
if (-not (Test-Path -LiteralPath $theme)) {
    Write-Error ('Tema assente: ' + $theme)
}
if (-not (Test-Path -LiteralPath $docCss)) {
    Write-Error ('Stile documento assente: ' + $docCss)
}

function Test-MarpDeck([string] $FullName) {
    $head = Get-Content -LiteralPath $FullName -TotalCount 40
    $inFrontmatter = $false
    $index = 0
    foreach ($line in $head) {
        if ($index -eq 0 -and $line -eq '---') {
            $inFrontmatter = $true
            $index++
            continue
        }
        if ($inFrontmatter -and $line -eq '---') {
            return $false
        }
        if ($inFrontmatter -and $line -match '^\s*marp:\s*true\s*$') {
            return $true
        }
        $index++
    }
    return $false
}

function Get-OfficeKind([string] $Extension) {
    switch ($Extension.ToLowerInvariant()) {
        { $_ -in '.doc', '.docx', '.docm', '.rtf', '.odt' } { 'word' }
        { $_ -in '.xls', '.xlsx', '.xlsm', '.ods' } { 'excel' }
        { $_ -in '.ppt', '.pptx', '.pptm', '.odp' } { 'powerpoint' }
        default { $null }
    }
}

function Export-OfficePdf([string] $FullName, [string] $Kind, [int] $MaxPages = 0) {
    $soffice = @(
        'C:\Program Files\LibreOffice\program\soffice.com',
        'C:\Program Files (x86)\LibreOffice\program\soffice.com'
    ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $soffice) {
        Write-Error 'LibreOffice non trovato. Serve per convertire i file di Word, Excel e PowerPoint.'
    }
    $pdf = [System.IO.Path]::ChangeExtension($FullName, '.pdf')
    if (Test-Path -LiteralPath $pdf) {
        Remove-Item -LiteralPath $pdf -Force
    }
    $profile = Join-Path $env:TEMP 'scalfaro-libreoffice'
    New-Item -ItemType Directory -Force -Path $profile | Out-Null
    $installation = ([Uri] $profile).AbsoluteUri
    $outDir = Split-Path -Parent $FullName
    Write-Host ($Kind + ' ' + $FullName)
    Push-Location -LiteralPath (Split-Path -Parent $soffice)
    try {
        & $soffice --headless --norestore "-env:UserInstallation=$installation" --convert-to pdf --outdir $outDir $FullName
    }
    finally {
        Pop-Location
    }
    if (-not (Test-Path -LiteralPath $pdf)) {
        Write-Error ('PDF non scritto: ' + $pdf)
    }
    if ($MaxPages -gt 0) {
        Invoke-FitPdf $pdf $MaxPages
    }
}

function Get-MarpCliPath {
    Join-Path $PSScriptRoot 'node_modules\@marp-team\marp-cli\marp-cli.js'
}

function Ensure-DocTools {
    $pdfLib = Join-Path $PSScriptRoot 'node_modules\pdf-lib'
    $marked = Join-Path $PSScriptRoot 'node_modules\marked'
    $marpJs = Get-MarpCliPath
    if ((Test-Path -LiteralPath $pdfLib) -and (Test-Path -LiteralPath $marked) -and (Test-Path -LiteralPath $marpJs)) {
        return
    }
    Push-Location -LiteralPath $PSScriptRoot
    try {
        & npm install --no-fund --no-audit
        if ($LASTEXITCODE -ne 0) {
            Write-Error 'npm install in operativo/_tools/presentazioni non riuscito.'
        }
    }
    finally {
        Pop-Location
    }
}

function Invoke-MarpCli {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]] $MarpArgs)
    $marpJs = Get-MarpCliPath
    if (-not (Test-Path -LiteralPath $marpJs)) {
        Ensure-DocTools
    }
    if (Test-Path -LiteralPath $marpJs) {
        & node $marpJs @MarpArgs
        return
    }
    & npx --yes '@marp-team/marp-cli' @MarpArgs
}

function Invoke-FitPdf([string] $PdfPath, [int] $MaxPages) {
    Ensure-DocTools
    $fitScript = Join-Path $PSScriptRoot 'fit-pages.mjs'
    & node $fitScript $PdfPath $MaxPages
    if ($LASTEXITCODE -ne 0) {
        Write-Error ('Adattamento pagine non riuscito: ' + $PdfPath)
    }
}

function Get-JavaMajor([string] $Exe) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $raw = & $Exe -version 2>&1 | Out-String
    }
    finally {
        $ErrorActionPreference = $previous
    }
    if ($raw -match 'version "(\d+)\.(\d+)') {
        $major = [int]$Matches[1]
        if ($major -eq 1) { return [int]$Matches[2] }
        return $major
    }
    return 0
}

function Get-JavaExe {
    $candidates = @()
    $patterns = @(
        'C:\Program Files\Java\*\bin\java.exe',
        'C:\Program Files\Eclipse Adoptium\*\bin\java.exe',
        'C:\Program Files\Microsoft\jdk-*\bin\java.exe',
        'C:\Program Files\Amazon Corretto\*\bin\java.exe',
        'C:\Program Files\Zulu\*\bin\java.exe',
        'C:\Program Files\BellSoft\*\bin\java.exe'
    )
    foreach ($pattern in $patterns) {
        $candidates += @(Get-Item -Path $pattern -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    }
    $command = Get-Command java.exe -ErrorAction SilentlyContinue
    if ($command -and $command.Source) { $candidates += $command.Source }
    $best = $null
    $bestMajor = 0
    foreach ($exe in @($candidates | Select-Object -Unique)) {
        if (-not $exe) { continue }
        $major = Get-JavaMajor $exe
        if ($major -gt $bestMajor) {
            $bestMajor = $major
            $best = $exe
        }
    }
    if ($bestMajor -ge 11) { return $best }
    return $null
}

function Get-PlantUmlJar {
    Join-Path $PSScriptRoot 'vendor\plantuml.jar'
}

function Ensure-PlantUmlJar {
    $version = '1.2026.7'
    $url = 'https://github.com/plantuml/plantuml/releases/download/v1.2026.7/plantuml.jar'
    $jar = Get-PlantUmlJar
    $versionFile = Join-Path $PSScriptRoot 'vendor\plantuml.version'
    $ready = (Test-Path -LiteralPath $jar) -and (Test-Path -LiteralPath $versionFile)
    if ($ready) {
        $written = (Get-Content -LiteralPath $versionFile -Raw).Trim()
        $size = (Get-Item -LiteralPath $jar).Length
        if ($written -eq $version -and $size -gt 8MB) { return $jar }
    }
    Write-Host ('Scarico PlantUML ' + $version + '...')
    $dir = Split-Path -Parent $jar
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $tmp = $jar + '.download'
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $previous = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'
        try {
            Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -UserAgent 'ScalfaroPdf'
        }
        finally {
            $ProgressPreference = $previous
        }
        $size = (Get-Item -LiteralPath $tmp).Length
        $stream = [System.IO.File]::OpenRead($tmp)
        try {
            $header = New-Object byte[] 2
            $read = $stream.Read($header, 0, 2)
        }
        finally {
            $stream.Close()
        }
        $zip = ($read -eq 2 -and $header[0] -eq 0x50 -and $header[1] -eq 0x4B)
        if (-not $zip -or $size -lt 8MB) {
            Write-Error ('Download di PlantUML non valido. URL: ' + $url)
        }
        Move-Item -LiteralPath $tmp -Destination $jar -Force
        Set-Content -LiteralPath $versionFile -Value $version -Encoding Ascii
    }
    catch {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
        if ($_.FullyQualifiedErrorId -match 'WriteErrorException|Microsoft.PowerShell.Commands.WriteErrorException') {
            throw
        }
        Write-Error ('PlantUML non scaricato. URL: ' + $url + ' — ' + $_.Exception.Message)
    }
    return $jar
}

function Get-PumlPdfPath([string] $FullName) {
    $fallback = [System.IO.Path]::ChangeExtension($FullName, '.pdf')
    $head = @(Get-Content -LiteralPath $FullName -TotalCount 40 -ErrorAction SilentlyContinue)
    foreach ($line in $head) {
        if ($line -match '^\s*@startuml(?:\s+(\S+))?\s*$') {
            if (-not $Matches[1]) { return $fallback }
            $name = $Matches[1].Trim('"').Trim("'")
            if ($name -match '[\\/]' -or $name -match '^\.+') { return $fallback }
            $dir = Split-Path -Parent $FullName
            if ($name -notmatch '\.pdf$') { $name = [System.IO.Path]::ChangeExtension($name, '.pdf') }
            return (Join-Path $dir $name)
        }
    }
    return $fallback
}

function Export-PumlPdf {
    param([System.IO.FileInfo[]] $Files)
    $java = Get-JavaExe
    if (-not $java) {
        Write-Error 'Java 11 o successivo non trovato. Serve per convertire i file PlantUML (.puml).'
    }
    $jar = Ensure-PlantUmlJar
    $paths = @($Files | ForEach-Object { $_.FullName })
    foreach ($path in $paths) {
        Write-Host ('PlantUML ' + $path)
    }
    $useSmetana = -not (Get-Command dot.exe -ErrorAction SilentlyContinue)
    $step = 20
    for ($offset = 0; $offset -lt $paths.Count; $offset += $step) {
        $end = [Math]::Min($offset + $step - 1, $paths.Count - 1)
        $chunk = @($paths[$offset..$end])
        $javaArgs = @(
            '-Djava.awt.headless=true',
            '-jar', $jar,
            '-tpdf',
            '-charset', 'UTF-8'
        )
        if ($useSmetana) { $javaArgs += '-Playout=smetana' }
        $javaArgs += $chunk
        $previous = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            & $java @javaArgs
            $code = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $previous
        }
        if ($code -ne 0) {
            Write-Error ('PlantUML ha restituito ' + $code + '.')
        }
    }
    foreach ($path in $paths) {
        $pdf = Get-PumlPdfPath $path
        if (-not (Test-Path -LiteralPath $pdf)) {
            Write-Error ('PDF non scritto: ' + $pdf)
        }
    }
}

function Resolve-PdfInput([string] $Name) {
    $path = if ([System.IO.Path]::IsPathRooted($Name)) { $Name } else { Join-Path $startDir $Name }
    $found = @(Get-Item -LiteralPath $path -ErrorAction SilentlyContinue)
    if ($found.Count -eq 0) {
        $found = @(Get-Item -Path $path -ErrorAction SilentlyContinue)
    }
    if ($found.Count -eq 0) {
        Write-Error ('Percorso assente: ' + $Name)
    }
    return $found
}

if ($ScaricaPlantUml -and -not $Target -and -not $All) {
    Ensure-PlantUmlJar | Out-Null
    Write-Host 'PlantUML pronto.'
    return
}

$mdFiles = @()
$officeFiles = @()
$pumlFiles = @()
$explicitMd = @{}
if ($All) {
    if (-not $root) {
        Write-Error 'pdf -All percorre la knowledge base Scalfaro. In una copia della cartella indica i file o la cartella delle lezioni.'
    }
    $mdFiles = @(Get-ChildItem -LiteralPath $root -Recurse -Filter '*.md' -File)
}
elseif (-not $Target) {
    $one = Join-Path $startDir 'lezione.md'
    if (-not (Test-Path -LiteralPath $one)) {
        Write-Error ('In questa cartella non c''è lezione.md: ' + $startDir)
    }
    $mdFiles = @(Get-Item -LiteralPath $one)
    $explicitMd[$mdFiles[0].FullName] = $true
}
else {
    foreach ($name in $Target) {
        foreach ($item in @(Resolve-PdfInput $name)) {
            if ($item.PSIsContainer) {
                $mdFiles += @(Get-ChildItem -LiteralPath $item.FullName -Recurse -Filter '*.md' -File)
                continue
            }
            $officeKind = Get-OfficeKind $item.Extension
            if ($officeKind) {
                $officeFiles += [PSCustomObject] @{ File = $item; Kind = $officeKind }
                continue
            }
            if ($item.Extension -eq '.puml') {
                $pumlFiles += $item
                continue
            }
            if ($item.Extension -ne '.md') {
                Write-Error ('Formato non gestito: ' + $item.Name + '. Vedi pdf -?')
            }
            $mdFiles += $item
            $explicitMd[$item.FullName] = $true
        }
    }
}

foreach ($office in $officeFiles) {
    Export-OfficePdf $office.File.FullName $office.Kind $Pagine
}

$decks = New-Object System.Collections.Generic.List[System.IO.FileInfo]
$docs = New-Object System.Collections.Generic.List[System.IO.FileInfo]
foreach ($file in $mdFiles) {
    $full = $file.FullName
    if ($full -match '\\node_modules\\' -or $full -match '\\\.git\\') {
        continue
    }
    if (Test-MarpDeck $full) {
        $decks.Add($file)
    }
    elseif ($explicitMd.ContainsKey($full)) {
        $docs.Add($file)
    }
}

if ($officeFiles.Count -eq 0 -and $pumlFiles.Count -eq 0 -and $decks.Count -eq 0 -and $docs.Count -eq 0) {
    Write-Error 'Niente da esportare. Nomi espliciti: pdf .\esercizi.md .\scheda.docx .\diagramma.puml. Cartella e -All prendono solo i deck Marp. Vedi pdf -?'
}

if ($Pagine -gt 0 -and $decks.Count -gt 0) {
    Write-Host '-Pagine non cambia le slide: restano una pagina per slide.'
}

if ($Pagine -gt 0 -and $pumlFiles.Count -gt 0) {
    Write-Host '-Pagine non cambia i diagrammi PlantUML: restano una pagina.'
}

if ($pumlFiles.Count -gt 0) {
    Export-PumlPdf @($pumlFiles)
}

if ($decks.Count -gt 0) {
    Write-Host ('Deck Marp: ' + $decks.Count)
    $pushed = $false
    try {
        if ($root) {
            Push-Location -LiteralPath $root
            $pushed = $true
        }
        foreach ($deck in $decks) {
            $pdf = [System.IO.Path]::ChangeExtension($deck.FullName, '.pdf')
            Write-Host ('Slide ' + $deck.FullName)
            Invoke-MarpCli -MarpArgs @(
                '--no-stdin', '--pdf', '--allow-local-files',
                '--theme-set', $theme,
                '-o', $pdf,
                $deck.FullName
            )
            if ($LASTEXITCODE -ne 0) {
                Write-Error ('Marp CLI ha restituito ' + $LASTEXITCODE + ' per ' + $deck.FullName)
            }
        }
    }
    finally {
        if ($pushed) { Pop-Location }
    }
}

if ($docs.Count -gt 0) {
    $docScript = Join-Path $PSScriptRoot 'md-doc-pdf.mjs'
    Ensure-DocTools
    Write-Host ('Documenti: ' + $docs.Count)
    foreach ($doc in $docs) {
        $pdf = [System.IO.Path]::ChangeExtension($doc.FullName, '.pdf')
        Write-Host ('Documento ' + $doc.FullName)
        if ($Pagine -gt 0) {
            & node $docScript $doc.FullName $pdf $docCss $Pagine
        }
        else {
            & node $docScript $doc.FullName $pdf $docCss
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Error ('Export documento ha restituito ' + $LASTEXITCODE + ' per ' + $doc.FullName)
        }
        if (-not (Test-Path -LiteralPath $pdf)) {
            Write-Error ('PDF non scritto: ' + $pdf)
        }
    }
}

Write-Host 'Export PDF completato.'
