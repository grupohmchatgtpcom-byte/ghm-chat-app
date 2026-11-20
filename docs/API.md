# La API del chat para la app (fase 1)

> **Revisar con `docs/CAMBIOS_WEB.md`** (22 oct 2026): los `ajax/*` responden
> `{ok:false, error}` sin `motivo`; el anti-bots del hosting puede devolver un 200
> con HTML (o un 415 en archivos, o un 403 que nombra a Imunify360); `ajax/poll` sale como `text/html`; y hay
> endpoints nuevos (`info_mensaje`, `audio_escuchado`, `cobro`, `cotizacion`…).

El lado del servidor vive en el repositorio del sistema: `routes/chat_app.php`,
`App\Http\Middleware\TokenChatApp`, `App\ChatApp\*` y
`App\Http\Controllers\Api\ChatAppController`. Allí está documentado en
`docs/modulos.md`, «La API de la app nativa del chat».

- **Base**: `https://sistema.grupohmvenezuela.com/api/chat/v1`
- **Cabeceras**: `Accept: application/json` siempre, y `Authorization: Bearer
  <token>` en todo menos `vincular`.
- **Sin cookies ni CSRF.** La app no guarda ni manda cookies.

## Errores

Todos responden `{"ok": false, "error": "texto para el usuario", "motivo": "…"}`.
La app decide qué hacer por `motivo`, nunca por el texto:

| motivo | HTTP | Qué hace la app |
|---|---|---|
| `credenciales` | 401 | Usuario o contraseña mal: lo dice y deja reintentar |
| `datos` | 422 | Falta usuario o contraseña |
| `acceso` | 403 | Inactivo, sin permiso de entrar o sin acceso al chat. Enseña `error`. **No borra el token**: si lo reactivan, el teléfono sigue sirviendo |
| `requiere_enlace` | 403 | La cuenta exige dispositivo vinculado: pide el enlace de «Teléfono» (pegarlo o escanear el QR que el administrador ve en Usuarios › Dispositivos) y repite `vincular` con `enlace` |
| `enlace` | 403 | El enlace no es de esta cuenta o ya se usó. Enseña `error` |
| `token` | 401 | El token ya no vale (cerró sesión, caducó, lo desvincularon). **Borra el token** y vuelve a la pantalla de vincular |
| `ranura` | 401 | El administrador desvinculó el «Teléfono». Borra el token y pide el enlace nuevo |
| `suplantacion` | 401 | El token era el de una cuenta en la que entró el Admin y ya no vale (se cerró, caducó, dejó de ser Admin). **No borra nada**: vuelve a la cuenta propia con el token del teléfono |
| — | 429 | Demasiados intentos: esperar |

## `POST vincular`

Cuerpo: `usuario`, `contrasena`, `modelo` (p. ej. «Samsung SM-A515F»),
`version_app`, y `enlace` solo si la cuenta exige dispositivo vinculado. El
enlace vale entero (`https://…/dispositivo/vincular/<32 hex>`) o solo el token.

```json
{"ok": true, "token": "ghmc_…", "dispositivo_id": 12, "usuario": {"id": 35, "username": "jperez"}}
```

- **El token se guarda en el almacén seguro del teléfono** y no vuelve a
  pedirse la contraseña.
- Caduca tras 90 días sin uso.
- Hay como mucho 3 teléfonos por usuario: al vincular el cuarto, sale el
  menos usado.
- Límite: 5 intentos por minuto por usuario y 60 por hora por IP.

## `POST desvincular`

Cerrar sesión en la app. El token deja de valer. Si la cuenta exige
dispositivo, la ranura «Teléfono» queda libre, y para volver a entrar hace
falta otra vez el enlace.

## `GET arranque`

Lo que la web lleva escrito dentro de la página del chat:

```json
{
  "ok": true,
  "usuario": {"id": 35, "username": "jperez", "nombre": "Juan Pérez"},
  "perfil": {"id": 35, "nombre": "…", "iniciales": "JP", "color": "#…", "rol": "…", "cargo": "…", "cedula": "…", "telefono": "…", "desde": "…"},
  "permisos": {"admin": false, "administrar": false, "crear_grupo": true, "crear_privado": true},
  "herramientas_propias": ["mi_planificacion"],
  "tiempo_real": {"canal": "usuario:35", "evento": "chat", "escribiendo": "escribiendo", "efecto": "efecto", "url": "https://…/api/chat/v1/tiempo-real"},
  "servidor": {"ahora": "2026-10-17T10:15:00-04:00", "zona": "America/Caracas"}
}
```

- `tiempo_real` es `null` si el servidor no tiene Ably configurado. Entonces
  solo queda el sondeo.
- **Las fechas del chat vienen en la hora del negocio, sin zona**
  (`2026-10-17 10:15:00`). La app las interpreta en `servidor.zona` y usa
  `servidor.ahora` para corregir el reloj del teléfono al calcular «hace 2 min».

## `GET tiempo-real`

El `TokenRequest` firmado de Ably para el canal propio. Va al `authCallback`
de `ably_flutter`. El evento `chat` trae `{conv}`: la señal de que hay que
sondear, no el mensaje.

## `ajax/{acción}` (GET o POST)

**Los mismos endpoints del chat web** (`/chat/ajax/{acción}`), con los mismos
parámetros y respuestas, pero sin `csrf_token`. La lista completa, con qué hace
cada uno, está en `docs/INVENTARIO.md`. Los del núcleo:

- `conversaciones`, `poll`, `mensajes`
- `enviar` (con `cliente_uuid` para no duplicar), `leidos`, `escribiendo`
- `reaccionar`, `fijar_mensaje`, `eliminar_mensaje`, `reenviar_mensaje`
- `upload`, `buscar_contactos`, `grupos`, `miembros`, `conv_detalle`
- `carpetas`, `preferencias`, `menciones`

## `GET archivo/{id}`

Los adjuntos: fotos, videos y documentos. El cargador de imágenes de la app
manda la cabecera `Authorization`, igual que las demás peticiones.

## Límite de peticiones

300 por minuto por teléfono. El sondeo del chat pide cada 3,5 s, y al abrir se
precargan 8 chats.

## Lo que se montó con el token en las fases 4 a 8 (22 oct 2026)

