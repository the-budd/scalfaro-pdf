<#
.SYNOPSIS
Pacchetto di installazione del comando pdf.

.DESCRIPTION
Prepara il PC per export-marp-pdf.ps1 e registra il comando pdf
per tutti gli utenti e tutte le cartelle.

Software:
  Windows PowerShell 5.1 (già presente)
  Node.js 18 o successivo, in Program Files
  Microsoft Edge o Google Chrome
  LibreOffice, per Word, Excel, PowerPoint, OpenDocument e RTF
  Java 11 o successivo, per i diagrammi PlantUML (.puml)

Le librerie Node restano in questa cartella (npm install).

.EXAMPLE
.\installa-pdf.cmd

.EXAMPLE
.\installa-pdf.ps1 -Verifica
#>
param(
    [switch] $Completa,
    [switch] $SoloComando,
    [switch] $SenzaLibreOffice,
    [switch] $Disinstalla,
    [switch] $Verifica,
    [switch] $Attesa
)

$script:exitCode = 0
$script:reportBlocks = 0

function Test-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-ProgramFiles64 {
    if ($env:ProgramW6432) { return $env:ProgramW6432 }
    return $env:ProgramFiles
}

function Get-BinDir {
    Join-Path (Get-ProgramFiles64) 'Scalfaro\bin'
}

function Get-ExportScript {
    Join-Path $PSScriptRoot 'export-marp-pdf.ps1'
}

function Get-PackageFiles {
    @(
        'export-marp-pdf.ps1',
        'md-doc-pdf.mjs',
        'fit-pages.mjs',
        'package.json',
        'theme\scalfaro-marp.css',
        'theme\scalfaro-doc.css'
    )
}

function Get-MissingPackageFiles {
    $missing = @()
    foreach ($relative in @(Get-PackageFiles)) {
        $path = Join-Path $PSScriptRoot $relative
        if (-not (Test-Path -LiteralPath $path)) { $missing += $relative }
    }
    return $missing
}

function Assert-RepoLayout {
    $scriptPath = Get-ExportScript
    if ($scriptPath -match '[%&"!]') {
        throw ('Percorso non adatto al comando di sistema: ' + $scriptPath)
    }
    $missing = @(Get-MissingPackageFiles)
    if ($missing.Count -gt 0) {
        throw ('Nella cartella del pacchetto mancano: ' + ($missing -join ', ') + '. Copia l''intera cartella, compresa theme.')
    }
}

function Get-NodeMajor([string] $Exe) {
    $raw = & $Exe -v 2>&1 | Out-String
    if ($raw -match 'v(\d+)') { return [int]$Matches[1] }
    return 0
}

