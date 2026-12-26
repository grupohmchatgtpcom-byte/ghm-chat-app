import 'package:flutter/material.dart';

import '../modelos/conversacion.dart';
import '../modelos/util.dart';
import 'apariencia.dart';

/// Las herramientas que la app ya hace por sí misma (fase 6, una por una). Las demás se ofrecen igual y dicen que
/// por ahora se usan desde el chat web.
const herramientasNativas = {'revision_gratis', 'mi_aviso', 'olvido_marca', 'solicitud_deuda', 'cobro', 'descuento', 'solicitud_pago', 'presupuesto', 'egreso', 'ingreso', 'observacion', 'catalogo', 'catalogo_tecno', 'mi_planificacion', 'planificacion_diaria', 'panel_equipo', 'cierre_cajas', 'cierre_tienda', 'devolucion_factura', 'mi_ruta', 'planificar_rutas', 'pedido_pop', 'pedido_comodato', 'pedido', 'cotizacion', 'pos', 'asistencia', 'carga_compra', 'solicitud_ajuste', 'solicitud_traslado', 'descuentos_dia', 'checkin_diario', 'lavado_vehiculo', 'salida_vehiculo', 'carga_combustible', 'descarga_combustible', 'checkin_equipos', 'checkin_llaves', 'checkin_supervisor_tienda', 'checkin_vehiculos', 'cambio_negociacion', 'cambio_retiro_entrega', 'conteo_inventario', 'codigos_barras', 'deuda_colaborador', 'hacer_entrega'};

/// Si el chat tiene el ⊞: los grupos y «Tú»; al admin (`permisos.admin`, el rol `Admin#<negocio>`), también los chats
/// 1 a 1 (11 nov 2026, `App\Chat\HerramientasDelAdmin`). A quien no es admin, un 1 a 1 no le da herramientas.
bool chatConHerramientas(Conversacion c, {required bool admin}) => c.esGrupo || c.esPropia || (admin && c.tipo == 'privada');

/// Herramientas retiradas del menú `+` (`⊞`) del chat porque ahora se disparan automáticamente desde el ERP/POS
/// (p. ej. `verificacion_pago_tienda`, que entra sola desde el POS al cobrar con Transferencia Banesco El Rey).
const herramientasRetiradasDelMenu = {'verificacion_pago_tienda'};

List<Map<String, dynamic>> filtrarHerramientasActivas(List<Map<String, dynamic>> lista) =>
    lista.where((h) => !herramientasRetiradasDelMenu.contains(aTexto(h['clave']).trim())).toList();

/// Lo que da `ajax/integraciones` (o lo guardado en el teléfono): las herramientas del chat y, al admin, que vienen TODAS
/// (`admin_todas`, 11 nov 2026): primero las de este chat y después las demás, cada una con `en_chat = false` y su
/// `aviso`, con el texto de la línea que las separa (`aviso_fuera`). Se pueden usar igual: el servidor deja al admin.
class HerramientasDelChat {
  const HerramientasDelChat({required this.lista, this.adminTodas = false, this.avisoFuera = ''});