Fuera de `ajax/*`, las rutas de `routes/chat_app.php` son los **mismos
métodos** que usa la web, con el token. Lo que escribe fuera de `chat/*` lleva
además `BloqueoPorCierrePendiente` (423), como en el navegador.

| Para qué | Rutas |
|---|---|
| Versión y descarga del APK (fase 8) | `GET version`, `GET descargar` |
| Avisos con la app cerrada (fase 4) | `POST avisos/registrar` |
| Mi panel, el aviso propio, Metas y el Proceso (fase 7) | `GET mi-panel/datos`, `GET/POST mi-panel/mi-aviso` (+ `anular`, `deshacer`), `GET mi-panel/metas/inicio` (con `filtros` y `hoy`) y `/datos`; «Venta de filtros» (0.9.7, 28 oct): `GET mi-panel/metas/filtros?desde=&hasta=` (sin tope: todos los filtros de cada vendedor y del top; `mas_productos` siempre 0), `GET mi-panel/metas/filtros/facturas?producto=&vendedor=&desde=&hasta=` (`vendedor` opcional: sin él, las de todos los que mira; 404 si el producto no es del negocio) y `GET mi-panel/metas/filtros/factura/{id}` (la factura entera; 404 si no es una venta con filtros) — solo gerentes con equipo y Admin, 403 `{success:false, msg}` a los demás o con un vendedor fuera de su equipo; contestan `success`, no `ok`; sin el bloqueo por cierre (solo leen), `GET mi-panel/proceso/inicio`, `/datos` y `/{id}`, `POST mi-panel/proceso/{id}/apartar` y `/entregar`; «Carga de compra» y «Descarga de inventario» (27 oct): `GET mi-panel/inventario/{carga,descarga}/inicio`, `/datos` y `/{id}`, `POST …/{id}/accion`; «Verificar y cargar como compra» nativo (0.9.7, 28 oct): `GET mi-panel/inventario/carga/{id}/compra` (el borrador; con `no_soportado`, la pantalla web), `POST …/compra/calcular` (JSON: la cuenta de `LineaCompra`), `GET …/compra/productos?q=`, `…/compra/producto?variation_id=&proveedor=`, `…/compra/proveedores?q=`, y `POST …/compra` (multipart: `datos` en JSON, `documentos[]`, `fotos[]`; 422 con `errores{campo:{paso,msg}}`; lleva el bloqueo, 423) |
| Asistencias de RRHH y el ranking (fase 7) | `GET mi-panel/asistencias/datos`, `/resumen`, `/ranking/datos`, `/ranking/persona/{id}`; `POST …/avisos`, `…/avisos/{id}/resolver`, `…/faltas`, `…/entradas`, `…/marcas`, `…/sin-salida`, `…/quitar-justificacion`, `…/deshacer` |
| «Cashea» de Mi panel (0.9.8, 29 oct 2026), a quien tiene `cashea.view` (`datos.secciones.cashea`) | `GET mi-panel/cashea/inicio` → `{ok, ubicaciones[{id,nombre}], puede_pagar, decimal, hoy}`; `GET mi-panel/cashea/resumen` → `{total, vencido, vencido_semanas}` (el botón; sin `ok`); los métodos de `CasheaController` con los filtros de la web (`periodo`, `ref`, `desde`, `hasta`, `semana`, `ubicacion`, `q`): `GET mi-panel/cashea/datos`, `/facturas` (`pagina`), `/pagos` (con `semanas_con_saldo`), `/tasa?fecha=`, `/semana/{lunes}/pdf`, `/reporte/pdf` y `/excel` (contestan sin `ok` ni `success`). Con `ubicacion`, `datos` trae `estimado: true` y su deuda, sus semanas y `cuenta` son los de esa tienda (lo financiado exacto, lo pagado estimado); en `/pagos` cada pago lleva `estimado{usd,bs}` y cada semana suya `estimado`, y el PDF de la semana sale de ella; `semanas_con_saldo` y `resumen` son siempre del grupo. `POST mi-panel/cashea/pagos` (multipart: `fecha`, `referencia`, `monto_bs`, `tasa`, `nota`, `soporte` y `reparto[<lunes>]`, los montos como TEXTO sin miles y con el `decimal` del inicio, porque los lee `num_uf()`; `{success, msg, id}`; 422 con `msg` o con `errors`; 403 sin `cashea.pagos`; lleva el bloqueo, 423) |
| Las fotos de asistencia | `GET rrhh/uploads/{ruta}` (`urlFotoRrhh` reescribe las de `/uploads/...`) |
| Los pasos del pedido (fase 5) | `POST sales-order/{id}/authorize`, `/deny`, `/advance-status`, `/apartar`, `/verificar` (piden `X-Requested-With`) |
| Los comentarios de las fichas (fase 5) | `POST avisos/mios/{tipo}`, `GET avisos/hilos/{tipo}/{id}`, `POST avisos/hilo/{id}/comentar`, `GET avisos/hilo/{id}/anteriores`, `POST avisos/comentario/{id}/reaccionar` |
| La campana de notificaciones (0.9.7, 28 oct 2026), sin el bloqueo a propósito (marcar leído no toca el negocio) | `GET notificaciones` → `{success, no_leidas, items[]}`, las 40 últimas, cada una con `id` (uuid), `msg` (ya en texto), `icono` (emoji), `link`, `leida`, `fecha` (`d/m/Y H:i`), `conv` y `mensaje` (la ficha del pedido en un grupo), `entidad_tipo` y `entidad_id` (sus comentarios); `POST notificaciones/{id}/leer`, `POST notificaciones/leer-todas`. Los de la campana del chat web (`NotificacionController`) |
| «Pasar a pedido» una cotización | `POST rutas/cotizacion/{id}/a-pedido` |
| Observación y catálogo (fase 6) | `GET observaciones/escribir`, `POST observaciones/crear`; `GET catalogo/inicio`, `GET catalogo/productos` |
| «Solicitar descuento» (27 oct 2026), sin el bloqueo a propósito (en la web vive bajo `chat/*`) | `GET descuento/clientes` (`?q=`: vacío, los que deben primero), `GET descuento/cliente/{id}` (`facturas[]` con `vencida`, `valery`, `con_lineas`, `desc_pendiente`), `GET descuento/cliente/{id}/factura?numero=` (`factura`, `lineas[]` con `precio` de lista y `actual` de hoy, `contenido`), `POST descuento` (JSON: `contact_id`, `invoice_no`, `tipo` general\|producto, `observacion`, `conversacion_id`, y `pct` + `monto` o `detalle[]` {`line_id`, `pct`}) → `{success, id, monto, msg, ficha_en}`; un rechazo, 422 con `msg` |
| Cierre de cajas (fase 6), sin el bloqueo a propósito | `GET caja-tienda/chat/lista` (`?ver=recibidos&desde=&hasta=`), `GET caja-tienda/chat/cierres/{id}`, `POST caja-tienda/chat/cierres/{id}` (JSON: `accion`, `ok[]`, `rechazados[]`, `observacion`, `conv`) |
| Mi planificación y Panel del equipo (fase 6) | `GET planificacion/chat/inicio`, `/datos`, `/equipo`; `POST planificacion/tareas`, `/dia`, `tareas/{id}` (`_method` PUT o DELETE), `tareas/{id}/estado`, `/fijar`, `/posponer`, `/observaciones`, `tareas/{id}/subtareas`, `subtareas/{id}` (PUT o DELETE), `subtareas/{id}/estado`, `/posponer`, `/observaciones`, `series/{id}/ocurrencias` |
| Mis clientes (fase 6) | `GET rutas/chat/inicio`, `/mi-ruta` (`?fecha=&vendedor_id=`), `/mis-clientes` (`?filtro=&sin_visita=&buscar=&pagina=`), `/ruta-asignada`, `/calendario`, `/mis-pedidos` (`?filtro=`), `/ficha/{cliente}`, `/historial/{cliente}`, `/deuda/{cliente}`, `/documento/{transaccion}`; `POST rutas/mi-ruta/armar` (`contactos[]`) |
| La visita (fase 6) | `GET rutas/evaluar/{cliente}/datos` (`?parada=`); `POST rutas/evaluar/{cliente}` (multipart: `tipo`, `checklist_json`, `latitud`, `longitud`, `fotos[]`, `obs_factura[]`, `resultado`, `nota_visita`, `observacion`, `confirmo_ubicacion`, `guardar_ubicacion`, `es_entrega`, `link_entrega`, `parada_id`, `chat_conv`); `POST …/factura/{factura}/observacion`, `…/descuento-especial`; `POST rutas/planificadas/{ruta}/clientes/{parada}/llegada` |
| Planificar rutas (fase 6) | `GET rutas/chat/planificar` (`?desde=&hasta=&ruta=`), `GET rutas/search-contacto` (`?term=&gerente_id=&excluir[]=`); `POST rutas/planificadas` (`_method` PUT o DELETE en `rutas/planificadas/{id}`), `POST rutas/planificadas/{id}/activa` |
| El POS: solicitud de POP y de comodato, nuevo pedido, cotización y vender (fase 6) | `GET pos/inicio` (`?tipo=pop\|comodato\|pedido\|cotizacion\|venta`), `GET pos/productos` (`?location_id=&term=&page=&tipo=`, siempre con `formato=json`), `GET pos/clientes` (`?q=`); `POST pos/carrito` (JSON, solo calcula), `POST pos/guardar` (JSON), `POST pos/caja` (`location_id`, `monto`: abre la caja) |

