# Lo que la web del chat ganó desde la pausa (17 → 22 oct 2026)

La app se pausó el 17 oct 2026 al terminar la fase 2. Desde entonces la web del chat siguió creciendo, y Marcos
pidió dejarlo anotado para hacerlo también en la app («lista todo lo nuevo que se ha agregado al chat y ponlo en
las notas para la app», 22 oct 2026).

Cómo leerlo:

- Va **por fase de la app**: cada cosa en la fase donde toca hacerla.
- De cada una: qué hace, qué endpoints usa (y si ya aceptan el token del teléfono), las reglas que no son obvias,
  dónde está en la web y la prueba que la fija en el sistema.
- **«Acepta el token»** = está bajo `/api/chat/v1` (`routes/chat_app.php`). Lo que es ruta web con sesión necesita
  primero su versión con token: lo recoge la lista del final.
- Lo que este archivo deja viejo en `PLAN.md`, `API.md` e `INVENTARIO.md` está al final.

Las rutas de `public/chat-module/` se llaman desde la app como `/api/chat/v1/ajax/<nombre>` (ver `API.md`).

---

## Lo que ya le pasa a la 0.2.1 (arreglarlo al retomar, antes de la fase 3)

1. **La página del anti-bots del hosting le hace perder mensajes.** Cuando el WebShield de Imunify360 desconfía de
   una IP (sobre todo de operadoras móviles), cambia TODAS las respuestas de ese teléfono por su página «verificando
   tu navegador»: un 200 con ~7 KB de HTML, y un 415 a los archivos. Puede pasarle a `/api/chat/v1` como a todo el
   dominio. Hoy `lib/api/api.dart` (`_leer`) lo toma por `ApiError(200)` sin `motivo`, y entonces:
   - `ColaEnvio.vaciar` **saca el mensaje de la cola y lo deja en rojo aunque nunca llegó** (solo conserva sin red,
     ≥500 y 429);
   - `_cargarArranque`, sin arranque guardado, manda a la pantalla de vincular;
   - las fotos (`archivo/{id}`) no cargan.
   **Qué hacer:** un cuerpo que empiece por `<` (con cualquier status y content-type), o un 415 en `archivo`, es un
   error propio (`motivo: 'verificacion'`) que se trata como sin red: conservar la cola con su `cliente_uuid`,
   quedarse en `Fase.sinRed`, avisar «El servidor está verificando la conexión», reintentar con espera y **nunca
   borrar el token**. La app no puede pasar el desafío (no ejecuta JS). La cura de verdad es del hosting: excluir
   `/api/chat/v1` de WebShield (pendiente, ver `docs/entorno-despliegue.md` del sistema). Desde la 0.9.19 también es
   verificación el 403 de 107 bytes que da a quien no tiene su cookie (`_leer`, si el cuerpo nombra a Imunify360), con
   `status` 0 para que las pantallas no digan «tu rol no puede»; un 403 del sistema sigue igual. La web lo trata en el
   envoltorio de `fetch` (`esPaginaEnVezDeDatos`, por el contenido, nunca por el content-type: `ajax/poll` sale como
   `text/html`); prueba `ChatVerificacionDelHostingTest`.
2. **Las notas de voz se ven como texto**: la 0.2.1 no conoce el tipo `audio` (ver la fase 3).
3. **Las fichas nuevas se ven como JSON crudo**: el `contenido` de un mensaje-ficha es el JSON de su snapshot, la
   `_Ficha` provisional lo pinta tal cual y `FichaAccion.titulo` no conoce `cobro`, `cotizacion` ni
   `asistencia_aviso`. Hasta la fase 5, al menos un título y una línea por tipo (ver la fase 5).

---

## Resumen

La última columna dice dónde quedó en la app (22 oct 2026, rama `fases-6-7`, versión 0.6.0).

