import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/cache_offline.dart';
import '../modelos/conteo.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin;
import '../ui/ficha_comun.dart';
import '../ui/ficha_inventario.dart';
import '../ui/foto_producto.dart';
import 'conteo_contar.dart';
import 'visor_imagenes.dart';

// El «Conteo de inventario» de Mi panel (app 0.9.8, 29 oct 2026), como la web (`chat/conteos.blade.php`): una pestaña por
// fase, filtros por tienda y fecha, y el detalle con las cajas de la ficha web (corregir, quitar, añadir con su sentido),
// «Lo que ha pasado», el reporte y los botones de show. No hay un proceso propio: cada botón es el MISMO método de
// `InventoryCountController` (`AccionesDelChat::hacer`, `POST mi-panel/conteos/{id}/accion`), que lo vuelve a comprobar
// todo, y la corrección de una línea, el del lápiz de la web (`POST …/lineas/{linea}`). Aquí solo se lee y se pide.

/// El nombre del botón de Mi panel (`ConteoEnMiPanel::TITULO`): hace falta antes de abrir. Dentro manda el del servidor.
const tituloDeConteo = 'Conteo de inventario';

/// Las fases de la barra del detalle cuando se abre sin la lista (desde una ficha del chat): las de
/// `InventoryCountController::FASES`, sin «Cerrado». Con la lista, las del servidor.
const List<Map<String, dynamic>> _fasesDeReserva = [
  {'numero': 1, 'nombre': 'Conteo'},
  {'numero': 2, 'nombre': 'Revisión de la tienda'},
  {'numero': 3, 'nombre': 'Revisión de Operaciones'},
  {'numero': 4, 'nombre': 'Aprobación administrativa'},
  {'numero': 5, 'nombre': 'Ajuste de stock'},
];

/// Lo que dice una pestaña vacía (`VACIO` de la web).
const _vacio = {
  'revision': ('Nada por revisar en la tienda', 'Cuando un analista termine un conteo, sale aquí hasta que el líder de tienda lo acepte o lo rechace.'),
  'operaciones': (
    'Nada por revisar en Operaciones',
    'Los conteos aceptados por la tienda, o de tiendas sin líder que los acepte, esperan aquí a que Operaciones los revise y los envíe a aprobación.'
  ),
  'aprobacion': ('Nada esperando aprobación', 'Los conteos que Operaciones revisó y envió esperan aquí a administración.'),
  'por_ajustar': ('Nada por ajustar', 'Los conteos aprobados esperan aquí a que Operaciones aplique el ajuste de stock.'),
  'cerrados': ('Ningún conteo cerrado', 'Aquí quedan los aplicados al stock y los descartados.'),
};

const _rojo = Color(0xFFB91C1C);
const _verde = Color(0xFF15803D);
const _azul = Color(0xFF1D4ED8);
const _violeta = Color(0xFF5B21B6);
const _violetaFondo = Color(0xFFEDE9FE);
const _violetaBorde = Color(0xFFC4B5FD);

/// El ámbar de «te toca» en las fases de arriba: la insignia (con su tinta, que se lee igual de día y de noche) y el
/// borde de la fase, un punto más oscuro de día para que se distinga sobre la tarjeta blanca.
const _ambar = Color(0xFFF59E0B);
const _ambarTinta = Color(0xFF451A03);
Color get _ambarBorde => pal.nocturno ? _ambar : const Color(0xFFD97706);

/// Abre el DETALLE nativo de un conteo: la tarjeta del chat lo usa para «Ver el conteo» y «Revisar y enviar a
/// aprobación». Con [paso], abre además el cuadro de ese paso en cuanto llega el detalle (si sigue tocándole).
/// [enlaceWeb]: la pantalla web del conteo (el `link` de la ficha), para quien recibe la ficha y no entra al conteo de
/// Mi panel (el detalle le contesta 403 o 404).
Future<void> abrirConteoDelPanel(BuildContext context, Api api, int id, {String? paso, AlmacenLocal? local, int miId = 0, String enlaceWeb = ''}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => ConteoDetallePantalla(api: api, id: id, paso: paso, local: local, miId: miId, enlaceWeb: enlaceWeb),
  ));
}

/// Las pestañas —Contando, Revisión de la tienda, Revisión de Operaciones, Aprobación, Por ajustar y Cerrados— con su
/// número, los filtros (tienda y fechas), el buscador y las tarjetas de la pestaña, 40 como mucho.
class ConteoPantalla extends StatefulWidget {
  const ConteoPantalla({super.key, required this.api, this.local, this.miId = 0});

  final Api api;

  /// Dónde se guarda, en el teléfono, lo contado que no llegó al sistema, y de quién es.
  final AlmacenLocal? local;
  final int miId;

  @override
  State<ConteoPantalla> createState() => _ConteoPantallaState();
}

class _ConteoPantallaState extends State<ConteoPantalla> {
  List<Map<String, dynamic>> _vistas = const [];
  List<Map<String, dynamic>> _fases = const [];
  String _titulo = tituloDeConteo;

  /// Vacía hasta el inicio: el servidor abre la que le toca a quien mira.
  String _vista = '';
  Map<String, dynamic> _conteos = const {};

  /// Cuántos esperan un paso de quien mira en cada pestaña, con los filtros (`por_hacer` de `ConteoEnMiPanel::lista`).
  Map<String, dynamic> _porHacer = const {};
  List<Map<String, dynamic>> _items = const [];

  /// Los conteos abiertos de OTROS que quien mira puede ayudar a contar (`de_otros`, solo en «Contando», 16 nov 2026).
  List<Map<String, dynamic>> _deOtros = const [];
  List<Map<String, dynamic>> _ubicaciones = const [];
  bool _mas = false;
  bool _puedeCrear = false;
  bool _iniciado = false;
  bool _cargando = false;
  String? _error;
  int _pedido = 0;
  final _buscar = TextEditingController();
  Timer? _esperaBuscar;
  int? _tienda;