Las herramientas de gastos (`ajax/form_data`, `ajax/ejecutar_integracion`),
el cobro (`ajax/cobro`) y publicar del catálogo (`ajax/catalogo_publicar`)
van por `ajax/*`. Lo que no perdonan está en el código de cada pantalla
(`lib/pantallas/tramite_nuevo.dart`, `cobro_estado.dart`,
`catalogo_chat.dart`): `payload` con corchetes y nunca como JSON, los montos
sin separador de miles, `variation_ids` separados por comas.

**El cobro en efectivo y «Ver factura» (0.9.37; servidor del 13 nov 2026,
`App\Cxc2\RecibidoEfectivo`)**: la ficha del cobro (en el mensaje, en `estado`,
en `detalle` y en la respuesta de `recibir`) trae `recibido`: null si el cobro no
lleva ese paso, o `{pendiente, por, fecha, nota, puede}`. `puede` es de quien
mira: lo ponen `estado` y `detalle`, y en el mensaje viene en false. La tarjeta
pinta el paso «Recibido» entre Registrado y Verificado (hecho con `fecha`, o si
ya está verificado o procesado), «Efectivo por recibir en Administración» con
`pendiente` y, con `puede`, «Marcar como recibido», que pregunta antes y manda
`POST ajax/cobro` con `accion=recibir` e `id` → `{ok, msg, cobro}` (403, 404 o
422 con `error`). No pide la herramienta de cobros: lo usa Administración, que
recibe la ficha por la regla. «Ver factura» (una por factura, hasta tres) pide
`GET ajax/cobro?accion=factura_impresa&id=&numero=` → `{ok, url}` y abre esa
factura impresa (`show_invoice`) como las demás páginas del sistema; el
historial de la factura (`factura_del_cobro`) pasa a llamarse «Historial de la
factura». Sin la clave `recibido` (un servidor de antes), la ficha queda como en
la 0.9.36, con «Ver la factura» y sin «Ver factura».

**La visita**: el `checklist_json` tiene la forma de `recoger()` de la web y
el servidor lo vuelve a mirar (`Visita::faltantes`, `puntuar`,
`preguntaFacturaVencida`): lo arma `VisitaEstado.recoger()` y lo fija
`test/fase6_rutas_test.dart`. Sin ubicación o sin foto, 422. El pedido, la
solicitud de POP y el cobro de la visita se hacen en el navegador (`url_pedido`,
`url_pedido_pop`, `url_cobro`): quedan atados a la visita por cliente, usuario
y mes (`PedidoDeVisita::sellar`), y al volver a la app se releen los
`comprobantes`. La llegada pide la ruta de la parada: desde la cartera solo se
conoce si el cliente está pendiente en la ruta de hoy.

