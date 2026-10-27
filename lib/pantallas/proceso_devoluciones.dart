import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import 'ficha_pedido.dart';
import 'visor_imagenes.dart';

// «Devoluciones» dentro del Proceso de facturación (27 oct 2026, `App\Devoluciones\EnElProceso`), como la web
// (`chat/proceso.blade.php`): solo contado y crédito; los reembolsos siguen en el módulo de Devoluciones del sistema.
// Aquí solo se lee y se llama a los pasos de siempre (`ProcesoDevolucionesController::accion` →
// `ReturnRequestController`), que lo vuelven a comprobar todo: qué botón sale lo dice el servidor (`acciones`).

/// El botón de cada devolución en la lista, según el paso que le toca a quien mira (`DEV_ACCION` de la web).
const _textoAccion = {
  'verificar': '📦 Verificar la mercancía',
  'aprobar': 'Revisar y aprobar',
  'procesar': '↩️ Procesar devolución',
};

/// El título de la hoja (`DEV_TITULO`).
const _tituloPaso = {
  'verificar': 'Verificar la mercancía',
  'aprobar': 'Aprobar devolución',
  'procesar': 'Procesar devolución',
};

/// El botón verde del pie de la hoja (`DEV_HACER`).
const _textoHacer = {
  'verificar': '✓ Mercancía verificada',
  'aprobar': '✓ Aprobar',
  'procesar': '↩️ Procesar',
};

/// La nota del paso, opcional (`DEV_NOTA`).
const _notaPaso = {
  'verificar': 'Nota de la verificación',
  'aprobar': 'Nota de la aprobación',
  'procesar': 'Nota al procesar',
};

List<String> _accionesDe(Map<String, dynamic> d) => (d['acciones'] is List ? d['acciones'] as List : const []).map(aTexto).toList();

/// El paso que toca —verificar, aprobar o procesar—, o '' si ninguno. Rechazar y anular van dentro de la hoja.
String _principal(List<String> acciones) => const ['verificar', 'aprobar', 'procesar'].where(acciones.contains).firstOrNull ?? '';

/// «Pidió Ana Pérez · Hoy · Pendiente».
String _subtitulo(Map<String, dynamic> d) => [
      if (txt(d, 'solicitante').isNotEmpty) 'Pidió ${txt(d, 'solicitante')}',
      txt(d, 'hace'),
      txt(d, 'estado_label'),
    ].where((x) => x.isNotEmpty).join(' · ');

/// La lista de las devoluciones: cuatro pestañas —por verificar, por aprobar, por procesar y hechas—, la búsqueda y el
/// filtro de fecha del proceso, de 40 en 40, y cada una con el botón del paso que le toca a quien mira.
class ProcesoDevolucionesPantalla extends StatefulWidget {
  const ProcesoDevolucionesPantalla({super.key, required this.api, required this.dev, required this.inicio});

  final Api api;

  /// `devoluciones` del inicio del proceso: el título, las pestañas, sus números, las que le tocan y las fotos que caben.
  final Map<String, dynamic> dev;

  /// El inicio entero: los periodos del filtro de fecha y los días que salen en «Hechas».
  final Map<String, dynamic> inicio;

  @override
  State<ProcesoDevolucionesPantalla> createState() => _ProcesoDevolucionesPantallaState();
}

class _ProcesoDevolucionesPantallaState extends State<ProcesoDevolucionesPantalla> {
  late String _vista = _vistaInicial();
  String _periodo = 'todo';
  DateTimeRange? _rango;
  final _buscar = TextEditingController();
  Timer? _esperaBuscar;
  final _lista = <Map<String, dynamic>>[];
  bool _hayMas = false;
  bool _cargando = false;
  String? _error;
  late Map<String, dynamic> _conteos = aMapa(widget.dev['conteos']);
  int _pedido = 0;

  List<Map<String, dynamic>> get _vistas => aListaDeMapas(widget.dev['vistas']);

