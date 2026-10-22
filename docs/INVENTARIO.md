# Inventario del chat web (PWA): la lista de control de «todo nativo»

Lo que hace el chat web el 17 oct 2026, leído de la rama `desarrollo-jesus`
(commit `4b80a6b5`). La app nativa está terminada cuando cada línea de aquí
tiene su equivalente, o una decisión escrita de no hacerlo.

> **Del 17 al 22 oct la web cambió**: lo nuevo y qué líneas de aquí quedaron
> viejas (el audio y la «Info. del mensaje», el cobro de la 177, Apartar y
> Entregar con foto, la visita, las fichas nuevas, Mi panel y Metas) está en
> `docs/CAMBIOS_WEB.md`, «Lo que este archivo deja viejo en los otros».

**Cómo leer las líneas**:
- `A:x` es `/chat/ajax/x`, que despacha `ChatController@ajax` a
  `public/chat-module/ajax_x.php` y pide `chat.view` (el Admin pasa siempre).
- [J] devuelve JSON, [H] devuelve HTML y [B] devuelve el archivo.
- Hoy todo POST exige CSRF; con el token de la app (fase 1) deja de hacer falta.

Archivos de origen en el sistema:
- `resources/views/chat/index.blade.php`: HTML en las líneas 495–1702, CSS en 1704–8069 y JS en 8071–23559.
- `dashboard.blade.php` y `metas.blade.php`.
- `public/chat-sw.js` y `public/chat-offline.js`.
- `ChatController` y `SesionDelChat`.
- Las rutas del chat, en `routes/web.php` 1694–1717.

## Arranque

- `GET /chat` [H] (`chat.view`, sin caché); con `?pwa=1` pone la cookie
  `ghm_chat_pwa` y enseña la pantalla de inicio.
- **La configuración va escrita dentro de la página, sin endpoint JSON**: id
  y nombre, `MiPerfil`, herramientas propias, `NM_PUEDE`, `puedeAdmin`, la
  clave VAPID y `TIEMPO_REAL`. La app necesita un **endpoint de arranque**
  (fase 1).

## A. Lista de chats (1–12)

1. Lista: avatar con iniciales y color, título, hora relativa, vista previa («Tú:» o el autor; 📷📄🎬📋⚙️), no leídos, «@» de mención, 📌, punto verde en las privadas y «escribiendo…». `A:conversaciones` [J] y `A:poll` [J].
2. Orden: las fijadas primero, después por el último mensaje.
3. Pestañas Todas / No leídas / Grupos / Privados / ⭐. Local.
4. Botón de filtro Todas ↔ No leídas. Local.
5. Buscar por título, subtítulo o último texto. Local.
6. Fila «Chats archivados» arriba, con nombres y número sin leer, que abre la vista Archivados. Local.
7. «••» › Fijar o desfijar: `A:preferencias` accion=favorito.
8. «••» › Carpetas…: `A:carpetas`.
9. «••» › Archivar o desarchivar: `A:preferencias` accion=archivado.
10. «••» › Eliminar: en una privada la quita de mi lista; en un grupo lo borra para todos (`puedeAdmin`: `chat.delete_messages`, `chat.manage_group` o Admin; el servidor también deja al creador). `A:preferencias` accion=eliminar.
11. Chat propio «Tú · Notas personales»: `A:buscar_contactos` iniciar_con=yo.
12. Fuera de la lista: «(N) Chat Interno - SIGEH» en el título, punto en la pestaña y número en el menú del sistema, con `total_no_leidos` de `A:poll`.

## B. Carpetas (13–22) — todo por `A:carpetas` [J]

13. Crear: nombre de hasta 40, 12 emojis, máximo 10 carpetas (accion=crear).
14. Filas arriba de «Todas», con dos nombres +N, suma azul de no leídos, «@» y hora. Sus chats ya no salen sueltos.
15. Entrar: cabecera «← nombre ⋮» y lista filtrada.
16. Menú de la carpeta (pulsación larga o ⋮): renombrar, cambiar emoji, subir, bajar, eliminar.
17. Modo selección: pulsación larga de 480 ms con vibración, contador y ✕.
18. Selección › Añadir a carpeta: hoja con ✓ o – y «Crear y añadir».
19. Selección › Quitar de la carpeta (solo dentro de una).
20. Selección › Fijar los marcados (`A:preferencias` favorito, uno por uno).
21. Selección › Archivar los marcados.
22. Con chats seleccionados, tocar una carpeta los mete en ella.

