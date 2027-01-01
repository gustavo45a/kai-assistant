
# vantablackhub objetivo 
El objetivo de Vantablack Hub (de Zynoox) es hacer llegar la intelignecia artificial a todos los lugares del mundo sin importar que no tenga acceso a internet o no tengas un buen equipo para usar otras plataformas similares , kai las podra ejecutar. 

## Firma de la app Android

Android solo actualiza una app encima de la instalada si ambas están firmadas **con la misma clave**. Sin una clave propia, cada compilación de GitHub usa una clave temporal distinta y los usuarios tendrían que desinstalar la app (y perder sus chats y modelos) en cada versión. Por eso las versiones oficiales se firman siempre con una clave propia:

1. **Crea la clave, una sola vez y en tu propio equipo.**

   **Windows** (PowerShell). Si no tienes Java, instálalo primero y reabre PowerShell: `winget install EclipseAdoptium.Temurin.17.JDK` (si tienes Android Studio, el script usa el Java que trae).
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\crear_clave_firma.ps1
   ```
   Si no tienes el repositorio clonado, descarga solo el script desde
   <https://raw.githubusercontent.com/gustavo45a/kai-assistant/main/scripts/crear_clave_firma.ps1> (clic derecho, *Guardar como*) y ejecútalo igual.

   **Linux, macOS o Codespace** (necesita Java: `sudo apt install -y default-jre-headless`):
   ```bash
   bash scripts/crear_clave_firma.sh
   ```

   Ambos crean `kai-firma` en tu carpeta de usuario con la clave, una contraseña aleatoria y el texto que debes guardar en GitHub.
2. **Respalda esa carpeta** en un lugar seguro (por ejemplo, un gestor de contraseñas). Si pierdes la clave, nunca más podrás actualizar la app encima de la ya instalada. Nunca la subas a git.
3. **Guarda 3 secretos** en GitHub, en *Settings → Secrets and variables → Actions → New repository secret*:

   | Secreto | Valor |
   |---|---|
   | `ANDROID_KEYSTORE_BASE64` | el contenido de `ANDROID_KEYSTORE_BASE64.txt` |
   | `ANDROID_KEYSTORE_PASSWORD` | la contraseña que aparece en `SECRETOS.txt` |
   | `ANDROID_KEY_ALIAS` | `kai` |

4. A partir de la siguiente compilación, GitHub firma los APK con tu clave e imprime su **huella SHA-256** (también en el resumen de la ejecución). Debe ser igual a la que mostró el script y **no debe cambiar nunca** entre versiones.

Si faltan los secretos, la compilación de `main` **no publica la release** y te explica qué falta. En otras ramas solo avisa y firma con una clave temporal.

> Quien ya tenga instalada una versión firmada con otra clave (por ejemplo, las de prueba) debe desinstalarla una vez; después las actualizaciones se instalan encima sin problemas.
