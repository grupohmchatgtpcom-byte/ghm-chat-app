import 'package:flutter/material.dart';

import '../modelos/conversacion.dart';
import '../modelos/util.dart';
import 'apariencia.dart';

/// Las herramientas que la app ya hace por sí misma (fase 6, una por una). Las demás se ofrecen igual y dicen que
/// por ahora se usan desde el chat web.
const herramientasNativas = {'revision_gratis', 'mi_aviso', 'cobro', 'descuento', 'solicitud_pago', 'presupuesto', 'egreso', 'ingreso', 'observacion', 'catalogo', 'mi_planificacion', 'panel_equipo', 'cierre_cajas', 'cierre_tienda', 'devolucion_factura', 'mi_ruta', 'planificar_rutas', 'pedido_pop', 'pedido_comodato', 'pedido', 'cotizacion', 'pos', 'asistencia', 'carga_compra', 'solicitud_traslado', 'descuentos_dia', 'checkin_diario', 'lavado_vehiculo', 'salida_vehiculo', 'carga_combustible', 'descarga_combustible', 'checkin_equipos', 'checkin_llaves', 'checkin_vehiculos', 'cambio_negociacion', 'cambio_retiro_entrega', 'conteo_inventario', 'codigos_barras'};

/// Si el chat tiene el ⊞: los grupos y «Tú»; al admin (`permisos.admin`, el rol `Admin#<negocio>`), también los chats
/// 1 a 1 (11 nov 2026, `App\Chat\HerramientasDelAdmin`). A quien no es admin, un 1 a 1 no le da herramientas.
bool chatConHerramientas(Conversacion c, {required bool admin}) => c.esGrupo || c.esPropia || (admin && c.tipo == 'privada');

/// Lo que da `ajax/integraciones` (o lo guardado en el teléfono): las herramientas del chat y, al admin, que vienen TODAS
/// (`admin_todas`, 11 nov 2026): primero las de este chat y después las demás, cada una con `en_chat = false` y su
/// `aviso`, con el texto de la línea que las separa (`aviso_fuera`). Se pueden usar igual: el servidor deja al admin.
class HerramientasDelChat {
  const HerramientasDelChat({required this.lista, this.adminTodas = false, this.avisoFuera = ''});

  /// La respuesta del servidor, lo guardado desde la 0.9.36 (con las claves del admin) o una lista suelta, que es lo que
  /// se guardaba antes (y lo que se sigue guardando a quien no es admin).
  factory HerramientasDelChat.fromJson(dynamic j) {
    if (j is List) return HerramientasDelChat(lista: aListaDeMapas(j));
    final m = aMapa(j);
    return HerramientasDelChat(lista: aListaDeMapas(m['extensiones']), adminTodas: aBool(m['admin_todas']), avisoFuera: aTexto(m['aviso_fuera']).trim());
  }

  final List<Map<String, dynamic>> lista;
  final bool adminTodas;

  /// «No está en este grupo», «No está en este chat» (1 a 1) o «No está en tu chat personal» («Tú»).
  final String avisoFuera;

  /// Para guardarla en el teléfono: la lista de siempre, o con `admin_todas` y `aviso_fuera` si vienen todas (sin ellas, el
  /// ⊞ sin señal pintaría las de fuera como si fueran del chat).
  Object paraGuardar() => adminTodas ? {'admin_todas': true, 'aviso_fuera': avisoFuera, 'extensiones': lista} : lista;
}

/// Si una herramienta no está activada en este chat y el admin la ve por serlo (`en_chat = false`).
bool herramientaDeFuera(Map<String, dynamic> h) => h['en_chat'] == false;