## C. Conversación (23–37)

23. Abrir: pinta al instante lo guardado (memoria o IndexedDB), marca leído y pide `A:mensajes` [J]: 40 mensajes, o hasta 100 si hay no leídos.
24. Banda «N mensajes no leídos»: el chat abre anclado ahí y la banda se suelta al tocar, escribir o llegar al final.
25. Separadores de día (Hoy, Ayer, «2 de octubre») y fecha flotante al desplazarse.
26. Botón «ir al final» con el número de mensajes ajenos sin ver.
27. Cargar anteriores de 50 en 50: `A:mensajes?cursor=`.
28. Cabecera: avatar, título y, debajo, «En línea» o «Desconectado», «Grupo · N en línea» o «X está escribiendo…». Viene de `presencia` en `A:poll`.
29. Botones 🔍 buscar y ⓘ información. **El 🔔 es un stub (alert).**
30. Menú ⋮: Fijar, Archivar y Eliminar. **Silenciar es un stub**, aunque el servidor ya lo soporta.
31. Banner del mensaje fijado: rota entre varios, «Ver lista», ✕ desfijar.
32. Lista de fijados: Ver, desfijar y «Desfijar todos». `A:fijar_mensaje` [J].
33. ✓ enviado y ✓✓ leído por otro miembro, en vivo (`max_leido_id`).
34. Marcar leído al abrir, al llegar mensajes con la pantalla visible y al volver: `A:leidos` [J]. Si cambia, push «sync» a los otros dispositivos.
35. Pitido al llegar un mensaje ajeno.
36. «Escribiendo…»: se emite como mucho cada 3 s con `A:escribiendo` y se recibe por el evento Ably `escribiendo` (nunca en «Tú»).
37. Precarga en segundo plano de 8 chats (con no leídos y recientes).

## D. Mensajes y sus acciones (38–57)

38. Mini-markdown: **negrita**, `código`, > cita. «pedido `folio`» es tocable (ver 57).
39. 1-3 emojis solos salen grandes; uno solo se anima con Lottie (Noto), con efecto a pantalla completa (corazones, confeti, risa, fuego, lluvia) y vibración.
40. En privado, tocar el emoji grande lo reproduce en el otro si tiene el chat abierto: `A:efecto` [J] y evento Ably `efecto`. Si no, aviso «Si X tuviera el chat abierto…».
41. Nombre del remitente con color por persona en grupos; «🤖 Sistema ERP» si es de sistema o no tiene autor.
42. «↗️ Reenviado» y cita del mensaje respondido; tocar la cita lleva a él.
43. Borrado: «🚫 Este mensaje fue eliminado».
44. Estados de envío: provisional, «⚠️ No se envió · toca para reintentar», «🕒 Sin conexión · se enviará solo», «⛔ motivo · toca para recuperar el texto».
45. Enviar: `A:enviar` [J] con `cliente_uuid` (no se duplica) y 3 reintentos; sin red va a la cola.
46. Responder desde el menú o deslizando a la derecha: `A:enviar` con `responde_a`.
47. Reenviar desde el menú o deslizando a la izquierda: varios destinos, buscador y vista previa. `A:reenviar_mensaje` [J] copia también el adjunto y la ficha.
48. Menú del mensaje (pulsación larga), con la barra de reacciones encima.
49. «Info. del mensaje»: **solo un alert**.
50. «Mensaje privado a X» (en grupos, mensajes de otros): `A:buscar_contactos` iniciar_con; exige `chat.create_private`.
51. Descargar adjunto: `/chat/archivo/{id}` [B].
52. Fijar o desfijar, lo puede hacer cualquier miembro: `A:fijar_mensaje`.
53. **Destacar es solo local** y se pierde al recargar.
54. Copiar texto.
55. Eliminar para todos, con confirmación y solo `puedeAdmin`: `A:eliminar_mensaje` [J].
56. Ir a un mensaje y resaltarlo (desde cita, fijados, búsqueda, aviso o mención), trayendo hasta 40 páginas anteriores.
57. Ir a la ficha de un pedido desde cualquier referencia: `A:ficha_pedido` [J]. Sin ficha a su alcance, abre el estatus `sales-order/{id}/estatus` [H].

