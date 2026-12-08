<#
.SYNOPSIS
  Crea la clave con la que se firma la app Android y te dice qué guardar en GitHub (Windows).

.DESCRIPTION
  Úsalo UNA sola vez, en tu propio equipo. Necesita Java (el programa "keytool"). Lo busca solo en
  el PATH, en JAVA_HOME, en Android Studio y en las carpetas habituales de Java. Si no tienes Java:
      winget install EclipseAdoptium.Temurin.17.JDK
  (después cierra y vuelve a abrir PowerShell).

  Ejecútalo así (el primer parámetro evita el bloqueo de scripts de Windows):
      powershell -ExecutionPolicy Bypass -File scripts\crear_clave_firma.ps1
      powershell -ExecutionPolicy Bypass -File scripts\crear_clave_firma.ps1 -Carpeta D:\mi-firma

  IMPORTANTE: guarda una COPIA de la carpeta que crea (el archivo .jks y la contraseña) en un lugar
  seguro, por ejemplo un gestor de contraseñas. Si pierdes la clave, nunca más podrás actualizar la
  app encima de la que ya tengan instalada tus usuarios. Nunca la subas a git.
#>
param(
    [string]$Carpeta = (Join-Path $HOME 'kai-firma')
)

# keytool escribe avisos en stderr aunque todo salga bien: el éxito se comprueba con $LASTEXITCODE.
$ErrorActionPreference = 'Continue'

function Fallar([string]$mensaje) {
    Write-Host ''
    Write-Host $mensaje -ForegroundColor Red
    exit 1
}

function Buscar-Keytool {
    $enPath = Get-Command keytool -ErrorAction SilentlyContinue
    if ($enPath) { return $enPath.Source }
    if ($env:JAVA_HOME) {
        $deJavaHome = Join-Path $env:JAVA_HOME 'bin\keytool.exe'
        if (Test-Path $deJavaHome) { return $deJavaHome }
    }
    foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA)) {
        if (-not $base) { continue }
        $hallado = Get-ChildItem -ErrorAction SilentlyContinue -Path @(
            (Join-Path $base 'Android\Android Studio\jbr\bin\keytool.exe'),
            (Join-Path $base 'Android\Android Studio\jre\bin\keytool.exe'),
            (Join-Path $base 'Java\*\bin\keytool.exe'),
            (Join-Path $base 'Eclipse Adoptium\*\bin\keytool.exe'),
            (Join-Path $base 'Microsoft\jdk-*\bin\keytool.exe'),
            (Join-Path $base 'Programs\Eclipse Adoptium\*\bin\keytool.exe')
        ) | Select-Object -First 1
        if ($hallado) { return $hallado.FullName }
    }
    return $null
}

$keytool = Buscar-Keytool
if (-not $keytool) {
    Fallar @'
No encontré Java (keytool). Instálalo con:
    winget install EclipseAdoptium.Temurin.17.JDK
y vuelve a abrir PowerShell. (Si tienes Android Studio, también sirve: ábrelo una vez y reintenta.)
'@
}

$almacen = Join-Path $Carpeta 'kai-release.jks'
$alias = 'kai'

if (Test-Path $almacen) {
    Fallar @"
Ya existe $almacen y no la voy a sobrescribir: cambiaría la firma de la app.
Si de verdad quieres otra, indica otra carpeta:  -Carpeta D:\otra-carpeta
"@
}

New-Item -ItemType Directory -Force -Path $Carpeta | Out-Null
# Que solo tu usuario pueda leer la carpeta (si no se puede, no es grave).
try { & icacls $Carpeta /inheritance:r /grant:r "$($env:USERNAME):(OI)(CI)F" 2>&1 | Out-Null } catch { }

# Contraseña aleatoria segura, solo con letras y números (sin caracteres que rompan key.properties).
$bytes = New-Object byte[] 20
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($bytes)
$rng.Dispose()
$clave = -join ($bytes | ForEach-Object { $_.ToString('x2') })

# PKCS12 usa la misma contraseña para el almacén y la clave. RSA 4096, válida unos 27 años.
$salida = & $keytool -genkeypair -storetype PKCS12 -keystore $almacen -alias $alias `
    -keyalg RSA -keysize 4096 -validity 10000 `
    -storepass $clave -keypass $clave `
    -dname 'CN=Vantablack Hub, O=Kai Assistant' 2>&1
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $almacen)) {
    Fallar ("keytool no pudo crear la clave:`n" + ($salida | Out-String))
}

# El archivo en base64, en una sola línea, que es lo que espera GitHub Actions.
$sinBom = New-Object System.Text.UTF8Encoding($false)
$base64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($almacen))
[System.IO.File]::WriteAllText((Join-Path $Carpeta 'ANDROID_KEYSTORE_BASE64.txt'), $base64, $sinBom)

$listado = & $keytool -list -v -keystore $almacen -storepass $clave 2>&1 | Out-String
$huella = ''
if ($listado -match 'SHA-?256:\s*([0-9A-Fa-f:]{95})') { $huella = $Matches[1].ToUpper() }
if (-not $huella) { Fallar "No pude leer la huella de la clave creada:`n$listado" }

$secretos = @"
Secretos de GitHub para firmar la app (Settings > Secrets and variables > Actions > New repository secret)

  Nombre                       Valor
  ---------------------------  ------------------------------------------------------------
  ANDROID_KEYSTORE_BASE64      todo el contenido del archivo ANDROID_KEYSTORE_BASE64.txt
  ANDROID_KEYSTORE_PASSWORD    $clave
  ANDROID_KEY_ALIAS            $alias

(ANDROID_KEY_PASSWORD no hace falta: esta clave usa la misma contraseña.)

Huella SHA-256 de la clave (en cada compilación, GitHub imprime la del APK; deben ser iguales):
  $huella
"@
[System.IO.File]::WriteAllText((Join-Path $Carpeta 'SECRETOS.txt'), $secretos, $sinBom)

Write-Host ''
Write-Host "Listo. Se creó la carpeta: $Carpeta" -ForegroundColor Green
Write-Host '  kai-release.jks              la clave (¡respáldala!)'
Write-Host '  SECRETOS.txt                 lo que debes guardar en GitHub (contiene la contraseña)'
Write-Host '  ANDROID_KEYSTORE_BASE64.txt  el valor del primer secreto'
Write-Host ''
Write-Host "Huella SHA-256: $huella"
Write-Host ''
Write-Host 'Siguiente paso: en GitHub abre  Settings > Secrets and variables > Actions  y crea los 3 secretos'
Write-Host 'de SECRETOS.txt. Para el primero, copia el contenido de ANDROID_KEYSTORE_BASE64.txt:'
Write-Host "  Get-Content -Raw '$Carpeta\ANDROID_KEYSTORE_BASE64.txt' | Set-Clipboard"
