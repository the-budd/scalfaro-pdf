# Crea pacchetto-pdf.zip accanto a questo script: file minimi per un altro PC.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$files = @(
    'export-marp-pdf.ps1',
    'installa-pdf.ps1',
    'installa-pdf.cmd',
    'prepara-pacchetto.ps1',
    'md-doc-pdf.mjs',
    'fit-pages.mjs',
    'package.json',
    'package-lock.json',
    'theme\scalfaro-marp.css',
    'theme\scalfaro-doc.css'
)

$missing = @()
foreach ($relative in $files) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $relative))) {
        $missing += $relative
    }
}
if ($missing.Count -gt 0) {
    throw ('Mancano: ' + ($missing -join ', '))
}

$zipPath = Join-Path $PSScriptRoot 'pacchetto-pdf.zip'
if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}

$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($relative in $files) {
        $source = Join-Path $PSScriptRoot $relative
        $entry = $relative.Replace('\', '/')
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $source, $entry)
    }
}
finally {
    $zip.Dispose()
}

Write-Host ('Pacchetto scritto: ' + $zipPath)