| Qué | Desde | Fase | API para la app | En la app |
|---|---|---|---|---|
| Notas de voz como Telegram | 17 oct | 3 | `ajax/upload` y `ajax/audio_escuchado`: aceptan el token | hecho |
| «Info. del mensaje»: quién lo vio | 20 oct | 2 (acciones del mensaje) | `ajax/info_mensaje`: acepta el token | hecho |
| La foto de cada producto en la ficha del pedido | 17 oct | 5 | `ajax/pedido`: acepta el token | hecho |
| Fichas nuevas: cobro, cotización, aviso de asistencia, visita completa | 17-22 oct | 5 | `ajax/*` y `avisos/*` con token | hecho |
| «Registrar un cobro», herramienta propia | 17-20 oct | 6 | `ajax/cobro`: acepta el token | hecho, con Mis cobros |
| El cobro: primero las facturas y después el método, que lo manda la negociación de la venta (divisa: en divisa o en bolívares a la USDT o más; BCV: en bolívares; las dos no van juntas) | 27 oct (`7a8bea52`, `c235f73c`) | 6 | `ajax/cobro`: cada factura trae `moneda` (`divisa`/`bcv`/null) y `inicio` la tabla `negociacion`; el error llega en `errores.monto`, `errores.tasa` o `errores.facturas` | hecho en la 0.9.5 (27 oct): `cobro.dart` y `cobro_estado.dart`; los métodos salen de la tabla del servidor, y sin ella (o sin `moneda`) cualquier método, como antes |
| El cobro empieza por el cliente y la foto va después de la factura y el método; «Usar remanente» paga con el saldo a favor del cliente, sin foto ni referencia, y dice de dónde viene | 11 nov (`f5204db8`) | 6 | `ajax/cobro`: `cliente` trae `remanente` (null sin saldo a favor; `saldo`, `pendiente`, `disponible`, `origen[]` y `cubre[número]`); con `metodo = anticipo_cliente` se manda el reparto (el monto es su suma) sin tasa, cuenta, referencia, IVA ni fotos; sus errores llegan en `errores.monto` (a «Cómo pagó») y `errores.facturas` (al reparto) | hecho en la 0.9.36 (11 nov): `cobro.dart`, `cobro_estado.dart` y `cobro_mis.dart`; el botón sale con `disponible > 0` y el reparto repite `calcularReparto` de la web con `cubre` |
| El admin ve y usa todas las herramientas del chat en cualquier chat donde esté, también en uno 1 a 1; las que no están activadas ahí, debajo de una línea «… · solo admin» y con el aviso ámbar en la esquina | 11 nov (`635cb73d`) | 6 | `ajax/integraciones` al admin (`permisos.admin` del arranque, el rol `Admin#<negocio>`): `admin_todas`, `aviso_fuera` y en cada una `en_chat`/`aviso`, primero las del chat; también en los 1 a 1 (a los demás, 400). Las puertas del servidor (`Mensajero::grupoConHerramienta`, `ajax_ejecutar_integracion`) le dejan usarlas | hecho en la 0.9.36 (11 nov): `herramientas_chat.dart` (`HerramientasDelChat`, `chatConHerramientas`, `PastillaDeFuera`) y `conversacion.dart`; lo guardado para abrir sin señal lleva `admin_todas` y `aviso_fuera` (a los demás, la lista suelta de siempre) |
| El buzón de sugerencias de «Revisión gratis»: lo que el cliente escribe en su ficha del portal llega por las Reglas como la ficha `revision_sugerencia` (con su hilo de comentarios), y el panel tiene la pestaña «Sugerencias» con «Marcar como leída» | 10 nov (`4ab4db5c`) | 6 | `mi-panel/revision-gratis/sugerencias?ubicacion&desde` (de 25 en 25, primero las sin leer: `{total, nuevas, mas, filas[]}`) y `POST …/sugerencias/{id}/leida` (`{fila, nuevas}`; ese `nuevas` es de TODAS las tiendas de quien mira, sin el filtro); `datos` trae `sugerencias_nuevas`; con el token | hecho en la 0.9.36 (11 nov): `ficha_sugerencia.dart` (`TarjetaSugerencia`, y `TextoDeSugerencia` y `AccionesDeSugerencia`, que usa también el panel) y la pestaña en `revision_panel.dart` (`_Sugerencias`; `pestana: 'sugerencias'` la abre ahí, y un 403 dice «No tienes acceso al panel»). «Ver más» pide desde las que hay menos las marcadas aquí y no repite; con una tienda elegida, el número baja de a uno |
| «Solicitar descuento», herramienta `descuento` (el «Registrar Descuento» de CxC2 paso a paso; la ficha con su sello) | 26 oct | 6 | en la web es un iframe a `/chat/descuento?conv=<id>`; la app usa `descuento/*` con el token (`chat_app.descuento.*`, los MISMOS métodos de `DescuentoChatController`) | hecho (27 oct): `lib/pantallas/descuento.dart`; con borrador en el teléfono desde la 0.9.8 (29 oct), como el cobro (la web no lo lleva) |
| «Cotización» y «Pasar a pedido» | 20 oct | 6 (con el POS, al final) | `pos/*` con token; la ficha por `ajax/*` | hecho (23 oct, sin descuentos por línea) |
| «Solicitud de POP» y «Solicitud de comodato» | 20 oct | 6 (con el POS, al final) | `pos/*` con token | hecho (23 oct) |
| «Nuevo pedido» del chat | — | 6 (con el POS, al final) | `pos/*` con token | hecho (23 oct, sin descuentos por línea) |
| «POS (vender)»: caja, cobro en $ y Bs, factura | — | 6 (con el POS, al final) | `pos/*` y `pos/caja` con token | hecho (23 oct; sin saldo a favor ni Desc. 2) |
| «Escribir una observación»: la ficha queda en el chat | 20 oct | 5 y 6 | `observaciones/escribir` y `/crear` con token | hecho |
| Solicitud de pago, presupuesto y egreso | — | 6 | `ajax/form_data` y `ajax/ejecutar_integracion` | hecho |
| Publicar del catálogo | — | 6 | `catalogo/inicio`, `/productos` y `ajax/catalogo_publicar` | hecho |
| «Cierre de cajas»: el soporte antes de marcar el monto | 20 oct | 6 | `caja-tienda/chat/*` con token | hecho |
| «Mis clientes»: visita con foto, paso a paso, «sí estaba» | 20-22 oct | 5 y 6 | `rutas/chat/*` y `rutas/evaluar/*` con token | hecho; el pedido y el cobro de la visita, en el navegador |
| «Mis clientes» → Cuenta: el estado de cuenta en PDF (facturas pendientes y pagadas con sus abonos) | 23-24 oct | 6 | `GET rutas/chat/ficha/{cliente}/estado-cuenta` (`rutas.chat.estado_cuenta`, `RutaController::chatEstadoCuenta`): en producción desde el 24 oct 11:30, solo en `routes/web.php`; devuelve el PDF o `{success:false,msg}` con 403/404 | pendiente: falta montarla en `chat_app.php` con el token y el botón en la pestaña Cuenta |
| «Mi planificación» y «Panel del equipo» | — | 6 | `planificacion/chat/*` con token | hecho |
| «Planificar rutas» | — | 6 | `rutas/chat/planificar`, `rutas/search-contacto` y `rutas/planificadas` con token | hecho |
| «Avisar a RRHH», marcada a todos | 22 oct | 6 | `mi-panel/mi-aviso` con token | hecho |
| «Asistencias» de RRHH en Mi panel, con el ranking | 20-22 oct | 7 | `mi-panel/asistencias/*` con token | hecho |
| El aviso del trabajador en Mi panel, con su cola sin señal | 20-22 oct | 7 | `mi-panel/mi-aviso` con token | hecho |
| Metas y logros por período 21 → 20 | 22 oct | 7 | `mi-panel/metas/*` | hecho |
| «Proceso de facturación» en Mi panel | 22 oct | 7 (y 5: pasos del pedido) | `mi-panel/proceso/*` | hecho |
| «Nuevo ingreso» con soportes (1 a 4), herramienta `ingreso` del chat | 24 oct | 6 | en la web es un iframe a `/gastos/registrar-ingreso/chat?conv=<id>`; la app guarda en `POST gastos/registrar-ingreso` con el token (`chat_app.gastos.ingreso`, el MISMO `storeIngreso`) y lee las opciones de `ajax/form_data` | hecho (0.8.2, 26 oct): `TramiteNuevoPantalla` con `clave: 'ingreso'` |
| Los soportes en grande en las fichas del flujo de caja (gasto) y del cobro: mosaico tipo álbum (1, 2, 3, 4 y «+N») y visor al tocar | 24 oct (`dfe0187f`) | 5 | el comprobante del cobro también como imagen: `GET /chat/cobro/{id}/comprobante/{n}` (`CobrosChat::puedeVer`); `ajax/cobro?accion=foto` sigue igual y es el que usa la app | hecho (0.8.2): `lib/ui/galeria_soportes.dart` |
| La ficha del movimiento del flujo de caja (`formato: movimiento`: registrado, editado, eliminado) | 23-24 oct (`e78e513f`) | 5 | por `ajax/*`; su hilo es el del `gasto` | hecho (0.8.2): `TipoFicha.movimiento`, como `renderizarTarjetaMovimientoCaja` |
| El número de un pedido en un aviso («autorizó el pedido `X`») abre su ficha | 23 oct | 5 | `ajax/ficha_pedido?conv=&folio=` (acepta el token) | hecho (0.8.2) |
| Deshacer el pedido desde su ficha: solicitar, aprobar o rechazar la eliminación; facturado, la devolución | 24-26 oct (`e7dcd7a8`) | 5 | `sales-order/{id}/solicitar-eliminacion`, `/aprobar-eliminacion` y `/rechazar-eliminacion` con el token (`chat_app.pedido.*`); la devolución es pantalla web. El servidor solo da esos botones a la app que manda `X-App-Version` ≥ 0.8.2 (`TokenChatApp::versionAlMenos`) | hecho (0.8.2): `_segunSuForma` de `ficha_pedido.dart` |
| El POP lo entrega el vendedor que lo pidió; poner en ruta pide la ubicación de Google Maps si el cliente no la tiene | 26 oct (`a66093be`) | 7 | `mi-panel/proceso/{id}` trae `entrega` {guardada, mapa, buscar, visita} y `pop_vendedor`; `advance-status` rechaza la dirección fiscal (`Entrega::FALTA_UBICACION` / `NO_ES_MAPS`) | hecho (0.8.2): `paso_pedido.dart` y `proceso.dart` |
| La ficha del catálogo con la presentación 1xN y el stock en cajas (GHMOIL) | 24 oct (`0f081950`, rama `test` de David) | 5 | el item del snapshot trae `presentacion` | hecho: se pinta si llega |
| «Carga de compra» y «Descarga de inventario» en Mi panel: pestañas, tarjetas con su paso y la hoja con el detalle (`App\Inventario\EnMiPanel`) | 27 oct (`ee699fc1`) | 7 | `GET mi-panel/inventario/{tipo}/inicio` (`MiPanelAppController::inventarioInicio`: título y pestañas en lista + la primera página), `/datos`, `/{id}` y `POST /{id}/accion` (`InventarioPanelController`, sin el bloqueo por cierre: en la web viven bajo `chat/*`); `mi-panel/datos` trae `inventario_por_hacer` y las secciones `carga`/`descarga` solo con `X-App-Version` ≥ 0.9.7 (`APP_CON_INVENTARIO`) | hecho: `inventario_panel.dart`, con el cuadro y los botones de `ficha_inventario.dart` |
| «Horas extras» en el ranking de asistencia: segmentado «Asistencia / Horas extras», desde un cuarto de hora, de más a menos | 27 oct (`ee699fc1`) | 7 | `mi-panel/asistencias/ranking/datos` ya trae `extras` por fila y `resumen.extras`/`con_extras` | hecho: `asistencias_ranking.dart`; lo elegido se guarda en `ranking_orden` |
| «Venta de filtros» en Metas y logros: botón «Filtros» en la tarjeta morada (solo gerentes con equipo y Admin), Hoy / Mes / Fechas, quién vende más con TODOS sus filtros al tocarlo, los que no vendieron y todos los más vendidos; cada filtro abre sus facturas y cada factura su detalle con la negociación (`App\Metas\VentaFiltros`) | 28 oct (`619cd327`, sin tope y con las facturas en `44089be2`) | 7 | `GET mi-panel/metas/filtros?desde=&hasta=`, `/filtros/facturas?producto=&vendedor=` y `/filtros/factura/{id}` (los MISMOS métodos de `MetasLogrosController`) y `filtros`/`hoy` en `mi-panel/metas/inicio` | hecho (0.9.7): `VentaFiltrosPantalla`, `FacturasDeFiltroPantalla` y `FacturaDeFiltroPantalla` en `metas.dart`; las listas van fila a fila en slivers |