  /// Abre en la primera pestaña donde a quien mira le toca algo; si no, en la primera que espera algo (`vistaInicial`).
  String _vistaInicial() {
    final vistas = _vistas;
    if (vistas.isEmpty) return '';
    final mias = aMapa(widget.dev['mias']);
    final conteos = aMapa(widget.dev['conteos']);
    for (final v in vistas) {
      if (aInt(mias[txt(v, 'clave')]) > 0) return txt(v, 'clave');
    }
    for (final v in vistas) {
      if (!aBool(v['hecho']) && aInt(conteos[txt(v, 'clave')]) > 0) return txt(v, 'clave');
    }
    return txt(vistas.first, 'clave');
  }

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

  String _iso(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  Future<void> _cargar({bool mas = false}) async {
    final mia = ++_pedido;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/proceso/devoluciones/datos', query: {
        'vista': _vista,
        'desde': '${mas ? _lista.length : 0}',
        'periodo': _periodo,
        if (_buscar.text.trim().isNotEmpty) 'buscar': _buscar.text.trim(),
        if (_periodo == 'rango' && _rango != null) ...{'fecha_desde': _iso(_rango!.start), 'fecha_hasta': _iso(_rango!.end)},
      }));
      if (!mounted || mia != _pedido) return;
      setState(() {
        if (!mas) _lista.clear();
        _lista.addAll(aListaDeMapas(r['devoluciones']));
        _hayMas = aBool(r['hay_mas']);
        // Con un filtro de fecha, los números de las pestañas son los de esas fechas.
        _conteos = r['conteos_vista'] is Map<String, dynamic> ? r['conteos_vista'] as Map<String, dynamic> : aMapa(r['conteos']);
      });
    } on ApiError catch (e) {
      if (mounted && mia == _pedido) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
    if (mounted && mia == _pedido) setState(() => _cargando = false);
  }

  Future<void> _elegirPeriodo(String p) async {
    if (p == 'rango') {
      final hoy = DateTime.now();
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(hoy.year - 2),
        lastDate: hoy,
        initialDateRange: _rango ?? DateTimeRange(start: hoy.subtract(const Duration(days: 7)), end: hoy),
      );
      if (r == null || !mounted) return;
      _rango = r;
    }
    setState(() => _periodo = p);
    _cargar();
  }

  Future<void> _abrir(Map<String, dynamic> d) async {
    final max = aInt(widget.dev['max_fotos']);
    final hecho = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ProcesoDevolucionPantalla(api: widget.api, devolucion: d, maxFotos: max > 0 ? max : 5),
    ));
    if (hecho == true && mounted) _cargar();
  }

  String _vacio(Map<String, dynamic> vista) {
    final nombre = txt(vista, 'nombre');
    final q = _buscar.text.trim();
    if (q.isNotEmpty) return 'Ninguna devolución de «$nombre» con «$q».';
    if (_periodo != 'todo') return 'No hay devoluciones de esa fecha en «$nombre».';
    if (aBool(vista['hecho'])) return 'Nada todavía. Aquí salen las de los últimos ${aInt(widget.inicio['dias_hechos'])} días.';
    return 'Todo al día: no hay devoluciones esperando en «$nombre».';
  }

  @override
  Widget build(BuildContext context) {
    final periodos = aListaDeMapas(widget.inicio['periodos']);
    final vista = _vistas.where((v) => txt(v, 'clave') == _vista).firstOrNull ?? const <String, dynamic>{};
    final titulo = txt(widget.dev, 'titulo').isEmpty ? 'Devoluciones' : txt(widget.dev, 'titulo');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: Text('${txt(widget.dev, 'ico')} $titulo'.trim()),
        backgroundColor: pal.pantalla(pal.superficie),
        bottom: _cargando ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 30),
          children: [
            if (_vistas.length > 1) _pestanas(),
            TextField(
              controller: _buscar,
              textInputAction: TextInputAction.search,
              onChanged: (_) {
                _esperaBuscar?.cancel();
                _esperaBuscar = Timer(const Duration(milliseconds: 350), _cargar);
              },
              decoration: InputDecoration(
                hintText: 'Buscar por factura, cliente o número',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(top: 8),
                children: [
                  for (final p in periodos)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(txt(p, 'clave') == 'rango' && _periodo == 'rango' && _rango != null
                            ? '${_rango!.start.day}/${_rango!.start.month} – ${_rango!.end.day}/${_rango!.end.month}'
                            : txt(p, 'nombre')),
                        selected: _periodo == txt(p, 'clave'),
                        onSelected: (_) => _elegirPeriodo(txt(p, 'clave')),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (_error != null && _lista.isEmpty)
              CargandoFicha(error: _error, alReintentar: _cargar)
            else if (_lista.isEmpty && !_cargando)
              Padding(
                padding: const EdgeInsets.all(28),
                child: Text(_vacio(vista), textAlign: TextAlign.center, style: TextStyle(color: pal.gris, fontSize: 14)),
              )
            else ...[
              for (final d in _lista) _TarjetaDevolucion(d: d, alAbrir: () => _abrir(d)),
              if (_hayMas)
                OutlinedButton(onPressed: _cargando ? null : () => _cargar(mas: true), child: const Text('Ver más devoluciones')),
            ],
          ],
        ),
      ),
    );
  }

  /// Las pestañas. Cuatro no caben en una fila del teléfono: van de dos en dos, como en la web.
  Widget _pestanas() {
    final vistas = _vistas;
    final porFila = vistas.length > 3 ? 2 : vistas.length;
    final filas = <Widget>[];
    for (var i = 0; i < vistas.length; i += porFila) {
      final fin = i + porFila > vistas.length ? vistas.length : i + porFila;
      filas.add(Row(children: [for (final v in vistas.sublist(i, fin)) Expanded(child: _pestana(v))]));
    }
    return Container(
      padding: const EdgeInsets.all(3),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: pal.borde, borderRadius: BorderRadius.circular(12)),
      child: Column(children: filas),
    );
  }

  Widget _pestana(Map<String, dynamic> v) {
    final clave = txt(v, 'clave');
    final on = clave == _vista;
    final n = _conteos[clave];
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        onTap: () {
          setState(() => _vista = clave);
          _cargar();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(color: on ? pal.tarjeta : Colors.transparent, borderRadius: BorderRadius.circular(9)),
          child: Text(
            '${txt(v, 'nombre')}${n == null ? '' : ' · ${aInt(n)}'}',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? pal.tinta : pal.oscuro(Color(0xFF475569))),
          ),
        ),
      ),
    );
  }
}