## E. Adjuntos (58–69)

58. 📎 › Documento (pdf, office, txt, csv, zip, rar): `A:upload` [J], uno por petición, 30 MB como máximo; exige `chat.send_media`.
59. 📎 › Fotos y videos (varios): van al visor previo.
60. 📎 › Cámara: va al visor previo.
61. **📎 › Audio no funciona**: el servidor rechaza el audio. **La PWA no tiene notas de voz.**
62. 📎 › Contacto: elegir a alguien y `A:enviar` tipo=contacto.
63. Pegar o arrastrar fotos y videos: van al visor previo.
64. Visor previo: carrusel, quitar, «+», pie de foto por imagen con emojis, Enter envía.
65. Editor de foto: girar, recortar, dibujar (9 colores, 4 grosores), texto y emojis como pegatinas que se mueven y agrandan, deshacer hasta 8 pasos.
66. Achica las fotos a 1600 px (JPEG 0,60) y las sube una a una con «⏳ Subiendo…», con errores entendibles (413, 5xx, sesión).
67. Foto en la burbuja con su hueco reservado por las medidas, y reintento al tocar si falló.
68. Video con reproductor y documento como tarjeta con peso y descarga.
69. Visor de fotos y videos: anterior, siguiente, contador y descargar.

## F. Emojis y reacciones (70–75)

70. Panel como Telegram: categorías, búsqueda en español, recientes y ⌫ que repite al mantenerlo. En el teléfono ocupa el alto del teclado. Datos de `/chat-pwa/emojis.json`.
71. Selector de emojis del pie de foto: 5 categorías y buscador.
72. Reaccionar: una por persona; el mismo emoji la quita y otro la cambia; chispas al ponerla. `A:reaccionar` [J].
73. Barra rápida (👍 ❤️ ✅ ❗ 🔥 😂 🙏) y panel con todos.
74. Pastillas debajo de la burbuja: tocar pone o quita la tuya; mantener dice quién reaccionó.
75. Reacciones recientes de este teléfono.

## G. Menciones, solo en grupos (76–80)

76. Autocompletar «@» con los miembros y «@todos»: `A:menciones?accion=miembros` [J], guardado 5 min.
77. Resaltado en el texto, y marca especial si me mencionan a mí o a todos.
78. Botón flotante «@» con las menciones sin ver; lleva a la más vieja: `accion=pendientes`.
79. Marcar como vistas al aparecer: `accion=visto`.
80. «@» en la lista y en las carpetas. El aviso «📣 X te mencionó» suena aunque el chat esté silenciado.

## H. Grupos y miembros (81–93)

81. Información del grupo: avatar, nombre, ✏️ editar (`puede_herramientas`), descripción, número de miembros, Buscar, Notif. (stub), Más. `A:conv_detalle` [J].
82. Miembros: 6 visibles y «Ver todos», propietario o miembro, en línea.
83. Herramientas activas del grupo en chips y «Configurar» (propietario, creador, `chat.manage_group` o Admin).
84. Multimedia (últimas 18), Archivos (últimos 20) y Enlaces. **«Ver todos» de Archivos y Enlaces no hace nada.**
85. Ancho del panel ajustable en PC.
86. Editar nombre (hasta 150) y descripción (hasta 2000): `A:grupos` accion=editar. Deja mensaje de sistema.
87. Configurar las 15 herramientas del grupo: `A:grupos` accion=herramientas. Deja mensaje de sistema.
88. Agregar integrantes: `A:buscar_contactos` y `A:miembros` agregar. **Desajuste**: la web lo ofrece a quien administra o creó el grupo, pero el servidor exige `chat.manage_group`.
89. Retirar integrantes, con confirmación y nunca al propietario: `A:miembros` retirar.
90. Opciones de reenvío (si el grupo tiene solicitud de pago, egreso o presupuesto): grupos destino por tipo de ficha, más «Tú». Los de grupos donde no estoy salen con 🔒. `A:reenvios` GET y POST.
91. Fila «Configuración del grupo»: abre Gestionar integrantes.
92. A propósito no hay «Salir del grupo» ni «Vaciar chat».
93. Información de una privada: nombre, cargo, en línea, cédula, **departamento fijo «Comercial»** (fallo), correo, teléfono, multimedia, archivos y enlaces.

