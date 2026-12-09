# Crea la llave de subida (upload key) de Sana y Salva para Google Play.
#
# Uso (PowerShell, desde la carpeta del repositorio):
#   powershell -ExecutionPolicy Bypass -File tool\play\crear_llave.ps1
#
# - Guarda la llave FUERA del repositorio, en
#   %USERPROFILE%\Documents\llaves-sana-y-salva\upload-keystore.jks
# - Genera una contraseña larga al azar y escribe android\key.properties
#   (que git ignora).
# - Nunca sobrescribe una llave existente.
#
# Con Play App Signing, Google guarda la llave que firma la app para las
# usuarias. Esta es solo la llave de SUBIDA: si se pierde, se puede pedir un
# reemplazo en la consola de Play. Igual hay que respaldarla (ver
# docs/play_store.md).
$ErrorActionPreference = 'Stop'

$repo = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$carpeta = Join-Path $env:USERPROFILE 'Documents\llaves-sana-y-salva'
$llave = Join-Path $carpeta 'upload-keystore.jks'
$propiedades = Join-Path $repo 'android\key.properties'
$alias = 'upload'

if (Test-Path $llave) {
    Write-Host "Ya existe una llave en $llave. No se crea otra." -ForegroundColor Yellow
    exit 1
}

# keytool viene con el Java de Android Studio.
$keytool = (Get-Command keytool -ErrorAction SilentlyContinue).Source
if (-not $keytool) {
    $candidatos = @(
        "$env:JAVA_HOME\bin\keytool.exe",
        "$env:ProgramFiles\Android\Android Studio\jbr\bin\keytool.exe",
        "$env:LOCALAPPDATA\Programs\Android Studio\jbr\bin\keytool.exe"
    )
    $keytool = $candidatos | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}
if (-not $keytool) { throw 'No se encontró keytool. Revisa "flutter doctor -v" (línea Java binary).' }

# 32 caracteres al azar (letras y números: sin símbolos que rompan el .properties).
$letras = [char[]]'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
$bytes = New-Object byte[] 32
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$clave = -join ($bytes | ForEach-Object { $letras[$_ % $letras.Length] })

New-Item -ItemType Directory -Force -Path $carpeta | Out-Null
& $keytool -genkeypair -v `
    -keystore $llave -storetype PKCS12 `
    -alias $alias -keyalg RSA -keysize 4096 -validity 10000 `
    -storepass $clave -keypass $clave `
    -dname 'CN=Sana y Salva, O=Sana y Salva, C=CL'
if ($LASTEXITCODE -ne 0) { throw 'keytool falló.' }

$rutaGradle = $llave -replace '\\', '/'
@"
storePassword=$clave
keyPassword=$clave
keyAlias=$alias
storeFile=$rutaGradle
"@ | Set-Content -Encoding ASCII $propiedades

# Copia de la contraseña junto a la llave, para el respaldo.
@"
Llave de subida de Sana y Salva (Google Play)
Archivo:    upload-keystore.jks
Alias:      $alias
Contraseña: $clave
Creada:     $(Get-Date -Format 'yyyy-MM-dd HH:mm')

RESPALDA esta carpeta completa en dos lugares (p. ej. un pendrive guardado
en casa y un gestor de contraseñas o una nube con verificación en dos pasos).
No la subas a GitHub ni la mandes por chat.
"@ | Set-Content -Encoding UTF8 (Join-Path $carpeta 'LEEME-contraseña.txt')

# Con Java en espanol, "keytool -list -v" se cae (MissingFormatArgumentException):
# se fuerza el ingles solo para listar las huellas.
$env:JAVA_TOOL_OPTIONS = '-Duser.language=en -Duser.country=US'
& $keytool -list -v -keystore $llave -storepass $clave 2>$null | Select-String 'SHA1:|SHA256:'
Remove-Item Env:JAVA_TOOL_OPTIONS
Write-Host ''
Write-Host "Llave creada en $carpeta" -ForegroundColor Green
Write-Host "android\key.properties escrito (git lo ignora)." -ForegroundColor Green
Write-Host 'AHORA: respalda esa carpeta en dos lugares.' -ForegroundColor Yellow