**El POS: el teléfono no manda precios.** `SellPosController::store()` graba el
precio que le llega, así que la app solo manda qué producto, cuántos, qué PD o
PM eligió (`tipo_precio`), si es caja o bulto (`empaque`) y si la cantidad la
tocó la persona (`editada`, para el paso solo al precio mayor). El servidor
pinta la fila con el mismo código que la del POS web (`App\PosApp\Fila`, que
fija `ChatAppPosFilaTest` contra el HTML de `sale_pos/product_row`), suma el
carrito (`App\PosApp\Carrito`) y arma el formulario del POS
(`App\PosApp\FormularioPos`). `pos/carrito` contesta `lineas[]` con
`precio`, `total`, `opciones[]` y `empaques[]`, más `errores[]`, `descuento`
(`puede`, `tope`: `null` es sin tope), `subtotal` y `total`: la pantalla pinta
eso y nunca suma por su cuenta. La solicitud de POP y la de comodato van a 0 y
enseñan el costo (el PD1). Fuera por ahora: los descuentos por línea
(Descuento por producto y Desc. 2).

**Vender**: es el carrito del pedido más el cobro (`App\PosApp\Cobro`). La
app manda `pagos[]` con `metodo` y `monto` **en la moneda del método** (Bs si
el método es en Bs: tarjeta, transferencia, Bs efectivo, biopago, pago móvil,
los dos bancos nuevos), más `referencia` y `punto_venta_id` cuando el método
los pide, y `anticipo` si lo de más queda como saldo del cliente. `pos/carrito`
con `tipo=venta` devuelve además `cobro`: la `tasa` de la venta (la mezcla de
`get_tasa_efectiva` si el usuario tiene BCV y USDT), cada pago en `usd`,
`pagado`, `faltante`, `sobrante`, `estado`, los `metodos` y `puntos` de la
tienda, `bloqueos[]` (lo que `store()` rechazaría) y `avisos[]`. Guardar manda
también la `tasa` que se vio y contesta 409 con `codigo`: `sin_caja` (abrirla
con `pos/caja`), `tasa` (cambió: revisar los Bs) o `stock` (vende más de lo
que hay: reenviar con `confirmar_stock`); el cuerpo trae el carrito nuevo. Sin
respuesta tras enviar NO se reintenta solo: la venta pudo quedar registrada.
Una venta no deja ficha en el grupo; devuelve `venta` (`id`, `folio`, `total`,
`url` de la factura pública). El saldo a favor como método de pago y el Desc. 2
de pronto pago siguen en la web.

**Cashea en el cobro (0.9.36)**: el método Cashea (`custom_pay_1`) es un candado,
no un precio (`App\Ventas\VentaCashea`). La app lo trata aparte solo si `cobro`
trae `cashea` (`metodo`, `disponible`, `motivos[]`, `pct_maximo`, `pct_minimo`,
`maximo`, `minimo`, `propuesto`, `financia`, `inicial`; los montos en $): sin
`disponible` no deja elegirlo y enseña los `motivos`; elegido, la fila toma
`propuesto` (el 60 %) y la inicial «sin tocar» se rehace con el resto; al
teclear no pasa de `maximo` y al salir del campo no baja de `minimo`; si cambia
el total, vuelve a `propuesto`; el total enseña `financia` e `inicial`. Lo que
`store()` rechazaría (sin monto, sin inicial, el tope, la orden) llega en
`bloqueos`, con cualquier fila Cashea en `pagos[]` aunque su monto sea 0. El
campo de la orden toma su pista de `metodos[].ayuda` y acepta solo números y
«/». Sin el bloque, Cashea es un método más, como hasta la 0.9.35. La app no
manda nada nuevo: `pagos[]` con `metodo`, `monto` y `referencia` (la orden).

**Promociones (0.9.36)**: el botón del catálogo manda `promociones=1` a
`pos/productos` (`App\Ventas\PromocionesDelPos`, en producción desde el 9 nov
2026): solo los combos y lo marcado «¿Es promoción?», a la venta → «Sin precio»
→ agotadas, todas en la página 1 (`hay_mas` false). Sale en el pedido, la
cotización y la venta, salvo que `pos/inicio` diga `promociones: false` (el
negocio no tiene ninguna).

**Facturar un pedido** (27 oct 2026, `App\PosApp\FacturarPedido`): es «Vender»
con el pedido, como el POS web con `?so_id=`. `GET pos/inicio?tipo=venta&pedido=<id>`
trae `pedido` (`folio`, `bloqueado`, `material`, `cliente`, `condicion`,
`moneda`, `dias`, `nota`, `descuento_pct`, `puede_credito` y `lineas[]` con
`so_line_id`, `cantidad`, `pendiente` y `producto`), con la tienda del pedido y
`cambia_ubicacion: false`; 403 si el rol no factura y 422 si el pedido ya no está
por facturar. `pos/carrito` y `pos/guardar` llevan `pedido_id` y, en cada línea,
su `so_line_id`: la línea cobra lo del pedido (sin `opciones`), no pasa de
`pendiente` y no entra otro producto; el cliente es el del pedido. `descuento`
trae `editable` (solo el Admin, si el pedido está autorizado), `del_pedido` y
`recortado` (el del pedido no cabe en el tope de quien factura). Guardar acepta
`a_credito` («Totalizar Pedido», sin pagos; 403 sin `puede_credito`) y `conv`,
donde la ficha del pedido pasa a Facturado; un POP o un comodato va siempre sin
cobro, en 0. Contesta además `pedido` (`folio`, `estado`).