## I. Nuevo mensaje, nuevo grupo y contactos (94–101)

94. Botón ✏️ «Nuevo mensaje»: pantalla sobre la lista, con búsqueda y orden por última vez (en línea primero) o por nombre. `A:buscar_contactos` [J].
95. Tocar un contacto abre o crea el chat privado (`chat.create_private`).
96. «Mis notas»: abre el chat propio.
97. Nuevo grupo › elegir miembros con ✓ y chips arriba; ⌫ con la búsqueda vacía quita el último. Exige `chat.create_group` o Admin.
98. Nuevo grupo › datos: nombre sugerido, descripción, las 15 herramientas (Todas o Ninguna), miembros y ✓. `A:grupos` accion=crear; el creador queda propietario.
99. Menú «+»: chat privado, grupo, nueva carpeta, Instalar, Activar notificaciones, Estado de avisos.
100. Pestaña «Contactos»: la misma pantalla de Nuevo mensaje.
101. Tarjeta de contacto en una burbuja, con «Enviar mensaje».

## J. Perfil y ajustes (102–104)

102. «Mi usuario»: nombre, cargo o rol, usuario, correo, cédula, teléfono, «en la empresa desde» y aviso si no tiene ficha de colaborador. **Va escrito en la página** (`App\Chat\MiPerfil`).
103. Pestaña «Sistema»: abre `/home`.
104. Las herramientas personales se configuran fuera del chat (`users.chat_herramientas`). No hay tema, idioma ni cerrar sesión.

## K. Búsqueda (105)

105. Buscar en la conversación, **solo en lo ya cargado**: «N de M», ▲ ▼. No hay búsqueda en el servidor.

## L. No leídos, avisos y push (106–118)

106. Campana con los avisos del sistema (icono, título, detalle, fecha, contador), recargada cada 2 min: `GET /chat/ajax/notificaciones` [J].
107. Tocar un aviso lo marca leído (`POST /notificaciones/{id}/leer`) y lleva al hilo, a la conversación y el mensaje, o al enlace.
108. «Ver todas»: `/notificaciones` [H].
109. Total de no leídos con una sola regla (`NoLeidos`); la cabecera del sistema usa `/chat/unread-count`.
110. Número sobre el icono de la app y limpieza de los avisos ya leídos.
111. Activar avisos: Web Push VAPID y aviso de prueba (`A:push_suscribir`, `A:push_probar`).
112. Banner «Activa las notificaciones» y modal «Activa los avisos», solo con la app instalada.
113. Estado de avisos (bloqueados, activos en N dispositivos, último aviso) y aviso de prueba: `A:push_estado`.
114. Re-suscripción diaria y renovación en el service worker.
115. «Estoy mirando»: ese teléfono no recibe push durante 40 s; al ocultarse lo avisa con `A:push_ausente`.
116. Una sola notificación agrupa todos los chats («N mensajes de M chats»), con 2 botones para los últimos; el push «sync» la vacía.
117. Tocar la notificación abre esa conversación.
118. `A:push_baja` existe, pero nada la llama.

## M. Tiempo real (119–122)

119. Sondeo adaptativo: 3,5 s activo, 8 s visible, 20 s inactivo, 60 s oculto; con hash para responder «sin_cambios». `A:poll` [J].
120. Timbre Ably: token de `GET /chat/tiempo-real` [J] y canal `usuario:{id}`; el evento `chat` hace sondear al momento. Con el timbre, el sondeo se espacia.
121. Presencia: punto verde y «N en línea» (ventana de 90 s).
122. Abrir, enviar o recibir adelanta el siguiente sondeo.

## N. Fichas por `entidad_tipo` (123–156)

**Trámites** (`solicitud_pago`, `presupuesto`, `egreso`, `egreso_tarjeta` y cualquier tipo desconocido):