  /// La respuesta del servidor, lo guardado desde la 0.9.36 (con las claves del admin) o una lista suelta, que es lo que
  /// se guardaba antes (y lo que se sigue guardando a quien no es admin).
  factory HerramientasDelChat.fromJson(dynamic j) {
    if (j is List) return HerramientasDelChat(lista: filtrarHerramientasActivas(aListaDeMapas(j)));
    final m = aMapa(j);
    return HerramientasDelChat(
      lista: filtrarHerramientasActivas(aListaDeMapas(m['extensiones'])),
      adminTodas: aBool(m['admin_todas']),
      avisoFuera: aTexto(m['aviso_fuera']).trim(),
    );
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

/// Si la herramienta está marcada como favorita por el usuario.
bool herramientaFavorita(Map<String, dynamic> h) => aBool(h['favorita']);

/// Cantidad de veces que el usuario ha usado esta herramienta.
int herramientaUsos(Map<String, dynamic> h) => aInt(h['usos']);

/// Ordena de forma estable:
///  1. Las del chat (`!herramientaDeFuera`) antes que las de fuera (`en_chat == false`).
///  2. Favoritas primero.
///  3. Mayor cantidad de usos frecuentes (`usos` descendente).
///  4. Orden original.
List<Map<String, dynamic>> ordenarHerramientas(List<Map<String, dynamic>> lista) {
  final indexadas = filtrarHerramientasActivas(lista).asMap().entries.toList();
  indexadas.sort((a, b) {
    final ha = a.value;
    final hb = b.value;
    final fueraA = herramientaDeFuera(ha) ? 1 : 0;
    final fueraB = herramientaDeFuera(hb) ? 1 : 0;
    if (fueraA != fueraB) return fueraA.compareTo(fueraB);

    final favA = herramientaFavorita(ha) ? 1 : 0;
    final favB = herramientaFavorita(hb) ? 1 : 0;
    if (favA != favB) return favB.compareTo(favA);

    final usosA = herramientaUsos(ha);
    final usosB = herramientaUsos(hb);
    if (usosA != usosB) return usosB.compareTo(usosA);

    return a.key.compareTo(b.key);
  });
  return indexadas.map((e) => e.value).toList();
}

String _normalizarBusqueda(String texto) {
  const con = 'áàäâãéèëêíìïîóòöôõúùüûñçÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇ';
  const sin = 'aaaaaeeeeiiiiooooouuuuncAAAAAEEEEIIIIOOOOOUUUUNC';
  var res = texto.toLowerCase();
  for (var i = 0; i < con.length; i++) {
    res = res.replaceAll(con[i], sin[i].toLowerCase());
  }
  return res;
}

/// El ⊞ del chat (las herramientas del grupo, o las de «Tú»), como el menú de la web (`ajax/integraciones`): cada
/// una con su icono, su estrella de favorita y buscador. Devuelve la clave elegida, o null.
Future<String?> elegirHerramienta(
  BuildContext context,
  List<Map<String, dynamic>> lista, {
  bool sinRed = false,
  bool adminTodas = false,
  String avisoFuera = '',
  Future<bool> Function(String clave, bool favorita)? onToggleFavorita,
}) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => _HojaHerramientas(
      hojaContext: hoja,
      listaInicial: lista,
      sinRed: sinRed,
      adminTodas: adminTodas,
      avisoFuera: avisoFuera,
      onToggleFavorita: onToggleFavorita,
    ),
  );
}

class _HojaHerramientas extends StatefulWidget {
  const _HojaHerramientas({
    required this.hojaContext,
    required this.listaInicial,
    required this.sinRed,
    required this.adminTodas,
    required this.avisoFuera,
    this.onToggleFavorita,
  });

  final BuildContext hojaContext;
  final List<Map<String, dynamic>> listaInicial;
  final bool sinRed;
  final bool adminTodas;
  final String avisoFuera;
  final Future<bool> Function(String clave, bool favorita)? onToggleFavorita;

  @override
  State<_HojaHerramientas> createState() => _HojaHerramientasState();
}

class _HojaHerramientasState extends State<_HojaHerramientas> {
  final TextEditingController _busquedaCtrl = TextEditingController();
  late List<Map<String, dynamic>> _lista;
  String _busqueda = '';
  bool _soloFavoritas = false;

  @override
  void initState() {
    super.initState();
    _lista = ordenarHerramientas(widget.listaInicial.map((e) => Map<String, dynamic>.from(e)).toList());
  }

  @override
  void dispose() {
    _busquedaCtrl.dispose();
    super.dispose();
  }