**Las rutas de entrega por lo que les falta, y el cambio de chofer** (12 nov
2026, `App\Entregas\Recorrido::senas` y `CambioDeChofer`): cada estado se llama
por lo que le falta (`Ruta::NOMBRES`: `cerrada` «Por aceptar», `aceptada` «Por
cargar», `en_curso` «Por entregar», «Abierta», «Terminada») y la app agrupa por
`estado`, con sus nombres, colores y ayudas fijos (`lib/ui/rutas_comun.dart`).
`mis_rutas[]` del inicio del proceso, `GET mi-panel/rutas/mias` y `rutas[]` de
`GET mi-panel/rutas/panel?chofer=ID` traen las señas: `clientes` (sin repetir, en
el orden de las paradas), `facturas`, `folios` (se enseñan solo sin facturas),
`asigno`, `asignada` («dd/mm HH:MM») y `cambia_chofer`; la lista de choferes (el
panel sin `chofer`) no las trae: ahí cada estado lleva su cuenta. `GET
mi-panel/rutas/{id}` trae además `chofer_id`, `arma` y `no_cambia_por` (null: se
puede). Cambiar el chofer es de quien arma rutas (`rutas_panel.todos` o
`ruta.arma`; a los demás, 403): `GET mi-panel/rutas/{id}/chofer` → `{ruta (el
resumen con sus señas y chofer), no_cambia_por, gente[{id, nombre, chofer, foto,
vehiculo, rutas[]}]}`, y `POST mi-panel/rutas/{id}/chofer` con `chofer_id` →
`{success:1, msg, ruta}` o `{success:0, msg}` (422 sin `chofer_id`). La que ya le
llegó a alguien vuelve a «Por aceptar» a nombre del nuevo, que recibe el push
`ruta_nueva`; quien la tenía ya no la ve (403 al abrirla: la llamada y la ruta se
cierran solas). A quien la tenía le llega además `ruta_retirada` (servidor
8b03f8a0; solo datos: `ruta`, `titulo` «Ruta reasignada», `cuerpo` y `texto`,
`conv` 0): la app calla la llamada de esa ruta (`idRuta + ruta`) y avisa como un
aviso normal (canal `mensajes`, `idRutaRetirada + ruta`; tocarlo no abre ninguna
llamada). Con la app delante, la llamada y la ruta de esa ruta se cierran con el
aviso y el inicio y el panel se ponen al día (`AvisosPush.rutasRetiradas`); con la
app en el fondo, al volver, la llamada, la ruta por aceptar o por cargar y el
inicio se vuelven a leer. Las 0.9.36 y anteriores lo ignoran (sin `conv`). Sin las
claves nuevas (un servidor de antes), la tarjeta sale con su nombre y su cuenta,
como en la 0.9.36, y sin el botón.

**Planificación**: los `usuario_id` son de `sigeh_usuarios` (el `yo.id` del
inicio o los `miembros[].id` del equipo), nunca de `users`. Editar borra lo que
no se manda, y nada es idempotente (completar otra vez cobra otra vez el
retraso; posponer cuesta 10 puntos cada vez): no se reintenta solo. Un fallo
del negocio llega como 200 con `success: 0` (`exigirExito` lo convierte en
error).

**Errores de Asistencias**: `{ok:false, codigo, mensaje, sugerencia, persona}`
con 422/409/403/404. `ApiError.cuerpo` trae la respuesta entera: la hoja de
una hora enseña el botón de la `sugerencia` («Usar 5:30 pm») y un `conflicto`
repinta la tarjeta como recibo neutro. Las escrituras de Asistencias van en
JSON (`Api.postJson`): `fechas` y `versiones` son listas y mapas.

## Fotos y cambiar de cuenta (26 oct 2026)

**Fotos de perfil y de grupo** (`ajax/fotos`). La de perfil es la del usuario
del sistema (`media` de Ultimate POS); cada una que se pone queda en el
historial (`usuario_fotos_perfil`).

| Acción | Qué hace |
|---|---|
| `GET accion=mapa` | `{fotos: {usuario_id: ruta}, firma}` de todo el negocio. El sondeo trae `fotos_firma`: si cambia, se pide otra vez |
| `GET accion=historial&usuario=ID` | Las fotos de perfil de alguien, la vigente primero |
| `POST accion=perfil` + archivo `foto` | Pone la propia (el servidor la endereza, la recorta cuadrada y la deja en 720 px) |
| `POST accion=eliminar_perfil&id=ID` / `accion=quitar_perfil` | Quitar una del historial / la vigente (vuelve la anterior) |
| `POST accion=grupo&conversacion_id=ID` + `foto`, o `accion=quitar_grupo` | La del grupo: solo quien lo administra (`puede_foto` en `conv_detalle`) |

Las rutas son relativas (`/uploads/...`), nunca absolutas.

**Cambiar de cuenta** (solo el Admin del negocio, desde su propia cuenta). El
`arranque` trae `cuenta: {dispositivo_id, principal, puede_cambiar,
suplantada_por, desde}`.

- `GET cuentas/usuarios?q=`: `usuarios[]` (`id`, `nombre`, `username`,
  `foto`, `rol`, `puede`, `motivo`) y `hay_mas`, hasta 40. Va siempre con el
  token del teléfono del Admin (`Api.getCon`), también estando dentro de otra
  cuenta.
- `POST cuentas/entrar` con `usuario_id`: `{token, dispositivo_id, usuario,
  suplantado_por}`. El token se da UNA vez; desde ahí la app usa ese token para
  todo y es esa persona: lee, escribe y marca como leído por ella. El servidor
  anota todo a nombre del Admin.
- `POST cuentas/salir`: con el token de la cuenta, sale de ella. Con el del
  teléfono, `{dispositivo_id}` o `{todas: true}`.
- Dentro de otra cuenta el token de Firebase **no** se manda
  (`avisos/registrar`): los avisos siguen llegando al teléfono del Admin, y al
  tocar uno la app vuelve primero a su cuenta.
- Un 401 que llega con un token que ya no es el de la sesión (se cambió de
  cuenta mientras iba la petición) no saca de nada (`Api._leer`).

## Conteo de inventario y «📷 Reconocer» (0.9.37, 12 nov 2026)

**Anular por Dirección** (`App\Conteos\Anulacion`). La tarjeta y la hoja de
`mi-panel/conteos` traen `anulacion` (`quien`, `cuando`, `motivo`, `detalle`:
lo que se reversó) y `solicitud_anulacion` (`quien`, `cuando`, `motivo`), null
si no hay; si algún día llega `rechazo_anulacion` (la forma de
`Anulacion::rechazo`), la hoja lo enseña. Un anulado viene con `estado.detalle`
vacío y `totales.deuda` en 0: la barra de fases no marca nada hecho, «Lo que ha
pasado» no lleva «Ahora» y no se habla de deuda. Los cuatro botones (`anular`,
`aprobar_anulacion`, `rechazar_anulacion`, `solicitar_anulacion`) llegan solo
en la hoja y van por `accion` + `nota`; anular y pedirla, en su bloque al final
(como la web), no en el pie.

