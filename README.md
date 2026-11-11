# GHM Chat — app nativa (Android)

El chat interno de Grupo HM Venezuela reescrito en **Flutter**, solo para Android.
Los iPhone siguen usando el chat web instalado como PWA.

## Decisiones (17 oct 2026)

- **Todo nativo** (opción B). La app tiene todo lo que tiene el chat web
  (`/chat`), y nada se abre como página web: la lista, las conversaciones, las
  fichas, las 15 herramientas, Mi panel y Metas se reescriben en Flutter.
  - El costo de esa decisión: **cada cambio futuro del chat se hace dos veces**,
    en la web y en la app. La lista de control está en `docs/INVENTARIO.md`.
- **Repositorio propio**, privado, en la cuenta `grupohmchatgtpcom-byte`.
  - Vive en la carpeta `android_app/` del sistema, pero está excluido del
    repositorio del sistema (`.git/info/exclude`) y de `_up.py`.
  - Así un despliegue del sistema nunca sube este código al servidor.
- **Se compila en la nube** (GitHub Actions, `.github/workflows/apk.yml`). En
  la PC de trabajo no hay Java ni el kit de Android.
  - Desde el 11 nov 2026 sí hay Flutter 3.35.7, en `F:\herramientas\flutter`, para
    no esperar al CI en el análisis y las pruebas: `python tools/probar.py`
    (ver «Probar en la PC», abajo).
- **Se reparte el APK desde el sistema**, sin Play Store.
- El servidor es el mismo: la app habla con `sistema.grupohmvenezuela.com`.
  - La API que le hace falta (vincular el teléfono con un token, sin la
    sesión ni el CSRF de la web) se construye en el sistema, en la fase 1 de
    `docs/PLAN.md`.

## Compilar

Cada push a `main` (o lanzarlo a mano, «Run workflow») compila. El APK queda
como artefacto `ghm-chat-apk` de la ejecución, en la pestaña **Actions** del
repositorio. Para repartirlo no hace falta bajarlo: se publica con
`tools/publicar.py` (abajo) y los teléfonos se actualizan solos.

Antes del APK corren `flutter analyze` y `flutter test`: si fallan, no hay APK.

### Probar en la PC

`python tools/probar.py` hace lo mismo que el trabajo `revisar` del CI: `pub get`,
`flutter analyze --no-fatal-infos` y `flutter test`.

- **Solo unas pruebas**: `python tools/probar.py test/codigos_barras_test.dart`.
  Con `--sin-analisis` se salta el análisis, y con `--solo-analisis`, las pruebas.
- **Dónde vive**: Flutter 3.35.7 en `F:\herramientas\flutter` (en el PATH del
  usuario) y la caché de paquetes en `F:\herramientas\pub-cache` (`PUB_CACHE`).
  C: tiene poco espacio.
- **Si el CI sube de versión** (`flutter-version` en `apk.yml`), aquí se cambia
  igual.

La carpeta `android/` la genera la primera ejecución con la plantilla de
Flutter y la deja como artefacto `plataforma-android`, para commitearla. Desde
entonces se edita a mano: firma, permisos y Firebase.

## La clave de firma

Android solo instala una actualización si viene firmada con **la misma clave**
que la versión instalada. **Si la clave se pierde, ningún teléfono puede
actualizar**: todos tienen que desinstalar y reinstalar como una app nueva.

- **Nunca va al repositorio** (`.gitignore` la excluye). Vive en los secretos
  de GitHub del repositorio.
- **Grupo HM guarda una copia fuera de GitHub**, con su contraseña, en un sitio
  seguro.
- **La definitiva existe desde el 23 oct 2026** (alias `ghmchat`, PKCS12): está
  en los tres secretos de abajo y su copia, con la contraseña y la huella, en
  `Documentos › GHM Chat - clave de firma` del puesto de Informática. Esa
  carpeta hay que guardarla también en otro sitio. Sin los secretos, el APK
  sale con la clave de depuración (sirve para probar, no para repartir), la
  ejecución lo avisa y `tools/publicar.py` se niega a publicarlo.
- Los secretos los pone el **dueño del repositorio** (los colaboradores no
  pueden): Settings › Secrets and variables › Actions.
  - `FIRMA_P12_BASE64`: el archivo `.p12` en base64.
  - `FIRMA_CLAVE`: su contraseña. Solo letras y números: el archivo de
    propiedades de Gradle lee la barra invertida como escape.
  - `FIRMA_ALIAS`: el alias de la clave dentro del archivo.

## Publicar una versión (la app se actualiza sola)

Los teléfonos preguntan al abrir la app (y al volver a ella, como mucho cada
media hora) qué versión se reparte (`GET version`). Si hay una más nueva sale
su tarjeta: lo que trae, «Actualizar ahora» con la barra de la descarga, y el
instalador de Android. «Más tarde» la deja 3 horas; con `--obligatoria` no se
puede cerrar. La primera vez que se abre la versión nueva sale «Esto es lo
nuevo».

1. Subir la versión **en los dos sitios**: `version:` del `pubspec.yaml`
   (`0.8.0+10`: la compilación, tras el «+», siempre crece) y `versionApp` /
   `buildApp` de `lib/config.dart`.
2. Escribir lo nuevo en `assets/novedades.json`: una entrada con esa versión y
   esa compilación, y cada novedad con su `emoji`, `titulo` y `texto`, en el
   idioma de quien la usa. De ahí salen las dos tarjetas.
3. Commit y push.
4. `python tools/publicar.py` dice qué publicaría (lanza la compilación del APK
   de ese commit si no la hay y comprueba que salió con la clave definitiva).
   `python tools/publicar.py --aplicar` la publica: es escribir en producción,
   con el OK de quien manda. Usa UNA conexión SSH.

**La primera instalación** de un teléfono: en su navegador, con la sesión del
sistema abierta, `https://sistema.grupohmvenezuela.com/chat/app/descargar`
(baja la versión publicada). Android pedirá permitir instalar desde el
navegador. Desde ahí, se actualiza sola.

## Identidad de la app

- Nombre visible: **GHM Chat**. Color: `#00286A`, el de la PWA.
- Paquete: `com.grupohmvenezuela.chat_ghm`. **No se puede cambiar** después de
  repartir el primer APK: Android lo trataría como otra app.