  /// hoy, semana, mes o rango (con [_rango]); vacío, sin fechas.
  String _periodo = '';
  DateTimeRange? _rango;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _esperaBuscar?.cancel();
    _buscar.dispose();
    super.dispose();
  }

  static String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Desde y hasta del período elegido, con el día del teléfono (el de Caracas, como el de los conteos).
  (String, String)? get _fechas {
    final hoy = DateUtils.dateOnly(DateTime.now());
    switch (_periodo) {
      case 'hoy':
        return (_iso(hoy), _iso(hoy));
      case 'semana':
        return (_iso(hoy.subtract(Duration(days: hoy.weekday - 1))), _iso(hoy));
      case 'mes':
        return (_iso(DateTime(hoy.year, hoy.month, 1)), _iso(hoy));
      case 'rango':
        final r = _rango;
        return r == null ? null : (_iso(r.start), _iso(r.end));
    }
    return null;
  }

  bool get _hayFiltros => _tienda != null || _fechas != null;

  void _aplicarRespuestaPanel(Map<String, dynamic> r, {required bool inicio}) {
    if (inicio) {
      _iniciado = true;
      _vistas = aListaDeMapas(r['vistas']);
      _fases = aListaDeMapas(r['fases']);
      _puedeCrear = aBool(r['puede_crear']);
      if (txt(r, 'titulo').isNotEmpty) _titulo = txt(r, 'titulo');
    }
    if (txt(r, 'vista').isNotEmpty) _vista = txt(r, 'vista');
    _conteos = aMapa(r['conteos']);
    _items = aListaDeMapas(r['items']);
    _deOtros = aListaDeMapas(r['de_otros']);
    // Un servidor de antes no lo manda: al menos la pestaña que se mira, por sus tarjetas.
    _porHacer = r['por_hacer'] is Map ? aMapa(r['por_hacer']) : {_vista: _items.where((it) => aBool(it['por_hacer'])).length};
    _mas = aBool(r['mas']);
    _ubicaciones = aListaDeMapas(r['ubicaciones']);
    _esOffline = esRespuestaOffline(r);
    _offlineEn = fechaRespuestaOffline(r);
  }

  bool _esOffline = false;
  String _offlineEn = '';

  /// La pestaña que se mira. La primera vez, el inicio (título, pestañas y fases, con la misma forma de la lista);
  /// luego, solo la lista. Una respuesta vieja (otra pestaña, otro filtro) no pisa a la nueva.
  Future<void> _cargar() async {
    final mia = ++_pedido;
    final inicio = !_iniciado;
    final q = _buscar.text.trim();
    final f = _fechas;
    final ruta = '/mi-panel/conteos/${inicio ? 'inicio' : 'datos'}';
    final query = <String, String>{
      if (_vista.isNotEmpty) 'vista': _vista,
      if (_tienda != null) 'ubicacion': '$_tienda',
      if (f != null) 'desde': f.$1,
      if (f != null) 'hasta': f.$2,
      if (q.isNotEmpty) 'q': q,
    };
    if (inicio || _items.isEmpty) {
      final cache = await widget.api.leerCache(ruta, query: query.isEmpty ? null : query);
      if (cache != null && mounted && mia == _pedido) {
        setState(() => _aplicarRespuestaPanel(cache, inicio: inicio));
      }
    }
    if (!mounted || mia != _pedido) return;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get(ruta, query: query));
      if (!mounted || mia != _pedido) return;
      setState(() => _aplicarRespuestaPanel(r, inicio: inicio));
    } on ApiError catch (e) {
      if (mounted && mia == _pedido && (!_iniciado || !e.sinRed)) {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      }
    }
    if (mounted && mia == _pedido) setState(() => _cargando = false);
  }

  void _elegirVista(String clave) {
    if (clave == _vista) return;
    setState(() {
      _vista = clave;
      _items = const [];
      _deOtros = const [];
      _mas = false;
    });
    _cargar();
  }

  /// Abre la hoja; con [paso], ya con el cuadro de ese paso. Lo que se hace allí pone la lista al día por detrás.
  Future<void> _abrir(Map<String, dynamic> it, {String? paso}) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ConteoDetallePantalla(
        api: widget.api,
        id: aInt(it['id']),
        item: it,
        paso: paso,
        fases: _fases,
        alCambiar: _cargar,
        local: widget.local,
        miId: widget.miId,
      ),
    ));
  }

  /// Contar en el teléfono: uno nuevo, o seguir uno abierto. Al volver, la lista se pone al día.
  Future<void> _contar({int? id, bool ayudar = false, bool especifico = false}) async {
    await abrirContarConteo(context, widget.api, id: id, local: widget.local, miId: widget.miId, fases: _fases, ayudar: ayudar, especifico: especifico);
    if (mounted) _cargar();
  }

  /// «Ayudar a contar» abre la pantalla de contar con `ayudar=1` (su primer guardado anota a quien ayuda); «Seguir
  /// ayudando», sin él.
  void _ayudar(int id, {required bool sigo}) => _contar(id: id, ayudar: !sigo);

  void _tocarPaso(Map<String, dynamic> it, Map<String, dynamic> a) {
    final enlace = txt(a, 'enlace');
    if (enlace.isNotEmpty) {
      final n = conteoDelEnlace(enlace);
      _contar(id: n > 0 ? n : aInt(it['id']));
      return;
    }
    // «Revisar y enviar a aprobación» abre el detalle y no el paso: revisar ES mirar las cajas y corregir lo que haga
    // falta (el paso queda en el pie de la hoja), como la web.
    _abrir(it, paso: txt(a, 'clave') == 'analizar' ? null : txt(a, 'clave'));
  }

  Future<void> _elegirTienda() async {
    final elegida = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (h) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(h).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: Icon(_tienda == null ? Icons.radio_button_checked : Icons.radio_button_off, color: pal.azulPrimario),
                title: const Text('Todas las tiendas'),
                onTap: () => Navigator.of(h).pop(0),
              ),
              for (final u in _ubicaciones)
                ListTile(
                  leading: Icon(_tienda == aInt(u['id']) ? Icons.radio_button_checked : Icons.radio_button_off, color: pal.azulPrimario),
                  title: Text(txt(u, 'nombre')),
                  onTap: () => Navigator.of(h).pop(aInt(u['id'])),
                ),
            ],
          ),
        ),
      ),
    );
    if (elegida == null || !mounted) return;
    setState(() => _tienda = elegida == 0 ? null : elegida);
    _cargar();
  }

  /// Las fechas, en una lista como la de las tiendas: cualquiera, hoy, esta semana, este mes o las que se elijan.
  Future<void> _elegirFechas() async {
    final p = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (h) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final o in const [('', 'Cualquier fecha'), ('hoy', 'Hoy'), ('semana', 'Esta semana'), ('mes', 'Este mes'), ('rango', 'Elegir las fechas…')])
              ListTile(
                leading: Icon(_periodo == o.$1 ? Icons.radio_button_checked : Icons.radio_button_off, color: pal.azulPrimario),
                title: Text(o.$1 == 'rango' && _periodo == 'rango' ? 'Del ${_textoDeRango()}' : o.$2),
                onTap: () => Navigator.of(h).pop(o.$1),
              ),
          ],
        ),
      ),
    );
    if (p == null || !mounted) return;
    if (p == 'rango') {
      final hoy = DateUtils.dateOnly(DateTime.now());
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(hoy.year - 3),
        lastDate: hoy,
        initialDateRange: _rango,
        helpText: 'Fechas del conteo',
      );
      if (r == null || !mounted) return;
      setState(() {
        _periodo = 'rango';
        _rango = r;
      });
    } else {
      if (p == _periodo) return;
      setState(() => _periodo = p);
    }
    _cargar();
  }

  String _textoDeRango() {
    final r = _rango;
    if (r == null) return '';
    String dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
    return r.start == r.end ? dm(r.start) : '${dm(r.start)} al ${dm(r.end)}';
  }

  /// Con [buscar], también la búsqueda (lo que ofrece la pestaña vacía); la × de los filtros deja lo escrito.
  void _quitarFiltros({bool buscar = true}) {
    if (buscar) _buscar.clear();
    setState(() {
      _tienda = null;
      _periodo = '';
      _rango = null;
    });
    _cargar();
  }

  String _nombreDeVista(String clave) => txt(_vistas.where((v) => txt(v, 'clave') == clave).firstOrNull ?? const <String, dynamic>{}, 'nombre');

  @override
  Widget build(BuildContext context) {
    final ayuda = txt(_vistas.where((v) => txt(v, 'clave') == _vista).firstOrNull ?? const <String, dynamic>{}, 'ayuda');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: Text(_titulo),
        backgroundColor: pal.pantalla(pal.superficie),
        actions: [
          Padding(
            padding: EdgeInsets.only(right: _puedeCrear ? 4 : 10),
            child: Center(child: BotonObservacionCheckin(api: widget.api, soloIcono: _puedeCrear)),
          ),
          if (_puedeCrear)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: TextButton.icon(
                onPressed: () => _contar(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Nuevo conteo'),
              ),
            ),
        ],
        bottom: _cargando && _iniciado ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: !_iniciado
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 30),
                children: [
                  if (_esOffline) BannerDatosOffline(guardadoEn: _offlineEn, alReintentar: _cargar),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text('Del conteo en la tienda al ajuste de stock, y contar desde el teléfono.', style: TextStyle(fontSize: 13, color: pal.gris)),
                  ),
                  if (_puedeCrear)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: OutlinedButton.icon(
                        key: const ValueKey('cn_iniciar_especifico'),
                        onPressed: () => _contar(especifico: true),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                          foregroundColor: pal.oscuro(_violeta),
                          backgroundColor: pal.claro(const Color(0xFFF5F3FF)),
                          side: BorderSide(color: pal.claro(_violetaBorde)),
                        ),
                        icon: const Icon(Icons.gps_fixed_rounded),
                        label: const Text('Iniciar conteo específico'),
                      ),
                    ),
                  _pestanas(),
                  if (ayuda.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
                      child: Text(ayuda, style: TextStyle(fontSize: 12.5, height: 1.4, color: pal.gris)),
                    ),
                  _filtros(),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _buscar,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) {
                      _esperaBuscar?.cancel();
                      _esperaBuscar = Timer(const Duration(milliseconds: 350), _cargar);
                    },
                    decoration: InputDecoration(
                      hintText: 'Buscar por número, tienda o analista',
                      prefixIcon: const Icon(Icons.search_rounded),
                      isDense: true,
                      filled: true,
                      fillColor: pal.tarjeta,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_error != null && _items.isEmpty)
                    CargandoFicha(error: _error, alReintentar: _cargar)
                  else if (_items.isEmpty && _deOtros.isEmpty && _cargando)
                    const CargandoFicha()
                  else if (_vista == 'contando')
                    ..._contandoConDeOtros()
                  else if (_items.isEmpty)
                    _vacioDeLaVista()
                  else ...[
                    for (final it in _items) _tarjeta(it),
                    if (_mas)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('Se ven los 40 más recientes. Busca o filtra para encontrar otro.',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _tarjeta(Map<String, dynamic> it) => _TarjetaConteo(
        it: it,
        alAbrir: () => _abrir(it),
        alPaso: (a) => _tocarPaso(it, a),
        alAyudar: (sigo) => _ayudar(aInt(it['id']), sigo: sigo),
      );

  /// «Contando» (16 nov 2026, como la web): los propios primero y, aparte, «De otros»: los de otras personas que ya salen en
  /// la lista (por el rol, o porque ya ayuda) y los que el servidor ofrece para ayudar (`de_otros`), sin repetir. Con
  /// búsqueda o filtros, lo ofrecido no se filtra: no se enseña.
  List<Widget> _contandoConDeOtros() {
    final mios = _items.where((it) => it['es_mio'] != false).toList();
    final ajenos = _items.where((it) => it['es_mio'] == false).toList();
    final enLista = {for (final it in _items) aInt(it['id'])};
    final ofrecidos = _buscar.text.trim().isEmpty && !_hayFiltros
        ? _deOtros.where((c) => !enLista.contains(aInt(c['id']))).toList()
        : const <Map<String, dynamic>>[];
    final nOtros = ajenos.length + ofrecidos.length;
    return [
      if (mios.isEmpty) _vacioDeLaVista() else ...mios.map(_tarjeta),
      if (nOtros > 0) ...[
        Padding(
          key: const ValueKey('cn_de_otros'),
          padding: const EdgeInsets.fromLTRB(2, 14, 2, 2),
          child: Semantics(
            header: true,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: 'De otros', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
              TextSpan(text: '  $nOtros', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris)),
            ])),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
          child: Text(
            'Conteos que otras personas tienen abiertos. Con «Ayudar» cuentas con ellas: lo tuyo se suma a su conteo y nadie pisa lo del otro. Terminarlo le toca a quien lo empezó.',
            style: TextStyle(fontSize: 12.5, height: 1.4, color: pal.gris),
          ),
        ),
        ...ajenos.map(_tarjeta),
        for (final c in ofrecidos) TarjetaDeOtroConteo(c: c, alAyudar: (sigo) => _ayudar(aInt(c['id']), sigo: sigo)),
      ],
      if (_mas)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Se ven los 40 más recientes. Busca o filtra para encontrar otro.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris)),
        ),
    ];
  }

  /// Las fases, todas a la vista y de tres en tres (30 oct 2026): en la tira que se deslizaba había que ir de lado a lado,
  /// y lo que esperaba a quien mira en una fase que no se veía pasaba sin que se enterara. Cada una con cuántos tiene y,
  /// si algo le toca, su número en ámbar, como los no leídos del chat.
  Widget _pestanas() {
    const porFila = 3;
    final filas = <Widget>[];
    for (var i = 0; i < _vistas.length; i += porFila) {
      final tramo = _vistas.skip(i).take(porFila).toList();
      filas.add(IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var j = 0; j < porFila; j++) ...[
              if (j > 0) const SizedBox(width: 8),
              Expanded(child: j < tramo.length ? _faseDe(tramo[j]) : const SizedBox()),
            ],
          ],
        ),
      ));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          for (var i = 0; i < filas.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            filas[i],
          ],
        ],
      ),
    );
  }

  Widget _faseDe(Map<String, dynamic> v) {
    final clave = txt(v, 'clave');
    return _Fase(
      key: ValueKey('fase_$clave'),
      nombre: txt(v, 'nombre'),
      cuantos: _conteos[clave] == null ? null : aInt(_conteos[clave]),
      teToca: aInt(_porHacer[clave]),
      activa: clave == _vista,
      alTocar: () => _elegirVista(clave),
    );
  }

  /// La tienda (si hay más de una) y las fechas (`armarFiltros` de la web): un botón cada una, que abre su lista, en una
  /// sola fila (30 oct 2026; antes, cinco píldoras que se deslizaban). Con alguno puesto, la × los quita.
  Widget _filtros() {
    final conTiendas = _ubicaciones.length > 1 || _tienda != null;
    final nombreTienda = _tienda == null
        ? 'Todas las tiendas'
        : txt(_ubicaciones.where((u) => aInt(u['id']) == _tienda).firstOrNull ?? const <String, dynamic>{}, 'nombre');
    final fechas = switch (_periodo) {
      'hoy' => 'Hoy',
      'semana' => 'Esta semana',
      'mes' => 'Este mes',
      'rango' => _textoDeRango(),
      _ => 'Cualquier fecha',
    };
    return Row(
      children: [
        if (conTiendas) ...[
          Flexible(
            child: _Filtro(
              icono: Icons.storefront_outlined,
              texto: nombreTienda.isEmpty ? 'Tienda #$_tienda' : nombreTienda,
              activo: _tienda != null,
              alTocar: _elegirTienda,
            ),
          ),
          const SizedBox(width: 8),
        ],
        Flexible(child: _Filtro(icono: Icons.event_outlined, texto: fechas, activo: _periodo.isNotEmpty, alTocar: _elegirFechas)),
        if (_hayFiltros)
          IconButton(
            tooltip: 'Quitar los filtros',
            onPressed: () => _quitarFiltros(buscar: false),
            icon: Icon(Icons.close_rounded, color: pal.gris),
          ),
      ],
    );
  }

  /// La pestaña vacía: por qué (la búsqueda, los filtros o que no hay), dónde hay algo y empezar uno nuevo.
  Widget _vacioDeLaVista() {
    final q = _buscar.text.trim();
    final nombre = _nombreDeVista(_vista);
    final otra = _vistas.map((v) => txt(v, 'clave')).where((k) => k != _vista && aInt(_conteos[k]) > 0).firstOrNull;
    final String titulo;
    final String texto;
    if (q.isNotEmpty) {
      titulo = 'Sin resultados';
      texto = 'Ningún conteo en «$nombre» coincide con «$q».';
    } else if (_hayFiltros) {
      titulo = 'Nada con estos filtros';
      texto = 'No hay conteos con estos filtros en «$nombre».';
    } else if (_vista == 'contando') {
      titulo = 'Ningún conteo abierto';
      texto = _puedeCrear
          ? 'Empieza uno con «Nuevo conteo»: eliges la tienda y cuentas desde el teléfono, con fotos.'
          : 'Aquí salen los conteos mientras el analista los cuenta o los corrige.';
    } else {
      titulo = _vacio[_vista]?.$1 ?? (nombre.isEmpty ? 'Nada por aquí' : 'Nada en «$nombre»');
      texto = _vacio[_vista]?.$2 ?? '';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      child: Column(
        children: [
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
          if (texto.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.35)),
            ),
          if (_vista == 'contando' && _puedeCrear && q.isEmpty && !_hayFiltros) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: FilledButton.icon(onPressed: () => _contar(), icon: const Icon(Icons.add_rounded), label: const Text('Nuevo conteo')),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: () => _contar(especifico: true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: pal.oscuro(_violeta),
                  backgroundColor: pal.claro(const Color(0xFFF5F3FF)),
                  side: BorderSide(color: pal.claro(_violetaBorde)),
                ),
                icon: const Icon(Icons.gps_fixed_rounded),
                label: const Text('Iniciar conteo específico'),
              ),
            ),
          ],
          if (otra != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: OutlinedButton(onPressed: () => _elegirVista(otra), child: Text('Ver «${_nombreDeVista(otra)}» (${aInt(_conteos[otra])})')),
            ),
          if (q.isNotEmpty || _hayFiltros)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton(
                onPressed: _quitarFiltros,
                child: Text(q.isNotEmpty ? (_hayFiltros ? 'Quitar la búsqueda y los filtros' : 'Quitar la búsqueda') : 'Quitar los filtros'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Una píldora que se elige: los filtros de las cajas, en la hoja.
class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.texto, required this.activo, required this.alTocar, this.chico = false});

  final String texto;
  final bool activo;
  final VoidCallback alTocar;
  final bool chico;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: activo,
      child: Material(
        color: activo ? pal.oscuro(_azul) : pal.tarjeta,
        shape: StadiumBorder(side: BorderSide(color: activo ? pal.oscuro(_azul) : pal.borde)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: alTocar,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: chico ? 12 : 14, vertical: chico ? 7 : 9),
            child: Text(
              texto,
              maxLines: 1,
              style: TextStyle(fontSize: chico ? 12.5 : 13, fontWeight: FontWeight.w700, color: activo ? Colors.white : pal.tinta2),
            ),
          ),
        ),
      ),
    );
  }
}

/// Una fase en la cuadrícula de arriba: cuántos conteos tiene (con los filtros) y su nombre; la que se mira, llena de
/// azul. Si alguno espera un paso de quien mira, su número en la insignia ámbar y el borde ámbar: el mismo aviso que
/// «Te toca» en la tarjeta, pero visible sin abrir la fase.
class _Fase extends StatelessWidget {
  const _Fase({super.key, required this.nombre, required this.cuantos, required this.teToca, required this.activa, required this.alTocar});

