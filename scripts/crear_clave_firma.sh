#!/usr/bin/env bash
# Crea la clave con la que se firma la app Android y te dice qué guardar en GitHub.
#
# Úsalo UNA sola vez, en tu propio equipo (Linux, macOS o el Codespace). Requiere Java:
#   Debian/Ubuntu:  sudo apt install -y default-jre-headless
#
#   bash scripts/crear_clave_firma.sh                # crea ~/kai-firma/
#   bash scripts/crear_clave_firma.sh /otra/carpeta  # o en otra carpeta
#
# IMPORTANTE: guarda una COPIA de la carpeta que crea (el archivo .jks y la contraseña) en un
# lugar seguro, por ejemplo un gestor de contraseñas. Si pierdes la clave, nunca más podrás
# actualizar la app encima de la que ya tengan instalada tus usuarios. Nunca la subas a git.
set -euo pipefail

DIR="${1:-$HOME/kai-firma}"
KEYSTORE="$DIR/kai-release.jks"
ALIAS="kai"

command -v keytool >/dev/null 2>&1 || { echo "Falta Java (keytool). Instálalo con: sudo apt install -y default-jre-headless"; exit 1; }

if [ -e "$KEYSTORE" ]; then
  echo "Ya existe $KEYSTORE y no la voy a sobrescribir: cambiaría la firma de la app."
  echo "Si de verdad quieres otra, indica otra carpeta: bash $0 /otra/carpeta"
  exit 1
fi

umask 077
mkdir -p "$DIR"

# Contraseña aleatoria solo con letras y números (sin caracteres que rompan el archivo key.properties).
if command -v openssl >/dev/null 2>&1; then
  PASS="$(openssl rand -hex 20)"
else
  PASS="$(head -c 20 /dev/urandom | od -An -tx1 | tr -d ' \n')"
fi

# PKCS12 usa la misma contraseña para el almacén y la clave. RSA 4096, válida unos 27 años.
keytool -genkeypair -storetype PKCS12 -keystore "$KEYSTORE" -alias "$ALIAS" \
  -keyalg RSA -keysize 4096 -validity 10000 \
  -storepass "$PASS" -keypass "$PASS" \
  -dname "CN=Vantablack Hub, O=Kai Assistant" 2>/dev/null

# El archivo en base64, en una sola línea, que es lo que espera GitHub Actions.
base64 < "$KEYSTORE" | tr -d '\n' > "$DIR/ANDROID_KEYSTORE_BASE64.txt"

FINGERPRINT="$(keytool -list -v -keystore "$KEYSTORE" -storepass "$PASS" 2>/dev/null | sed -n 's/^[[:space:]]*SHA256:[[:space:]]*//p' | head -n1)"

cat > "$DIR/SECRETOS.txt" <<TXT
Secretos de GitHub para firmar la app (Settings > Secrets and variables > Actions > New repository secret)

  Nombre                       Valor
  ---------------------------  ------------------------------------------------------------
  ANDROID_KEYSTORE_BASE64      todo el contenido del archivo ANDROID_KEYSTORE_BASE64.txt
  ANDROID_KEYSTORE_PASSWORD    $PASS
  ANDROID_KEY_ALIAS            $ALIAS

(ANDROID_KEY_PASSWORD no hace falta: esta clave usa la misma contraseña.)

Huella SHA-256 de la clave (en cada compilación, GitHub imprime la del APK; deben ser iguales):
  $FINGERPRINT
TXT

echo
echo "Listo. Se creó la carpeta: $DIR"
echo "  kai-release.jks              la clave (¡respáldala!)"
echo "  SECRETOS.txt                 lo que debes guardar en GitHub (contiene la contraseña)"
echo "  ANDROID_KEYSTORE_BASE64.txt  el valor del primer secreto"
echo
echo "Huella SHA-256: $FINGERPRINT"
echo
echo "Siguiente paso: en GitHub abre  Settings > Secrets and variables > Actions  y crea los 3 secretos"
echo "de SECRETOS.txt. Para el primero, copia el contenido de ANDROID_KEYSTORE_BASE64.txt:"
echo "  - Linux con escritorio:  xclip -selection clipboard < $DIR/ANDROID_KEYSTORE_BASE64.txt"
echo "  - o ábrelo y copia todo el texto."
