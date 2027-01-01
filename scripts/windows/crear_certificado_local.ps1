# Crea un certificado de firma de código AUTOFIRMADO para Zynoox (Vantablack Hub) y lo instala como de confianza en
# ESTE PC. Sirve para que el programa firmado no aparezca como "editor desconocido" en tu equipo.
# No sirve para otras personas: solo un certificado de una entidad reconocida (o Microsoft Store) quita la
# advertencia para todo el mundo. Ejecuta en PowerShell como administrador.
#
# Uso:   .\crear_certificado_local.ps1 -Nombre "Gustavo (Vantablack Hub)"
# Salida: vantablack_firma.pfx (privado: NO lo subas) y vantablack_firma.cer (público)
#         y el texto en Base64 para el secreto de GitHub WINDOWS_PFX_BASE64.
param(
  [string]$Nombre = "Zynoox",
  [string]$Clave = $(Read-Host "Elige una contraseña para el archivo .pfx" -AsSecureString | ForEach-Object { [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($_)) })
)
$cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject "CN=$Nombre, O=Zynoox" -CertStoreLocation Cert:\CurrentUser\My `
  -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 -NotAfter (Get-Date).AddYears(5)
$sec = ConvertTo-SecureString -String $Clave -Force -AsPlainText
Export-PfxCertificate -Cert $cert -FilePath vantablack_firma.pfx -Password $sec | Out-Null
Export-Certificate -Cert $cert -FilePath vantablack_firma.cer | Out-Null
# Confiar en el certificado en este PC (editores de confianza y raíz).
Import-Certificate -FilePath vantablack_firma.cer -CertStoreLocation Cert:\LocalMachine\TrustedPublisher | Out-Null
Import-Certificate -FilePath vantablack_firma.cer -CertStoreLocation Cert:\LocalMachine\Root | Out-Null
[Convert]::ToBase64String([IO.File]::ReadAllBytes("vantablack_firma.pfx")) | Set-Content vantablack_firma_base64.txt
Write-Host "Listo. Secretos de GitHub (Settings > Secrets > Actions):"
Write-Host "  WINDOWS_PFX_BASE64   = contenido de vantablack_firma_base64.txt"
Write-Host "  WINDOWS_PFX_PASSWORD = la contraseña que elegiste"
Write-Host "Guarda vantablack_firma.pfx en un lugar seguro (copia de seguridad) y NO lo subas a GitHub."