  final String nombre;
  final int? cuantos;
  final int teToca;
  final bool activa;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    // De noche, la elegida es un tinte del acento con su borde: el azul lleno, con la letra blanca, no se leería.
    final noche = pal.nocturno;
    final vacia = (cuantos ?? 0) == 0;
    final fondo = activa ? (noche ? pal.seleccion : _azul) : pal.tarjeta;
    final borde = activa ? (noche ? pal.azulPrimario : _azul) : (teToca > 0 ? _ambarBorde : pal.borde);
    final numero = activa ? (noche ? pal.tinta : Colors.white) : (vacia ? pal.gris : pal.tinta);
    final letra = activa ? (noche ? pal.tinta2 : const Color(0xF2FFFFFF)) : (vacia ? pal.gris : pal.tinta2);
    final cuantosTxt = cuantos == null ? '' : ': $cuantos ${cuantos == 1 ? 'conteo' : 'conteos'}';
    final tocaTxt = teToca == 0 ? '' : ', ${teToca == 1 ? 'te toca 1' : 'te tocan $teToca'}';
    return Semantics(
      container: true,
      button: true,
      selected: activa,
      label: '$nombre$cuantosTxt$tocaTxt',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: fondo,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borde, width: activa || teToca > 0 ? 1.5 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(13),
            onTap: alTocar,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          cuantos == null ? '–' : '$cuantos',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.fade,
                          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.15, color: numero, fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ),
                      if (teToca > 0)
                        Container(
                          constraints: const BoxConstraints(minWidth: 22),
                          height: 22,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: _ambar, borderRadius: BorderRadius.circular(999)),
                          child: Text('$teToca', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: _ambarTinta, height: 1)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(nombre, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.2, color: letra)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un filtro de arriba (la tienda o las fechas): lo elegido y la flecha de su lista. Puesto, con el borde azul.
class _Filtro extends StatelessWidget {
  const _Filtro({required this.icono, required this.texto, required this.activo, required this.alTocar});

  final IconData icono;
  final String texto;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final color = activo ? pal.oscuro(_azul) : pal.tinta2;
    return Semantics(
      button: true,
      selected: activo,
      child: Material(
        color: activo ? pal.seleccion : pal.tarjeta,
        shape: StadiumBorder(side: BorderSide(color: activo ? pal.oscuro(_azul) : pal.borde)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icono, size: 18, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.expand_more_rounded, size: 18, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// El estado con el número de su fase; «Cerrado» va sin número, como en la web (no es un paso de la barra).
class _ChipEstado extends StatelessWidget {
  const _ChipEstado({required this.x});

  final Map<String, dynamic> x;

  @override
  Widget build(BuildContext context) {
    final estado = aMapa(x['estado']);
    final tono = tonoDeConteo(txt(estado, 'color'));
    final n = aInt(aMapa(x['fase'])['numero']);
    final numerada = n >= 1 && n <= 5;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 3, 10, 3),
      decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (numerada)
            Container(
              width: 18,
              height: 18,
              margin: const EdgeInsets.only(right: 5),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: tono.letra, shape: BoxShape.circle),
              child: Text('$n', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: tono.fondo, height: 1)),
            )
          else
            const SizedBox(width: 6),
          Flexible(
            child: Text(txt(estado, 'texto'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: tono.letra, height: 1.3)),
          ),
        ],
      ),
    );
  }
}

/// El motivo del rechazo o la devolución vigente: el título, quién y cuándo, y lo que dijo.
class _Motivo extends StatelessWidget {
  const _Motivo({required this.clave, required this.detalle, this.de});

  final String clave;
  final String detalle;

  /// Quién rechazó (la hoja lo sabe por `flujo.rechazo`).
  final ({String titulo, String quien, String cuando})? de;

  @override
  Widget build(BuildContext context) {
    final m = leerMotivoConteo(detalle);
    final rechazado = clave == 'rechazado';
    final titulo = rechazado ? (de?.titulo ?? 'Motivo del rechazo') : (m.titulo.isEmpty ? 'Lo devolvieron' : m.titulo);
    final quien = rechazado
        ? [de?.quien ?? '', de?.cuando ?? ''].where((s) => s.isNotEmpty).join(' · ')
        : [m.quien, m.cuando].where((s) => s.isNotEmpty).join(' · ');
    final tono = rechazado ? tonoRojo : tonoNaranja;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(10), border: Border.all(color: tono.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: tono.letra)),
          if (quien.isNotEmpty) Text(quien, style: TextStyle(fontSize: 11.5, color: tono.letra)),
          if (m.nota.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(m.nota, style: TextStyle(fontSize: 12.5, color: pal.tinta2, height: 1.35)),
            ),
        ],
      ),
    );
  }
}

/// Un aviso de la anulación (`avisoAnulacion` y `avisoSolicitud` de la web), con la forma del de una devolución: el título,
/// quién y cuándo, el motivo y, debajo, lo que se reversó o lo que falta.
class _AvisoDeAnulacion extends StatelessWidget {
  const _AvisoDeAnulacion({super.key, required this.titulo, required this.tono, required this.quien, required this.motivo, this.pie = ''});

  final String titulo;
  final Tono tono;
  final String quien;
  final String motivo;
  final String pie;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(10), border: Border.all(color: tono.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: tono.letra)),
          if (quien.isNotEmpty) Text(quien, style: TextStyle(fontSize: 11.5, color: tono.letra)),
          if (motivo.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(motivo, style: TextStyle(fontSize: 12.5, color: pal.tinta2, height: 1.35)),
            ),
          if (pie.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(pie, style: TextStyle(fontSize: 12, color: pal.gris, height: 1.35)),
            ),
        ],
      ),
    );
  }
}

String _quienYCuando(Map<String, dynamic> m) => [txt(m, 'quien'), txt(m, 'cuando')].where((s) => s.isNotEmpty).join(' · ');

/// Anulado por Dirección (`anulacion`): quién, cuándo y el motivo; en la hoja, también lo que se reversó ([conDetalle]).
class _AvisoAnulacion extends StatelessWidget {
  const _AvisoAnulacion({required this.a, this.conDetalle = false});

  final Map<String, dynamic> a;
  final bool conDetalle;

  @override
  Widget build(BuildContext context) => _AvisoDeAnulacion(
        key: const ValueKey('cn_anulado'),
        titulo: 'Anulado por Dirección',
        tono: tonoRojo,
        quien: _quienYCuando(a),
        motivo: txt(a, 'motivo'),
        pie: conDetalle ? txt(a, 'detalle') : '',
      );
}

/// La solicitud de anulación pendiente (`solicitud_anulacion`): quién la pidió, cuándo y por qué, y lo que falta ([pie]).
class _AvisoSolicitud extends StatelessWidget {
  const _AvisoSolicitud({required this.s, this.pie = ''});

  final Map<String, dynamic> s;
  final String pie;

  @override
  Widget build(BuildContext context) => _AvisoDeAnulacion(
        key: const ValueKey('cn_solicitud'),
        titulo: 'Anulación pedida a Dirección',
        tono: tonoNaranja,
        quien: _quienYCuando(s),
        motivo: txt(s, 'motivo'),
        pie: pie,
      );
}

/// La última solicitud rechazada (`rechazo_anulacion`, la forma de `Anulacion::rechazo`): quién la pidió y quién la
/// rechazó, cuándo y por qué. El conteo siguió su paso.
class _AvisoRechazoAnulacion extends StatelessWidget {
  const _AvisoRechazoAnulacion({required this.r});

  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) {
    final pidio = [txt(r, 'pidio'), txt(r, 'pedida')].where((s) => s.isNotEmpty).join(' · ');
    return _AvisoDeAnulacion(
      key: const ValueKey('cn_rechazo_anulacion'),
      titulo: 'Solicitud de anulación rechazada',
      tono: tonoGris,
      quien: ['Lo rechazó ${_quienYCuando(r)}', if (pidio.isNotEmpty) 'la pidió $pidio'].join(' · '),
      motivo: txt(r, 'motivo'),
      pie: txt(r, 'motivo_pedida').isEmpty ? '' : 'Se pidió por: ${txt(r, 'motivo_pedida')}',
    );
  }
}

/// Productos, Faltan (con su dinero), Sobran (con el suyo), la Neta y lo que quedó por contar (`cifras` de la web).
class _Cifras extends StatelessWidget {
  const _Cifras({required this.x});

  final Map<String, dynamic> x;

  @override
  Widget build(BuildContext context) {
    final neta = aNum(x['neta']);
    final pc = !aBool(x['es_especifico']) && x['por_contar'] is Map<String, dynamic> ? x['por_contar'] as Map<String, dynamic> : null;
    Widget cifra(String et, String v, {bool cero = false, Widget? debajo, Color? color}) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(et.toUpperCase(), style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.gris)),
              Text(v,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: cero ? pal.gris2 : pal.oscuro(color ?? pal.tinta),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )),
              if (debajo != null) debajo,
            ],
          ),
        );
    Widget plata(dynamic m, Color tono) {
      final v = aNum(m);
      return Text(dineroConteo(v), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: v == 0 ? pal.gris2 : pal.oscuro(tono)));
    }

    final mas = aInt(pc?['mas']);
    final menos = aInt(pc?['menos']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cifra('Productos', cantConteo(aNum(x['productos'])), cero: aNum(x['productos']) == 0),
            cifra('Faltan', cantConteo(aNum(x['faltante_u'])), cero: aNum(x['faltante_u']) == 0, debajo: plata(x['monto_faltante'], _rojo)),
            cifra('Sobran', cantConteo(aNum(x['sobrante_u'])), cero: aNum(x['sobrante_u']) == 0, debajo: plata(x['monto_sobrante'], _verde)),
            cifra('Neta', dineroConteo(neta), cero: neta == 0, color: neta < 0 ? _rojo : _verde),
          ],
        ),
        if (pc != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text.rich(
              TextSpan(
                style: TextStyle(fontSize: 12, color: pal.gris),
                children: [
                  const TextSpan(text: 'Por contar: '),
                  TextSpan(text: cantConteo(mas), style: TextStyle(fontWeight: FontWeight.w800, color: mas > 0 ? pal.oscuro(const Color(0xFFB45309)) : pal.gris)),
                  const TextSpan(text: ' con stock · '),
                  TextSpan(text: cantConteo(menos), style: TextStyle(fontWeight: FontWeight.w800, color: menos > 0 ? pal.oscuro(_rojo) : pal.gris)),
                  const TextSpan(text: ' en negativo'),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Un conteo en la lista (`tarjeta` de la web): el número, la tienda, quién lo contó y su líder, el estado con su fase,
/// «Te toca», el motivo, las cifras y el botón del paso que le toca a quien mira; si no le toca nada, «Ver detalle».
class _TarjetaConteo extends StatelessWidget {
  const _TarjetaConteo({required this.it, required this.alAbrir, required this.alPaso, required this.alAyudar});

  final Map<String, dynamic> it;
  final VoidCallback alAbrir;
  final ValueChanged<Map<String, dynamic>> alPaso;

  /// «Ayudar a contar» (false) o «Seguir ayudando» (true), en el conteo abierto de otro.
  final ValueChanged<bool> alAyudar;

  @override
  Widget build(BuildContext context) {
    final ayuda = ayudaDeLaTarjeta(it);
    final principal = ayuda != null ? null : pasoDeLaTarjeta(it);
    final estado = aMapa(it['estado']);
    final clave = txt(estado, 'clave');
    final lider = txt(it, 'lider');
    final sub = [
      quienCuentaConteo(it),
      lider.isNotEmpty ? 'Líder: $lider' : 'Sin líder de tienda',
      txt(it, 'fecha'),
    ].where((s) => s.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: alAbrir,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.claro(const Color(0xFFE7E9EC)))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(txt(it, 'numero'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
                    Text(txt(it, 'hace'), style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(txt(it, 'tienda').isEmpty ? 'Sin tienda' : txt(it, 'tienda'),
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta2)),
                ),
                Text(sub, style: TextStyle(fontSize: 12, color: pal.gris)),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _ChipEstado(x: it),
                      if (aBool(it['es_especifico'])) const Pastilla('Conteo específico', fondo: _violetaFondo, letra: _violeta, grande: true),
                      if (aBool(it['por_hacer'])) Pastilla('Te toca', fondo: const Color(0xFFFEF3C7), letra: const Color(0xFFB45309), grande: true),
                      if (it['solicitud_anulacion'] is Map) Pastilla('Anulación pedida', fondo: const Color(0xFFFEE2E2), letra: _rojo, grande: true),
                      if (lider.isEmpty && clave == 'aprobado') Pastilla('Sin líder de tienda', fondo: const Color(0xFFFEE2E2), letra: _rojo, grande: true),
                    ],
                  ),
                ),
                if (txt(estado, 'detalle').isNotEmpty) _Motivo(clave: clave, detalle: txt(estado, 'detalle')),
                if (it['anulacion'] is Map) _AvisoAnulacion(a: aMapa(it['anulacion'])),
                if (it['solicitud_anulacion'] is Map) _AvisoSolicitud(s: aMapa(it['solicitud_anulacion'])),
                Padding(padding: const EdgeInsets.only(top: 10), child: _Cifras(x: it)),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: ayuda != null
                      ? BotonAyudarConteo(sigo: ayuda.sigo, alTocar: () => alAyudar(ayuda.sigo))
                      : principal != null
                      ? FilledButton(
                          onPressed: () => alPaso(principal),
                          style: FilledButton.styleFrom(
                            backgroundColor: colorDelPaso(principal),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(double.infinity, 40),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text(txt(principal, 'etiqueta'), textAlign: TextAlign.center),
                        )
                      : SizedBox(width: double.infinity, child: OutlinedButton(onPressed: alAbrir, child: const Text('Ver detalle'))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «Ayudar a contar» (con contorno: todavía no ayuda) o «Seguir ayudando» (lleno), a lo ancho.
class BotonAyudarConteo extends StatelessWidget {
  const BotonAyudarConteo({super.key, required this.sigo, required this.alTocar, this.ancho = true});

  final bool sigo;
  final VoidCallback alTocar;
  final bool ancho;

  @override
  Widget build(BuildContext context) {
    final forma = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    final tam = Size(ancho ? double.infinity : 0, 44);
    const azul = Color(0xFF1D4ED8);
    return sigo
        ? FilledButton.icon(
            key: const ValueKey('cn_seguir_ayudando'),
            onPressed: alTocar,
            icon: const Icon(Icons.groups_rounded, size: 20),
            label: const Text('Seguir ayudando'),
            style: FilledButton.styleFrom(backgroundColor: azul, foregroundColor: Colors.white, minimumSize: tam, shape: forma),
          )
        : OutlinedButton.icon(
            key: const ValueKey('cn_ayudar'),
            onPressed: alTocar,
            icon: const Icon(Icons.volunteer_activism_outlined, size: 20),
            label: const Text('Ayudar a contar'),
            style: OutlinedButton.styleFrom(
              foregroundColor: pal.oscuro(azul),
              side: BorderSide(color: pal.oscuro(azul), width: 1.5),
              minimumSize: tam,
              shape: forma,
            ),
          );
  }
}

/// Un conteo abierto de otro que no está en la lista de quien mira (`de_otros`, `tarjetaDeOtro` de la web): lo justo para
/// decidir si ayuda.
class TarjetaDeOtroConteo extends StatelessWidget {
  const TarjetaDeOtroConteo({super.key, required this.c, required this.alAyudar});

  final Map<String, dynamic> c;
  final ValueChanged<bool> alAyudar;

  @override
  Widget build(BuildContext context) {
    final lineas = aInt(c['lineas']);
    final listos = aInt(c['listos']);
    final sub = [
      'De ${txt(c, 'dueno').isEmpty ? 'otro analista' : txt(c, 'dueno')}',
      '$listos de $lineas ${lineas == 1 ? 'listo' : 'listos'}',
      if (txt(c, 'guardado_hace').isNotEmpty) 'guardado ${txt(c, 'guardado_hace')}',
    ].join(' · ');
    final mas = [
      for (final n in (c['tambien_ayudan'] is List ? c['tambien_ayudan'] as List : const [])) aTexto(n),
    ].where((n) => n.isNotEmpty).toList();
    final sigo = aBool(c['ayudo']);
    return Padding(
      key: ValueKey('cn_otro_${aInt(c['id'])}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: pal.tarjeta,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: pal.claro(const Color(0xFFE7E9EC))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(txt(c, 'numero'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
                if (aBool(c['es_especifico'])) const Pastilla('Específico', fondo: _violetaFondo, letra: _violeta),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(txt(c, 'tienda').isEmpty ? 'Sin tienda' : txt(c, 'tienda'),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta2)),
            ),
            Text(sub, style: TextStyle(fontSize: 12, color: pal.gris)),
            if (mas.isNotEmpty) Text('También ${mas.length == 1 ? 'ayuda' : 'ayudan'} ${mas.join(', ')}', style: TextStyle(fontSize: 12, color: pal.gris)),
            if (lineas > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: listos / lineas,
                    minHeight: 5,
                    backgroundColor: pal.claro(const Color(0xFFE2E8F0)),
                    color: const Color(0xFF15803D),
                    semanticsLabel: '$listos de $lineas listos',
                  ),
                ),
              ),
            Padding(padding: const EdgeInsets.only(top: 10), child: BotonAyudarConteo(sigo: sigo, alTocar: () => alAyudar(sigo))),
          ],
        ),
      ),
    );
  }
}