  Future<void> _alternarFavorita(String clave) async {
    final idx = _lista.indexWhere((e) => aTexto(e['clave']) == clave);
    if (idx < 0) return;
    final anterior = herramientaFavorita(_lista[idx]);
    final nuevo = !anterior;

    setState(() {
      _lista[idx] = {..._lista[idx], 'favorita': nuevo};
      _lista = ordenarHerramientas(_lista);
    });

    if (widget.onToggleFavorita != null) {
      final ok = await widget.onToggleFavorita!(clave, nuevo);
      if (!ok && mounted) {
        setState(() {
          final i2 = _lista.indexWhere((e) => aTexto(e['clave']) == clave);
          if (i2 >= 0) {
            _lista[i2] = {..._lista[i2], 'favorita': anterior};
            _lista = ordenarHerramientas(_lista);
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fueraTexto = widget.avisoFuera.isNotEmpty ? widget.avisoFuera : 'No está en este grupo';
    final hayDelChat = _lista.any((h) => !herramientaDeFuera(h));
    final totalFavs = _lista.where(herramientaFavorita).length;

    final q = _normalizarBusqueda(_busqueda.trim());
    final filtradas = _lista.where((h) {
      if (_soloFavoritas && !herramientaFavorita(h)) return false;
      if (q.isEmpty) return true;
      final pajar = _normalizarBusqueda('${aTexto(h['titulo'])} ${aTexto(h['subtitulo'])} ${aTexto(h['descripcion'])} ${aTexto(h['badge'])} ${aTexto(h['clave'])}');
      return pajar.contains(q);
    }).toList();

    final hayDelChatFiltradas = filtradas.any((h) => !herramientaDeFuera(h));
    final primeraDeFuera = widget.adminTodas && hayDelChatFiltradas ? filtradas.indexWhere(herramientaDeFuera) : -1;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(widget.hojaContext).height * 0.85),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text('Herramientas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            if (_lista.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: TextField(
                  key: const ValueKey('herramientas_busqueda'),
                  controller: _busquedaCtrl,
                  onChanged: (v) => setState(() => _busqueda = v),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Buscar herramienta...',
                    hintStyle: TextStyle(color: pal.gris2, fontSize: 13.5),
                    prefixIcon: Icon(Icons.search_rounded, size: 20, color: pal.gris),
                    suffixIcon: _busqueda.isNotEmpty
                        ? IconButton(
                            key: const ValueKey('herramientas_busqueda_limpiar'),
                            icon: Icon(Icons.close_rounded, size: 18, color: pal.gris),
                            onPressed: () {
                              _busquedaCtrl.clear();
                              setState(() => _busqueda = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: pal.superficie,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.gris2.withValues(alpha: 0.35))),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.gris2.withValues(alpha: 0.35))),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.azulPrimario, width: 1.5)),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: Wrap(
                  spacing: 8,
                  children: [
                    _ChipFiltroHerramientas(
                      key: const ValueKey('herramientas_chip_todas'),
                      etiqueta: 'Todas (${_lista.length})',
                      activo: !_soloFavoritas,
                      onTap: () => setState(() => _soloFavoritas = false),
                    ),
                    _ChipFiltroHerramientas(
                      key: const ValueKey('herramientas_chip_favoritas'),
                      etiqueta: '⭐ Favoritas ($totalFavs)',
                      activo: _soloFavoritas,
                      onTap: () => setState(() => _soloFavoritas = true),
                    ),
                  ],
                ),
              ),
            ],
            // Al admin, qué está viendo (el texto de la web).
            if (widget.adminTodas && _lista.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  hayDelChat
                      ? 'Como admin ves todas las herramientas. Primero las de este chat; las demás las puedes usar igual:'
                      : 'Como admin puedes usar cualquier herramienta aquí, aunque este chat no la tenga:',
                  style: TextStyle(fontSize: 13, height: 1.35, fontWeight: FontWeight.w500, color: pal.gris),
                ),
              ),
            if (widget.sinRed)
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
            if (_lista.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
                child: Text('Este chat no tiene herramientas.', style: TextStyle(color: pal.gris)),
              )
            else if (filtradas.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_soloFavoritas && q.isEmpty ? '⭐' : '🔍', style: const TextStyle(fontSize: 28)),
                      const SizedBox(height: 6),
                      Text(
                        _soloFavoritas && q.isEmpty ? 'Aún no tienes herramientas favoritas' : 'Sin coincidencias',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _soloFavoritas && q.isEmpty
                            ? 'Toca la estrella en cualquier herramienta para tenerla siempre arriba.'
                            : 'Prueba con otro nombre o palabra clave.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: pal.gris),
                      ),
                    ],
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                  itemCount: filtradas.length,
                  separatorBuilder: (context, i) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final h = filtradas[i];
                    final clave = aTexto(h['clave']);
                    final esOlvido = clave == 'olvido_marca';
                    final esSolDeuda = clave == 'solicitud_deuda';
                    final iconoTxt = aTexto(h['icono']).isNotEmpty
                        ? aTexto(h['icono'])
                        : (esOlvido ? '🕒' : (esSolDeuda ? '🧾' : ''));
                    final tituloTxt = aTexto(h['titulo']).isNotEmpty
                        ? aTexto(h['titulo'])
                        : (esOlvido ? 'Reportar marca / olvido' : (esSolDeuda ? 'Solicitud de carga de deuda' : clave));
                    final subtituloTxt = aTexto(h['subtitulo']).isNotEmpty
                        ? aTexto(h['subtitulo'])
                        : (esOlvido ? 'RRHH / Asistencia' : (esSolDeuda ? 'Deudas de colaboradores' : ''));
                    final puede = h['puede_crear'] != false;
                    final color = aColor(h['color']) ??
                        (esOlvido
                            ? const Color(0xFFD97706)
                            : (esSolDeuda ? const Color(0xFF0F766E) : pal.azulPrimario));
                    final nativa = herramientasNativas.contains(clave);
                    final fuera = widget.adminTodas && herramientaDeFuera(h);
                    final fav = herramientaFavorita(h);
                    final usos = herramientaUsos(h);
                    final tarjeta = Opacity(
                      opacity: puede ? 1 : 0.55,
                      child: Material(
                        color: pal.superficie,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => Navigator.of(widget.hojaContext).pop(puede ? clave : '!$clave'),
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
                                  child: Text(iconoTxt, style: const TextStyle(fontSize: 24)),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(tituloTxt, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta)),
                                          ),
                                          if (usos > 0)
                                            Container(
                                              margin: const EdgeInsets.only(left: 6),
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: pal.tarjeta,
                                                borderRadius: BorderRadius.circular(6),
                                                border: Border.all(color: pal.gris2.withValues(alpha: 0.3)),
                                              ),
                                              child: Text('$usos ${usos == 1 ? 'uso' : 'usos'}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.gris)),
                                            ),
                                        ],
                                      ),
                                      if (subtituloTxt.isNotEmpty)
                                        Text(subtituloTxt, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(color))),
                                      const SizedBox(height: 3),
                                      Text(aTexto(h['descripcion']), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.3)),
                                      if (!puede)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 4),
                                          child: Text('Tu rol no puede usarla.', style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFFB91C1C)))),
                                        )
                                      else if (!nativa)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 4),
                                          child: Text('Por ahora, desde el chat web.', style: TextStyle(fontSize: 12, color: pal.gris2)),
                                        ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  key: ValueKey('herramienta_fav_$clave'),
                                  tooltip: fav ? 'Quitar de favoritas' : 'Agregar a favoritas',
                                  onPressed: () => _alternarFavorita(clave),
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    fav ? Icons.star_rounded : Icons.star_outline_rounded,
                                    color: fav ? const Color(0xFFEAB308) : pal.gris2,
                                    size: 24,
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
    );
  }
}

class _ChipFiltroHerramientas extends StatelessWidget {
  const _ChipFiltroHerramientas({super.key, required this.etiqueta, required this.activo, required this.onTap});

  final String etiqueta;
  final bool activo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: activo ? pal.azulPrimario.withValues(alpha: 0.12) : pal.superficie,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: activo ? pal.azulPrimario : pal.gris2.withValues(alpha: 0.35)),
          ),
          child: Text(
            etiqueta,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: activo ? pal.azulPrimario : pal.gris,
            ),
          ),
        ),
      ),
    );
  }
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