---

## Fase 2 — Lo que cambió en el núcleo

### «Info. del mensaje»: quién lo vio (20 oct, `b4c25b79`)

- `GET ajax/info_mensaje?mensaje_id=` (acepta el token) → `{ok:true, es_grupo, vistos:[{id,nombre,retirado}],
  sin_ver:[…]}`. 403 «No tienes acceso a ese mensaje» si quien pregunta no está hoy en el chat o no estaba cuando se
  envió (también si el mensaje está borrado); 400 sin id; 500 si falla.
- «Visto» es `ultimo_leido_id >= id`: no hay hora. Quien pregunta cuenta como visto y el autor no sale; `retirado`
  solo en grupos; nombres de `Menciones::nombre`, en orden alfabético. Vale también para fichas.
- **En la app:** «Info.» en el menú del mensaje (`lib/ui/menu_mensaje.dart`, hoy no está): arriba el autor (cargo),
  la fecha y el adjunto con su tamaño (`Adjunto.tamanioLegible`); debajo «Visto por N» y «Sin ver N», con «ya no está
  en el grupo». Un mensaje provisional no se pregunta: «Todavía se está enviando».
- `docs/modulos.md`, «“Info. del mensaje”: quién lo vio». Prueba: `ChatQuienLoVioTest`.

### La ficha pedida por su número, solo a quien le toca (19 oct, `b61a4eb9`)

- `App\Avisos\QuienVeLaFicha::puede`: la ve quien la tiene en su conversación, quien es miembro activo de un chat
  donde está, o quien tiene algo que hacer con ella según su módulo (el chofer del pedido, quien aprueba…).
- **Lo que ahora devuelve:** `ajax/pedido?pedido_id=&conv=` sin `mensaje_id` → 403 `{ok:false, error:'Ese pedido no
  te toca.'}`; `ajax/ficha_info` de un presupuesto o solicitud sin ficha en ningún chat → 403 «Ese documento no te
  toca.»; y el hilo de una ficha ajena sigue en 200 pero con `documento.ficha: null`, `link: ''` y solo el título.
- **En la app:** esos 403 llegan sin `motivo` y quieren decir «este documento no es tuyo» (se enseña su `error`);
  nunca son `acceso` (cuenta bloqueada). `ficha: null` = pintar solo el título. Prueba: `QuienVeLaFichaTest`.

### Una ficha se refresca en su sitio (y sale una sola vez en un grupo, 22 oct)

- Lo que el vendedor hace desde su grupo deja UNA ficha aunque una regla también la mande a ese grupo, y la marca de
  asistencia tomada desde un grupo al que una regla manda la foto sale una vez. Es del servidor: la app solo no tiene
  que publicar copias por su cuenta.
- **Lo que la app sí tiene que saber:** una ficha se REFRESCA en sitio (el mismo `mensaje_id` con `contenido` y
  `accion.snapshot` reescritos: `FichaEnElChat::SE_REFRESCAN` = pedido, observación, cobro) y ese refresco no suena
  el timbre (salvo `CotizacionesChat::refrescar` y el paso del pedido que deja además un texto). Con la caché de la
  2e **no hay que fiarse del snapshot guardado**: al abrir una ficha se pide fresca, como la web (`ajax/pedido`,
  `ajax/cobro?accion=estado`, `ajax/cotizacion`, `ajax/visita`).