123. Estado, avisos de observación o rechazo, fecha, concepto, proveedor, forma de pago, primer ítem +N y monto en Bs y $. **El soporte sale siempre «protegido»** (fallo: los `puedeVer*` van fijos en false).
124. «📄 Ver ficha completa»: `A:ficha_info` [J].
125. Aceptar: `A:accion_tramite` accion=aceptar (`solicitudes_pago.aceptar` o `presupuestos.aprobar`).
126. Poner en observación, con nota: accion=observar.
127. Rechazar, con motivo: accion=rechazar.
128. «Procesar solicitud (Registrar egreso) ↗»: abre `gastos.create_gasto` [H].
129. «Ver en Solicitudes de pago / Presupuestos / Gastos ↗» [H].
130. Historial: las fichas viejas ofrecen «⬇️ Ir al estado actual», y el texto «actualizó el trámite…» se pinta como tarjeta de auditoría (por expresión regular).

**Pedido** (`pedido`, de venta o POP):

131. Estado, folio, los 7 pasos, cliente, ubicación, vendedor, fecha, total o costo POP, ítems y último paso con su nota. «💬 Comentar».
132. «📦 Ver pedido y gestionar»: el detalle completo. `A:pedido` [J].
133. Autorizar o denegar (también en mora y con carta): **modal HTML** `sales-order/{id}/ver-para-autorizar` [H].
134. Facturar en el POS: **el POS entero en iframe** `/pos/create?so_id=` [H].
135. Marcar facturado sin factura: **modal HTML** `ver-para-procesar` (no en POP).
136. Apartar en almacén: **modal HTML** `ver-para-apartar`.
137. Verificar: **modal HTML** `ver-para-verificar`.
138. Poner en ruta: **modal HTML** `ver-para-ruta`.
139. Marcar entregado: `POST sales-order/{id}/advance-status` [J].
140. Ver estatus: **modal HTML** `sales-order/{id}/estatus` (`QuienVe::puedeVer`).
141. Carta de exposición de motivos: `sales-order/{id}/carta-mora` (PDF).
142. Avisos de etapa en texto con el folio tocable.

**Visita**:

143. Resultado, cliente, vendedor, fecha, fotos, GPS, % de evaluación, nota y comprobantes.
144. «📍 Ver visita»: mapa, comprobantes y fotos. `A:visita` [J].
145. Pasar la cotización a pedido: `POST rutas/cotizacion/{t}/a-pedido` [J].
146. Estatus del pedido de la visita [H].
147. Historial del cliente: `visitas.historial` [H].

**Observación, asistencia y cierre de caja**:

148. Observación: prioridad, tipo, categoría, fotos, texto, autor, origen y fecha. «💬 Comentar».
149. Asistencia: evento, «Qué cambió», marcas del día (MANUAL, FUERA DE HORA, foto), notas, autor, «Ver en asistencia ↗», y el formato antiguo. «💬 Comentar».
150. Cierre de caja, formato evento (10 eventos): cifras, cambios, cajas y «Abrir el cierre ↗». «💬 Comentar».
151. Cierre de caja, formato revisión: campos y soportes con ✓ o ✕, «Por corregir», revisión plegable. «💬 Comentar».

**Ruta, catálogo y contacto**:

152. Ruta: asignada, cerrada o reemplazada, con vendedor, fecha, clientes y notas. «🗺️ Ver mi ruta».
153. Catálogo: un producto (foto, precios Mayor y Detal, stock, ficha técnica) o una lista de 4 +N.
154. «🔗 Abrir catálogo» y «📄 PDF», con hoja para compartir (Web Share, WhatsApp, Telegram, correo, copiar enlace).
155. Contacto: tarjeta con «Enviar mensaje».
156. Fotos de asistencia como mensaje de imagen; los tipos de las Reglas sin ficha, como texto con enlace.

## O. Hilos de comentarios (157–165)

Quién los ve lo decide el servidor (la audiencia de la regla).

157. «💬 Comentar» o «N comentarios (k nuevos)» con las caras de los últimos autores: `POST /avisos/mios/{tipo}` [J], por lotes, cada 7 s.
158. Ventana del hilo con la ficha fijada arriba: `GET /avisos/hilos/{tipo}/{id}` [J].
159. Varios hilos (uno por regla) en bloques.
160. «Ver comentarios anteriores»: `GET /avisos/hilo/{id}/anteriores` [J].
161. Comentar con hasta 4 fotos y cita: `POST /avisos/hilo/{id}/comentar` [J, multipart].
162. Menú del comentario: reacciones, Responder, Copiar, quién reaccionó. `POST /avisos/comentario/{id}/reaccionar` [J].
163. Pastillas de reacción debajo del comentario.
164. Sondeo cada 5 s y botón ↓.
165. Abrir el hilo con un enlace directo (desde push, campana o Mi panel).

