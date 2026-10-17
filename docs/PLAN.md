# Plan de la app nativa del chat

Opción B, todo nativo (17 oct 2026). Estimación total: **4 a 6 meses**.

Las fases van en orden porque cada una se apoya en la anterior. Cada fase
termina con un APK que se instala y se prueba en un teléfono de verdad.

## Fase 0 — Repositorio, compilación y firma (1-2 días)

- Repositorio privado en `grupohmchatgtpcom-byte`.
- GitHub Actions: analizar, probar y compilar el APK en cada push.
- La carpeta `android/` generada por la plantilla de Flutter, commiteada.
- La clave de firma definitiva en los secretos de GitHub, con su copia fuera.

## Fase 1 — La API del chat para la app (en el SISTEMA, ~1 semana)

Sin esto la app no puede hacer nada. Se construye en el repositorio del
sistema, no aquí.

- **Token de dispositivo**: el teléfono se vincula una vez con usuario y
  contraseña y recibe un token. Se guarda cifrado en la base (como una
  contraseña), caduca por inactividad y se puede revocar. El patrón ya existe
  en `App\Http\Middleware\TokenAsistencia`.
- **`chat_bootstrap.php` acepta ese token** (`Authorization: Bearer`).
  - Es la única puerta de los endpoints del chat: un archivo, no 38.
  - Con token no pide CSRF ni sesión, y una sesión vencida responde **401 en
    JSON**, no un 302 al login.
  - **No cambia la autenticación de ninguna pantalla fuera del chat.**
- **«Teléfonos vinculados»** en la ficha del usuario: modelo, último uso y
  botón Desvincular.
- Registrar el token de avisos (FCM) de cada teléfono.
- Lo que hoy devuelve HTML para pintar (fichas, herramientas) necesita su
  versión en JSON. La lista exacta sale de `docs/INVENTARIO.md`.

## Fase 2 — El núcleo (2-3 semanas)

- Vincular el teléfono; el token en el almacén seguro.
- Lista de chats con carpetas y no leídos; buscar.
- Conversación privada y de grupo: enviar, responder, reenviar, editar,
  borrar y todo lo que el chat web haga con un mensaje.
- Tiempo real con Ably (el timbre del servidor ya existe: `App\Chat\Timbre`).
- Caché local, para abrir al instante, y **cola de envío sin conexión**: los
  vendedores en la calle hoy pierden mensajes.

## Fase 3 — Adjuntos y expresión (~2 semanas)

- Fotos (achicadas antes de subir), archivos y notas de voz.
- Emojis como Telegram: el panel, el emoji grande animado y el efecto al tocar.
- Menciones: @Nombre y @todos.

## Fase 4 — Avisos y grupos (1-2 semanas)

- Avisos con la app cerrada (Firebase Cloud Messaging). **Grupo HM crea el
  proyecto de Firebase.**
- Nuevo mensaje y Nuevo grupo, miembros, ajustes del grupo, perfil.

## Fase 5 — Fichas y comentarios (2-3 semanas)

- Cada tipo de ficha (pedido, solicitud de pago, presupuesto, cierre de caja,
  observación, avisos de las Reglas de notificación…) con sus botones:
  autorizar, verificar, marcar entregado, recibir, devolver…
- Los hilos de comentarios de cada ficha.

## Fase 6 — Las herramientas (2-3 meses)

Las 16, una por una, empezando por las más usadas. Cada una es una pantalla
de Flutter que habla con la API del sistema: planificación, panel del equipo,
cierre de cajas, mi ruta, planificar rutas, pedido, pedido POP, POS, cobro,
observación, catálogo, solicitud de pago, egreso, presupuesto, asistencia… La
lista exacta y sus endpoints están en `docs/INVENTARIO.md`.

## Fase 7 — Mi panel y Metas (1-2 semanas)

## Fase 8 — Actualizador y descarga (2-3 días)

- La app avisa cuando hay versión nueva y la instala.
- En el chat web, desde un Android, «Descargar la app». El APK va detrás de
  la sesión y **nunca en una carpeta de `public/` con el nombre de una ruta**
  (Apache la tapa con un 403 que no sale en los logs).

## Pendiente de decidir

- **Cuándo se reparte.** Esperar a que esté todo (fase 8) o repartir al
  terminar la fase 5, con las herramientas que falten abriéndose
  provisionalmente como web dentro de la app. Lo segundo da la app a la gente
  meses antes.
- **Cómo no se desajustan web y app.** Con todo nativo, cada cambio del chat se
  hace dos veces. Cuando la app se reparta, el `CLAUDE.md` del sistema tiene
  que decirlo como trampa, igual que las pantallas de gastos que el chat
  copia aparte.