/// El ⊞ del chat (las herramientas del grupo, o las de «Tú»), como el menú de la web (`ajax/integraciones`): cada
/// una con su icono y su color. Devuelve la clave elegida, o null. [sinRed]: son las guardadas en el teléfono, y lo dice.
/// [adminTodas]: al admin le llegan todas; las que no están en este chat van debajo de una línea con [avisoFuera] y cada
/// una con su pastilla ámbar en la esquina, como la web («⚠ No está en este grupo»). Se tocan y se abren igual.
Future<String?> elegirHerramienta(BuildContext context, List<Map<String, dynamic>> lista, {bool sinRed = false, bool adminTodas = false, String avisoFuera = ''}) {
  final fueraTexto = avisoFuera.isNotEmpty ? avisoFuera : 'No está en este grupo';
  final hayDelChat = lista.any((h) => !herramientaDeFuera(h));
  // La línea va antes de la primera de fuera, y solo si antes hubo alguna del chat (como la web).
  final primeraDeFuera = adminTodas && hayDelChat ? lista.indexWhere(herramientaDeFuera) : -1;
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(hoja).height * 0.8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text('Herramientas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            // Al admin, qué está viendo (el texto de la web).
            if (adminTodas && lista.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(
                  hayDelChat
                      ? 'Como admin ves todas las herramientas. Primero las de este chat; las demás las puedes usar igual:'
                      : 'Como admin puedes usar cualquier herramienta aquí, aunque este chat no la tenga:',
                  style: TextStyle(fontSize: 13, height: 1.35, fontWeight: FontWeight.w500, color: pal.gris),
                ),
              ),
            if (sinRed)
              Container(
                margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF3C7)), borderRadius: BorderRadius.circular(12)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.cloud_off_rounded, size: 18, color: pal.oscuro(const Color(0xFF92400E))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Sin conexión: son las que el teléfono tenía guardadas. «Tomar asistencia» funciona igual y sus marcas suben solas cuando vuelva el internet.',
                        style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(const Color(0xFF92400E))),
                      ),
                    ),
                  ],
                ),
              ),
            if (lista.isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 30),
                child: Text('Este chat no tiene herramientas.', style: TextStyle(color: pal.gris)),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                  itemCount: lista.length,
                  separatorBuilder: (context, i) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final h = lista[i];
                    final clave = aTexto(h['clave']);
                    final puede = h['puede_crear'] != false;
                    final color = aColor(h['color']) ?? pal.azulPrimario;
                    final nativa = herramientasNativas.contains(clave);
                    final fuera = adminTodas && herramientaDeFuera(h);
                    final tarjeta = Opacity(
                      opacity: puede ? 1 : 0.55,
                      child: Material(
                        color: pal.superficie,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => Navigator.of(hoja).pop(puede ? clave : '!$clave'),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
                                  child: Text(aTexto(h['icono']), style: const TextStyle(fontSize: 24)),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(aTexto(h['titulo']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta)),
                                      if (aTexto(h['subtitulo']).isNotEmpty)
                                        Text(aTexto(h['subtitulo']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(color))),
                                      const SizedBox(height: 3),
                                      Text(aTexto(h['descripcion']), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.3)),
                                      if (!puede)
                                        Padding(
                                          padding: EdgeInsets.only(top: 4),
                                          child: Text('Tu rol no puede usarla.', style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFFB91C1C)))),
                                        )
                                      else if (!nativa)
                                        Padding(
                                          padding: EdgeInsets.only(top: 4),
                                          child: Text('Por ahora, desde el chat web.', style: TextStyle(fontSize: 12, color: pal.gris2)),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                    if (!fuera) return tarjeta;
                    // La de fuera: su pastilla en la esquina de arriba, montada sobre el borde (el hueco de arriba la
                    // deja a la vista); y antes de la primera, la línea «… · solo admin».
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (i == primeraDeFuera) _LineaDeFuera(texto: fueraTexto),
                        Padding(
                          padding: const EdgeInsets.only(top: 9),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              tarjeta,
                              Positioned(top: -9, right: 12, child: PastillaDeFuera(texto: aTexto(h['aviso']).trim().isNotEmpty ? aTexto(h['aviso']).trim() : fueraTexto)),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// La línea antes de las herramientas que no están en este chat: «NO ESTÁ EN ESTE GRUPO · SOLO ADMIN», en ámbar entre
/// dos rayas, como la web.
class _LineaDeFuera extends StatelessWidget {
  const _LineaDeFuera({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    final raya = Expanded(child: Container(height: 1, color: pal.claro(const Color(0xFFFCD34D))));
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 2),
      // El texto toma lo suyo (con la letra grande del teléfono, en dos líneas) y las rayas, lo que queda.
      child: LayoutBuilder(
        builder: (context, caja) => Row(
          children: [
            raya,
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: caja.maxWidth > 72 ? caja.maxWidth - 56 : caja.maxWidth),
              child: Text(
                '$texto · solo admin'.toUpperCase(),
                key: const ValueKey('herramientas_linea_fuera'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, height: 1.3, color: pal.oscuro(const Color(0xFF92400E))),
              ),
            ),
            const SizedBox(width: 8),
            raya,
          ],
        ),
      ),
    );
  }
}

/// «⚠ No está en este grupo»: la pastilla ámbar de la esquina de una herramienta que el admin ve por serlo
/// (fondo #fffbeb, letra #92400e, borde #fcd34d, como la web).
class PastillaDeFuera extends StatelessWidget {
  const PastillaDeFuera({super.key, required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFFFFBEB)),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: pal.claro(const Color(0xFFFCD34D))),
        boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Text('⚠ $texto', maxLines: 1, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF92400E)))),
    );
  }
}