## P. Herramientas ⚡ (166–183)

166. ⚡ sale siempre en grupos; en «Tú», solo si tiene herramientas propias.
167. Menú: `A:integraciones?conv=` [J]. Las que no puede usar salen atenuadas con «Sin Permiso». En grupo, las activas del grupo; en «Tú», `HerramientasPersonales::deUsuario`.
168. Modal con «← Volver» por niveles y ✕.

| # | Herramienta | Cómo es hoy | API para la app |
|---|---|---|---|
| 169 | mi_planificacion | iframe `/planificacion/chat?vista=mi`, que trabaja sobre JSON (`/planificacion/chat/datos` y escrituras de tareas, subtareas y series) | **existe**: falta que acepte el token |
| 170 | panel_equipo | iframe `vista=equipo` sobre `/planificacion/chat/equipo` [J] | **existe** |
| 171 | cierre_cajas | iframe `/caja-tienda/chat` [H] (rama `cierre-cajas-revision`) | **nueva** |
| 172 | mi_ruta | iframe `/rutas/chat?vista=mi` sobre JSON (mi-ruta, mis-clientes, ruta-asignada, calendario, mis-pedidos, ficha, documento, historial, deuda) y escrituras (armar, evaluar). Lleva **el POS y CxC2 dentro** | **casi toda existe**: faltan el POS y el cobro |
| 173 | planificar_rutas | iframe `vista=planificar` sobre `/rutas/chat/planificar` [J] | **existe** |
| 174 | pedido | **el POS entero** en iframe `/pos/create?sale_type=sales_order` | **nueva, la más grande** |
| 175 | pedido_pop | el mismo POS con `sub_type=pop` | **nueva** (la del POS) |
| 176 | pos | el POS, venta directa | **nueva** (la del POS) |
| 177 | cobro | **CxC2 entero** en iframe `/cxc2` [H] | **nueva** |
| 178 | observacion | iframe `/observaciones/chat` [H]; guarda en `POST /observaciones/crear` [J] | **media**: guardar existe, faltan las opciones del formulario |
| 179 | catalogo | iframe `/catalogo?embedded=1` [H]; publicar en `A:catalogo_publicar` [J] | **media**: publicar existe, falta el listado |
| 180 | solicitud_pago | formulario propio en JS: `A:form_data` + `A:ejecutar_integracion` [J] | **existe** |
| 181 | egreso | formulario propio en JS, con comprobante: las mismas | **existe** |
| 182 | presupuesto | formulario propio en JS, con borrador: las mismas | **existe** |
| 183 | asistencia | iframe del terminal, con **reconocimiento facial en el navegador** (face-api) y cola sin red | **nueva**, y además el reconocimiento facial nativo |

## Q. Mi panel (184–193)

184. `GET /chat/mi-panel` [H]: **sin versión JSON** (`MiDashboard::de` ya arma los datos). Cada sección según `MiDashboard::secciones`.
185. Inicio: «Hola, X», «Metas y logros», un botón por sección con su número, «N por autorizar» o «N por hacer» y comentarios nuevos.
186. Lista de pedidos: folio, total, cliente, vendedor, estado, «hace…» y los 7 pasos.
187. «Ver completo ›» abre el detalle del pedido y «Volver» regresa con sus filtros.
188. Filtros: Míos / Mi equipo / Por hacer, período, vendedor, y chips de estado o de paso.
189. Comentarios de cada pedido, cada 10 s (`/avisos/mios/pedido`).
190. «Iniciar conversación» en un pedido sin hilo: `POST /avisos/hilo/0/comentar` con `pedido_id`.
191. Solicitudes de pago y su enlace (`solicitudes_pago.view` o `.create`).
192. Presupuestos sin enviar y su enlace.
193. Solicitudes de descuento (vigente, usada, caducada). Máximo 25 por lista.

## R. Metas y logros (194–202)

Pantalla [H] con datos en JSON: `/chat/mi-panel/metas/datos` [J].