**Terminar con todo lo de la tienda contado**: cada `POST inventory-counts`
(`store()`) contesta `por_contar` (`{mas, menos}`), y la pantalla de contar pone
al día lo de la tienda sin agregar; la hoja de Mi panel no deja terminar con
`por_contar` > 0. **«💾 Guardar borrador»**: guarda lo pendiente como siempre y
después manda lo que hay con `soporte: 1`; la respuesta trae `soporte`
(`enviado`, `reciente`, `sin_grupo`, `cerrado` o `error`). El autoguardado nunca
lo manda.

**Como mucho dos «Contando»**: `GET mi-panel/conteos/contar` (sin número)
contesta 403 con el porqué en `msg`; la portada de la herramienta
(`mi-panel/conteo-inventario`) lo trae en `tope` y apaga «Empezar».

**Reconocer el producto** (`App\Productos\HuellasDeFotos`):

- `GET mi-panel/conteos/reconocer?conteo=<id>` (o `?ubicacion=<id>` para uno
  nuevo) `[&desde=<hasta anterior>]` → `{success, modelo, version, dim,
  ubicacion_id, hasta, completo, ids[], productos[{id, variaciones[], nombre,
  sku, marca, foto, huellas[]}]}`, cada huella en base64 de 1.024 bytes int8. La
  app las guarda por tienda (`HuellasDeTienda`, en `AlmacenLocal`) y la vez
  siguiente pide solo lo cambiado; `ids` va entero. Otro `modelo` o `version`:
  «actualiza la app».
- La huella de una foto la calcula el MISMO `huella_producto.js` de la web, con
  TensorFlow.js 4.22.0 y MobileNet V3 Small, en un WebView sin pantalla
  (`lib/reconocer/motor_huellas.dart`). Se bajan una vez (unos 4 MB) de
  `/js/huella_producto.js` y `/assets/reconocer/…`; los dos `.wasm` van en
  `assets/wasm`. Sin WebGL y con lienzos de procesador: coseno ≥ 0,998 contra
  las huellas de producción con la misma foto (283 fotos).
- `POST codigos-barras/huellas` con `{huellas:[{producto, orden, archivo,
  modelo, version, vector}]}` (hasta 30): tras guardar fotos en «Códigos de
  barras», sin estorbar (lo que falle, lo prepara el Admin).
- El modo «Código de barras» usa la búsqueda del conteo
  (`inventory-counts/search-product`); con `opciones`, se elige la
  presentación (también al escribir el código en «Buscar»).

## Tareas asignadas (0.9.38, 13 nov 2026)

Mi panel trae `datos.secciones.tareas` (solo a la app desde la 0.9.38,
`MiPanelAppController::APP_CON_TAREAS`) y, arriba, `tareas_resumen`
(`{pendientes, vencidas, prorrogas, equipo_vencidas}`, null si no le sale). El
cuadro va después de Asistencias, como en la web: el número son las mías por
hacer y la píldora roja la primera que aplique («N vencidas», «N piden tiempo»,
«N del equipo vencidas»).

Las rutas son las `mi-panel/tareas*` de `routes/chat_app.php`, a los MISMOS
métodos de `TareasController` (`lib/estado/tareas_estado.dart`):

- `GET mi-panel/tareas` → `{ok, ahora, yo, es_admin, puede_asignar, equipo[],
  mias[], del_equipo[], prorrogas[], gestiona_equipos, equipos[], todos[],
  limites}` (`App\Tareas\Vista::paraLaPantalla`). `prorrogas[]` son TAREAS (cada
  una con su `prorroga` pendiente), no prórrogas sueltas. `equipo[]` puede traer
  nulos: se saltan. La `foto` de una persona es la ruta del chat
  (`/uploads/media/…`, la de `Avatar`), no una URL; las `fotos` de lo hecho sí
  son URL.
- Escrituras, todas `x-www-form-urlencoded` salvo marcar hecha; las listas van
  con índice (`para[0]`, `miembros[0]`), como el resto de la app:
  `POST mi-panel/tareas` (`para[]`, `titulo`, `detalle`, `vence`),
  `{id}/editar` (`titulo`, `detalle`, `vence`), `{id}/cancelar` (`motivo`),
  `{id}/hecha` (multipart: `nota` y `fotos[]`, hasta `max_fotos`, achicadas a
  1600 px y JPEG 82 %), `{id}/prorroga` (`hasta`, `motivo`),
  `prorrogas/{id}/resolver` (`acepta` 1/0 y `respuesta` al rechazar) y
  `equipos` (`coordinador`, `miembros[]` o `deshacer: 1`).
- Las horas que se mandan son `Y-m-d\TH:i` en la hora de Caracas
  (`Tareas::leerHora`). La app la saca del desfase de `ahora` («-04:00»), no del
  huso del teléfono.
- Con ok, la respuesta trae `datos` (lo mismo que el GET) y se repinta sin otra
  vuelta. Un error de `TareasController` llega como 4xx con `{ok:false, msg}` y
  se enseña tal cual; un 404 de `findOrFail` llega en inglés (`message`) y la app
  lo dice en español y pone la lista al día.
- La urgencia y la cuenta regresiva se calculan en el teléfono cada 30 s con la
  hora del servidor (`ahora` − reloj del teléfono): `vence_en`,
  `por_vencer_desde` y `asignada_en`, como `T.urgencia`, `T.dur` y `T.fraccion`
  de la web.
- Los avisos llegan como texto al chat «Tú», sin ficha: no hay nada que tocar en
  el chat.

## Transferencias en el Proceso y su ficha (0.9.44, 19 nov 2026)

Las transferencias de stock salen en el Proceso de facturación junto a los
pedidos (`App\Traslados\EnElProceso`). El servidor solo las manda desde la
0.9.44 (`EnElProceso::APP_CON_TRASLADOS`, por la cabecera `X-App-Version`): a
una app de antes, ni filas, ni la pestaña «Rechazadas», ni el número.

- `GET mi-panel/proceso/inicio` trae `traslados` (bool). Con true, la lista
  lleva el filtro Todo / Pedidos / Transferencias: `GET mi-panel/proceso/datos`
  con `clase=todos|pedidos|traslados`, y `conteos_vista` con los números de
  las pestañas ya filtrados. Lo elegido se recuerda mientras la app está
  abierta, como el `sessionStorage` de la web.
