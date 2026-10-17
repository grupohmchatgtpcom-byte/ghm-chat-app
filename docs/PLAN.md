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

**Estado: EN PRODUCCIÓN desde el 17 oct 2026** (rama `chat-app-api`, fundida en
`desarrollo-jesus`). El contrato está en `docs/API.md`. Hay dos decisiones de Marcos:
- Quien exige dispositivo vinculado entra con el enlace de «Teléfono», que
  deja a la app como su único teléfono.
- El chat web sigue para iPhone, PC y quien lo prefiera en Android.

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
- Un **endpoint de arranque**: hoy la configuración del chat (perfil,
  permisos, herramientas propias, tiempo real) va escrita dentro de la
  página, sin JSON (`docs/INVENTARIO.md`, «Arranque»).
- **Sin Sanctum**: instalar paquetes de composer en producción es de lo más
  delicado de este servidor. El token se hace a mano, como el de asistencia.
- **Las rutas que no son del chat** (planificación, rutas, avisos, pedidos,
  observaciones) también tienen que aceptar el token. Van en un grupo de
  rutas propio de la app, en su propio archivo (no en `routes/web.php`, el que
  más se pisa entre ramas), que apunta a **los mismos controladores**.
  - Riesgo a revisar: los controladores de Ultimate POS leen
    `session('user.business_id')`. Sin sesión de navegador hay que darles esos
    valores en cada petición.

## Fase 2 — El núcleo (2-3 semanas)

Va en entregas cortas, cada una con su APK para probar en un teléfono:

- **2a — hecha (17 oct 2026, rama `fase-2`)**:
  - Vincular el teléfono.
  - La lista de chats: pestañas, no leídos, menciones y archivados.
  - La conversación: mensajes, fotos, documentos, contactos, fichas con su
    texto, respuestas citadas y reacciones.
  - Enviar texto sin duplicar al reintentar.
  - El sondeo de la web cada 4-8 s.
- **2b**: tiempo real, «escribiendo…» y en línea. Ably por SSE sobre `http`, sin
  el plugin nativo: el token se pide a `tiempo-real` y se cambia en Ably.
- **2c**: responder, reenviar, reaccionar, fijar, borrar y el menú del mensaje.
- **2d**: carpetas, archivar, fijar el chat, búsqueda y Nuevo mensaje.
- **2e**: guardado en el teléfono (abrir al instante) y la cola de envío sin
  conexión.

- Vincular el teléfono; el token en el almacén seguro.
- Lista de chats con carpetas y no leídos; buscar.
- Conversación privada y de grupo: enviar, responder, reenviar, editar,
  borrar y todo lo que el chat web haga con un mensaje.
- Tiempo real con Ably (el timbre del servidor ya existe: `App\Chat\Timbre`).
- Caché local, para abrir al instante, y **cola de envío sin conexión**: los
  vendedores en la calle hoy pierden mensajes.

## Fase 3 — Adjuntos y expresión (~2 semanas)

- Fotos y videos (achicadas antes de subir), el editor de fotos, documentos y
  compartir contacto.
- Emojis como Telegram: el panel, el emoji grande animado y el efecto al tocar.
- Reacciones y menciones (@Nombre y @todos).
- **Las notas de voz NO existen en la web** (adjuntar audio falla en el
  servidor). Si se quieren, son una función nueva en las dos.

## Fase 4 — Avisos y grupos (1-2 semanas)

- Avisos con la app cerrada (Firebase Cloud Messaging). **Grupo HM crea el
  proyecto de Firebase.**
- Nuevo mensaje y Nuevo grupo, miembros, ajustes del grupo, perfil.

## Fase 5 — Fichas y comentarios (2-3 semanas)

- Cada tipo de ficha (pedido, solicitud de pago, presupuesto, cierre de caja,
  observación, avisos de las Reglas de notificación…) con sus botones:
  autorizar, verificar, marcar entregado, recibir, devolver…
- Los hilos de comentarios de cada ficha.
- **API nueva**: los pasos del pedido son hoy modales HTML del sistema
  (autorizar con carta de mora, marcar facturado, apartar, verificar, poner en
  ruta y estatus). Cada uno necesita su endpoint JSON, que llame a la misma
  lógica de `SalesOrderController`, no a una copia.

## Fase 6 — Las herramientas (2-3 meses)

Las 15, una por una. Cada una es una pantalla de Flutter que habla con la
API del sistema. Qué API tiene ya cada una está en `docs/INVENTARIO.md`,
sección P:

- **Ya tienen API** (solo falta el token): solicitud de pago, egreso,
  presupuesto, mi planificación, panel del equipo y planificar rutas.
- **API a medias**: mi ruta (le faltan el POS y el cobro que lleva dentro),
  observación (le faltan las opciones del formulario) y catálogo (le falta el
  listado).
- **API nueva**: cierre de cajas, cobro (CxC2) y asistencia (además del
  reconocimiento facial, que hoy corre en el navegador).
- **El POS** (pedido, pedido POP y venta): el más grande y el más delicado, y
  va **al final**. Las reglas de precio (PD/PM, combos, diferencial,
  descuentos, `pm_qty`) viven repartidas entre `pos.js` y el servidor.
  - En la app **el servidor calcula y la app solo muestra**, como la compra
    por empaque (`App\Compras\LineaCompra`).
  - Una cuenta de precios hecha en la app cobraría distinto que la web sin
    que nada avise.

## Fase 7 — Mi panel y Metas (1-2 semanas)

- Mi panel necesita su API (hoy es una página HTML); los datos ya los arma
  `App\Chat\MiDashboard`.
- Metas ya responde en JSON (`/chat/mi-panel/metas/datos`).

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
- **Los fallos de la web** (silenciar que no silencia, el comprobante siempre
  «protegido», «Ver todos» que no hace nada…; lista en `docs/INVENTARIO.md`):
  arreglarlos en las dos, o no copiarlos a la app.
- **Notas de voz**: no existen en la web. ¿Se hacen como función nueva?