194. Entran el vendedor, quien tiene vendedores vinculados y el Admin.
195. Selector de mes y de a quién se mira (o tocando a alguien del ranking).
196. Anillo con el % de la meta, ventas, variación contra el mes anterior, unidades y ritmo.
197. Facturas y ticket, clientes atendidos y nuevos, venta foco, cobertura.
198. Mis comisiones (solo mirándose a sí mismo): `?seccion=comisiones&cierre=`.
199. Metas por producto, en % o en unidades.
200. Ranking por ventas o por meta.
201. Lo más vendido y clientes nuevos.
202. «‹» vuelve a Mi panel.

## S. PWA, instalación y sin conexión (203–212)

En la app nativa casi todo esto cambia de forma; no se copia tal cual.

203. Manifiesto `/chat/manifest.json`.
204. Service worker: push, guardar el armazón y página «Sin conexión».
205. Pantalla de inicio de al menos 1,4 s.
206. Instalar la PWA. **En la app no aplica.**
207. Cookie `ghm_chat_pwa` y sesión de 24 h en el chat. **En la app lo reemplaza el token de dispositivo.**
208. Copia local en IndexedDB por usuario, 30 días: se pinta al arrancar y sin red. **En la app: base de datos local.**
209. Cola de salida (solo textos) con `cliente_uuid`, que se vacía también con la app cerrada (Background Sync). **En la app: WorkManager.**
210. Renovar el CSRF ante un 419 y saltar al login si la sesión murió. **Con el token desaparece.**
211. Enlaces directos `?conv=N` y `?hilo_tipo=&hilo_id=`.
212. Cola sin red del terminal de asistencia.

## T. Navegación (213–217)

213. «Atrás» del teléfono simulado para unas 25 pantallas y capas.
214. Diseño doble: en el teléfono, lista y conversación son pantallas separadas; en PC, dos paneles más el de información.
215. Esc cierra capas.
216. «← Volver» por niveles dentro de las herramientas.
217. Mi panel abierto desde su pestaña no entra en la pila de «atrás».

## Fallos y cosas a medias de la web (no copiarlos sin decidir)

- Silenciar y la 🔔 de la conversación son stubs (el servidor ya sabe silenciar).
- «Destacar» es solo local; «Info. del mensaje» es un alert.
- «Ver todos» de Archivos y Enlaces no hace nada; el departamento sale siempre «Comercial».
- El comprobante de los trámites sale siempre «protegido».
- Adjuntar audio falla en el servidor y **no hay notas de voz**.
- Pegar una imagen en un formulario de trámite llama a `handleSoporteFileGenerico`, que no existe.
- «Agregar miembro» se ofrece a quien el servidor rechaza.
- `ajax_archivo.php`, `ajax_carpeta_conv.php` y `ajax_push_baja.php` no los usa nadie.

## Totales

- **217 funciones.**
- **Endpoints:**
  - 36 `ajax_*.php`: 33 en uso y 3 sin uso.
  - 12 rutas propias de `/chat`.
  - Unas 25 rutas del sistema: avisos, sales-order, gastos, catálogo…
  - 8 pantallas en iframe, cada una con sus endpoints.

## Lo más difícil de pasar a nativo

1. Las herramientas que hoy son pantallas enteras del sistema en iframe: **el POS** (pedido, POP, venta), **Rutas** (con visita, GPS, cámara, y el POS y CxC2 dentro), **CxC2**, Planificación, Catálogo, Observaciones y Cierre de cajas.
2. Los pasos del pedido, que son modales HTML del sistema sin API JSON: autorizar (con carta de mora), procesar, apartar, verificar, ruta y estatus.
3. La autenticación: hoy es sesión más CSRF, sin tokens, y la configuración va escrita en la página.
4. Los avisos: hoy son Web Push con service worker; la app usa Firebase (FCM).
5. Sin conexión: base de datos local y cola de envío con la app cerrada.
6. El terminal de asistencia con reconocimiento facial.
7. El tiempo real mixto: Ably, sondeo de respaldo y presencia.
8. Unas 12 fichas con datos heterogéneos y formatos viejos.
9. Las interacciones tipo Telegram: editor de fotos, emojis animados, reacciones, menciones y gestos.
10. La navegación: unas 25 capas, enlaces directos y diseño de teléfono y de PC.