// ── El detalle ───────────────────────────────────────────────────────

/// Lo que no va en el pie de la hoja (`FUERA_DEL_PIE` de la web): «Devolver un paso» va con «Lo que ha pasado», y anular
/// o pedir la anulación, en su bloque al final.
const _fueraDelPie = {'devolver', 'anular', 'solicitar_anulacion'};

/// La hoja de un conteo (`pintarHoja` de la web): la barra de fases y el estado, las cifras y sus datos, «Lo que ha
/// pasado», las cajas de faltantes y sobrantes (que Operaciones corrige), la diferencia neta y la deuda, el reporte, lo
/// contado con sus fotos y, a quien puede, «Eliminar». Abajo, los pasos de quien mira, cada uno en el MISMO cuadro de la
/// ficha del chat (`pedirNotaDelPaso`); hecho, la hoja se repinta con el detalle que devuelve el servidor.
class ConteoDetallePantalla extends StatefulWidget {
  const ConteoDetallePantalla({
    super.key,
    required this.api,
    required this.id,
    this.item,
    this.paso,
    this.fases,
    this.alCambiar,
    this.local,
    this.miId = 0,
    this.enlaceWeb = '',
  });

  final Api api;
  final int id;

  /// La pantalla web del conteo: a quien no entra al conteo de Mi panel (403 o 404) se le ofrece abrirla.
  final String enlaceWeb;

  /// La tarjeta de la lista: el número del título mientras llega el detalle.
  final Map<String, dynamic>? item;

  /// El paso del botón de la tarjeta: su cuadro se abre en cuanto llega el detalle.
  final String? paso;

  /// Las fases de la barra (las del inicio de la lista); sin ellas, las de siempre.
  final List<Map<String, dynamic>>? fases;

  /// Hecho un paso: la lista de detrás se pone al día.
  final VoidCallback? alCambiar;

  final AlmacenLocal? local;
  final int miId;

  @override
  State<ConteoDetallePantalla> createState() => _ConteoDetallePantallaState();
}