- Una fila de traslado tiene las MISMAS claves que la de un pedido, con
  `clase: 'traslado'`, su bloque `traslado` (`origen`, `destino`, `lineas`,
  `rechazo`, `ver_url`) y `tipo` en null. **Nunca se mira `tipo`**: la app lo
  pinta como POP o «0 al cliente». Sus acciones tienen claves propias:
  `autorizar_traslado`, `reenviar_traslado`, `facturar_traslado`,
  `apartar_traslado` y `verificar_traslado`. `armar_ruta` y `entregar` son las
  de un pedido, porque sus puertas ya saben de traslados.
- `GET mi-panel/proceso/{id}` de un traslado devuelve `EnElProceso::detalle`:
  `origen` y `destino` como `{id, nombre, como}`, `lineas[]` (con `cantidad` ya
  escrita, `unidad`, `entrada`, `precio` al P1, `hay`, `alcanza`, `apartado`,
  `ok`, `nota`), `faltan`, `rechazo`, `devuelto`, `fotos`, `historial` (lo más
  viejo primero), `puede` (`autorizar`, `rechazar`, `reenviar`, `facturar`,
  `apartar`, `verificar`) y `factura_url`. Si `puede` ya no deja el paso
  pedido, la hoja solo se ve (`lib/pantallas/proceso_traslado.dart`).
- `POST mi-panel/proceso/traslado/{id}/{accion}` contesta `{success, msg}`, con
  422 si no se pudo:
  - `autorizar`: lo factura; no se puede si `faltan` > 0.
  - `rechazar`: con `motivo`; la app pide al menos 5 letras.
  - `reenviar`, `facturar`.
  - `apartar`: `lineas` en JSON `{línea: {apartado}}`, `notas` y `confirmar`
    (0 = avance). Con `confirmar=1`, multipart con `foto_factura` y `fotos[]`
    (1 a 10).
  - `verificar`: `lineas` en JSON `{línea: {ok, nota}}`, `notas` y
    `decision=aprobar|rechazar`. Aprobada, se arma la ruta ahí mismo, como en
    un pedido.
- La de un traslado en camino que no va en ruta se entrega por
  `POST mi-panel/proceso/{id}/entregar` (multipart `fotos[]`), que con un
  traslado llama a `EnRuta::entregar`.
- La factura del traslado se baja con el token en
  `formatos/traslado/{id}/pdf`, la ruta de la app del PDF del conteo (desde el
  19 nov 2026 también la abre quien ve el traslado en el Proceso). La
  `factura_url` que traen la fila, el detalle y la ficha es de la web: no se
  abre con el token. «Ver en Transferencias» y «Corregir en Transferencias»
  son pantallas web con sesión y no van en la app: «Detalle» abre la hoja sin
  acciones.
- **Rutas**: `GET mi-panel/rutas/pedido/{id}` de un traslado trae
  `entrega.tienda` (el nombre de la tienda destino), y la hoja de armar ruta
  habla de la tienda. Las paradas de `mi-panel/rutas/{id}` traen
  `traslado: true`: su número es «🔁 Transferencia …» y la factura firmada la
  firma la tienda.
- **La ficha del chat** (`entidad_tipo: 'traslado'`, `AvisoTraslado::ficha`):
  `TipoFicha.traslado`, pintada del snapshot (`lib/ui/ficha_traslado.dart`).
  Lleva `origen` y `destino` como texto, la línea de seis `pasos` con su
  `paso`, `alerta` (borde ámbar), `sigue`, `motivo`, `fotos` (relativas),
  hasta cuatro `productos` y `mas`, y `total` ya escrito. «Abrir en el
  Proceso» lee su enlace `proceso`
  (`/chat/mi-panel/proceso?paso=…&vista=…&clase=traslados&buscar=…`) y abre
  ese paso con su pestaña, su filtro y su número buscado. Sus comentarios van
  por `avisos/hilos/traslado/{id}`.

## Los días de crédito y los historiales en orden (0.9.45, 20 nov 2026)

`negociacion` (`resumen.negociacion` del detalle del Proceso y
`pedido.negociacion` de la ficha, `App\Chat\PedidosChat`) trae `condicion`
(`contado` o `credito`), `moneda` y `base`. A crédito trae además
`dias_credito` (int, o null si el vendedor no los puso) y `plazo` («15 días»,
«1 mes», o null). Para las apps de antes, `base` los lleva al final: «Crédito ·
Divisa · 15 días» o «Crédito · Divisa · ⚠ sin días de crédito».

- La Verificación de negociación los enseña aparte (`diasDeCredito` de
  `lib/pantallas/paso_pedido.dart`): el título sin ese final, y la fila «Días
  de crédito» o el aviso ámbar «El vendedor no puso los días de crédito». Sin
  la clave `dias_credito`, todo queda como antes.
- La cuenta del pedido (`TotalesPedido`) pinta `base` entera. Si es larga, se
  parte ella y la etiqueta «🤝 Negociación» queda en una línea.
- Los `historial` llegan del más viejo al más nuevo, por id, y se pintan así,
  de arriba hacia abajo: ficha del pedido, paso del Proceso, traslado y
  devolución. Cargas y descargas (`inventario_panel`) siguen con lo último
  arriba.

## «Observaciones» en Mi panel (0.9.45, 20 nov 2026)

El tablero de `App\Observaciones\Panel` (la web es `chat/observaciones.blade.php`). El servidor lo enciende desde la
0.9.45 (`MiPanelAppController::APP_CON_OBSERVACIONES`).

- **Portada:** `datos.secciones.observaciones` y, arriba, `observaciones_resumen` = `{pendientes, alta}` o null. El
  cuadro 📝 enseña las pendientes y la píldora roja «N altas».
- **Datos:** `GET mi-panel/observaciones` devuelve `ahora`, `alcance` (`todas` o `propias`: subtítulo «Las que
  escribiste»), `puede_resolver`, `yo`, `limites` (`nota_min`, `nota_max`, `max_pendientes`, `max_resueltas`),
  `totales` (`pendientes`, `alta`, `resueltas`, `resueltas_30`), `personas` por id y `observaciones`.
  - Cada observación lleva `id`, `tipo_id`, `tipo`, `categoria`, `origen`, `prioridad`, `descripcion`, `autor`,
    `creada_en`, `fotos` (URL), `comentarios`, `conversacion`, `estado` y `resuelta` (`{en, por, nota}` o null).
  - Llegan hasta 300 pendientes y las 120 resueltas más recientes. Si `totales` dice más, la pantalla lo avisa.