/// Una devolución en la lista (`tarjetaDev` de la web): el paso que le toca a quien mira sale en su botón; si no le
/// toca nada, «Ver detalle» y quién lo hace.
class _TarjetaDevolucion extends StatelessWidget {
  const _TarjetaDevolucion({required this.d, required this.alAbrir});

  final Map<String, dynamic> d;
  final VoidCallback alAbrir;

  @override
  Widget build(BuildContext context) {
    final principal = _principal(_accionesDe(d));
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.claro(Color(0xFFE7E9EC)))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Cabecera(d: d, motivoCorto: true, conQuien: principal.isEmpty),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: principal.isNotEmpty
                ? FilledButton(
                    onPressed: alAbrir,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 40), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                    child: Text(_textoAccion[principal] ?? principal),
                  )
                : OutlinedButton(onPressed: alAbrir, child: const Text('Ver detalle')),
          ),
        ],
      ),
    );
  }
}

/// Lo de arriba de una devolución, en la lista y en su hoja: el número y lo que se devuelve, el cliente, quién la pidió,
/// los sellos, el motivo (recortado en la lista), por qué se rechazó y quién hace el paso que espera.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.d, this.motivoCorto = false, this.conQuien = false});

  final Map<String, dynamic> d;

  /// En la lista, el motivo en tres líneas como mucho; en la hoja va entero en su bloque.
  final bool motivoCorto;
  final bool conQuien;

  @override
  Widget build(BuildContext context) {
    final sub = _subtitulo(d);
    final rechazo = txt(d, 'estado') == 'rechazada' ? txt(d, 'nota') : '';
    final quien = txt(d, 'quien');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(txt(d, 'folio'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
            const SizedBox(width: 8),
            Text(usd(d['monto']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
        Padding(padding: const EdgeInsets.only(top: 2), child: Text(txt(d, 'cliente'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta2))),
        if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12, color: pal.gris)),
        Padding(padding: const EdgeInsets.only(top: 8), child: _Sellos(d: d)),
        if (motivoCorto && txt(d, 'motivo').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '«${txt(d, 'motivo')}»',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: pal.tinta2, fontStyle: FontStyle.italic, height: 1.35),
            ),
          ),
        if (rechazo.isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: pal.claro(Color(0xFFFEF2F2)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.claro(Color(0xFFFECACA))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Rechazada', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF991B1B)))),
                Text(rechazo, style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35)),
              ],
            ),
          ),
        if (conQuien && quien.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Lo hace $quien.', style: TextStyle(fontSize: 12, color: pal.gris, fontStyle: FontStyle.italic)),
          ),
      ],
    );
  }
}