- Pruebas: `ChatAsistenciaTest`, `ReglaAlGrupoDelVendedorTest`, `ChatCobroTest`.

---

## Fase 3 — Adjuntos y expresión

### Notas de voz como Telegram (17 oct, `88b62ba3`)

Marcos decidió grabar como Telegram y 5 minutos como máximo. **`PLAN.md` decía que no existían en la web: ya
existen.**

- **Grabar:** mantener el micrófono graba y soltar envía. Deslizar a la izquierda cancela; hacia arriba pone el
  candado y el botón pasa a «enviar». A los 5:00 se envía sola.
- **Subir:** `ajax/upload` con `nota_voz=1`, `duracion_ms` y `onda` (48 barras de 0 a 31 en base 32), y
  `responde_a` si es una respuesta. Mejor en m4a/AAC, que suena en todas partes.
- **Leer:** los mensajes traen `adjunto.duracion_ms`, `adjunto.onda` y `sin_escuchar`.
- **Escuchado:** al poner la nota de otro, `POST ajax/audio_escuchado` con `mensaje_id`.
- **El reproductor:** onda que se llena, tocar la onda adelanta, velocidad 1x / 1,5x / 2x, y al terminar sigue con la
  siguiente sin escuchar.
- **Ojo:** `finfo` a veces dice VIDEO de una voz (webm/mp4 son contenedores): solo `nota_voz=1` la marca como audio.
  `duracion_ms` como mucho 300 000. Llegan como mensajes `tipo: 'audio'`, que la 0.2.1 no conoce.
- `docs/modulos.md`, «Notas de voz en el chat». Prueba: `ChatNotasDeVozTest`.

---

## Fase 5 — Fichas y comentarios

### La foto de cada producto en la ficha del pedido (17 oct, `8a92c9b5`)

- Cada línea de `ajax/pedido` (`pedido.lineas[]`) trae `imagen`: una ruta RELATIVA `/uploads/img/…`, o `null`. La app
  le antepone la URL base del sistema.
- La miniatura va al lado del nombre del producto; tocarla abre un visor con todas las fotos del pedido, empezando por
  la tocada. Sin foto, o si no carga: una caja gris que no se amplía.
- En pantalla estrecha, el precio por unidad («$114,00 c/u») va bajo el nombre.
- Las solicitudes de POP y de comodato son esta misma ficha, con `pop`, `comodato`, `costo_pop` y `lineas[].costo`
  (ver la fase 6).
- **Los pasos del pedido cambiaron (22 oct):** «Marcar entregado» es ahora `tipo: modal` (`sales-order.ver-para-entregar`,
  con foto obligatoria) y «Facturado sin factura» es `tipo: avanzar`, directo. «Apartar» también exige foto. El
  endpoint JSON que la fase 5 haga para esos pasos tiene que pasar por `chat.proceso.apartar` / `chat.proceso.entregar`
  (`FotosDelPedido::marcarRecibidas`), o el servidor no avanza el pedido (ver «Proceso de facturación», fase 7).
- Web: `detallePedidoHtml`, `verFotoProductoPedido` y `fotoProductoPedidoRota` en `chat/index.blade.php`. Pruebas:
  `PedidoFotosEnLaFichaTest`, `ProcesoFacturacionTest`.

### La ficha del cobro (`entidad_tipo = 'cobro'`, 17-19 oct)

- Snapshot de `CobrosChat::snapshot`: estado, cliente, metodo_label, monto_bs, tasa, total_usd, iva_usd, ref,
  facturas[], reporto, verificado, procesado, fotos.
- Botones: Comprobante, «Abrir en CxC2» (con `puede_cxc2`, abre `/cxc2/{id}`) y «Escribirle» a quien lo reportó.
- Queda en el GRUPO desde donde se registró, si el grupo está activo, tiene la herramienta y la persona sigue en él;
  si no, en su «Tú». La comentan también los miembros del grupo.
- Se pone al día con `ajax/cobro?accion=estado&ids=` al pintarse y cada minuto (hasta 60 fichas).
- El detalle: `ajax/cobro?accion=detalle&id=` (los `pasos[]` de CxC2, `que_falta`, cómo quedó cada factura y el `hilo`).
- **Comentar va por las rutas web de avisos** (`POST /avisos/mios/cobro`, `GET /avisos/hilos/cobro/{id}`,
  `POST /avisos/hilo/{id}/comentar`): hoy no aceptan el token.

### La ficha de la cotización (`entidad_tipo = 'cotizacion'`, 20 oct)

- `GET ajax/cotizacion?mensaje_id=` (acepta el token; solo a los miembros de esa conversación) → `cotizacion` (el
  snapshot del pedido más `estado` cotizacion|cotizacion_convertida, `estado_label` «Pendiente / Pasó a pedido / Pasó
  a venta», `vigente` y `pedido{id,folio}`), `enlace` (el público `/quote/{token}`, solo si sigue vigente y nunca se
  guarda), `whatsapp` (58… o null) y `puede_pasar`.
- Botones: WhatsApp, «Abrir para imprimir», «Copiar enlace» y «🛒 Pasar a pedido» (ver la fase 6). Sin hilo de
  comentarios.
- Al pasarla a pedido, todas sus fichas dicen «Pasó al pedido X» y cada conversación lo oye por el timbre.

### La ficha del aviso de retraso o ausencia (`entidad_tipo = 'asistencia_aviso'`, 20-22 oct)