class _ConteoDetallePantallaState extends State<ConteoDetallePantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  int? _errorStatus;
  bool _ocupado = false;
  bool _pasoAbierto = false;
  String? _bajando;
  final _ver = <String, int>{'faltante': 30, 'sobrante': 30, 'contados': 40};
  String _contFiltro = 'todos';
  final _contBusca = TextEditingController();
  final _cajaBusca = <String, TextEditingController>{
    'faltante': TextEditingController(),
    'sobrante': TextEditingController(),
  };
  int _vez = 0;

  List<Map<String, dynamic>> get _fases => (widget.fases == null || widget.fases!.isEmpty) ? _fasesDeReserva : widget.fases!;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _contBusca.dispose();
    for (final c in _cajaBusca.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargar() async {
    final vez = ++_vez;
    final teniamosDatos = _d != null;
    setState(() {
      _error = null;
      _errorStatus = null;
    });
    if (_d == null) {
      final cache = await widget.api.leerCache('/mi-panel/conteos/${widget.id}');
      if (cache != null && mounted && vez == _vez && _d == null) {
        setState(() => _d = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/conteos/${widget.id}'));
      if (!mounted || vez != _vez) return;
      setState(() => _d = r);
      _abrirPasoDeLaTarjeta();
    } on ApiError catch (e) {
      if (!mounted || vez != _vez) return;
      if (_d != null) {
        if (teniamosDatos || !e.sinRed) {
          avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se puso al día.' : e.mensaje, mal: true);
        }
        return;
      }
      setState(() {
        _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
        _errorStatus = e.status;
      });
    }
  }

  Map<String, dynamic>? _accion(String clave) => aListaDeMapas(_d?['acciones']).where((a) => txt(a, 'clave') == clave).firstOrNull;

  /// El paso del botón de la tarjeta, una sola vez y con el de AHORA (pudo cambiar desde la lista).
  void _abrirPasoDeLaTarjeta() {
    final clave = widget.paso;
    if (_pasoAbierto || clave == null || clave.isEmpty) return;
    _pasoAbierto = true;
    final a = _accion(clave);
    if (a == null) {
      avisoCorto(context, 'Ese paso ya no está a tu cargo: el conteo cambió mientras tanto.', mal: true);
      return;
    }
    if (txt(a, 'enlace').isNotEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tocar(a);
    });
  }

  List<Map<String, dynamic>> get _lineas => aListaDeMapas(_d?['lineas']);

  /// En blanco: todavía sin contar (29 oct 2026; el 0 es «no hay ninguno» y sí deja terminar).
  List<Map<String, dynamic>> get _ceros => [for (final l in _lineas) if (aNumONulo(l['contado']) == null) l];

  List<Map<String, dynamic>> get _sinFoto => [for (final l in _lineas) if (aListaDeMapas(l['fotos']).isEmpty) l];

  Future<void> _contar() async {
    await abrirContarConteo(context, widget.api, id: widget.id, local: widget.local, miId: widget.miId, abrirElDetalle: false);
    if (!mounted) return;
    widget.alCambiar?.call();
    _cargar();
  }

  Future<void> _tocar(Map<String, dynamic> a) async {
    if (_ocupado) return;
    final clave = txt(a, 'clave');
    if (txt(a, 'enlace').isNotEmpty) {
      await _contar();
      return;
    }
    final d = _d;
    if (d == null) return;
    if (clave == 'aplicar' && aBool(d['sin_lider'])) {
      avisoCorto(context, 'No se puede aplicar: la tienda no tiene líder de tienda asignado. Asígnalo en Configuración → Ubicaciones y vuelve a abrir el conteo.', mal: true);
      return;
    }
    final porContar = aBool(d['es_especifico']) ? 0 : porContarDeConteo(d);
    if (clave == 'finalizar' && (_ceros.isNotEmpty || _sinFoto.isNotEmpty || porContar > 0)) {
      await _noSePuedeTerminar();
      return;
    }
    final nota = await pedirNotaDelPaso(context, a);
    if (nota == null || !mounted) return;
    await _mandar({'accion': clave, 'nota': nota});
  }

  /// Las reglas de la pantalla de contar: un producto sin cantidad o sin su foto no deja terminar. Se dice cuáles y se lleva a
  /// arreglarlos (el servidor lo mira igual, `AvisoConteo::faltaParaTerminar`).
  Future<void> _noSePuedeTerminar() async {
    final ceros = _ceros;
    final sinFoto = _sinFoto;
    final tienda = aBool(_d?['es_especifico']) ? 0 : porContarDeConteo(_d ?? const {});
    final seguir = _accion('continuar');
    List<Widget> lista(List<Map<String, dynamic>> l) => [
          for (final x in l.take(8)) Text('• ${txt(x, 'producto')}', style: TextStyle(fontSize: 13, color: pal.tinta2)),
          if (l.length > 8) Text('y ${l.length - 8} más', style: TextStyle(fontSize: 13, color: pal.gris)),
        ];
    final ir = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Todavía no se puede terminar'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (ceros.isNotEmpty) ...[
                Text(
                    ceros.length == 1
                        ? 'Un producto no tiene cantidad (0 si no hay ninguno). Cuéntalo o quítalo en la pantalla de contar.'
                        : '${ceros.length} productos no tienen cantidad (0 si no hay ninguno). Cuéntalos o quítalos en la pantalla de contar.',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
                ...lista(ceros),
                const SizedBox(height: 8),
              ],
              if (sinFoto.isNotEmpty) ...[
                Text(
                    sinFoto.length == 1
                        ? 'Un producto no tiene foto. Tómasela en la pantalla de contar.'
                        : '${sinFoto.length} productos no tienen foto. Tómale una a cada uno en la pantalla de contar.',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
                ...lista(sinFoto),
                const SizedBox(height: 8),
              ],
              if (tienda > 0)
                Text(
                    tienda == 1
                        ? 'Falta 1 producto de la tienda por contar. Agrégalo y cuéntalo en la pantalla de contar, con 0 si no hay ninguno.'
                        : 'Faltan ${cantConteo(tienda)} productos de la tienda por contar. Agrégalos y cuéntalos en la pantalla de contar, con 0 si no hay ninguno.',
                    key: const ValueKey('cn_falta_tienda'),
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cerrar')),
          if (seguir != null) FilledButton(onPressed: () => Navigator.of(c).pop(true), child: Text(txt(seguir, 'etiqueta'))),
        ],
      ),
    );
    if (ir == true && mounted) await _contar();
  }

  /// Un paso (o «Eliminar»): el método de la web. Hecho, la hoja se repinta con lo que devuelve; sin detalle (ya no lo
  /// ve, o lo eliminó), se cierra con su aviso.
  Future<void> _mandar(Map<String, String> campos) async {
    final mensajero = ScaffoldMessenger.of(context);
    final navegador = Navigator.of(context);
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.api.post('/mi-panel/conteos/${widget.id}/accion', campos));
      widget.alCambiar?.call();
      final msg = txt(r, 'msg').isEmpty ? 'Listo.' : txt(r, 'msg');
      final detalle = r['detalle'];
      if (!mounted) return;
      if (detalle is! Map<String, dynamic>) {
        navegador.pop();
        mensajero
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(msg)));
        return;
      }
      setState(() {
        _d = detalle;
        _ocupado = false;
      });
      avisoCorto(context, msg);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisoCorto(context, e.sinRed ? '${e.avisoCorto}: el paso no se hizo.' : e.mensaje, mal: true);
      // El paso ya no toca (otro lo hizo antes, o cambió de paso): se pone al día lo que se ve.
      if (!e.sinRed && (e.status == 422 || e.status == 404 || e.status == 200)) _cargar();
    }
  }

  Future<void> _eliminar() async {
    final d = _d;
    if (d == null) return;
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Eliminar el conteo'),
        content: Text('Se borra el conteo #${widget.id} con todas sus líneas y fotos, sin tocar el stock. Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.of(c).pop(true),
            style: FilledButton.styleFrom(backgroundColor: _rojo, foregroundColor: Colors.white),
            child: const Text('Eliminar el conteo'),
          ),
        ],
      ),
    );
    if (si == true && mounted) await _mandar({'accion': 'eliminar', 'nota': ''});
  }

  /// Corregir una línea (el lápiz), quitarla de su caja o añadirla a una: su editor, que guarda con el método de la web.
  Future<void> _editarLinea(Map<String, dynamic> l, String tipo, {String caja = ''}) async {
    final r = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditorLinea(api: widget.api, conteo: widget.id, linea: l, tipo: tipo, caja: caja),
    );
    if (r == null || !mounted) return;
    widget.alCambiar?.call();
    final detalle = r['detalle'];
    if (detalle is Map<String, dynamic>) setState(() => _d = detalle);
    final nombreCaja = caja == 'faltante' ? 'Faltantes' : 'Sobrantes';
    avisoCorto(
        context,
        tipo == 'quitar'
            ? 'Quitado de la caja: queda exacto.'
            : tipo == 'anadir'
                ? 'Añadido a $nombreCaja.'
                : (txt(r, 'msg').isEmpty ? 'Cantidad corregida.' : txt(r, 'msg')));
  }

  /// «＋ Añadir a…»: elegir uno que salió exacto y en verdad falta o sobra. A Faltantes, solo los que tienen algo en el
  /// sistema: con 0 no puede faltar nada.
  Future<void> _anadir(String caja) async {
    final libres = _libresDe(caja);
    final elegido = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ElegirExacto(libres: libres, caja: caja),
    );
    if (elegido == null || !mounted) return;
    final l = _lineas.where((x) => aInt(x['id']) == elegido).firstOrNull;
    if (l != null) await _editarLinea(l, 'anadir', caja: caja);
  }

  List<Map<String, dynamic>> _libresDe(String caja) =>
      [for (final x in aListaDeMapas(_d?['exactos_libres'])) if (caja != 'faltante' || aNum(x['sistema']) > 0) x];

  /// Baja un PDF o el CSV con el token y lo abre con la app del teléfono que lo sepa leer. Lo que no es del reporte
  /// (el ajuste de stock, la ficha web) se abre en el sistema.
  Future<void> _bajarYAbrir(String relativa, String archivo, String tipo) async {
    final url = urlDeLaAppConteo(relativa);
    if (url == null) {
      await abrirEnlace(context, urlDelSitio(relativa));
      return;
    }
    if (_bajando != null) return;
    final mensajero = ScaffoldMessenger.of(context);
    setState(() => _bajando = archivo);
    try {
      final dir = await getTemporaryDirectory();
      final nombre = archivo.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
      final f = await widget.api.descargar(url, File('${dir.path}/$nombre'));
      final r = await OpenFilex.open(f.path, type: tipo);
      if (r.type == ResultType.noAppToOpen) {
        mensajero.showSnackBar(const SnackBar(content: Text('No hay en el teléfono una app que abra este tipo de archivo.')));
      } else if (r.type != ResultType.done) {
        mensajero.showSnackBar(SnackBar(content: Text(r.message.isEmpty ? 'No se pudo abrir el archivo.' : r.message)));
      }
    } on ApiError catch (e) {
      mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: el archivo no se pudo bajar.' : e.mensaje)));
    } catch (_) {
      mensajero.showSnackBar(const SnackBar(content: Text('No se pudo abrir el archivo.')));
    }
    if (mounted) setState(() => _bajando = null);
  }

  void _verFotos(Map<String, dynamic> l, int i) {
    final fotos = aListaDeMapas(l['fotos']);
    verImagenes(
      context,
      [for (final f in fotos) NetworkImage(urlFotoConteo(txt(f, 'path')), headers: widget.api.cabeceras)],
      inicial: i,
      titulo: txt(l, 'producto'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final cab = d ?? widget.item ?? const <String, dynamic>{};
    final numero = txt(cab, 'numero').isEmpty ? 'Conteo #${widget.id}' : txt(cab, 'numero');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.pantalla(pal.superficie),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(numero),
            if (txt(cab, 'tienda').isNotEmpty) Text(txt(cab, 'tienda'), style: TextStyle(fontSize: 12.5, color: pal.gris)),
          ],
        ),
      ),
      body: d == null
          ? (_error != null && (_errorStatus == 403 || _errorStatus == 404) && widget.enlaceWeb.isNotEmpty
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CargandoFicha(error: _error),
                    OutlinedButton(
                      onPressed: () => abrirEnlace(context, urlDelSitio(widget.enlaceWeb)),
                      child: const Text('Abrir en el sistema ↗'),
                    ),
                  ],
                )
              : CargandoFicha(error: _error, alReintentar: _error == null || _errorStatus == 403 || _errorStatus == 404 ? null : _cargar))
          : RefreshIndicator(onRefresh: _cargar, child: _cuerpo(d)),
      bottomNavigationBar: d == null ? null : _pie(d),
    );
  }

  Widget _cuerpo(Map<String, dynamic> d) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        _bloqueEstado(d),
        _bloqueResumen(d),
        _bloqueFlujo(d),
        ..._bloqueCajas(d),
        if (_bloqueReporte(d) case final rep?) rep,
        _bloqueContados(d),
        if (_bloqueAnulacion(d) case final anul?) anul,
        if (aBool(d['puede_eliminar']))
          _Bloque(
            titulo: 'Eliminar el conteo',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Se borra con todas sus líneas y fotos, sin tocar el stock. No se puede deshacer.', style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35)),
                const SizedBox(height: 8),
                BotonDelPaso(texto: '🗑️ Eliminar el conteo', estilo: 'peligro', alTocar: _ocupado ? null : _eliminar),
              ],
            ),
          ),
      ],
    );
  }

  /// «Anular por Dirección» (Dirección) o «Solicitar anulación» (quien participa en el conteo), 12 nov 2026: al final de la
  /// hoja, como «Eliminar», con lo que hace cada uno (`bloqueAnulacion` de la web). No son un paso del flujo: el pie es para
  /// decidir. Aprobar y rechazar una solicitud pendiente sí van en el pie.
  Widget? _bloqueAnulacion(Map<String, dynamic> d) {
    final a = _accion('anular') ?? _accion('solicitar_anulacion');
    if (a == null) return null;
    final anular = txt(a, 'clave') == 'anular';
    return _Bloque(
      key: const ValueKey('cn_anulacion'),
      titulo: anular ? 'Anular por Dirección' : '¿Este conteo está mal?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (txt(a, 'ayuda').isNotEmpty) Text(txt(a, 'ayuda'), style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35)),
          const SizedBox(height: 8),
          BotonDelPaso(texto: txt(a, 'etiqueta'), estilo: txt(a, 'estilo'), alTocar: _ocupado ? null : () => _tocar(a)),
        ],
      ),
    );
  }

  // ── El estado ──

  Widget _bloqueEstado(Map<String, dynamic> d) {
    final estado = aMapa(d['estado']);
    final clave = txt(estado, 'clave');
    final rech = aMapa(aMapa(d['flujo'])['rechazo']);
    final de = rech.isEmpty
        ? null
        : (
            titulo: txt(rech, 'de') == 'administracion'
                ? 'Rechazado por administración'
                : (txt(rech, 'de') == 'tienda' ? 'Rechazado por la tienda' : 'Rechazado'),
            quien: txt(rech, 'quien'),
            cuando: txt(rech, 'cuando'),
          );
    return _Bloque(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BarraFases(d: d, fases: _fases),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _ChipEstado(x: d),
              if (aBool(d['es_especifico'])) const Pastilla('Conteo específico', fondo: _violetaFondo, letra: _violeta, grande: true),
              if (aBool(d['por_hacer'])) Pastilla('Te toca', fondo: const Color(0xFFFEF3C7), letra: const Color(0xFFB45309), grande: true),
            ],
          ),
          if (txt(estado, 'detalle').isNotEmpty)
            clave == 'aplicado'
                ? Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(txt(estado, 'detalle'), style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35)),
                  )
                : _Motivo(clave: clave, detalle: txt(estado, 'detalle'), de: clave == 'rechazado' ? de : null),
          if (d['anulacion'] is Map) _AvisoAnulacion(a: aMapa(d['anulacion']), conDetalle: true),
          if (d['solicitud_anulacion'] is Map)
            _AvisoSolicitud(
              s: aMapa(d['solicitud_anulacion']),
              pie: _accion('aprobar_anulacion') != null
                  ? 'Apruébala o recházala con los botones de abajo.'
                  : 'Falta que Dirección la responda. Mientras tanto, el conteo sigue en su paso.',
            ),
          // La última solicitud rechazada (`Anulacion::rechazo`), si el servidor la manda; sin ella, «Lo que ha pasado» la cuenta.
          if (d['rechazo_anulacion'] is Map && d['solicitud_anulacion'] is! Map && d['anulacion'] is! Map)
            _AvisoRechazoAnulacion(r: aMapa(d['rechazo_anulacion'])),
          if (txt(d, 'aviso_lider').isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: tonoRojo.fondo, borderRadius: BorderRadius.circular(10), border: Border.all(color: tonoRojo.borde)),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: 'Sin líder de tienda. ', style: TextStyle(fontWeight: FontWeight.w800, color: tonoRojo.letra)),
                TextSpan(text: txt(d, 'aviso_lider'), style: TextStyle(color: pal.tinta2)),
              ]), style: const TextStyle(fontSize: 12.5, height: 1.35)),
            ),
        ],
      ),
    );
  }

  /// Las cifras y los nombres de la web: quien cuenta es el analista; el líder de tienda es a quien se le carga la deuda,
  /// y «Lo acepta», el usuario de la tienda al que se le asignó al terminarlo.
  Widget _bloqueResumen(Map<String, dynamic> d) {
    final flujo = aMapa(d['flujo']);
    return _Bloque(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Cifras(x: d),
          if (!aBool(d['es_especifico']) && d['por_contar'] is Map)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Productos de la tienda con stock que este conteo no incluyó: en vivo mientras está abierto; fijo desde que se terminó.',
                  style: TextStyle(fontSize: 11.5, color: pal.gris, height: 1.35)),
            ),
          const SizedBox(height: 8),
          _Dato(etiqueta: 'Tienda', valor: txt(d, 'tienda')),
          _Dato(etiqueta: 'Analista', valor: txt(d, 'supervisor')),
          // Quien ayudó a contarlo (16 nov 2026), con los productos que contó cada uno.
          if (loContaronConteo(d).isNotEmpty) _Dato(etiqueta: 'Lo contaron', valor: loContaronConteo(d)),
          _Dato(etiqueta: 'Líder de tienda', valor: txt(d, 'lider').isEmpty ? 'Sin asignar' : txt(d, 'lider')),
          if (txt(flujo, 'responsable').isNotEmpty) _Dato(etiqueta: 'Lo acepta', valor: txt(flujo, 'responsable')),
          if (txt(d, 'fecha').isNotEmpty) _Dato(etiqueta: 'Abierto', valor: txt(d, 'fecha')),
          if (txt(d, 'notas').isNotEmpty) NotaCitada(txt(d, 'notas')),
        ],
      ),
    );
  }

  // ── Lo que ha pasado ──

  Widget _bloqueFlujo(Map<String, dynamic> d) {
    final flujo = aMapa(d['flujo']);
    final cierre = aMapa(flujo['cierre']);
    final ajuste = aMapa(cierre['ajuste']);
    final historial = aListaDeMapas(d['historial']);
    final estado = aMapa(d['estado']);
    final clave = txt(estado, 'clave');
    final cerrado = conteoCerrado(clave);
    // La última devolución, ya superada: quien decide tiene que saber que ya lo devolvieron y por qué. La devolución a
    // Operaciones y el rechazo de administración ya van en la línea de tiempo con su hora: esas no se repiten.
    final antes = txt(flujo, 'devolucion');
    final notaRechazo = txt(aMapa(flujo['rechazo']), 'nota');
    final mismoRechazo = antes.isNotEmpty && notaRechazo.isNotEmpty && antes.startsWith('RECHAZADO ') && antes.endsWith(notaRechazo);
    final enLaLinea = antes.startsWith('DEVUELTO A OPERACIONES ');
    final verAntes = antes.isNotEmpty && antes != txt(estado, 'detalle') && !mismoRechazo && !enLaLinea;
    final ma = leerMotivoConteo(antes);
    final devolver = _accion('devolver');
    final filas = <Widget>[];
    for (final e in historial) {
      final que = txt(e, 'que');
      // La anulación en rojo, pedirla en naranja y la solicitud rechazada en gris (12 nov 2026, como la web).
      final color = que.startsWith('Rechazado') || que.startsWith('Anulado')
          ? _rojo
          : que.startsWith('Devuelto') || que.startsWith('Anulación pedida')
              ? const Color(0xFFC2410C)
              : que.startsWith('Descartado') || que.startsWith('Solicitud de anulación')
                  ? pal.gris
                  : pal.tinta2;
      final quien = [txt(e, 'quien'), txt(e, 'cuando')].where((s) => s.isNotEmpty).join(' · ');
      filas.add(Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(border: filas.isEmpty ? null : Border(top: BorderSide(color: pal.borde))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(que, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(color))),
            if (quien.isNotEmpty) Text(quien, style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()])),
            if (que.startsWith('Aplicado') && ajuste.isNotEmpty)
              InkWell(
                onTap: () => abrirEnlace(context, urlDelSitio(txt(ajuste, 'url'))),
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('Ajuste de stock ${txt(ajuste, 'ref')} ↗', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tgAzulTexto)),
                ),
              )
            else if (txt(e, 'nota').isNotEmpty)
              NotaCitada(txt(e, 'nota')),
          ],
        ),
      ));
    }
    if (!cerrado) {
      final tono = tonoDeConteo(txt(estado, 'color'));
      filas.add(Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
        decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(10)),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: 'Ahora · ', style: TextStyle(fontWeight: FontWeight.w800, color: tono.letra)),
            TextSpan(
              text: '${quienSigueConteo(d)}${d['solicitud_anulacion'] is Map ? ' Y Dirección tiene que responder la solicitud de anulación.' : ''}',
              style: TextStyle(color: pal.tinta2),
            ),
          ]),
          style: const TextStyle(fontSize: 12.5, height: 1.35),
        ),
      ));
    }
    return _Bloque(
      titulo: 'Lo que ha pasado',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...filas,
          if (verAntes)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: tonoNaranja.fondo, borderRadius: BorderRadius.circular(10)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('↩️ Lo devolvieron antes${[ma.quien, ma.cuando].where((s) => s.isNotEmpty).map((s) => ' · $s').join()}',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: tonoNaranja.letra)),
                  Text(ma.nota, style: TextStyle(fontSize: 12.5, color: pal.tinta2, height: 1.35)),
                ],
              ),
            ),
          // «Devolver un paso» va aquí: el pie es para decidir.
          if (devolver != null) ...[
            const SizedBox(height: 10),
            BotonDelPaso(texto: txt(devolver, 'etiqueta'), estilo: txt(devolver, 'estilo'), alTocar: _ocupado ? null : () => _tocar(devolver)),
            if (txt(devolver, 'ayuda').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(txt(devolver, 'ayuda'), style: TextStyle(fontSize: 12, color: pal.gris)),
              ),
          ],
        ],
      ),
    );
  }

  // ── Las cajas ──

  List<Widget> _bloqueCajas(Map<String, dynamic> d) {
    final t = aMapa(d['totales']);
    final falt = [for (final l in _lineas) if (txt(l, 'caja') == 'faltante') l];
    final sobr = [for (final l in _lineas) if (txt(l, 'caja') == 'sobrante') l];
    final neta = aNum(t['neta']);
    final sinPrecio = _lineas.any((l) => aNum(l['diferencia']) != 0 && !(aNum(l['precio']) > 0));
    final corregidas = _lineas.any((l) => aBool(l['corregida']));
    final estado = txt(aMapa(d['estado']), 'clave');
    final cerrado = conteoCerrado(estado);
    final deuda = aNum(t['deuda']);
    final String textoDeuda;
    if (cerrado) {
      textoDeuda = '';
    } else if (!(deuda > 0)) {
      textoDeuda = 'Sin deuda para el líder de tienda: ${aNum(t['monto_faltante']) > 0 ? 'lo que sobra cubre lo que falta.' : 'no falta nada.'}';
    } else {
      textoDeuda = 'Si se aplica así, se le carga ${dineroConteo(deuda)} como deuda a '
          '${txt(d, 'lider').isNotEmpty ? '${txt(d, 'lider')}, líder de tienda.' : 'el líder de tienda, que todavía no está asignado.'}';
    }
    final supNeta = aNum(t['supervisor_neta']);
    return [
      _caja(d, 'faltante', falt, aNum(t['monto_faltante'])),
      _caja(d, 'sobrante', sobr, aNum(t['monto_sobrante'])),
      _Bloque(
        titulo: 'Diferencia neta',
        derecha: 'al precio de venta',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Total('Faltante', dineroConteo(aNum(t['monto_faltante'])), color: _rojo),
            _Total('Sobrante', dineroConteo(aNum(t['monto_sobrante'])), color: _verde),
            _Total('Neta', dineroConteo(neta), grande: true, color: neta < 0 ? _rojo : (neta > 0 ? _verde : null)),
            if (textoDeuda.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(textoDeuda, style: TextStyle(fontSize: 12.5, color: pal.tinta2, height: 1.35))),
            if (sinPrecio)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Los insumos y el material POP cuentan a \$0.', style: TextStyle(fontSize: 12, color: pal.gris)),
              ),
            if (corregidas) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text('LO QUE CONTÓ EL ANALISTA, ANTES DE LAS CORRECCIONES',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.gris)),
              ),
              _Total('Faltaban ${cantConteo(aNum(t['supervisor_faltante_u']))}', dineroConteo(aNum(t['supervisor_monto_faltante'])), color: _rojo),
              _Total('Sobraban ${cantConteo(aNum(t['supervisor_sobrante_u']))}', dineroConteo(aNum(t['supervisor_monto_sobrante'])), color: _verde),
              _Total('Neta', dineroConteo(supNeta), grande: true, color: supNeta < 0 ? _rojo : (supNeta > 0 ? _verde : null)),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _caja(Map<String, dynamic> d, String tipo, List<Map<String, dynamic>> lineas, double total) {
    final titulo = tipo == 'faltante' ? 'Faltantes' : 'Sobrantes';
    final ctrl = _cajaBusca[tipo]!;
    final qRaw = ctrl.text.trim();
    final tokens = _tokensConteo(qRaw);
    final sup = txt(d, 'supervisor');
    final filtradas = tokens.isEmpty
        ? lineas
        : [for (final l in lineas) if (_coincideLineaConteo(l, tokens, supervisor: sup)) l];
    final tope = _ver[tipo] ?? 30;
    final vis = filtradas.take(tope).toList();
    final puede = aBool(d['puede_editar_cantidad']);
    final libres = puede ? _libresDe(tipo) : const <Map<String, dynamic>>[];
    return _Bloque(
      titulo: '$titulo · ${lineas.length}',
      derecha: qRaw.isNotEmpty ? '${filtradas.length} de ${lineas.length}' : dineroConteo(total),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (lineas.length >= 4 || qRaw.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                key: ValueKey('cn_buscar_caja_$tipo'),
                controller: ctrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Buscar en ${titulo.toLowerCase()} (SKU, producto, marca, nota)…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: qRaw.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Limpiar búsqueda',
                          onPressed: () {
                            ctrl.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          if (lineas.isEmpty)
            Text('Sin ${titulo.toLowerCase()}.', style: TextStyle(fontSize: 13, color: pal.gris))
          else if (filtradas.isEmpty)
            Text('Ningún producto en ${titulo.toLowerCase()} coincide con «$qRaw».', style: TextStyle(fontSize: 13, color: pal.gris)),
          for (var i = 0; i < vis.length; i++)
            _LineaCaja(
              l: vis[i],
              primera: i == 0,
              cabeceras: widget.api.cabeceras,
              puedeEditar: puede && !_ocupado,
              alCorregir: () => _editarLinea(vis[i], 'corregir'),
              alQuitar: () => _editarLinea(vis[i], 'quitar'),
            ),
          if (filtradas.length > vis.length)
            TextButton(onPressed: () => setState(() => _ver[tipo] = filtradas.length), child: Text('Ver los ${filtradas.length}')),
          if (lineas.isNotEmpty) _Total('Total ${tipo == 'faltante' ? 'faltante' : 'sobrante'}', dineroConteo(total), grande: true),
          if (libres.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(onPressed: _ocupado ? null : () => _anadir(tipo), child: Text('＋ Añadir a $titulo')),
            ),
        ],
      ),
    );
  }

  // ── El reporte ──

  Widget? _bloqueReporte(Map<String, dynamic> d) {
    final ajuste = aMapa(aMapa(aMapa(d['flujo'])['cierre'])['ajuste']);
    final csv = aMapa(d['csv']);
    final filas = <Widget>[];
    Widget fila(IconData icono, String titulo, String sub, VoidCallback alTocar, {bool bajando = false}) => InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                bajando
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(icono, size: 20, color: pal.tgAzulTexto),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                      if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    final pdf = txt(d, 'pdf');
    if (pdf.isNotEmpty) {
      final archivo = 'CONTEO-${widget.id}.pdf';
      filas.add(fila(Icons.print_outlined, 'Imprimir reporte', 'Se abre aparte, listo para imprimir', () => _bajarYAbrir(pdf, archivo, 'application/pdf'),
          bajando: _bajando == archivo));
    }
    for (final p in aListaDeMapas(d['pdfs'])) {
      final archivo = txt(p, 'archivo');
      filas.add(fila(Icons.download_rounded, txt(p, 'etiqueta'), archivo, () => _bajarYAbrir(txt(p, 'url'), archivo, 'application/pdf'),
          bajando: _bajando == archivo));
    }
    if (txt(csv, 'url').isNotEmpty) {
      final archivo = txt(csv, 'archivo');
      filas.add(fila(Icons.table_chart_outlined, 'Exportar CSV', '$archivo · para Excel', () => _bajarYAbrir(txt(csv, 'url'), archivo, 'text/csv'),
          bajando: _bajando == archivo));
    }
    if (ajuste.isNotEmpty) {
      filas.add(fila(Icons.open_in_new_rounded, 'Ajuste de stock ${txt(ajuste, 'ref')}', 'El que se generó al aplicarlo',
          () => abrirEnlace(context, urlDelSitio(txt(ajuste, 'url')))));
    }
    if (txt(d, 'link').isNotEmpty) {
      filas.add(fila(Icons.open_in_new_rounded, 'Abrir en el sistema', 'La ficha completa del conteo', () => abrirEnlace(context, urlDelSitio(txt(d, 'link')))));
    }
    if (filas.isEmpty) return null;
    return _Bloque(titulo: 'Reporte', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: filas));
  }

  // ── Lo contado ──

  Widget _bloqueContados(Map<String, dynamic> d) {
    final todas = _lineas;
    final qRaw = _contBusca.text.trim();
    final tokens = _tokensConteo(qRaw);
    final sup = txt(d, 'supervisor');
    bool esSinContar(Map<String, dynamic> l) => l.containsKey('sin_contar') ? aBool(l['sin_contar']) : aNumONulo(l['contado']) == null;
    final conDif = todas.where((l) => !esSinContar(l) && aNum(l['diferencia_supervisor']) != 0).length;
    final exactos = todas.where((l) => !esSinContar(l) && aNum(l['diferencia_supervisor']) == 0).length;
    final faltantes = todas.where((l) => !esSinContar(l) && aNum(l['diferencia_supervisor']) < 0).length;
    final sobrantes = todas.where((l) => !esSinContar(l) && aNum(l['diferencia_supervisor']) > 0).length;
    final conFoto = todas.where((l) => aListaDeMapas(l['fotos']).isNotEmpty).length;
    final lista = todas.where((l) {
      final sc = esSinContar(l);
      final dif = aNum(l['diferencia_supervisor']);
      if (_contFiltro == 'dif' && (sc || dif == 0)) return false;
      if (_contFiltro == 'exacto' && (sc || dif != 0)) return false;
      if (_contFiltro == 'faltante' && (sc || dif >= 0)) return false;
      if (_contFiltro == 'sobrante' && (sc || dif <= 0)) return false;
      if (_contFiltro == 'foto' && aListaDeMapas(l['fotos']).isEmpty) return false;
      return tokens.isEmpty || _coincideLineaConteo(l, tokens, supervisor: sup);
    }).toList();
    final hayFiltro = qRaw.isNotEmpty || _contFiltro != 'todos';
    final tope = _ver['contados'] ?? 40;
    final vis = lista.take(tope).toList();
    final quedan = lista.length - vis.length;
    return _Bloque(
      titulo: 'Productos contados',
      derecha: hayFiltro ? 'Mostrando ${lista.length} de ${todas.length}' : 'lo que contó el analista',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (todas.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                key: const ValueKey('cn_buscar_contados'),
                controller: _contBusca,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Buscar por SKU, producto, marca, nota o usuario…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: qRaw.isEmpty
                      ? null
                      : IconButton(
                          key: const ValueKey('cn_limpiar_contados'),
                          tooltip: 'Limpiar búsqueda',
                          onPressed: () {
                            _contBusca.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final o in [
                    ('todos', 'Todos', todas.length),
                    ('dif', 'Diferencias', conDif),
                    ('exacto', 'Exactos', exactos),
                    ('faltante', 'Faltantes', faltantes),
                    ('sobrante', 'Sobrantes', sobrantes),
                    ('foto', 'Con foto', conFoto),
                  ])
                    _Chip(
                      key: ValueKey('cn_filtro_${o.$1}'),
                      texto: '${o.$2} ${o.$3}',
                      activo: _contFiltro == o.$1,
                      chico: true,
                      alTocar: () => setState(() => _contFiltro = o.$1),
                    ),
                ],
              ),
            ),
          ],
          if (vis.isEmpty) ...[
            Text(qRaw.isNotEmpty ? 'Ningún producto coincide con «$qRaw».' : 'Ningún producto con este filtro.', style: TextStyle(fontSize: 13, color: pal.gris)),
            if (todas.isNotEmpty && hayFiltro)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const ValueKey('cn_reset_contados'),
                  onPressed: () {
                    _contBusca.clear();
                    setState(() => _contFiltro = 'todos');
                  },
                  child: const Text('Restablecer filtros'),
                ),
              ),
          ],
          for (var i = 0; i < vis.length; i++)
            _LineaContada(
              l: vis[i],
              primera: i == 0,
              api: widget.api,
              alVerFoto: (j) => _verFotos(vis[i], j),
            ),
          if (quedan > 0)
            TextButton(
              onPressed: () => setState(() => _ver['contados'] = tope + 40),
              child: Text('Ver ${quedan < 40 ? quedan : 40} más · quedan $quedan'),
            ),
        ],
      ),
    );
  }

  // ── El pie ──

  /// Los pasos de quien mira, con los botones de la ficha del chat: si son impares, el primero a lo ancho y los demás de
  /// dos en dos, como en la web. «Devolver un paso» va con «Lo que ha pasado». Sin ninguno, quién lo tiene y «Cerrar».
  Widget _pie(Map<String, dynamic> d) {
    final acciones = [for (final a in aListaDeMapas(d['acciones'])) if (!_fueraDelPie.contains(txt(a, 'clave'))) a];
    final filas = <Widget>[];
    if (acciones.isEmpty) {
      final quien = quienSigueConteo(d);
      if (quien.isNotEmpty) {
        filas.add(Text(quien, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35)));
      }
      filas.add(BotonDelPaso(texto: 'Cerrar', estilo: '', grande: true, alTocar: () => Navigator.of(context).pop()));
    } else {
      Widget boton(Map<String, dynamic> a) => BotonDelPaso(
            texto: _ocupado ? 'Un momento…' : txt(a, 'etiqueta'),
            estilo: txt(a, 'estilo'),
            grande: true,
            alTocar: _ocupado ? null : () => _tocar(a),
          );
      var i = 0;
      if (acciones.length.isOdd) {
        filas.add(boton(acciones.first));
        i = 1;
      }
      for (; i < acciones.length; i += 2) {
        filas.add(Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: boton(acciones[i])),
            const SizedBox(width: 8),
            Expanded(child: boton(acciones[i + 1])),
          ],
        ));
      }
    }
    return Material(
      color: pal.tarjeta,
      elevation: 8,
      shadowColor: const Color(0x330F172A),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = 0; j < filas.length; j++) ...[
                if (j > 0) const SizedBox(height: 8),
                filas[j],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// La barra de las fases (`pasosHtml` de la web): ✓ en lo hecho, el número en el resto y la actual con el color del
/// estado. Descartado, el ajuste de stock no se hizo; sin quien acepte en la tienda (`flujo.sin_revision`), la revisión
/// de la tienda tampoco: van con «–». Anulado por Dirección (12 nov 2026), ninguna queda hecha ni actual: todas apagadas,
/// con su número, y el estado en rojo debajo; lo que pasó lo cuenta «Lo que ha pasado».
class _BarraFases extends StatelessWidget {
  const _BarraFases({required this.d, required this.fases});

  final Map<String, dynamic> d;
  final List<Map<String, dynamic>> fases;

  @override
  Widget build(BuildContext context) {
    final n = aInt(aMapa(d['fase'])['numero']) == 0 ? 1 : aInt(aMapa(d['fase'])['numero']);
    final clave = txt(aMapa(d['estado']), 'clave');
    final tono = tonoDeConteo(txt(aMapa(d['estado']), 'color'));
    final ultima = fases.isEmpty ? 0 : aInt(fases.last['numero']);
    final sinRevision = aBool(aMapa(d['flujo'])['sin_revision']);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final f in fases)
          Expanded(
            child: Builder(builder: (context) {
              final k = aInt(f['numero']);
              var tipo = k < n ? 'hecho' : (k == n ? 'actual' : 'falta');
              if (k == ultima && clave == 'descartado') tipo = 'saltado';
              if (k == 2 && n > 2 && sinRevision) tipo = 'saltado';
              if (clave == 'anulado') tipo = 'anulado';
              final nombre = txt(f, 'nombre');
              final Color fondo;
              final Color letra;
              switch (tipo) {
                case 'hecho':
                  fondo = pal.oscuro(_verde);
                  letra = Colors.white;
                case 'actual':
                  fondo = tono.letra;
                  letra = tono.fondo;
                default:
                  fondo = pal.claro(const Color(0xFFF1F5F9));
                  letra = pal.gris;
              }
              final dicho = switch (tipo) {
                'hecho' => 'hecho',
                'saltado' => 'no se hizo',
                'actual' => 'aquí va',
                'anulado' => 'anulado',
                _ => 'falta',
              };
              // Cada fase, su propio nodo: «Conteo: hecho», «Ajuste de stock: anulado»…
              return Semantics(
                container: true,
                label: '$nombre: $dicho',
                child: ExcludeSemantics(
                  child: Column(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: fondo, shape: BoxShape.circle),
                        child: Text(tipo == 'hecho' ? '✓' : (tipo == 'saltado' ? '–' : '$k'),
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: letra, height: 1)),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(cortoDeFase[nombre] ?? nombre,
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: tipo == 'actual' ? FontWeight.w800 : FontWeight.w600,
                                color: tipo == 'falta' || tipo == 'anulado' ? pal.gris2 : pal.tinta2)),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
      ],
    );
  }
}

/// Una línea en su caja (`lineaCaja` de la web): el producto, lo que dice el sistema y lo contado (lo del analista
/// tachado si Operaciones lo corrigió), cuánto falta o sobra y su dinero, las observaciones y el lápiz y «Quitar».
class _LineaCaja extends StatelessWidget {
  const _LineaCaja({required this.l, required this.primera, required this.puedeEditar, required this.alCorregir, required this.alQuitar, this.cabeceras});

  final Map<String, dynamic> l;
  final bool primera;
  final Map<String, String>? cabeceras;
  final bool puedeEditar;
  final VoidCallback alCorregir;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    final dif = aNum(l['diferencia']);
    final precio = aNum(l['precio']);
    final corregida = aBool(l['corregida']);
    final cambioVivo = l['stock_vivo'] != null && (aNum(l['stock_vivo']) - aNum(l['sistema'])).abs() > 0.0001;
    final ops = [txt(l, 'editado_por'), txt(l, 'editado_at')].where((s) => s.isNotEmpty).map((s) => ' · $s').join();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: primera ? null : Border(top: BorderSide(color: pal.borde))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // La foto del producto, para reconocerlo (30 oct 2026).
              FotoProducto(txt(l, 'imagen'), nombre: txt(l, 'producto'), cabeceras: cabeceras),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(txt(l, 'producto'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                    if (txt(l, 'sku').isNotEmpty || txt(l, 'unidad').isNotEmpty)
                      Text([txt(l, 'sku'), txt(l, 'unidad')].where((s) => s.isNotEmpty).join(' · '), style: TextStyle(fontSize: 11.5, color: pal.gris)),
                    Text.rich(TextSpan(
                      style: TextStyle(fontSize: 12, color: pal.gris),
                      children: [
                        TextSpan(text: 'Sistema ${cantLineaConteo(aNum(l['sistema']), l)}'),
                        if (cambioVivo)
                          TextSpan(
                            text: ' · hoy ${cantLineaConteo(aNum(l['stock_vivo']), l)}',
                            style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFFB45309))),
                          ),
                        TextSpan(
                          text: ' · ${aNumONulo(l['contado']) == null ? 'sin contar' : 'contado ${cantLineaConteo(aNumONulo(l['contado']), l)}'}',
                        ),
                        if (corregida)
                          TextSpan(text: ' ${cantLineaConteo(aNum(l['contado_supervisor']), l)}', style: const TextStyle(decoration: TextDecoration.lineThrough)),
                      ],
                    )),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(dif == 0 ? 'Exacto' : '${dif < 0 ? 'Falta' : 'Sobra'} ${cantConteo(dif.abs())}',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(dif < 0 ? _rojo : (dif > 0 ? _verde : pal.gris)))),
                  Text(precio > 0 ? dineroConteo(aNum(l['monto'])) : 'a \$0', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta2)),
                  if (precio > 0) Text('${dineroConteo(precio)} c/u', style: TextStyle(fontSize: 11, color: pal.gris)),
                ],
              ),
            ],
          ),
          if (txt(l, 'observacion').isNotEmpty) _Obs(titulo: 'Observación del analista', texto: txt(l, 'observacion')),
          if (corregida || txt(l, 'obs_operaciones').isNotEmpty)
            _Obs(
              titulo: 'Operaciones$ops',
              texto:
                  '${corregida ? 'Lo corrigió de ${cantConteo(aNum(l['contado_supervisor']))} a ${cantConteo(aNumONulo(l['contado']))}. ' : ''}${txt(l, 'obs_operaciones')}',
              interna: true,
            ),
          if (puedeEditar)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(onPressed: alCorregir, child: const Text('✏️ Corregir')),
                  if (aBool(l['puede_quitar']))
                    OutlinedButton(
                      onPressed: alQuitar,
                      style: OutlinedButton.styleFrom(foregroundColor: pal.oscuro(_rojo)),
                      child: const Text('🗑️ Quitar'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Un producto en «Productos contados» (`lineaContada` de la web): lo que contó el analista, sus fotos y las notas.
class _LineaContada extends StatelessWidget {
  const _LineaContada({required this.l, required this.primera, required this.api, required this.alVerFoto});

  final Map<String, dynamic> l;
  final bool primera;
  final Api api;
  final ValueChanged<int> alVerFoto;

  @override
  Widget build(BuildContext context) {
    final dif = aNum(l['diferencia_supervisor']);
    // En blanco = sin contar (16 nov 2026, `sin_contar` del servidor): ni «contó 0» ni «Exacto», como la web. Un servidor
    // de antes no lo manda: se mira `contado`, que en blanco viene null.
    final sinContar = l.containsKey('sin_contar') ? aBool(l['sin_contar']) : aNumONulo(l['contado']) == null;
    final fotos = aListaDeMapas(l['fotos']);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: primera ? null : Border(top: BorderSide(color: pal.borde))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FotoProducto(txt(l, 'imagen'), nombre: txt(l, 'producto'), cabeceras: api.cabeceras),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(txt(l, 'producto'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                    if (txt(l, 'sku').isNotEmpty || txt(l, 'unidad').isNotEmpty)
                      Text([txt(l, 'sku'), txt(l, 'unidad')].where((s) => s.isNotEmpty).join(' · '), style: TextStyle(fontSize: 11.5, color: pal.gris)),
                    Text('Sistema ${cantConteo(aNum(l['sistema']))} · ${sinContar ? 'sin contar' : 'contó ${cantConteo(aNum(l['contado_supervisor']))}'}',
                        style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                  sinContar
                      ? 'Sin contar'
                      : dif == 0
                          ? 'Exacto'
                          : '${dif < 0 ? 'Falta' : 'Sobra'} ${cantConteo(dif.abs())}',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: sinContar ? pal.tinta2 : pal.oscuro(dif < 0 ? _rojo : (dif > 0 ? _verde : pal.gris)))),
            ],
          ),
          if (fotos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < fotos.length; i++)
                    Semantics(
                      button: true,
                      label: 'Ver la foto ${i + 1} de ${txt(l, 'producto')}${txt(fotos[i], 'fecha').isEmpty ? '' : ' · ${txt(fotos[i], 'fecha')}'}',
                      child: GestureDetector(
                        onTap: () => alVerFoto(i),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: FotoDeRed(urlFotoConteo(txt(fotos[i], 'path'), miniatura: true), alto: 56, ancho: 56, cabeceras: api.cabeceras),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (txt(l, 'observacion').isNotEmpty) _Obs(titulo: 'Observación del analista', texto: txt(l, 'observacion')),
          if (aBool(l['corregida']) || txt(l, 'obs_operaciones').isNotEmpty)
            _Obs(
              titulo: 'Operaciones${txt(l, 'editado_por').isEmpty ? '' : ' · ${txt(l, 'editado_por')}'}',
              texto: '${aBool(l['corregida']) ? 'Lo corrigió a ${cantConteo(aNumONulo(l['contado']))}. ' : ''}${txt(l, 'obs_operaciones')}',
              interna: true,
            ),
        ],
      ),
    );
  }
}

