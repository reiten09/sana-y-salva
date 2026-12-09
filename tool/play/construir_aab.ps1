# Compila el .aab firmado para Google Play (sabor "play").
#
# Uso (PowerShell, desde la carpeta del repositorio):
#   powershell -ExecutionPolicy Bypass -File tool\play\construir_aab.ps1
#   powershell -ExecutionPolicy Bypass -File tool\play\construir_aab.ps1 -Version 1.0.1
#
# - Sube solo el número de compilación (versionCode) en pubspec.yaml: Play
#   rechaza un .aab con un versionCode que ya usaste.
# - Con -Version cambia también el nombre visible (versionName).
# - Ofusca el código Dart y guarda los símbolos en build\simbolos\<código>
#   (sirven para leer errores de esa versión; no se suben a git).
# - Deja una copia en %USERPROFILE%\Documents\SanaySalva-play\
param([string]$Version)
$ErrorActionPreference = 'Stop'
$repo = Resolve-Path (Join-Path $PSScriptRoot '..\..')
Set-Location $repo

if (-not (Test-Path 'android\key.properties')) {
    throw 'Falta android\key.properties. Corre primero tool\play\crear_llave.ps1.'
}

$pubspec = Get-Content pubspec.yaml -Raw -Encoding UTF8
if ($pubspec -notmatch '(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$') {
    throw 'No se encontró "version: X.Y.Z+N" en pubspec.yaml.'
}
$nombre = if ($Version) { $Version } else { $Matches[1] }
$codigo = [int]$Matches[2] + 1
$pubspec = $pubspec -replace '(?m)^version:.*$', "version: $nombre+$codigo"
# UTF-8 sin BOM (Set-Content -Encoding UTF8 de PowerShell 5.1 agrega BOM).
[System.IO.File]::WriteAllText((Join-Path $repo 'pubspec.yaml'), $pubspec,
    (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Versión $nombre (código $codigo)" -ForegroundColor Cyan

flutter build appbundle --release --flavor play `
    --obfuscate --split-debug-info="build\simbolos\$codigo"
if ($LASTEXITCODE -ne 0) { throw 'La compilación falló.' }

$aab = 'build\app\outputs\bundle\playRelease\app-play-release.aab'
$destino = Join-Path $env:USERPROFILE 'Documents\SanaySalva-play'
New-Item -ItemType Directory -Force -Path $destino | Out-Null
$final = Join-Path $destino "SanaySalva-$nombre-$codigo.aab"
Copy-Item $aab $final -Force

# Comprueba que lo firmó la llave de subida y no la de depuración.
$jarsigner = (Get-Command jarsigner -ErrorAction SilentlyContinue).Source
if (-not $jarsigner) {
    $jarsigner = @("$env:JAVA_HOME\bin\jarsigner.exe",
        "$env:ProgramFiles\Android\Android Studio\jbr\bin\jarsigner.exe") |
        Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}
if ($jarsigner) {
    $firma = & $jarsigner -verify -verbose -certs $final 2>$null |
        Select-String 'CN=' | Select-Object -First 1
    Write-Host "Firmado por: $firma"
    if ("$firma" -match 'Android Debug') {
        throw 'Quedó firmado con la llave de DEPURACIÓN. Revisa android\key.properties.'
    }
}

Write-Host ''
Write-Host "Listo: $final" -ForegroundColor Green
Write-Host 'Recuerda hacer commit del cambio de versión en pubspec.yaml.'