function Get-MachineNode {
    $candidates = @(
        (Join-Path (Get-ProgramFiles64) 'nodejs\node.exe'),
        'C:\Program Files\nodejs\node.exe'
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
    return $null
}

function Get-BrowserPath {
    $candidates = @(
        'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
        'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
        'C:\Program Files\Google\Chrome\Application\chrome.exe',
        'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe'
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

function Get-LibreOfficePath {
    $candidates = @(
        'C:\Program Files\LibreOffice\program\soffice.com',
        'C:\Program Files (x86)\LibreOffice\program\soffice.com'
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

function Get-JavaMajor([string] $Exe) {
    $raw = & $Exe -version 2>&1 | Out-String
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

function Get-WingetExe {
    $command = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($command -and $command.Source -and ($command.Source -notmatch '\\WindowsApps\\')) {
        return $command.Source
    }
    $package = Get-AppxPackage -Name 'Microsoft.DesktopAppInstaller' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($package) {
        $bundled = Join-Path $package.InstallLocation 'winget.exe'
        if (Test-Path -LiteralPath $bundled) { return $bundled }
    }
    if ($command) { return $command.Source }
    $alias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    if (Test-Path -LiteralPath $alias) { return $alias }
    return $null
}

function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
}

function Send-EnvironmentChange {
    try {
        if (-not ('Scalfaro.EnvBroadcast' -as [type])) {
            Add-Type -Namespace Scalfaro -Name EnvBroadcast -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll", SetLastError=true, CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
public static extern System.IntPtr SendMessageTimeout(System.IntPtr hWnd, int Msg, System.IntPtr wParam, string lParam, int fuFlags, int uTimeout, out System.IntPtr lpdwResult);
'@
        }
        $result = [IntPtr]::Zero
        [void][Scalfaro.EnvBroadcast]::SendMessageTimeout([IntPtr]0xffff, 0x001A, [IntPtr]::Zero, 'Environment', 2, 5000, [ref]$result)
    }
    catch {
        Write-Host 'PATH aggiornato. Un nuovo accesso al PC lo rende visibile a tutti i programmi.'
    }
}

function Get-MachinePathParts {
    $current = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    if (-not $current) { return @() }
    return @($current -split ';' | Where-Object { $_.Trim() -ne '' })
}

function Test-SamePath([string] $Left, [string] $Right) {
    return ($Left.Trim().TrimEnd('\') -ieq $Right.Trim().TrimEnd('\'))
}

function Set-MachinePathParts([string[]] $Parts) {
    $updated = ($Parts -join ';')
    if ($updated.Length -gt 2047) {
        Write-Host 'Il PATH di sistema è molto lungo. Se il comando pdf non si trova, accorcia il PATH.'
    }
    [Environment]::SetEnvironmentVariable('Path', $updated, 'Machine')
    Update-SessionPath
    Send-EnvironmentChange
}

function Add-MachinePathEntry([string] $Entry) {
    $parts = @(Get-MachinePathParts)
    foreach ($part in $parts) {
        if (Test-SamePath $part $Entry) { return }
    }
    $parts += $Entry
    Set-MachinePathParts $parts
}

function Remove-MachinePathEntry([string] $Entry) {
    $kept = @()
    foreach ($part in @(Get-MachinePathParts)) {
        if (-not (Test-SamePath $part $Entry)) { $kept += $part }
    }
    Set-MachinePathParts $kept
}

function Test-PdfCommandFile {
    $cmdPath = Join-Path (Get-BinDir) 'pdf.cmd'
    if (-not (Test-Path -LiteralPath $cmdPath)) { return $false }
    $text = [System.IO.File]::ReadAllText($cmdPath)
    return ($text -match 'scalfaro-pdf')
}

function Test-PdfCommandOnPath {
    $bin = Get-BinDir
    foreach ($part in @(Get-MachinePathParts)) {
        if (Test-SamePath $part $bin) { return $true }
    }
    return $false
}

function Write-PdfCommand {
    $scriptPath = Get-ExportScript
    $encoding = [System.Text.Encoding]::Default
    $roundTrip = $encoding.GetString($encoding.GetBytes($scriptPath))
    if ($roundTrip -ne $scriptPath) {
        throw 'Il percorso contiene caratteri che il prompt dei comandi non conserva.'
    }
    $bin = Get-BinDir
    New-Item -ItemType Directory -Force -Path $bin | Out-Null
    $cmdPath = Join-Path $bin 'pdf.cmd'
    $lines = @(
        '@echo off',
        'rem scalfaro-pdf',
        ('set "PDF_SCRIPT={0}"' -f $scriptPath),
        '"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%PDF_SCRIPT%" %*',
        'exit /b %ERRORLEVEL%'
    )
    $text = ($lines -join "`r`n") + "`r`n"
    [System.IO.File]::WriteAllText($cmdPath, $text, $encoding)
    return $cmdPath
}

function Register-PdfCommand {
    Assert-RepoLayout
    $cmdPath = Write-PdfCommand
    Add-MachinePathEntry (Get-BinDir)
    return $cmdPath
}

function Unregister-PdfCommand {
    $bin = Get-BinDir
    $cmdPath = Join-Path $bin 'pdf.cmd'
    if (Test-PdfCommandFile) {
        Remove-Item -LiteralPath $cmdPath -Force
    }
    if (Test-Path -LiteralPath $bin) {
        $left = @(Get-ChildItem -LiteralPath $bin -Force)
        if ($left.Count -eq 0) {
            Remove-Item -LiteralPath $bin -Force
            $parent = Split-Path -Parent $bin
            $leftParent = @(Get-ChildItem -LiteralPath $parent -Force -ErrorAction SilentlyContinue)
            if ($leftParent.Count -eq 0) {
                Remove-Item -LiteralPath $parent -Force
            }
        }
    }
    Remove-MachinePathEntry $bin
}

function Install-WingetPackage([string] $Id) {
    $winget = Get-WingetExe
    if (-not $winget) { return $false }
    $accepted = @('-1978335189', '0')
    & $winget install --id $Id --exact --scope machine --accept-package-agreements --accept-source-agreements --disable-interactivity
    if ($accepted -contains [string]$LASTEXITCODE) { return $true }
    & $winget install --id $Id --exact --accept-package-agreements --accept-source-agreements --disable-interactivity
    return ($accepted -contains [string]$LASTEXITCODE)
}

function Install-MissingSoftware {
    param([switch] $SkipLibreOffice)
    $node = Get-MachineNode
    $nodeOk = $false
    if ($node) { $nodeOk = (Get-NodeMajor $node) -ge 18 }
    if (-not $nodeOk) {
        Write-Host 'Installazione di Node.js LTS...'
        Install-WingetPackage 'OpenJS.NodeJS.LTS' | Out-Null
        Update-SessionPath
        if (-not (Get-MachineNode)) {
            Write-Host 'Node.js non installato. Scaricalo da https://nodejs.org/it/download e rilancia il pacchetto.'
        }
    }
    else {
        Write-Host 'Node.js è già installato per tutti gli utenti.'
    }

    if (-not (Get-BrowserPath)) {
        Write-Host 'Installazione di Microsoft Edge...'
        Install-WingetPackage 'Microsoft.Edge' | Out-Null
        if (-not (Get-BrowserPath)) {
            Write-Host 'Edge non installato. Scaricalo da https://www.microsoft.com/edge'
        }
    }
    else {
        Write-Host 'Browser per i PDF già presente (Edge o Chrome).'
    }

    if (-not (Get-JavaExe)) {
        Write-Host 'Installazione di Java (Temurin 21)...'
        Install-WingetPackage 'EclipseAdoptium.Temurin.21.JDK' | Out-Null
        Update-SessionPath
        if (-not (Get-JavaExe)) {
            Write-Host 'Java non installato. Scaricalo da https://adoptium.net/ — serve per i file .puml.'
        }
    }
    else {
        Write-Host 'Java è già installato.'
    }

    if ($SkipLibreOffice) {
        Write-Host 'LibreOffice non richiesto in questa installazione.'
        return
    }
    if (-not (Get-LibreOfficePath)) {
        Write-Host 'Installazione di LibreOffice...'
        Install-WingetPackage 'TheDocumentFoundation.LibreOffice' | Out-Null
        if (-not (Get-LibreOfficePath)) {
            Write-Host 'LibreOffice non installato. Scaricalo da https://it.libreoffice.org/download/'
        }
    }
    else {
        Write-Host 'LibreOffice è già installato.'
    }
}

function Install-NpmLibraries {
    $node = Get-MachineNode
    if (-not $node) {
        $command = Get-Command node.exe -ErrorAction SilentlyContinue
        if ($command) { $node = $command.Source }
    }
    if (-not $node) {
        Write-Host 'npm non parte: manca Node.js.'
        return $false
    }
    $npm = Join-Path (Split-Path -Parent $node) 'npm.cmd'
    if (-not (Test-Path -LiteralPath $npm)) {
        Write-Host ('npm.cmd assente accanto a ' + $node)
        return $false
    }
    Push-Location -LiteralPath $PSScriptRoot
    try {
        & $npm install --no-fund --no-audit
        return ($LASTEXITCODE -eq 0)
    }
    finally {
        Pop-Location
    }
}

function Write-Status([string] $Label, [string] $Text, [switch] $Blocker) {
    Write-Host ('[{0}] {1}' -f $Label, $Text)
    if ($Blocker) { $script:reportBlocks++ }
}

function Get-UserPdfProfiles {
    $roots = @(
        (Join-Path $env:USERPROFILE 'Documents\WindowsPowerShell'),
        (Join-Path $env:USERPROFILE 'Documents\PowerShell')
    )
    $hits = @()
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($file in @(Get-ChildItem -LiteralPath $root -Filter '*.ps1' -File -ErrorAction SilentlyContinue)) {
            $text = [System.IO.File]::ReadAllText($file.FullName)
            if ($text -match 'function\s+pdf\b') { $hits += $file.FullName }
        }
    }
    return $hits
}

function Show-Report {
    $script:reportBlocks = 0
    Write-Host ''
    Write-Host 'Software per il comando pdf'

    $missing = @(Get-MissingPackageFiles)
    if ($missing.Count -eq 0) {
        Write-Status 'OK' ('Pacchetto ' + $PSScriptRoot)
    }
    else {
        Write-Status 'MANCA' ('File del pacchetto: ' + ($missing -join ', ')) -Blocker
    }

    $node = Get-MachineNode
    if ($node) {
        $major = Get-NodeMajor $node
        $shown = (& $node -v 2>&1 | Out-String).Trim()
        if ($major -ge 18) { Write-Status 'OK' ('Node.js ' + $shown + ' in Program Files') }
        else { Write-Status 'MANCA' ('Node.js ' + $shown + ' è troppo vecchio: serve la versione 18 o successiva') -Blocker }
    }
    else {
        Write-Status 'MANCA' 'Node.js in Program Files (winget: OpenJS.NodeJS.LTS)' -Blocker
    }

    $browser = Get-BrowserPath
    if ($browser) { Write-Status 'OK' ('Browser ' + $browser) }
    else { Write-Status 'MANCA' 'Microsoft Edge o Google Chrome' -Blocker }

    $office = Get-LibreOfficePath
    if ($office) { Write-Status 'OK' ('LibreOffice ' + $office) }
    else { Write-Status 'AVVISO' 'LibreOffice assente: Word, Excel e PowerPoint non si convertono' }

    $java = Get-JavaExe
    if ($java) { Write-Status 'OK' ('Java ' + $java) }
    else { Write-Status 'AVVISO' 'Java 11 assente: i file .puml non si convertono (winget: EclipseAdoptium.Temurin.21.JDK)' }

    $plantUml = Join-Path $PSScriptRoot 'vendor\plantuml.jar'
    if (Test-Path -LiteralPath $plantUml) { Write-Status 'OK' 'PlantUML per i file .puml' }
    else { Write-Status 'AVVISO' 'PlantUML si scarica al primo .puml, oppure con l''installazione' }

    $libraries = @(
        (Join-Path $PSScriptRoot 'node_modules\pdf-lib'),
        (Join-Path $PSScriptRoot 'node_modules\marked'),
        (Join-Path $PSScriptRoot 'node_modules\@marp-team\marp-cli\marp-cli.js')
    )
    $missingLibrary = $false
    foreach ($library in $libraries) {
        if (-not (Test-Path -LiteralPath $library)) { $missingLibrary = $true }
    }
    if ($missingLibrary) { Write-Status 'AVVISO' 'Librerie Node da installare con npm in questa cartella' }
    else { Write-Status 'OK' 'Librerie Node (marp-cli, marked, pdf-lib)' }

    if ((Test-PdfCommandFile) -and (Test-PdfCommandOnPath)) {
        Write-Status 'OK' ('Comando di sistema ' + (Join-Path (Get-BinDir) 'pdf.cmd'))
    }
    else {
        Write-Status 'AVVISO' 'Il comando pdf non è ancora nel PATH di sistema'
    }

    $profiles = @(Get-UserPdfProfiles)
    if ($profiles.Count -gt 0) {
        Write-Status 'AVVISO' 'Questo utente ha già una funzione pdf nel profilo PowerShell: in PowerShell ha la precedenza. cmd e gli altri utenti usano il comando di sistema.'
    }

    return $script:reportBlocks
}

function Install-PdfPackage {
    param([switch] $SkipLibreOffice, [switch] $Software)
    Assert-RepoLayout
    if ($Software) { Install-MissingSoftware -SkipLibreOffice:$SkipLibreOffice }
    else { Write-Host 'Installazione software saltata: si registra solo il comando.' }
    Update-SessionPath
    Write-Host 'Librerie Node nella cartella delle presentazioni...'
    if (-not (Install-NpmLibraries)) {
        Write-Host 'npm install non riuscito. Al primo uso pdf riprova da solo.'
        $script:exitCode = 1
    }
    Write-Host 'PlantUML per i file .puml...'
    try {
        & (Join-Path $PSScriptRoot 'export-marp-pdf.ps1') -ScaricaPlantUml
    }
    catch {
        Write-Host ('PlantUML non scaricato. Al primo pdf di un .puml si riprova. ' + $_.Exception.Message)
        $script:exitCode = 1
    }
    $cmdPath = Register-PdfCommand
    Write-Host 'Prova del comando: pdf help'
    $proc = Start-Process -FilePath $cmdPath -ArgumentList 'help' -Wait -PassThru -NoNewWindow
    if (-not $proc -or $proc.ExitCode -ne 0) {
        Write-Host 'La prova di pdf help non è riuscita.'
        $script:exitCode = 1
    }
    $blocks = Show-Report
    if ($blocks -gt 0) { $script:exitCode = 1 }
    Write-Host ''
    Write-Host 'I terminali già aperti vanno chiusi e riaperti, così leggono il PATH nuovo.'
    Write-Host 'Poi, nella cartella di una lezione: pdf'
}

function Invoke-Elevated([string[]] $Names) {
    $argList = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath)
    foreach ($name in $Names) { $argList += ('-' + $name) }
    if ($Attesa) { $argList += '-Attesa' }
    $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try {
        Start-Process -FilePath $powershell -Verb RunAs -ArgumentList $argList | Out-Null
    }
    catch {
        Write-Host 'Autorizzazione negata. Operazione annullata.'
        return $false
    }
    Write-Host 'Conferma il controllo account utente. Il risultato compare nella finestra nuova.'
    return $true
}

function Require-Admin([string[]] $Names) {
    if (Test-Admin) { return }
    if (-not (Invoke-Elevated $Names)) { $script:exitCode = 1 }
    exit $script:exitCode
}

function Read-MenuMode {
    Write-Host ''
    Write-Host 'Pacchetto PDF Scalfaro'
    Write-Host '  1  Installa tutto e registra il comando pdf per tutti gli utenti'
    Write-Host '  2  Registra solo il comando pdf'
    Write-Host '  3  Installa senza LibreOffice e registra il comando pdf'
    Write-Host '  4  Verifica i software, senza installare'
    Write-Host '  5  Rimuovi il comando pdf'
    Write-Host '  0  Esci'
    while ($true) {
        $choice = (Read-Host 'Scelta').Trim()
        switch ($choice) {
            '1' { return 'completa' }
            '2' { return 'comando' }
            '3' { return 'senza-lo' }
            '4' { return 'verifica' }
            '5' { return 'disinstalla' }
            '0' { return 'esci' }
            default { Write-Host 'Scelta non valida.' }
        }
    }
}

$exclusive = 0
if ($Disinstalla) { $exclusive++ }
if ($Verifica) { $exclusive++ }
if ($SoloComando) { $exclusive++ }
if ($Completa -or $SenzaLibreOffice) { $exclusive++ }

try {
    if ($exclusive -gt 1) {
        throw 'Indica una sola operazione tra -Completa, -SoloComando, -SenzaLibreOffice, -Verifica e -Disinstalla.'
    }

    $mode = $null
    if ($Disinstalla) { $mode = 'disinstalla' }
    elseif ($Verifica) { $mode = 'verifica' }
    elseif ($SoloComando) { $mode = 'comando' }
    elseif ($SenzaLibreOffice) { $mode = 'senza-lo' }
    elseif ($Completa) { $mode = 'completa' }
    else { $mode = Read-MenuMode }

    switch ($mode) {
        'esci' { }
        'verifica' {
            $blocks = Show-Report
            if ($blocks -gt 0) { $script:exitCode = 1 }
        }
        'disinstalla' {
            Require-Admin @('Disinstalla')
            Unregister-PdfCommand
            Write-Host 'Comando pdf rimosso dal PATH di sistema. Node.js e LibreOffice restano sul PC.'
            Show-Report | Out-Null
        }
        'comando' {
            Require-Admin @('SoloComando')
            Install-PdfPackage
        }
        'senza-lo' {
            Require-Admin @('SenzaLibreOffice')
            Install-PdfPackage -SkipLibreOffice -Software
        }
        'completa' {
            Require-Admin @('Completa')
            Install-PdfPackage -Software
        }
        default { throw ('Operazione sconosciuta: ' + $mode) }
    }
}
catch {
    Write-Host ('Errore: ' + $_.Exception.Message)
    $script:exitCode = 1
}
finally {
    if ($Attesa) {
        Write-Host ''
        Read-Host 'Invio per chiudere'
    }
}

exit $script:exitCode