/// Una observación de una línea: la del analista, o la de Operaciones (en azul, `interna`).
class _Obs extends StatelessWidget {
  const _Obs({required this.titulo, required this.texto, this.interna = false});

  final String titulo;
  final String texto;
  final bool interna;

  @override
  Widget build(BuildContext context) {
    final tono = interna ? tonoCeleste : tonoGris;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
      decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: tono.letra)),
          Text(texto.trim(), style: TextStyle(fontSize: 12.5, color: pal.tinta2, height: 1.35)),
        ],
      ),
    );
  }
}

/// El editor de una línea (`editorHtml` de la web): corregir con el lápiz (cualquier cantidad), quitar de su caja (queda
/// exacta: la cantidad la pone el servidor) o añadirla a una caja (en su sentido). Guarda él mismo y, hecho, se cierra con
/// lo que devolvió el servidor (el detalle de cómo quedó).
class _EditorLinea extends StatefulWidget {
  const _EditorLinea({required this.api, required this.conteo, required this.linea, required this.tipo, required this.caja});

  final Api api;
  final int conteo;
  final Map<String, dynamic> linea;

  /// corregir, quitar o anadir.
  final String tipo;

  /// faltante o sobrante, al añadir.
  final String caja;

  @override
  State<_EditorLinea> createState() => _EditorLineaState();
}