/// Contado o crédito, la factura y la tienda (`sellosDev`).
class _Sellos extends StatelessWidget {
  const _Sellos({required this.d});

  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final credito = txt(d, 'tipo') == 'credito';
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        if (txt(d, 'tipo_label').isNotEmpty)
          Pastilla(
            txt(d, 'tipo_label'),
            fondo: credito ? const Color(0xFFEDE9FE) : const Color(0xFFDBEAFE),
            letra: credito ? const Color(0xFF6D28D9) : const Color(0xFF1D4ED8),
          ),
        if (txt(d, 'factura').isNotEmpty) Pastilla('🧾 ${txt(d, 'factura')}', fondo: const Color(0xFFDCFCE7), letra: const Color(0xFF15803D)),
        if (txt(d, 'tienda').isNotEmpty) Pastilla('🏬 ${txt(d, 'tienda')}', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569)),
      ],
    );
  }
}

/// La hoja de una devolución (`pintarHojaDev` de la web): lo que se devuelve, por qué, la factura, lo que ha pasado con
/// las fotos de la mercancía de cada paso, y abajo los botones de los pasos que le tocan a quien mira. En crédito sin
/// aprobar, verificar, aprobar y rechazar llevan la foto de la mercancía (`requiere_fotos`), que va en `soportes[]`.
class ProcesoDevolucionPantalla extends StatefulWidget {
  const ProcesoDevolucionPantalla({super.key, required this.api, required this.devolucion, this.maxFotos = 5});

  final Api api;

  /// La fila de la lista: lo que se ve mientras llega el detalle.
  final Map<String, dynamic> devolucion;

  /// Cuántas fotos de la mercancía caben (`max_fotos` del inicio).
  final int maxFotos;

  @override
  State<ProcesoDevolucionPantalla> createState() => _ProcesoDevolucionPantallaState();
}