- **Resolver:** `POST mi-panel/observaciones/{id}/resolver` con `nota` (de 3 a 500 letras). Deja «✅ Resuelta: nota»
  en la conversación y le llega al autor.
- **Reabrir:** `POST mi-panel/observaciones/{id}/reabrir`. Las dos contestan `{ok, msg}`: 403 sin permiso, 422 sin
  nota, 404 si no la ve y 409 si ya estaba así.
- **Comentarios:** solo si `conversacion`, con los avisos de siempre (`observacion`, id).
- **Nueva:** `ObservacionNuevaPantalla` con `desdeChat: false`, que no manda `desde_chat` ni `conversacion_id`. Así
  solo les llega a los del tipo, como en la web. Se ofrece solo si `observaciones/escribir` trae tipos.

## «Material de marketing» en Mi panel (0.9.45, 20 nov 2026)

Solo ver y descargar: publicar sigue en la web. El servidor lee el módulo de David con `Api\MarketingAppController`
(74b117c1) y lo enciende desde la 0.9.45 (`MiPanelAppController::APP_CON_MARKETING`), solo si el módulo está arriba.

- **Portada:** `datos.secciones.marketing` y, arriba, `marketing_hoy` (las que tocan publicarse hoy). El cuadro 📣 la
  enseña con la pastilla «para hoy».
- **Datos:** `GET mi-panel/marketing`, con `tipo`, `desde`, `hasta` (Y-m-d) y `page` opcionales. Devuelve `tipos`,
  `pagina`, `hay_mas`, `total`, `hoy` y `publicaciones`, 20 por página y de la más nueva a la más vieja.
  - Cada publicación lleva `id`, `ubicacion`, `texto`, `fecha_publicar`, `creada_en` y `archivos`.
  - Cada archivo lleva `id`, `nombre`, `mime`, `tamano`, `tipo`, `descarga` y `miniatura`; las dos últimas son URL de
    Google Drive.
  - Sin permiso contesta 403, y 404 si el módulo no está.
- **Descargar** abre la URL de Drive fuera de la app. **Compartir** la baja con un cliente HTTP aparte, SIN el token del
  chat (no se le manda a Google), y la pasa a la hoja de compartir con el texto de su publicación. Si Drive contesta su
  página de confirmar (archivos de más de ~100 MB), pide usar «Descargar».
- La miniatura se pide directo a Drive con `Image.network`, sin cabeceras.

## «Egresos por aprobar» en Mi panel y en las fichas del chat (0.9.45, 20 nov 2026)

Todo egreso registrado a mano (Flujo de caja, el chat y la app) nace «Por aprobar»; lo aprueban o lo rechazan, con motivo,
María Figueroa, Fabiola Millán y Henry Maurera (`gastos.aprobar_egresos`, mirado con `hasPermissionTo`: el Admin no lo
tiene por serlo). Las reglas viven en `App\Gastos\AprobacionEgresos` (bae19892); la app solo pinta lo que llega.

- **Portada:** `datos.secciones.egresos` (solo a quien aprueba, desde `MiPanelAppController::APP_CON_EGRESOS = '0.9.45'`)
  y `egresos_por_aprobar` arriba, el número del cuadro 💸 con la pastilla ámbar «por aprobar».
- **Lista:** `GET mi-panel/egresos?estado=por_aprobar|rechazado|aprobado` (`desde`, `hasta` y `buscar` opcionales; la app
  busca en lo que ya llegó, como la web). Devuelve `puede_aprobar`, `cuantos` (`por_aprobar`, `rechazado`,
  `aprobados_hoy`), `hay_mas`, `tope` y `egresos`. Por aprobar llega de lo más viejo a lo más nuevo; lo decidido, lo último
  primero. Sin permiso de ver, 403.
  - Cada egreso: `id`, `tipo` (Egreso o Reembolso), `fecha`, `fecha_iso`, `hora`, `descripcion`, `categoria`, `cuenta`,
    `forma_pago`, `referencia`, `beneficiario`, `observacion`, `bs`, `usd`, `comision`, `tasa`, `registro`, `es_mio`,
    `soportes` (relativas; `.pdf` es PDF y lo demás, foto), `aprobacion` (`estado`, `label`, `por`, `cuando`, `nota`,
    `modulo`, o null), `texto` («Aprobado en Nómina por …») y `puede_decidir`.
- **Decidir:** `POST egresos/{id}/aprobar` y `POST egresos/{id}/rechazar` con `motivo` (5 a 500 letras; corto, 422).
  Devuelven `{ok, msg, egreso}` con el estado como quedó. 403 sin permiso, 404 si ya no existe, 409 si ya se decidió (trae
  `egreso` igual: la app lo guarda para que la ficha deje de ofrecer los botones) y 503 sin la migración.
  - Aprobar en la hoja pasa al siguiente que se puede decidir (`siguienteEgreso`, el `siguienteDe` de la web); sin otro,
    la hoja se cierra.
- **Fichas del chat:** la del movimiento de caja (`gasto` con `formato: movimiento`, tipo Egreso o Reembolso, no
  eliminada) y la del trámite «egreso» (`snapshot.gasto_id` o su `entidad_id`) llevan `FranjaEgreso`: piden el estado de
  HOY a `GET egresos/estados?ids=1,2,3` (hasta 60 en una petición para todas las que se ven, `EstadosEgresos`) y pintan
  «Por aprobar», «Aprobado por …» o «Rechazado por …» con su motivo. Con `puede_decidir`, «Rechazar» (el motivo se escribe
  ahí mismo) y «✓ Aprobar». Lo que no viene en la respuesta no se puede ver y no se pinta. Lo que se decide en Mi panel o en
  otra ficha se ve en todas (se guarda en `EstadosEgresos`); lo que decidan otros, cada 2 minutos con la app a la vista.
- Las fichas que llegan al decidir (`evento` `por_aprobar`, `aprobado` o `rechazado`, con su `emoji` y `color_cab`) son
  fichas `movimiento` de siempre: la app las pinta sin cambios.