class _EditorLineaState extends State<_EditorLinea> {
  late final _cant = TextEditingController(text: widget.tipo == 'corregir' ? cantidadParaEscribir(aNumONulo(widget.linea['contado'])) : '');
  late final _obs = TextEditingController(text: widget.tipo == 'corregir' ? txt(widget.linea, 'obs_operaciones') : '');
  String _error = '';
  bool _guardando = false;

  @override
  void dispose() {
    _cant.dispose();
    _obs.dispose();
    super.dispose();
  }

  double get _sistema => aNum(widget.linea['sistema']);

  String get _nombreCaja => switch (widget.tipo == 'quitar' ? txt(widget.linea, 'caja') : widget.caja) {
        'faltante' => 'Faltantes',
        'sobrante' => 'Sobrantes',
        _ => 'la caja',
      };

  /// Al añadir a una caja, la cantidad tiene que caer en SU sentido (lo vuelve a mirar el servidor, con este texto).
  String _fuera(double v) {
    if (widget.tipo != 'anadir') return '';
    final sisTxt = cantLineaConteo(_sistema, widget.linea);
    if (widget.caja == 'faltante' && !(v < _sistema)) {
      return 'En Faltantes lo contado tiene que ser MENOR que el sistema ($sisTxt). Si hay más, añádelo en Sobrantes.';
    }
    if (widget.caja == 'sobrante' && !(v > _sistema)) {
      return 'En Sobrantes lo contado tiene que ser MAYOR que el sistema ($sisTxt). Si hay menos, añádelo en Faltantes.';
    }
    return '';
  }