class _ProcesoDevolucionPantallaState extends State<ProcesoDevolucionPantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _ocupado = false;
  double _progreso = 0;
  final _notas = TextEditingController();
  final _fotos = <File>[];
  final _picker = ImagePicker();

  int get _id => aInt(widget.devolucion['id']);

  /// Manda el detalle, que es más fresco que la lista: el paso pudo cambiar mientras tanto.
  Map<String, dynamic> get _datos => _d ?? widget.devolucion;

  bool get _pideFotos => aBool(_d?['requiere_fotos']);

  String get _titulo => '${_tituloPaso[_principal(_accionesDe(_datos))] ?? 'Devolución'} · #$_id';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _notas.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/proceso/devoluciones/$_id'));
      if (mounted) setState(() => _d = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  bool _faltaFoto() {
    if (_pideFotos && _fotos.isEmpty) {
      avisoCorto(context, 'Falta la foto de la mercancía: es obligatoria.', mal: true);
      return true;
    }
    return false;
  }

  /// Rechazar (o anular una aprobada que todavía no se procesó): con su motivo, que es obligatorio.
  Future<void> _rechazar(String que) async {
    if (_ocupado || _faltaFoto()) return;
    final anular = que == 'anular';
    final motivo = await showDialog<String>(
      context: context,
      builder: (_) => _PedirMotivo(
        titulo: anular ? 'Anular la devolución #$_id' : 'Rechazar la devolución #$_id',
        etiqueta: anular ? 'Motivo para anular' : 'Motivo del rechazo',
        boton: anular ? 'Confirmar anular' : 'Confirmar rechazo',
      ),
    );
    if (motivo == null || motivo.trim().isEmpty || !mounted) return;
    await _hacer(que, motivo.trim());
  }

  /// El paso que toca. Procesar mueve el stock y registra la devolución de la factura: no se deshace desde aquí.
  Future<void> _hacerPaso(String que) async {
    if (_ocupado || _faltaFoto()) return;
    if (que == 'procesar') {
      final factura = txt(_datos, 'factura');
      final si = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('¿Procesar la devolución #$_id?'),
          content: Text('Vuelve el stock y queda registrada la devolución de la factura${factura.isEmpty ? '' : ' $factura'}.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Procesar')),
          ],
        ),
      );
      if (si != true || !mounted) return;
    }
    await _hacer(que, _notas.text.trim());
  }

  /// El paso en el servidor: el aviso que contesta y, si se hizo, de vuelta a la lista, que se pone al día.
  Future<void> _hacer(String que, String nota) async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _progreso = 0;
    });
    final ruta = '/mi-panel/proceso/devoluciones/$_id/$que';
    try {
      final conFotos = _pideFotos && _fotos.isNotEmpty;
      final r = exigirExito(await (conFotos
          ? widget.api.enviarConFotos(
              ruta,
              campos: {'nota': nota},
              fotos: _fotos,
              campo: 'soportes[]',
              alProgreso: (p) {
                if (mounted) setState(() => _progreso = p);
              },
            )
          : widget.api.post(ruta, {'nota': nota})));
      if (!mounted) return;
      avisoCorto(context, txt(r, 'msg').isEmpty ? 'Listo.' : txt(r, 'msg'));
      Navigator.of(context).pop(true);
      return;
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se guardó. Inténtalo de nuevo.' : e.mensaje, mal: true);
    }
    if (mounted) setState(() => _ocupado = false);
  }

  Future<void> _tomarFoto(ImageSource origen) async {
    final libres = widget.maxFotos - _fotos.length;
    if (libres <= 0) {
      avisoCorto(context, 'Son hasta ${widget.maxFotos} fotos.');
      return;
    }
    try {
      final List<XFile> xs;
      if (origen == ImageSource.camera) {
        final x = await _picker.pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 72);
        xs = x == null ? const [] : [x];
      } else {
        xs = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 72, limit: libres > 1 ? libres : null);
      }
      if (!mounted || xs.isEmpty) return;
      setState(() => _fotos.addAll(xs.take(libres).map((x) => File(x.path))));
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(_titulo), backgroundColor: pal.pantalla(pal.superficie)),
      body: _d == null ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar) : _cuerpo(_d!),
      bottomNavigationBar: _d == null ? null : _pie(),
    );
  }

  Widget _cuerpo(Map<String, dynamic> d) {
    final acciones = _accionesDe(d);
    final principal = _principal(acciones);
    final lineas = aListaDeMapas(d['lineas']);
    final factura = aMapa(d['factura_info']);
    final url = txt(d, 'url');
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        _Bloque(child: _Cabecera(d: d, conQuien: principal.isEmpty)),
        if (txt(d, 'motivo').isNotEmpty)
          _Bloque(
            titulo: '📝 Motivo de la devolución',
            child: Text(txt(d, 'motivo'), style: TextStyle(fontSize: 13.5, color: pal.tinta2, height: 1.4)),
          ),
        _Bloque(
          titulo: 'Productos',
          derecha: '${lineas.length} línea${lineas.length == 1 ? '' : 's'}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < lineas.length; i++) FilaProducto(l: lineas[i], primera: i == 0),
            ],
          ),
        ),
        _Bloque(
          titulo: '🧾 Factura',
          derecha: txt(factura, 'numero').isEmpty ? null : txt(factura, 'numero'),
          child: Column(
            children: [
              if (txt(factura, 'fecha').isNotEmpty) _Renglon(etiqueta: 'Fecha', valor: txt(factura, 'fecha')),
              _Renglon(etiqueta: 'Total de la factura', valor: usd(factura['total'])),
              _Renglon(etiqueta: 'Lo que se devuelve', valor: usd(d['monto']), grande: true),
            ],
          ),
        ),
        if (acciones.isNotEmpty && _pideFotos) _zonaFotos(),
        if (principal.isNotEmpty) _Bloque(child: _campoNotas('${_notaPaso[principal] ?? 'Nota'} (opcional)')),
        _Historial(eventos: aListaDeMapas(d['historial'])),
        if (url.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => abrirEnlace(context, url),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Abrir en el sistema'),
          ),
      ],
    );
  }

  /// Rechazar (o anular) a la izquierda, en rojo; el paso, en verde. Si no le toca nada, «Cerrar».
  Widget _pie() {
    final acciones = _accionesDe(_datos);
    final principal = _principal(acciones);
    final rojo = acciones.contains('rechazar') ? 'rechazar' : (acciones.contains('anular') ? 'anular' : '');
    final botones = <Widget>[
      if (rojo.isNotEmpty)
        _Boton(texto: rojo == 'anular' ? 'Anular' : 'Rechazar', color: const Color(0xFFDC2626), claro: true, alTocar: () => _rechazar(rojo)),
      if (principal.isNotEmpty)
        _Boton(texto: _textoHacer[principal] ?? principal, color: const Color(0xFF16A34A), alTocar: () => _hacerPaso(principal)),
      if (rojo.isEmpty && principal.isEmpty) _Boton(texto: 'Cerrar', color: pal.azulPrimario, claro: true, alTocar: () => Navigator.of(context).pop()),
    ];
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
            children: [
              if (_ocupado && _fotos.isNotEmpty && _progreso > 0 && _progreso < 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: LinearProgressIndicator(value: _progreso, color: pal.azulPrimario, backgroundColor: pal.borde),
                ),
              Row(
                children: [
                  for (var i = 0; i < botones.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: _ocupado ? _Boton(texto: 'Guardando…', color: pal.gris, alTocar: null) : botones[i]),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _zonaFotos() {
    return _Bloque(
      titulo: '📷 Foto de la mercancía',
      derecha: 'obligatoria · hasta ${widget.maxFotos}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_fotos.isNotEmpty)
            SizedBox(
              height: 86,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (var i = 0; i < _fotos.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Stack(
                        children: [
                          GestureDetector(
                            onTap: () => verImagenes(context, [for (final f in _fotos) FileImage(f)], inicial: i, titulo: 'Foto de la mercancía'),
                            child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(_fotos[i], width: 80, height: 80, fit: BoxFit.cover)),
                          ),
                          Positioned(
                            right: 2,
                            top: 2,
                            child: Semantics(
                              button: true,
                              label: 'Quitar la foto ${i + 1}',
                              child: GestureDetector(
                                onTap: _ocupado ? null : () => setState(() => _fotos.removeAt(i)),
                                child: Container(
                                  decoration: const BoxDecoration(color: Color(0xB30F172A), shape: BoxShape.circle),
                                  padding: const EdgeInsets.all(2),
                                  child: const Icon(Icons.close_rounded, size: 16, color: Colors.white),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _ocupado || _fotos.length >= widget.maxFotos ? null : () => _tomarFoto(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_rounded),
                  label: Text(_fotos.isEmpty ? 'Tomar foto' : (_fotos.length >= widget.maxFotos ? 'Ya tienes ${widget.maxFotos}' : 'Tomar otra')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _ocupado || _fotos.length >= widget.maxFotos ? null : () => _tomarFoto(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Galería'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _campoNotas(String etiqueta) {
    return TextField(
      controller: _notas,
      minLines: 2,
      maxLines: 5,
      maxLength: 500,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(labelText: etiqueta, border: const OutlineInputBorder(), filled: true, fillColor: pal.tarjeta),
    );
  }
}

/// El motivo de un rechazo o de una anulación: obligatorio, así que el botón no se enciende hasta que hay algo escrito.
class _PedirMotivo extends StatefulWidget {
  const _PedirMotivo({required this.titulo, required this.etiqueta, required this.boton});

  final String titulo;
  final String etiqueta;
  final String boton;

  @override
  State<_PedirMotivo> createState() => _PedirMotivoState();
}

class _PedirMotivoState extends State<_PedirMotivo> {
  final _texto = TextEditingController();

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final listo = _texto.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(widget.titulo),
      content: TextField(
        controller: _texto,
        autofocus: true,
        minLines: 2,
        maxLines: 5,
        maxLength: 500,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: widget.etiqueta, border: const OutlineInputBorder()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          onPressed: listo ? () => Navigator.of(context).pop(_texto.text.trim()) : null,
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
          child: Text(widget.boton),
        ),
      ],
    );
  }
}

/// Lo que ha pasado, lo último arriba: cada paso con quién, cuándo, su nota y las fotos de la mercancía que se pusieron
/// ahí (`historialHtml`). El motivo de la solicitud no se repite: va arriba, entero.
class _Historial extends StatelessWidget {
  const _Historial({required this.eventos});

  final List<Map<String, dynamic>> eventos;

  @override
  Widget build(BuildContext context) {
    if (eventos.isEmpty) return const SizedBox.shrink();
    final lista = eventos.reversed.toList();
    return _Bloque(
      titulo: 'Lo que ha pasado',
      child: Column(
        children: [
          for (var i = 0; i < lista.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(border: i == lista.length - 1 ? null : Border(bottom: BorderSide(color: pal.borde))),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 76,
                    child: Text(txt(lista[i], 'cuando'), style: TextStyle(fontSize: 11.5, color: pal.gris2, fontFeatures: const [FontFeature.tabularFigures()])),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(TextSpan(
                          style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                          children: [
                            TextSpan(text: txt(lista[i], 'label'), style: const TextStyle(fontWeight: FontWeight.w700)),
                            if (txt(lista[i], 'quien').isNotEmpty) TextSpan(text: ' · ${txt(lista[i], 'quien')}'),
                          ],
                        )),
                        if (txt(lista[i], 'notas').isNotEmpty) NotaCitada(txt(lista[i], 'notas')),
                        if (lista[i]['fotos'] is List && (lista[i]['fotos'] as List).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: _Miniaturas(urls: (lista[i]['fotos'] as List).map(aTexto).toList(), titulo: 'Fotos de la mercancía'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Las fotos de un paso, pequeñas; tocar una abre el visor con todas.
class _Miniaturas extends StatelessWidget {
  const _Miniaturas({required this.urls, required this.titulo});

  final List<String> urls;
  final String titulo;

  @override
  Widget build(BuildContext context) {
    final direcciones = [for (final u in urls) urlDelSitio(u)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MiniEtiqueta(titulo),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < direcciones.length; i++)
              Semantics(
                button: true,
                label: '$titulo, foto ${i + 1}',
                child: GestureDetector(
                  onTap: () => verImagenes(context, [for (final u in direcciones) NetworkImage(u)], inicial: i, titulo: titulo),
                  child: ClipRRect(borderRadius: BorderRadius.circular(8), child: FotoDeRed(direcciones[i], ancho: 58, alto: 58)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Una fila de la cuenta de la factura: la etiqueta a la izquierda y el monto a la derecha.
class _Renglon extends StatelessWidget {
  const _Renglon({required this.etiqueta, required this.valor, this.grande = false});

  final String etiqueta;
  final String valor;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: grande ? 6 : 2),
      child: Row(
        children: [
          Expanded(child: Text(etiqueta, style: TextStyle(fontSize: grande ? 14 : 13, fontWeight: grande ? FontWeight.w800 : FontWeight.w400, color: grande ? pal.tinta : pal.gris))),
          Text(
            valor,
            style: TextStyle(
              fontSize: grande ? 15 : 13,
              fontWeight: grande ? FontWeight.w800 : FontWeight.w600,
              color: pal.tinta,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bloque extends StatelessWidget {
  const _Bloque({required this.child, this.titulo, this.derecha});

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

class _Boton extends StatelessWidget {
  const _Boton({required this.texto, required this.color, required this.alTocar, this.claro = false});

  final String texto;
  final Color color;
  final VoidCallback? alTocar;
  final bool claro;

  @override
  Widget build(BuildContext context) {
    final forma = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    if (claro) {
      return OutlinedButton(
        onPressed: alTocar,
        style: OutlinedButton.styleFrom(
          foregroundColor: pal.oscuro(color),
          side: BorderSide(color: color, width: 1.5),
          minimumSize: const Size.fromHeight(50),
          shape: forma,
        ),
        child: Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
      );
    }
    return FilledButton(
      onPressed: alTocar,
      style: FilledButton.styleFrom(backgroundColor: color, minimumSize: const Size.fromHeight(50), shape: forma),
      child: Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }
}