- Cada aviso (nuevo, cambiado o anulado) y cada decisión de RRHH reparte una ficha cuyo documento es la novedad.
  - **La del grupo** la reparte la regla (`asistencia.aviso`, `asistencia.aviso_resuelto`); en producción va al grupo
    «ASISTENCIA GHM» (regla #5).
  - **La propia** llega al «Tú» del trabajador, a nombre de quien decidió, si su ficha tiene exactamente una cuenta
    enlazada cuyo nombre casa con ella.
- Snapshot de `AvisoAsistencia::fichaDeNovedad`: `id, titulo, evento, detalle, colaborador, colaborador_id, fecha,
  fecha_iso, aviso_tipo, motivo, estado, estado_clave, linea, sub, origen, resuelto, relato, nota, para_trabajador,
  link, eliminado`. **`relato` y `nota` solo vienen con `para_trabajador`: son privados** (pueden ser de salud).
- Pantalla: título en la barra («Aviso: llega tarde», «Falta justificada», «Decisión deshecha»…), «**Nombre** —
  llega tarde (≈ 8:30) · caso transporte», la cita del relato (solo en la propia), el origen y «Lo resolvió…». Color:
  morado ausencia, azul retraso, verde aprobado, rojo no justificado o «Día sin salida», gris anulado.
- Botones: «Ver mi aviso» en la propia, solo si `fecha_iso` es hoy (abre el aviso de Mi panel); «Revisar en
  Asistencias» en la del grupo, solo a quien gestiona la asistencia; «💬 Comentar» cuando hay hilo.
- **Para la app:** de la bandera `gestiona_asistencia` depende «Revisar en Asistencias», y hoy solo la recibe la web
  (`ChatController::index`): el `arranque` de la app (`Arranque::para`) no la trae.
- Este tipo vive en siete listas de la web y va antes de cualquier `/^asistencia/` (`.claude/rules/chat.md` del
  sistema). Pruebas: `TipoAsistenciaAvisoEnTodasLasListasTest`, `AvisoAsistenciaNovedadTest`.

### La ficha de la visita, completa (20-22 oct)

- `GET ajax/visita?mensaje_id=` (acepta el token) → `visita` (con `fotos_url`, `tipo_visita`, `en_rango`,
  `distancia_m` y `confirmo_ubicacion` true|false|null), `acciones[]` con su `transaction_id`, `evaluacion[]` (lo que
  se marcó) y `documentos[]` (los pedidos y cotizaciones de ESA visita, con su snapshot entero).
- La foto grande y los sellos: el tipo de visita; dentro o fuera de la dirección («a N m», radio de 500 m); «🙋 Dijo
  que no estaba…» en ámbar; y desde el 22 oct «🙋 Dijo que estaba en la ubicación del cliente» en azul. Con null
  (visitas de antes) no sale sello de respuesta.
- «Convertir» de la visita es `POST /rutas/cotizacion/{t}/a-pedido` (convierte esa misma transacción, sin mora ni
  etapas): **no es** el «Pasar a pedido» de la herramienta Cotización.
- Web: `renderizarTarjetaVisita`, `pintarVisitaChat`, `visitaSellosHtml`, `visitaEvaluacionHtml` y
  `abrirDocumentoVisita`. Prueba: `VisitasChatTest`.

### La ficha de la observación (20 oct)

- Queda en el chat desde donde se escribió (el grupo, si está activo, tiene la herramienta y quien escribe sigue en
  él; si no, en su «Tú»). Se refresca en vez de repetirse. En el grupo la ven todos, pero comentar sigue siendo de la
  lista del tipo y del autor (el botón sale si `POST /avisos/mios/observacion` devuelve un hilo).
- **Al autor le suena cada comentario**: un push directo (`Push::enviarA`, tag `comentario-observacion-<id>`). Es web
  push: la app lo recibirá con FCM (fase 4).
- Snapshot de `Observacion::ficha`: tipo, categoria, prioridad, prioridad_label, descripcion, autor, origen, fecha y
  fotos[] como URL de `/uploads`. Prueba: `ObservacionFichaEnElChatTest`.

### La ficha del cierre devuelto

- `entidad_tipo = 'cierre_caja'`: la de un cierre devuelto trae la `instruccion` «Abre el cierre y pulsa «Cuadrar
  caja»…» y el `link` relativo a `/caja-tienda/cierres/{id}` («Abrir el cierre ↗», en el navegador). Cuadrar caja no
  forma parte del chat. Prueba: `CuadrarCajaTest`.

---

## Fase 6 — Las herramientas

Hoy son 18 (`App\Chat\HerramientasPersonales::catalogo()`). Nuevas desde el inventario: **Cotización**, **Solicitud
de comodato** y **Avisar a RRHH**; y **Registrar un cobro** dejó de ser CxC2 en un iframe.

### «Registrar un cobro» (`cobro`, 17-20 oct)

El vendedor reporta un cobro desde la calle en una pantalla propia: foto → cliente → monto/tasa/fecha → cuenta y
referencia (o billetes) → facturas → «Revisa y envía», más «Mis cobros». El cobro lo crea `Cxc2Controller::store()`
con los mismos campos que su formulario: la cobranza lo procesa en CxC2 como siempre.

- **Un solo endpoint, acepta el token:** `ajax/cobro?accion=`
  - `GET inicio`: `metodos`, `divisas`, `billetes`, `bancos`, `tasas.{bcv,usdt}.{valor,ok,motivo}`, `max_fotos`=5,
    `max_bytes`, `es_cobranza` y `recientes[]` {id, nombre, empresa, rif, telefono, deuda, en_revision, reciente}.
  - `GET clientes&q=`; `GET cliente&contact_id=&fecha=` → `facturas[]` {numero, saldo, vence, dias_vencida,
    disponible, desc2, reserva_desc2, ambigua}, `tasa_habitual` y `vendedor`; `GET tasas&fecha=`.
  - `GET revisar` (los campos de `guardar` más `n_fotos`) → `total_usd`, `sobrante`, `bloqueos[]` y `avisos[]`.
  - `POST guardar` (multipart): `cliente_uuid` (anti-duplicado), `conv`, `contact_id`, `metodo`, `tipo_divisa`,
    `monto` (número), `tasa`, `tasa_tipo`, `fecha`, `banco`, `ref`, `billetes_N`, `reparto` (JSON [{numero, monto}]),
    `iva`, `anticipo_exceso` (1|0), `pago_con_descuento`, `nota` y `fotos[]` → `id`, `ya_estaba`, `mensaje_id`,
    `ficha` y `ficha_en{grupo,nombre}`. Si falla, 422 con `errores{foto|cliente|monto|fecha|tasa|datos|facturas|
    revisar|general}`: la clave dice a qué paso volver.
  - `GET mis_cobros` (`mios[]` y `de_mis_clientes[]`, 30 días), `detalle&id=`, `estado&ids=`, `foto&id=&n=` (base64)
    y `factura&contact_id=&numero=` («Ver qué compró»: `factura`, `lineas[]`, `movimientos[]`; las de GHM OIL
    anteriores a nov 2024 vienen sin líneas).
- **Reglas:**
  - El comprobante es obligatorio en todo método. «Efectivo en Bs» abre la cámara y deja el método y la fecha de hoy.
  - El cliente tiene que ser de su cartera. Antes de escribir, la lista enseña «Con deuda: N» (los que deben más de
    0,01) y aparte «Cobrados hace poco · al día»; la pestaña «De mis clientes · por el dpto. de CxC» lista los cobros
    de su cartera que registró otra persona.
  - La fecha: ni futura ni de más de 7 días atrás; el efectivo solo con la de hoy, salvo cobranza.
  - La tasa es la BCV o la USDT del día; «Otra» solo para `cxc2.procesar` o el Admin.
  - Ninguna factura llega marcada. El pago llena las tocadas en el orden en que se tocaron; si ya está repartido
    entero, la que se toca se lo lleva.
  - El IVA va en $, dentro del pago y fuera del reparto, y no puede ser todo el pago. Si sobra dinero, el pie lo
    pregunta (`anticipo_exceso` obligatorio). **El total en $ lo calcula el servidor.**
- Web: `public/chat-cobro.js` (`ChatCobro.*`), `public/chat-module/ajax_cobro.php`, `App\Cxc2\CobroFormulario`,
  `App\Cxc2\CobroDelChat`, `App\Chat\CobrosChat`. Prueba: `ChatCobroTest`. `docs/modulos.md`, «Registrar un cobro
  desde el chat».

### «Cotización» y «Pasar a pedido» (`cotizacion`, 20 oct)

- Abre el POS de pedidos solo para cotizar (`pos/create?sale_type=sales_order&modo=cotizacion&chat=CONV`, con
  «Guardar cotización» y «Cancelar»). Guardada, deja su ficha en el chat (fase 5).
- **Pasar a pedido:** desde la ficha, quien la hizo abre `pos/create?sale_type=sales_order&desde_cotizacion=ID&chat=CONV`
  y la guarda como un pedido normal (mora, etapas, avisos y ficha). Exige que siga pendiente, que la pase quien la
  hizo y pueda hacer pedidos, y el mismo cliente. El precio es el de hoy, con un aviso si cambió.
- Permiso: `pos.cotizacion` y además `so.create` o `sell.create` (`HerramientasPersonales::puedeCotizar`).
- En la app (23 oct): la misma pantalla del nuevo pedido, que guarda con `status = quotation` y `modo_chat =
  cotizacion` (`PosAppController::guardarPedido`). Pruebas: `ChatHerramientaCotizacionTest`, `ChatAppPosPedidoTest`.

### «Solicitud de POP» y «Solicitud de comodato» (`pedido_pop`, `pedido_comodato`, 20 oct)

- «Nuevo pedido POP» se llama ahora «Solicitud de POP», y nace la «Solicitud de comodato», igual con productos en
  comodato. Son pedidos (`sub_type` pop|comodato) a 0 para el cliente, con su costo interno (el PD1) y sin
  negociación ni descuentos. Su ficha es la del pedido.
- POS web: `pos/create?sale_type=sales_order&sub_type=pop|comodato&chat=CONV`. Permisos `so.crear_pop` y
  `so.crear_comodato`. Cada una lleva solo productos de su tipo. Al facturar la de comodato, el POS crea su fila en
  Comodatos (fuera de CxC).
- En la app (23 oct): `pos/*` con `tipo=pop|comodato` y `FormularioPos::material`, a 0 con el costo a la vista.
  Pruebas: `PedidoPopTest`, `PedidoComodatoTest`, `ChatAppPosTest`.

### «Escribir una observación» (`observacion`, 20 oct)

- La pantalla es HTML (`GET /observaciones/chat?conv=CONV`) y guarda con `POST /observaciones/crear` (multipart:
  `tipo_id`, `categoria_id`, `location_id`, `prioridad`, `descripcion`, `fotos[]` hasta 4, `desde_chat=1`,
  `conversacion_id`) → `{success, id, ficha_en}`. Las opciones del formulario siguen sin JSON. Rutas web.

### «Cierre de cajas» (`cierre_cajas`): el soporte antes del check (20 oct)

- Tocar un monto con soporte abre ese soporte antes de marcarlo, con el monto del cierre arriba para compararlo
  («📎 Ver el soporte» o «Ver sus N soportes»). En el último, «✓ Monto correcto» lo marca; «Rechazar: está borroso»
  rechaza el que se ve. Un monto ya marcado se desmarca al tocarlo; uno sin soporte se marca directo.
- `GET /caja-tienda/chat/cierres/{id}` → `cierre.cajas[].campos[].soportes[]` (las claves de los archivos de ese
  monto, nuevo) y `cajas[].soportes[]` {clave, etiqueta, tipo, url, pdf}. Qué soporte es de cada monto lo dice el
  servidor (`Revision::SOPORTE_DEL_CAMPO`). Recibir exige todo marcado y nada rechazado; devolver, una observación de
  10 caracteres o más.
- Rutas web con sesión. Prueba: `CajaTiendaRevisionTest::test_cada_monto_sabe_cuales_son_sus_soportes` (el visor es
  JS y ninguna prueba lo fija).

### «Mis clientes» (`mi_ruta`): la visita completa (20-22 oct)

- Toda visita lleva al menos una foto (también «Sin evaluación» y «No estaba»); la evaluación se completa paso a paso
  (cada «Siguiente» pide la observación de cada pregunta puntuable, los campos de la rama sí/no desplegada y una
  opción en cada checklist: la misma regla que `Visita::faltantes()` en el servidor); y cada factura vencida que se
  enseña pide su observación (`POST /rutas/evaluar/{cliente}/factura/{factura}/observacion`).
- `POST /rutas/evaluar/{cliente}` (multipart, `Accept: application/json`): `tipo`, `checklist_json`, `latitud` y
  `longitud` obligatorias, `fotos[]` (jpeg/png/webp hasta 15 MB), `obs_factura[]`, `confirmo_ubicacion` 1|0,
  `resultado`, `nota_visita`, `parada_id`, `chat_conv` → `{success, visita_id, porcentaje, ficha_chat}`; 422 con
  `errors{fotos|checklist_json|obs_factura|latitud}`.
- Rutas web con sesión. Pruebas: `VisitaTiposYUbicacionTest`, `VisitaFacturasVencidasTest`.

### «Avisar a RRHH» (`mi_aviso`, 22 oct)

- El aviso «llego tarde / hoy no voy» del propio trabajador, el mismo de Mi panel (fase 7), abierto solo. **Marcada a
  todos** (Marcos: «marcásela en el chat a todos los usuarios y si se crea un usuario nuevo que le salga
  predefinida»): está en `HerramientasPersonales::POR_DEFECTO`, una migración se la marcó a las listas guardadas y
  basta `chat.view`. Va primera de la lista. La app ya la recibe en `herramientas_propias` del `arranque`.
- En la web abre `/chat/mi-panel?solo_aviso=1` en su propio iframe. Quien no tiene su cuenta enlazada a una ficha de
  colaborador lee `MiAviso::SIN_FICHA` («pídele a RRHH que la enlace»); un domingo, un feriado, tras la salida o
  pasadas las 6 pm, por qué no hay nada que avisar (`MiAviso::hoy`).
- En la app: una pantalla nativa sobre los endpoints del aviso (fase 7). Prueba: `HerramientaAvisarARrhhTest`.

---

## Fase 7 — Mi panel y Metas

Mi panel según el rol y la bandeja «Por hacer» (17 oct) ya están en `INVENTARIO.md` (Q). Lo de abajo es posterior.
**Ninguna ruta `/chat/mi-panel/*` está en `routes/chat_app.php`**: hay que exponerlas con token (el `csrfValido` de
Asistencias y Mi aviso ya acepta el token del teléfono, `TokenChatApp::delTelefono`).

### «Asistencias» de RRHH (20-22 oct)

- La pantalla de RRHH: la cola «Por revisar» (sin fecha; grupos `llegadas`, `no_vienen`, `faltaron`, `sin_salida` y
  `en_camino`, que no cuenta), «El día» de cualquier fecha, la hoja de cada persona y el ranking. Entra quien tiene
  `sigeh.asistencia.autorizar_fuera_horario`, `ausencias` o `registrar_manual`; cada acción pide el suyo. **Nadie
  resuelve ni pone marcas en su propia ficha, tampoco el Admin** (403 `codigo: propio`).
- **Leer:** `GET /chat/mi-panel/asistencias/datos?fecha=` (con ETag: 304 si nada cambió; la web lo pide cada 30 s) →
  `hoy, ahora, fecha, es_hoy, dia_largo, domingo, feriado, permisos{autorizar,ausencias,registrar_manual,corregir,
  fotos}, yo, cola{total,grupos,titulos}, personas[], grupos, chips, resumen, pie, frecuentes`. `GET …/resumen` → el
  número del cuadro de Mi panel.
- **Cada persona** (`EstadoDelDia::persona`, que es quien decide el estado del día: la app no calcula «tarde», que es
  desde las 7:30): `entrada_txt`, `salida_txt` (la de nómina, la PRIMERA), `salida_dia_txt` (la de irse), `pausa`,
  `reingreso`, `salida_final`, `marcas[{tipo,etiqueta,hora_txt,foto,foto_mini,manual,por,fuera_horario}]`,
  `foto_fila`, `aviso{…}`, `intentos` y `acciones[]` (ya filtradas por permiso).
- **Escribir** (POST bajo `…/asistencias`): `/avisos`, `/avisos/{novedad}/resolver`, `/faltas` (con `versiones`:
  si otro ya decidió, 409 con su nombre), `/entradas` (aprobar, aprobar_jornada, como_salida, cerrar, rechazar),
  `/marcas` (`tipo` entrada|salida|reingreso|salida_final, `modo` poner|corregir, `observacion` SIEMPRE y la hora
  que se vio en `esperado`), `/sin-salida`, `/quitar-justificacion` y `/deshacer` (`token`, 10 minutos). Bien:
  `{ok, mensaje, deshacer, persona}`; mal: `{ok:false, codigo, mensaje, sugerencia, persona}` (422, 409, 403, 404;
  419 si caducó). El «¿Querías decir 5:30 pm?» llega en `sugerencia`.
- **Fotos:** la cara de cada fila es `foto_fila` (miniatura `?mini=1`, 128 px) y el visor usa las `marcas[].foto`.
  Las dos solo con `permisos.fotos`, servidas por `GET /uploads/{ruta}` (`rrhh.archivo`), que tampoco acepta el token.
- **Ranking:** `GET …/ranking/datos?periodo=dia|semana|mes&fecha=` → `filas[{colaborador_id,nombre,pct,nivel,tono,
  posicion,puntos,max,trabajados,faltas,tardes,entrada_media_txt,dia}]`, `resumen`, `anterior`, `siguiente`; y
  `GET …/ranking/persona/{colaborador}` con `dias[]` (404 si no está). Cada día vale 6 (entrada antes de 7:30 = 3,
  hasta 8:00 = 2, después 1; salida después de 5:30 pm = 3, de 5:00 a 5:30 = 2, antes 1; falta = 0 de 6). 80 % o más
  Excelente, 55 % o más Regular; empates comparten puesto.
- Web: `AsistenciasChatController`, `App\Asistencia\Servicios\*`, `chat/asistencias.blade.php`,
  `chat/asistencias_ranking.blade.php`. Pruebas: `AsistenciasRevisionTest`, `AsistenciasChatAccesoTest`,
  `AsistenciasFotosTest`, `AsistenciasRonda2Test`, `MarcaManualChatTest`, `NovedadesFlujoTest`,
  `RankingAsistenciaTest`.

### El aviso del trabajador (20-22 oct)

- «Voy tarde» o «Hoy no voy», con el motivo y lo que pasó. Solo la cuenta enlazada a UNA ficha activa que marca; el
  colaborador sale de la sesión, nunca del cuerpo.
- `POST /chat/mi-panel/mi-aviso` (`tipo` retraso|ausencia, `motivo` transporte|salud|personal|lluvia|otro, `relato`
  de 6 a 300 letras, `llega_aprox` HH:MM de la lista `horas` o `despues_9`, `clave_cliente` UUID, `escrito_en` solo
  desde la cola, `confirmo_identidad`) → `{ok, mensaje, detalle, aviso}`; `…/mi-aviso/anular` (`version`) y
  `…/mi-aviso/deshacer` (`token`, 10 min). **No hay GET en JSON**: la tarjeta viaja dentro del HTML de
  `/chat/mi-panel` (`MI_AVISO`, y `aviso_no` con `?solo_aviso=1`). Para la app hace falta un GET.
- La tarjeta (`MiAviso::armar`): `situacion` (invitar, retraso_pendiente, ausencia_pendiente, registrado_por_rrhh,
  entro_con_aviso, sin_efecto, tarde_sin_aviso, a_tiempo, entrada_pendiente, aprobado, no_justificado,
  ausente_escritorio, otro_estado), `titulo`, `texto`, `sello{texto,tono}`, `controles` (voy_tarde, no_voy, cambiar,
  explicar, ya_no_voy_tarde, al_final_si_voy), `aviso{…}`, `horas[]`, `motivos[{clave,etiqueta,frases}]`.
- Reglas: lo que RRHH ya decidió no se cambia desde el teléfono (409); el mismo aviso otra vez no se reescribe; **el
  relato es privado** y una cuenta compartida no lo ve y confirma por quién avisa; no se anota en la auditoría.
- **Sin señal** (la app lo necesita igual): la web guarda el aviso (IndexedDB `ghm-mi-aviso`, por `clave_cliente`)
  con `escrito_en` = la hora del teléfono al tocar «Enviar» (las 6 pm y la hora a la que llega se miden contra esa);
  lo sube al abrir, al volver la red o con «Enviar ahora», y el worker con Background Sync; solo si la sesión es del
  mismo usuario; caduca al cambiar el día o a las 12 h; un 422 por la hora se reintenta sin `llega_aprox`; otro 4xx
  (salvo 401 y 419) lo saca de la cola con una nota.
- Web: `MiAvisoController`, `App\Asistencia\Servicios\MiAviso`, `chat/dashboard.blade.php`, `public/chat-sw.js`.
  Pruebas: `MiAvisoEndpointTest`, `HerramientaAvisarARrhhTest`, `ChatOfflineTest`, `NovedadesFlujoTest`.

### Metas y logros por período de comisiones, del 21 al 20 (22 oct, `1977ec3e`)

- Todo (ventas, KPIs, metas, ranking, top, clientes nuevos y «Mis cobros y comisiones») va del 21 al 20, no por mes,
  y cada período se nombra por su día 20. **Cambió el JSON que el inventario da por hecho:**
  - `periodo` era `AAAA-MM` y ahora es `AAAA-MM-20` (uno inválido devuelve el de hoy);
  - `periodo.dias_mes` pasó a llamarse `dias_periodo`;
  - las comisiones ya no tienen selector propio: `…/metas/datos?seccion=comisiones&cierre=AAAA-MM-20`.
- El período en curso se compara con los mismos días del anterior; las metas del Tablero siguen siendo mensuales (le
  tocan las del mes en que cierra). Prueba: `MetasLogrosTest`.

### «Proceso de facturación» (22 oct)

- Un botón de Mi panel (su número: lo que espera en los pasos que quien mira puede hacer) que abre el pedido paso a
  paso: Solicitados, Facturación, Predespacho (con «devueltos»), Verificación y Ruta, cada uno con sus listas. Entra
  quien trabaja con pedidos; todos ven los cinco pasos y actúa quien tiene el permiso de cada uno.
- `GET /chat/mi-panel/proceso/datos` (de 40 en 40, `?paso=&vista=&desde=&buscar=&periodo=`), `GET …/proceso/{id}`
  (resumen, líneas con `imagen`, historial, fotos y acciones), `POST …/proceso/{id}/apartar` y `…/entregar`
  (multipart con `fotos[]`). Los demás pasos usan las rutas de siempre (`sales-order/{id}/authorize`, `/deny`,
  `/verificar`, `/advance-status`) y facturar abre el POS.
- **La foto del predespacho y la de la entrega son obligatorias en todas partes** (1 a 4 por paso, imágenes de hasta
  15 MB): el servidor no confirma el paso sin ellas.
- Web: `ProcesoFacturacionController`, `App\Pedidos\ProcesoFacturacion`, `App\Pedidos\FotosDelPedido`,
  `chat/proceso.blade.php`. Prueba: `ProcesoFacturacionTest`.

---

## Rutas que la app necesitará con token

Hoy son rutas web con sesión (no están en `routes/chat_app.php`). Cada una, cuando llegue su fase, se expone con el
token del teléfono llamando a la MISMA lógica, no a una copia:

- **Comentarios de las fichas** (fase 5): `POST /avisos/mios/{tipo}`, `GET /avisos/hilos/{tipo}/{id}`,
  `POST /avisos/hilo/{id}/comentar`.
- **Mi panel** (fase 7): `/chat/mi-panel` es HTML (sus datos los arma `App\Chat\MiDashboard`); `/chat/mi-panel/asistencias/*`
  (datos, resumen, ranking y sus POST); `/chat/mi-panel/mi-aviso` (+ `anular`, `deshacer`) y **un GET nuevo para la
  tarjeta**, que hoy solo viaja dentro del HTML; `/chat/mi-panel/metas/datos`; `/chat/mi-panel/proceso/*`; y
  `/chat/token`, que usa la cola del aviso. El `csrfValido` de Asistencias, Mi aviso y Proceso ya acepta el token.
- **Las fotos de asistencia**: `GET /uploads/{ruta}` (`rrhh.archivo`, con su permiso), con la miniatura `?mini=1`.
- **Herramientas** (fase 6): ya están todas con token salvo el POS (nuevo pedido, POP, comodato, cotización y
  vender) y la asistencia con la cara, que siguen en la web. Lo que se montó y cómo, en `API.md`, «Lo que se montó
  con el token en las fases 4 a 8».
- **El `arranque`** (`Arranque::para`) no trae `gestiona_asistencia`, de la que depende «Revisar en Asistencias».

Ya aceptan el token: `ajax/cobro`, `ajax/cotizacion`, `ajax/visita`, `ajax/pedido`, `ajax/info_mensaje`,
`ajax/upload` y `ajax/audio_escuchado`.

---

## Lo que este archivo deja viejo en los otros

- **`PLAN.md`:** las notas de voz (sí existen; corregido el 22 oct); la fase 5 no nombra las fichas de cobro,
  cotización y aviso de asistencia ni la foto obligatoria de Apartar y Entregar; no nombra el anti-bots como riesgo;
  la fase 6 hablaba de 15 herramientas (son 18) y del cobro como «API nueva» (ya tiene `ajax/cobro`); la fase 7, de
  Metas por mes.
- **`API.md`:** «todos responden con `motivo`» vale solo para `vincular` y `TokenChatApp`: los `ajax/*` responden
  `{ok:false, error}` sin `motivo`, y `ajax/ficha_pedido` usa `msg`, a veces con un 200. Le faltan el anti-bots (un 200
  con HTML, o un 415 en archivos), que `ajax/poll` sale como `text/html`, `info_mensaje` y `audio_escuchado`, y que
  `herramientas_propias` trae ya `mi_aviso` por defecto. Lo demás de la API (rutas, `TokenChatApp`, `Arranque`,
  límites) no cambió desde el 17 oct.
- **`INVENTARIO.md`:** el 49 y la línea de fallos de «Info. del mensaje» (ya no es un alert); el 61 y su línea de
  fallos (el audio funciona y hay notas de voz); el 131 (faltan el comodato y la foto de cada línea); el 135, el 136
  y el 139 (Apartar y Entregar con foto, y Facturado sin factura directo); del 143 al 147 (la visita); el 158
  (`ficha: null` para quien no le toca); la sección N (sin cobro, cotización ni aviso de asistencia); el 177 (el
  cobro ya no es CxC2 en un iframe); la Q (sin Asistencias, el aviso ni el proceso de facturación) y la R (Metas por
  mes).

Quien lo escribió: la sesión del 22 oct 2026, a partir del historial de git del sistema del 17 al 22 oct (commits
`31da585a` … `e956e073`) y de las secciones de `docs/modulos.md`. Para lo que pase después, el `git log` del sistema
sobre `resources/views/chat`, `public/chat-module`, `public/chat-cobro.js`, `public/chat-sw.js` y `app/Chat`.