  /// Cómo queda la línea con lo que se escribe, calculando el ajuste efectivo y el stock final real con la misma regla del servidor.
  ({String texto, bool mal, String alertaNegativo}) _previa() {
    final v = leerCantidadConteo(_cant.text);
    if (v == null || v.isNaN) return (texto: '', mal: false, alertaNegativo: '');
    final fuera = _fuera(v);
    if (fuera.isNotEmpty) return (texto: fuera, mal: true, alertaNegativo: '');

    final l = widget.linea;
    final sis = _sistema;
    final vivo = l['stock_vivo'] != null ? aNum(l['stock_vivo']) : sis;
    final dif = r4(v - sis);
    var difEf = dif;
    if (dif < 0) {
      if (vivo <= 0) {
        difEf = 0;
      } else if (vivo + dif < 0) {
        difEf = r4(-vivo);
      }
    } else if (dif > 0 && sis < 0 && vivo > sis) {
      final yaRep = math.min(sis.abs(), r4(vivo - sis));
      difEf = r4(math.max(0.0, dif - yaRep));
    }
    final stockFinal = r4(vivo + difEf);
    final sufijoStock = ' · Stock quedará en ${cantLineaConteo(stockFinal, l)}';

    var alerta = '';
    if (sis < 0 && v > 0) {
      final sisTxt = cantLineaConteo(sis, l);
      final vTxt = cantLineaConteo(v, l);
      final finTxt = cantLineaConteo(stockFinal, l);
      alerta =
          '⚠️ El sistema estaba en $sisTxt: escribir $vTxt indica que sí hay $vTxt físico en tienda y el stock quedará en $finTxt. Si NO hay físico en tienda, usa 0 para dejar el stock en 0.';
    }

    if (dif == 0) {
      return (
        texto: 'Queda exacto, lo mismo que el sistema: sale de su caja$sufijoStock.',
        mal: false,
        alertaNegativo: alerta,
      );
    }
    final precio = aNum(l['precio']);
    return (
      texto: 'Queda: ${dif < 0 ? 'falta' : 'sobra'} ${cantLineaConteo(dif.abs(), l)}${precio > 0 ? ' · ${dineroConteo(dif.abs() * precio)}' : ''}$sufijoStock',
      mal: false,
      alertaNegativo: alerta,
    );
  }

  Future<void> _guardar() async {
    final obs = _obs.text.trim();
    final campos = <String, String>{};
    if (widget.tipo == 'quitar') {
      if (obs.isEmpty) {
        setState(() => _error = 'Escribe la observación de Operaciones: por qué se quita.');
        return;
      }
      campos.addAll({'caja': 'exacto', 'obs_operaciones': obs});
    } else {
      final v = leerCantidadConteo(_cant.text);
      if (v == null) {
        setState(() => _error = 'Indica la cantidad contada.');
        return;
      }
      if (v.isNaN) {
        setState(() => _error = 'Escribe solo el número, con coma para los decimales (hasta 4).');
        return;
      }
      if (v > 999999999) {
        setState(() => _error = 'Esa cantidad es demasiado grande.');
        return;
      }
      final fuera = _fuera(v);
      if (fuera.isNotEmpty) {
        setState(() => _error = fuera);
        return;
      }
      if (obs.isEmpty) {
        setState(() => _error = 'Escribe la observación de Operaciones.');
        return;
      }
      // Con punto decimal: es un número que se guarda, no lo que teclea la gente.
      campos.addAll({'counted_qty': '${r4(v)}', 'obs_operaciones': obs});
      if (widget.tipo == 'anadir') campos['caja'] = widget.caja;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      final r = exigirExito(await widget.api.post('/mi-panel/conteos/${widget.conteo}/lineas/${aInt(widget.linea['id'])}', campos));
      if (mounted) Navigator.of(context).pop(r);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = e.sinRed ? '${e.avisoCorto}: no se guardó.' : e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.linea;
    final quitar = widget.tipo == 'quitar';
    final titulo = quitar ? 'Quitar de $_nombreCaja' : (widget.tipo == 'anadir' ? 'Añadir a $_nombreCaja' : 'Corregir la cantidad');
    final previa = _previa();
    final sisTxt = cantLineaConteo(_sistema, l);
    final cambioVivo = l['stock_vivo'] != null && (aNum(l['stock_vivo']) - _sistema).abs() > 0.0001;
    final pista = widget.tipo == 'anadir' ? (widget.caja == 'faltante' ? 'Menos de $sisTxt' : 'Más de $sisTxt') : null;
    final guardar = quitar ? 'Quitar de la caja' : (widget.tipo == 'anadir' ? 'Guardar en $_nombreCaja' : 'Guardar la corrección');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 4),
              Text(txt(l, 'producto'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.tinta2)),
              Text.rich(
                TextSpan(
                  style: TextStyle(fontSize: 12.5, color: pal.gris),
                  children: [
                    TextSpan(text: 'Sistema $sisTxt'),
                    if (cambioVivo)
                      TextSpan(
                        text: ' · hoy ${cantLineaConteo(aNum(l['stock_vivo']), l)}',
                        style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFFB45309))),
                      ),
                    TextSpan(
                      text: ' · ${aBool(l['sin_contar']) ? 'el analista no lo contó' : 'contó el analista ${cantLineaConteo(aNum(l['contado_supervisor']), l)}'}'
                          '${aBool(l['corregida']) ? ' · ahora ${cantLineaConteo(aNumONulo(l['contado']), l)}' : ''}',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (quitar)
                Text('Queda exacto: lo contado pasa a ser lo del sistema ($sisTxt). Sale de la caja y se puede volver a añadir.',
                    style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35))
              else ...[
                TextField(
                  controller: _cant,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() => _error = ''),
                  decoration: InputDecoration(
                    labelText: 'Existencia física real en tienda${txt(l, 'unidad').isEmpty ? '' : ' (${txt(l, 'unidad')})'}',
                    hintText: pista,
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (previa.texto.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(previa.texto,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: previa.mal ? pal.oscuro(_rojo) : pal.tinta2, height: 1.35)),
                  ),
                if (previa.alertaNegativo.isNotEmpty)
                  Container(
                    key: const ValueKey('cn_editor_alerta_negativo'),
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFFFFBEB)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pal.claro(const Color(0xFFF59E0B))),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          previa.alertaNegativo,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            color: pal.oscuro(const Color(0xFF92400E)),
                          ),
                        ),
                        const SizedBox(height: 7),
                        OutlinedButton(
                          key: const ValueKey('cn_editor_poner_cero'),
                          onPressed: _guardando
                              ? null
                              : () {
                                  _cant.value = const TextEditingValue(
                                    text: '0',
                                    selection: TextSelection.collapsed(offset: 1),
                                  );
                                  setState(() => _error = '');
                                },
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: pal.oscuro(const Color(0xFF92400E)),
                            side: BorderSide(color: pal.oscuro(const Color(0xFFD97706))),
                            backgroundColor: pal.tarjeta,
                          ),
                          child: const Text(
                            'Poner 0 físico (dejar stock en 0)',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _obs,
                minLines: 2,
                maxLines: 4,
                maxLength: 1000,
                autofocus: quitar,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() => _error = ''),
                decoration: InputDecoration(
                  labelText: 'Observación de Operaciones',
                  hintText: quitar ? 'Por qué se quita de la caja' : 'Por qué se corrige',
                  border: const OutlineInputBorder(),
                ),
              ),
              Text('Lo que contó el analista se conserva en el conteo.', style: TextStyle(fontSize: 12, color: pal.gris)),
              if (_error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(_rojo))),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: OutlinedButton(onPressed: _guardando ? null : () => Navigator.of(context).pop(), child: const Text('Cancelar'))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: _guardando ? null : _guardar,
                      style: FilledButton.styleFrom(backgroundColor: quitar ? _rojo : _azul, foregroundColor: Colors.white),
                      child: Text(_guardando ? 'Guardando…' : guardar, textAlign: TextAlign.center),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Elegir uno que salió exacto para añadirlo a una caja (`zonaAnadir` de la web), con su buscador.
class _ElegirExacto extends StatefulWidget {
  const _ElegirExacto({required this.libres, required this.caja});

  final List<Map<String, dynamic>> libres;
  final String caja;

  @override
  State<_ElegirExacto> createState() => _ElegirExactoState();
}

class _ElegirExactoState extends State<_ElegirExacto> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = _tokensConteo(_q.text.trim());
    final l = tokens.isEmpty ? widget.libres : [for (final x in widget.libres) if (_coincideLineaConteo(x, tokens)) x];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Text(
                  widget.caja == 'faltante'
                      ? 'Elige uno que salió exacto y en verdad falta: lo contado tiene que quedar por debajo del sistema.'
                      : 'Elige uno que salió exacto y en verdad sobra: lo contado tiene que quedar por encima del sistema.',
                  style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: TextField(
                  controller: _q,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(hintText: 'Producto o código', prefixIcon: Icon(Icons.search_rounded), isDense: true, border: OutlineInputBorder()),
                ),
              ),
              Flexible(
                child: l.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text('Ningún producto exacto con «${_q.text.trim()}».', style: TextStyle(fontSize: 13, color: pal.gris)),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final x in l.take(30))
                            ListTile(
                              dense: true,
                              title: Text(txt(x, 'producto')),
                              subtitle: Text([txt(x, 'sku'), 'Sistema ${cantConteo(aNum(x['sistema']))}'].where((s) => s.isNotEmpty).join(' · ')),
                              onTap: () => Navigator.of(context).pop(aInt(x['id'])),
                            ),
                          if (l.length > 30)
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text('Hay ${l.length}: escribe más para acotar.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un dato de la hoja: la etiqueta a la izquierda y el valor en negrita a la derecha (`.pf-dato`).
class _Dato extends StatelessWidget {
  const _Dato({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    if (valor.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 130), child: Text(etiqueta, style: TextStyle(fontSize: 13, color: pal.gris))),
          const SizedBox(width: 10),
          Expanded(child: Text(valor, textAlign: TextAlign.right, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta))),
        ],
      ),
    );
  }
}

/// Un total: el rótulo y su valor; el grande, con su raya encima.
class _Total extends StatelessWidget {
  const _Total(this.etiqueta, this.valor, {this.grande = false, this.color});

  final String etiqueta;
  final String valor;
  final bool grande;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: grande ? 7 : 3),
      decoration: grande ? BoxDecoration(border: Border(top: BorderSide(color: pal.borde))) : null,
      child: Row(
        children: [
          Expanded(
            child: Text(etiqueta,
                style: TextStyle(fontSize: grande ? 14 : 13, fontWeight: grande ? FontWeight.w800 : FontWeight.w500, color: grande ? pal.tinta : pal.gris)),
          ),
          Text(valor,
              style: TextStyle(
                fontSize: grande ? 15 : 13,
                fontWeight: FontWeight.w800,
                color: color == null ? pal.tinta : pal.oscuro(color!),
                fontFeatures: const [FontFeature.tabularFigures()],
              )),
        ],
      ),
    );
  }
}

class _Bloque extends StatelessWidget {
  const _Bloque({super.key, required this.child, this.titulo, this.derecha});

  final Widget child;
  final String? titulo;
  final String? derecha;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titulo != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(child: Text(titulo!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta))),
                  if (derecha != null) Text(derecha!, style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

String _normConteo(String s) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñ';
  const a = 'aaaaeeeeiiiioooouuuun';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().runes) {
    final c = String.fromCharCode(ch);
    final idx = de.indexOf(c);
    b.write(idx >= 0 ? a[idx] : c);
  }
  return b.toString();
}

List<String> _tokensConteo(String q) => _normConteo(q).split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

bool _coincideLineaConteo(Map<String, dynamic> l, List<String> tokens, {String supervisor = ''}) {
  if (tokens.isEmpty) return true;
  final hay = _normConteo([
    txt(l, 'producto'),
    txt(l, 'sku'),
    txt(l, 'marca'),
    txt(l, 'unidad'),
    txt(l, 'observacion'),
    txt(l, 'obs_operaciones'),
    txt(l, 'editado_por'),
    txt(l, 'contado_por'),
    supervisor,
  ].where((s) => s.isNotEmpty).join(' '));
  return tokens.every(hay.contains);
}
