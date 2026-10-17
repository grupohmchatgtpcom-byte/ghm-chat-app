# GHM Chat — app nativa (Android)

El chat interno de Grupo HM Venezuela reescrito en **Flutter**, solo para Android.
Los iPhone siguen usando el chat web instalado como PWA.

## Decisiones (17 oct 2026)

- **Todo nativo** (opción B). La app tiene todo lo que tiene el chat web
  (`/chat`), y nada se abre como página web: la lista, las conversaciones, las
  fichas, las 16 herramientas, Mi panel y Metas se reescriben en Flutter.
  - El costo de esa decisión: **cada cambio futuro del chat se hace dos veces**,
    en la web y en la app. La lista de control está en `docs/INVENTARIO.md`.
- **Repositorio propio**, privado, en la cuenta `grupohmchatgtpcom-byte`.
  - Vive en la carpeta `android_app/` del sistema, pero está excluido del
    repositorio del sistema (`.git/info/exclude`) y de `_up.py`.
  - Así un despliegue del sistema nunca sube este código al servidor.
- **Se compila en la nube** (GitHub Actions, `.github/workflows/apk.yml`). En
  la PC de trabajo no hay Flutter, Java ni el kit de Android.
- **Se reparte el APK desde el sistema**, sin Play Store.
- El servidor es el mismo: la app habla con `sistema.grupohmvenezuela.com`.
  - La API que le hace falta (vincular el teléfono con un token, sin la
    sesión ni el CSRF de la web) se construye en el sistema, en la fase 1 de
    `docs/PLAN.md`.

## Compilar

Cada push a `main` compila. El APK queda como artefacto `ghm-chat-apk` de la
ejecución, en la pestaña **Actions** del repositorio. Se descarga, se pasa al
teléfono y se instala.

Antes del APK corren `flutter analyze` y `flutter test`: si fallan, no hay APK.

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
- Hasta que exista la clave definitiva, el APK sale firmado con la clave de
  depuración. Sirve para probar, no para repartir. La ejecución lo avisa.
- Los secretos los pone el **dueño del repositorio** (los colaboradores no
  pueden): Settings › Secrets and variables › Actions.
  - `FIRMA_P12_BASE64`: el archivo `.p12` en base64.
  - `FIRMA_CLAVE`: su contraseña. Solo letras y números: el archivo de
    propiedades de Gradle lee la barra invertida como escape.
  - `FIRMA_ALIAS`: el alias de la clave dentro del archivo.

## Identidad de la app

- Nombre visible: **GHM Chat**. Color: `#00286A`, el de la PWA.
- Paquete: `com.grupohmvenezuela.chat_ghm`. **No se puede cambiar** después de
  repartir el primer APK: Android lo trataría como otra app.
