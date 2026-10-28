import 'dart:async';

import 'package:flutter/material.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/ficha_inventario.dart';
import 'compra_telefono.dart';
import 'visor_imagenes.dart';

// «Carga de compra» y «Descarga de inventario» de Mi panel (27 oct 2026, Marcos: «poner las solicitudes de compra, el
// proceso para aprobarlo, verificarlo… e igual con los procesos de descarga»), como la web (`chat/inventario.blade.php`).
// No hay un proceso propio: las tarjetas son las fichas del chat y los botones, los de la pantalla de cada módulo, según
// el permiso de quien mira (`App\Inventario\EnMiPanel`). Cada paso lo hace `AccionesDelChat::hacer` con el método de esa
// pantalla, que lo vuelve a comprobar todo. Aquí solo se lee y se pide.

/// El nombre de cada botón de Mi panel (`EnMiPanel::TITULOS`): hace falta antes de abrir. Dentro manda el del servidor.
const tituloDeInventario = {'carga': 'Carga de compra', 'descarga': 'Descarga de inventario'};

const _subtitulo = {
  'carga': 'Las solicitudes de carga, de la tienda a la compra recibida.',
  'descarga': 'Las descargas de inventario, de la solicitud al stock descargado.',
};

const _pistaBuscar = {
  'carga': 'Buscar por número, proveedor, factura o tienda',
  'descarga': 'Buscar por número, motivo o tienda',
};

/// El paso que se pinta como botón de la tarjeta: el PRIMERO de los de quien mira, como en la web.
Map<String, dynamic>? _principal(Map<String, dynamic> it) => aListaDeMapas(it['acciones']).firstOrNull;

/// Las pestañas —Por hacer, En curso, Procesadas y Anuladas (o Rechazadas)— con su número, el buscador y las tarjetas
/// de la pestaña, 40 como mucho. Cada tarjeta lleva el botón de su paso; tocarla abre su hoja.
class InventarioPantalla extends StatefulWidget {
  const InventarioPantalla({super.key, required this.api, required this.tipo, this.local, this.miId = 0});

  final Api api;

  /// `carga` o `descarga`.
  final String tipo;

  /// Dónde se guarda, en el teléfono, la compra a medio cargar (`CompraTelefonoPantalla`), y de quién es.
  final AlmacenLocal? local;
  final int miId;

  @override
  State<InventarioPantalla> createState() => _InventarioPantallaState();
}

class _InventarioPantallaState extends State<InventarioPantalla> {
  /// Las pestañas, del inicio (una lista: el orden lo dice el servidor). Vacía hasta que llega.
  List<Map<String, dynamic>> _vistas = const [];
  late String _titulo = tituloDeInventario[widget.tipo] ?? 'Mi panel';
  String _vista = 'por_hacer';
  Map<String, dynamic> _conteos = const {};
  List<Map<String, dynamic>> _items = const [];
  bool _mas = false;
  bool _cargando = false;
  String? _error;
  int _pedido = 0;
  final _buscar = TextEditingController();
  Timer? _esperaBuscar;

  bool get _esCarga => widget.tipo == 'carga';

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

  /// La pestaña que se mira. La primera vez, el inicio (título y pestañas, con la misma forma de la lista); luego, solo
  /// la lista. Una respuesta vieja (otra pestaña, otra búsqueda) no pisa a la nueva.
  Future<void> _cargar() async {
    final mia = ++_pedido;
    setState(() {
      _cargando = true;
      _error = null;
    });
    final q = _buscar.text.trim();
    try {
      final inicio = _vistas.isEmpty;
      final r = exigirExito(await widget.api.get(
        '/mi-panel/inventario/${widget.tipo}/${inicio ? 'inicio' : 'datos'}',
        query: {'vista': _vista, if (q.isNotEmpty) 'q': q},
      ));
      if (!mounted || mia != _pedido) return;
      setState(() {
        if (inicio) {
          _vistas = aListaDeMapas(r['vistas']);
          if (txt(r, 'titulo').isNotEmpty) _titulo = txt(r, 'titulo');
        }
        if (txt(r, 'vista').isNotEmpty) _vista = txt(r, 'vista');
        _conteos = aMapa(r['conteos']);
        _items = aListaDeMapas(r['items']);
        _mas = aBool(r['mas']);
      });
    } on ApiError catch (e) {
      if (mounted && mia == _pedido) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
    if (mounted && mia == _pedido) setState(() => _cargando = false);
  }

  void _elegirVista(String clave) {
    if (clave == _vista) return;
    setState(() {
      _vista = clave;
      // Lo de la otra pestaña no se queda a la vista mientras llega esta.
      _items = const [];
      _mas = false;
    });
    _cargar();
  }

  /// Abre su hoja; con [paso], ya con el cuadro de ese paso (el botón de la tarjeta). Lo que se hace allí pone la lista
  /// al día por detrás, como la web.
  Future<void> _abrir(Map<String, dynamic> it, {String? paso}) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => InventarioDetallePantalla(
        api: widget.api,
        tipo: widget.tipo,
        item: it,
        paso: paso,
        alCambiar: _cargar,
        local: widget.local,
        miId: widget.miId,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final q = _buscar.text.trim();
    final nombreVista = txt(_vistas.where((v) => txt(v, 'clave') == _vista).firstOrNull ?? const <String, dynamic>{}, 'nombre');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: Text(_titulo),
        backgroundColor: pal.pantalla(pal.superficie),
        bottom: _cargando && _vistas.isNotEmpty ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: _vistas.isEmpty
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 30),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(_subtitulo[widget.tipo] ?? '', style: TextStyle(fontSize: 13, color: pal.gris)),
                  ),
                  if (_vistas.length > 1) _pestanas(),
                  if (_ayudaDeLaVista.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
                      child: Text(_ayudaDeLaVista, style: TextStyle(fontSize: 12.5, height: 1.4, color: pal.gris)),
                    ),
                  TextField(
                    controller: _buscar,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) {
                      _esperaBuscar?.cancel();
                      _esperaBuscar = Timer(const Duration(milliseconds: 350), _cargar);
                    },
                    decoration: InputDecoration(
                      hintText: _pistaBuscar[widget.tipo],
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
                  else if (_items.isEmpty && _cargando)
                    const CargandoFicha()
                  else if (_items.isEmpty)
                    _Vacio(
                      titulo: q.isNotEmpty ? 'Sin resultados' : _tituloVacio(),
                      texto: q.isNotEmpty ? 'Nada con «$q» en «$nombreVista».' : _textoVacio(),
                    )
                  else ...[
                    for (final it in _items)
                      _Tarjeta(
                        it: it,
                        esCarga: _esCarga,
                        alAbrir: () => _abrir(it),
                        alPaso: (clave) => _abrir(it, paso: clave),
                      ),
                    if (_mas)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('Se ven las 40 más recientes. Busca para encontrar otra.',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  /// Lo que dice una pestaña vacía (`VACIO` de la web).
  /// Lo que dice una pestaña vacía: los mismos textos que `VACIO` de `chat/inventario.blade.php`. Desde el 28 oct 2026
  /// la carga (c8ae1905) y la descarga (bfced071) tienen sus pestañas por el paso en que va cada solicitud; las claves de
  /// antes se quedan por si el servidor aún las manda. Una clave que la app no conoce no rompe nada: el título sale con
  /// el nombre de la pestaña, y su explicación ya va arriba (`vistas[].ayuda`).
  String _tituloVacio() => switch (_vista) {
        'por_cargar' => 'Nada por cargar',
        'por_recibir' => 'Nada esperando el recibido',
        'por_verificar' => 'Nada por verificar',
        'por_autorizar' => 'Nada por autorizar',
        'por_procesar' => 'Nada por procesar',
        'por_presidencia' => 'Nada esperando a presidencia',
        'cerradas' => 'Ninguna cerrada todavía',
        'por_hacer' => 'Nada te espera',
        'en_curso' => 'Nada en curso',
        'procesadas' => 'Nada procesado todavía',
        _ => _nombreDeLaVista.isEmpty ? 'Nada por aquí' : 'Nada en «$_nombreDeLaVista»',
      };

  String _textoVacio() => switch (_vista) {
        'por_cargar' => 'Cuando una tienda pida una carga, sale aquí hasta que compras la cargue como compra.',
        'por_recibir' => 'Cuando compras cargue una compra, sale aquí hasta que Dirección la reciba.',
        'por_verificar' => 'Cuando una tienda pida una descarga, sale aquí hasta que operaciones la verifique.',
        'por_autorizar' => 'Las descargas verificadas salen aquí hasta que Dirección las autorice.',
        'por_procesar' => 'Las descargas autorizadas salen aquí hasta que se descuente el stock.',
        'por_presidencia' => _esCarga
            ? 'Las compras recibidas salen aquí hasta que presidencia las verifique.'
            : 'Las descargas procesadas salen aquí hasta que presidencia las verifique.',
        'por_hacer' => 'Cuando una solicitud necesite un paso tuyo, sale aquí.',
        'en_curso' => _esCarga ? 'No hay solicitudes de carga abiertas.' : 'No hay descargas abiertas.',
        _ => '',
      };

  String get _nombreDeLaVista => txt(_vistas.where((v) => txt(v, 'clave') == _vista).firstOrNull ?? const {}, 'nombre');

  /// Qué hay en la pestaña abierta (`vistas[].ayuda` del inicio, 28 oct 2026: Marcos, «no se entiende casi»).
  String get _ayudaDeLaVista => txt(_vistas.where((v) => txt(v, 'clave') == _vista).firstOrNull ?? const {}, 'ayuda');

  /// Las pestañas. Cuatro no caben en una fila del teléfono: van de dos en dos, como las devoluciones del Proceso.
  Widget _pestanas() {
    final porFila = _vistas.length > 3 ? 2 : _vistas.length;
    final filas = <Widget>[];
    for (var i = 0; i < _vistas.length; i += porFila) {
      final fin = i + porFila > _vistas.length ? _vistas.length : i + porFila;
      filas.add(Row(children: [for (final v in _vistas.sublist(i, fin)) Expanded(child: _pestana(v))]));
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
        onTap: () => _elegirVista(clave),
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

class _Vacio extends StatelessWidget {
  const _Vacio({required this.titulo, required this.texto});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
      child: Column(
        children: [
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
          if (texto.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.35)),
            ),
        ],
      ),
    );
  }
}

/// El estado y, si ya le toca, la presidencia: los sellos de la ficha del chat (`tonoDeInventario`, `tonoDePresidencia`).
List<Widget> _sellosDeEstado(Map<String, dynamic> it) {
  final tono = tonoDeInventario(txt(it, 'estado_color'));
  final hecha = aBool(it['presidencia_hecho']);
  final pres = tonoDePresidencia(hecha);
  return [
    if (txt(it, 'estado').isNotEmpty) Pastilla(txt(it, 'estado'), fondo: tono.fondo, letra: tono.letra, grande: true),
    if (txt(it, 'presidencia').isNotEmpty) Pastilla('🏛️ ${txt(it, 'presidencia')}', fondo: pres.fondo, letra: pres.letra, grande: true),
  ];
}

/// Una solicitud en la lista (`tarjeta` de la web): el número y su estado, el proveedor (o el motivo), la tienda y quién
/// la pidió, sus sellos y el botón del paso que le toca a quien mira; si no le toca nada, «Ver detalle».
class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.it, required this.esCarga, required this.alAbrir, required this.alPaso});

  final Map<String, dynamic> it;
  final bool esCarga;
  final VoidCallback alAbrir;
  final ValueChanged<String> alPaso;

  @override
  Widget build(BuildContext context) {
    final principal = _principal(it);
    final productos = aInt(it['productos']);
    final sub = [
      if (txt(it, 'tienda').isNotEmpty) '🏬 ${txt(it, 'tienda')}',
      if (txt(it, 'solicitante').isNotEmpty) 'Pidió ${txt(it, 'solicitante')}',
      txt(it, 'hace'),
    ].where((x) => x.isNotEmpty).join(' · ');
    final estado = tonoDeInventario(txt(it, 'estado_color'));
    final pres = tonoDePresidencia(aBool(it['presidencia_hecho']));
    final sellos = <Widget>[
      Pastilla('$productos ${productos == 1 ? 'producto' : 'productos'} · ${txt(it, 'unidades')} u', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569)),
      if (txt(it, 'documento').isNotEmpty) Pastilla('🧾 ${txt(it, 'documento_et')} ${txt(it, 'documento')}', fondo: const Color(0xFFDBEAFE), letra: const Color(0xFF1D4ED8)),
      if (txt(it, 'compra').isNotEmpty) Pastilla('🛒 Compra ${txt(it, 'compra')}', fondo: const Color(0xFFDCFCE7), letra: const Color(0xFF15803D)),
      if (txt(it, 'presidencia').isNotEmpty) Pastilla('🏛️ ${txt(it, 'presidencia')}', fondo: pres.fondo, letra: pres.letra),
    ];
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
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.claro(Color(0xFFE7E9EC)))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(txt(it, 'numero'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
                    if (txt(it, 'estado').isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Flexible(child: Pastilla(txt(it, 'estado'), fondo: estado.fondo, letra: estado.letra, grande: true)),
                    ],
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    txt(it, 'contraparte').isEmpty ? (esCarga ? 'Sin proveedor' : 'Sin motivo') : txt(it, 'contraparte'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta2),
                  ),
                ),
                if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12, color: pal.gris)),
                Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: sellos)),
                if (txt(it, 'estado_detalle').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(txt(it, 'estado_detalle'), style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35)),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: principal != null
                      ? FilledButton(
                          onPressed: () => alPaso(txt(principal, 'clave')),
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 40), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                          child: Text(txt(principal, 'etiqueta'), textAlign: TextAlign.center),
                        )
                      : OutlinedButton(onPressed: alAbrir, child: const Text('Ver detalle')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La hoja de una solicitud (`pintarHoja` de la web): el estado, sus datos, la nota, los productos, lo que ha pasado y
/// «Abrir en el sistema»; abajo, los pasos de quien mira. Cada paso pide lo suyo en el MISMO cuadro de la ficha del chat
/// (`pedirNotaDelPaso`), y hecho, la hoja se repinta con el detalle que devuelve el servidor. «Verificar y cargar como
/// compra» de una carga (lleva precios) es su flujo NATIVO por pasos (`CompraTelefonoPantalla`, 28 oct 2026), como el de
/// la web para el teléfono; lo que ese flujo no lleva, y cualquier otro paso con `enlace`, la pantalla del sistema.
class InventarioDetallePantalla extends StatefulWidget {
  const InventarioDetallePantalla({
    super.key,
    required this.api,
    required this.tipo,
    required this.item,
    this.paso,
    this.alCambiar,
    this.local,
    this.miId = 0,
  });

  final Api api;
  final String tipo;

  /// Dónde se guarda la compra a medio cargar (sin él, solo mientras está abierta), y de quién es.
  final AlmacenLocal? local;
  final int miId;

  /// La tarjeta de la lista: el número del título mientras llega el detalle.
  final Map<String, dynamic> item;

  /// El paso del botón de la tarjeta: su cuadro se abre en cuanto llega el detalle (con la nota, si la pide).
  final String? paso;

  /// Hecho un paso: la lista de detrás se pone al día.
  final VoidCallback? alCambiar;

  @override
  State<InventarioDetallePantalla> createState() => _InventarioDetallePantallaState();
}

class _InventarioDetallePantallaState extends State<InventarioDetallePantalla> with WidgetsBindingObserver {
  Map<String, dynamic>? _d;
  String? _error;
  bool _ocupado = false;
  bool _pasoAbierto = false;

  /// Se abrió «cargar como compra» en el sistema y la carga aún no tenía compra: al volver a la app se mira si ya la
  /// tiene (como la web, que la da por guardada cuando el detalle trae `compra_detalle`).
  bool _esperandoCompra = false;

  int get _id => aInt(widget.item['id']);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cargar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed && _esperandoCompra) {
      _esperandoCompra = false;
      _verSiYaHayCompra();
    }
  }

  /// De vuelta de la pantalla de la compra: con `compra_detalle`, guardada; se avisa y la lista se pone al día.
  Future<void> _verSiYaHayCompra() async {
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/inventario/${widget.tipo}/$_id'));
      if (!mounted) return;
      setState(() => _d = r);
      final c = aMapa(r['compra_detalle']);
      if (c.isNotEmpty) {
        avisoCorto(context, 'Compra ${txt(c, 'ref')} guardada: la carga quedó verificada.');
        widget.alCambiar?.call();
      }
    } on ApiError {
      // Sin red, la hoja se queda como estaba; «tirar para actualizar» no hace falta: el próximo paso la repinta.
    }
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/inventario/${widget.tipo}/$_id'));
      if (!mounted) return;
      setState(() => _d = r);
      _abrirPasoDeLaTarjeta();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  /// «Verificar y cargar como compra» de una carga: el flujo nativo (los demás pasos con enlace son una pantalla web).
  bool _esCompraNativa(Map<String, dynamic> a) => widget.tipo == 'carga' && txt(a, 'enlace').isNotEmpty;

  /// El paso del botón de la tarjeta, una sola vez y con el de AHORA (pudo cambiar desde la lista). «Cargar como compra»
  /// abre su flujo en cuanto llega el detalle, como la web (`verificarCompra`); otro con enlace no: la hoja abre y su
  /// botón lleva a la pantalla.
  void _abrirPasoDeLaTarjeta() {
    final clave = widget.paso;
    if (_pasoAbierto || clave == null || clave.isEmpty) return;
    _pasoAbierto = true;
    final a = aListaDeMapas(_d?['acciones']).where((x) => txt(x, 'clave') == clave).firstOrNull;
    if (a == null || (txt(a, 'enlace').isNotEmpty && !_esCompraNativa(a))) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tocar(a);
    });
  }

  Future<void> _tocar(Map<String, dynamic> a) async {
    if (_ocupado) return;
    final enlace = txt(a, 'enlace');
    if (_esCompraNativa(a)) {
      await _cargarComoCompra(enlace);
      return;
    }
    if (enlace.isNotEmpty) {
      await _abrirEnLaWeb(enlace);
      return;
    }
    final nota = await pedirNotaDelPaso(context, a);
    if (nota == null || !mounted) return;
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.api.post('/mi-panel/inventario/${widget.tipo}/$_id/accion', {'accion': txt(a, 'clave'), 'nota': nota}));
      if (!mounted) return;
      final detalle = r['detalle'];
      setState(() {
        if (detalle is Map<String, dynamic>) _d = detalle;
        _ocupado = false;
      });
      avisoCorto(context, txt(r, 'msg').isEmpty ? 'Listo.' : txt(r, 'msg'));
      widget.alCambiar?.call();
      return;
    } on ApiError catch (e) {
      if (!mounted) return;
      avisoCorto(context, e.sinRed ? '${e.avisoCorto}: el paso no se hizo.' : e.mensaje, mal: true);
      setState(() => _ocupado = false);
      // El paso ya no tocaba o lo hizo otro: los botones de ahora.
      if (!e.sinRed) _cargar();
    }
  }

  /// La pantalla del sistema sin su cabecera ni su menú (`embedded=1`), dentro de la app. Al volver se mira si la carga
  /// ya tiene su compra ([_verSiYaHayCompra]).
  Future<void> _abrirEnLaWeb(String enlace) async {
    _esperandoCompra = aMapa(_d?['compra_detalle']).isEmpty;
    await abrirEnlace(context, urlDelSitio('$enlace${enlace.contains('?') ? '&' : '?'}embedded=1'));
  }

  /// «Verificar y cargar como compra» (28 oct 2026): el flujo nativo por pasos. Guardada, la hoja se repinta con el
  /// detalle que devuelve el servidor, se avisa y la lista de detrás se pone al día. Si esa compra lleva lo que el flujo
  /// no sabe (`no_soportado`: lotes, vencimientos, otra moneda…), la pantalla web de siempre, como antes.
  Future<void> _cargarComoCompra(String enlace) async {
    final r = await Navigator.of(context).push<ResultadoCompraTelefono>(MaterialPageRoute<ResultadoCompraTelefono>(
      builder: (_) => CompraTelefonoPantalla(api: widget.api, id: _id, local: widget.local, miId: widget.miId, numero: txt(_d ?? widget.item, 'numero')),
    ));
    if (!mounted || r == null) return;
    if (r.usarWeb case final motivo?) {
      avisoCorto(context, motivo);
      await _abrirEnLaWeb(enlace);
      return;
    }
    if (r.error case final error?) {
      // Ya la verificó otro, o no es para este rol: la hoja, como está ahora.
      avisoCorto(context, error, mal: true);
      _cargar();
      return;
    }
    final detalle = r.detalle;
    if (detalle != null) {
      setState(() => _d = detalle);
    } else {
      _cargar();
    }
    avisoCorto(context, r.msg);
    widget.alCambiar?.call();
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final numero = txt(d ?? widget.item, 'numero');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(numero.isEmpty ? (tituloDeInventario[widget.tipo] ?? '') : numero), backgroundColor: pal.pantalla(pal.superficie)),
      body: d == null ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar) : _cuerpo(d),
      bottomNavigationBar: d == null ? null : _pie(d),
    );
  }

  Widget _cuerpo(Map<String, dynamic> d) {
    final lineas = aListaDeMapas(d['lineas']);
    final historial = aListaDeMapas(d['historial']).reversed.toList();
    final link = txt(d, 'link');
    final esCarga = widget.tipo == 'carga';
    final datos = <(String, String)>[
      (txt(d, 'contraparte_et').isEmpty ? (esCarga ? 'Proveedor' : 'Motivo') : txt(d, 'contraparte_et'), txt(d, 'contraparte')),
      ('Tienda', txt(d, 'tienda')),
      (txt(d, 'documento_et').isEmpty ? (esCarga ? 'Factura' : 'Ajuste de stock') : txt(d, 'documento_et'), txt(d, 'documento')),
      ('Compra', txt(d, 'compra')),
      ('Pidió', txt(d, 'solicitante')),
      ('Fecha', txt(d, 'fecha')),
    ].where((x) => x.$2.isNotEmpty).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        _Bloque(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(spacing: 6, runSpacing: 6, children: _sellosDeEstado(d)),
              if (txt(d, 'estado_detalle').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(txt(d, 'estado_detalle'), style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.35)),
                ),
              // «Verificado por presidencia» no es del Admin (`hasPermissionTo`): a los demás se les dice dónde está.
              if (txt(d, 'presidencia').isNotEmpty && !aBool(d['presidencia_hecho']) && !aListaDeMapas(d['acciones']).any((x) => txt(x, 'clave') == 'presidencia'))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('El botón «Verificado por presidencia» le sale solo a la presidencia, en su Mi panel.',
                      style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35)),
                ),
              if (datos.isNotEmpty) const SizedBox(height: 8),
              for (final x in datos) _Dato(etiqueta: x.$1, valor: x.$2),
            ],
          ),
        ),
        if (txt(d, 'nota').isNotEmpty)
          _Bloque(
            titulo: 'Nota de la solicitud',
            child: Text(txt(d, 'nota'), style: TextStyle(fontSize: 13.5, color: pal.tinta2, height: 1.4)),
          ),
        if (_adjuntos(d) case final adjuntos?) adjuntos,
        if (_compra(d) case final compra?) compra,
        _Bloque(
          // Con compra, esto es lo que pidió la tienda; lo comprado va en su bloque (como la web).
          titulo: aMapa(d['compra_detalle']).isEmpty ? 'Productos' : 'Lo que pidió la tienda',
          derecha: '${lineas.length}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < lineas.length; i++) _Linea(l: lineas[i], primera: i == 0),
              if (lineas.isEmpty) Text('Sin productos.', style: TextStyle(fontSize: 13, color: pal.gris)),
            ],
          ),
        ),
        if (historial.isNotEmpty)
          _Bloque(
            titulo: 'Lo que ha pasado',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < historial.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(border: i == historial.length - 1 ? null : Border(bottom: BorderSide(color: pal.borde))),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(txt(historial[i], 'que'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta2)),
                        if (txt(historial[i], 'quien').isNotEmpty || txt(historial[i], 'cuando').isNotEmpty)
                          Text(
                            [txt(historial[i], 'quien'), txt(historial[i], 'cuando')].where((x) => x.isNotEmpty).join(' · '),
                            style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                        if (txt(historial[i], 'nota').isNotEmpty) NotaCitada(txt(historial[i], 'nota')),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (link.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => abrirEnlace(context, urlDelSitio(link)),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Abrir en el sistema'),
          ),
      ],
    );
  }

  /// La factura, el comprobante y las fotos (28 oct 2026, «la carga de compra debe ser más específica»): de la tienda y de
  /// la compra. Las fotos se ven a pantalla completa; los documentos se abren en el navegador de la app.
  Widget? _adjuntos(Map<String, dynamic> d) {
    final a = aListaDeMapas(d['adjuntos']);
    if (a.isEmpty) return null;
    final hijos = <Widget>[];
    for (final g in const [('tienda', 'De la tienda'), ('compra', 'De la compra')]) {
      final l = a.where((x) => txt(x, 'de') == g.$1).toList();
      if (l.isEmpty) continue;
      final fotos = l.where((x) => txt(x, 'tipo') == 'foto').toList();
      final docs = l.where((x) => txt(x, 'tipo') != 'foto').toList();
      hijos.add(Padding(
        padding: EdgeInsets.only(top: hijos.isEmpty ? 0 : 10, bottom: 6),
        child: Text(g.$2.toUpperCase(), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.gris)),
      ));
      if (fotos.isNotEmpty) {
        hijos.add(Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < fotos.length; i++)
              Semantics(
                button: true,
                label: 'Ver ${txt(fotos[i], 'nombre')}',
                child: GestureDetector(
                  onTap: () => verImagenes(context, [for (final f in fotos) NetworkImage(txt(f, 'url'))], inicial: i, titulo: g.$2),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      txt(fotos[i], 'url'),
                      width: 76,
                      height: 76,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        width: 76,
                        height: 76,
                        color: pal.superficie,
                        child: Icon(Icons.broken_image_outlined, color: pal.gris),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ));
      }
      for (final x in docs) {
        hijos.add(InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => abrirEnlace(context, txt(x, 'url')),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const Text('📄 ', style: TextStyle(fontSize: 15)),
                Expanded(
                  child: Text(txt(x, 'nombre'),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tgAzulTexto)),
                ),
                Icon(Icons.open_in_new_rounded, size: 16, color: pal.gris),
              ],
            ),
          ),
        ));
      }
    }
    return _Bloque(titulo: 'Factura, comprobante y fotos', derecha: '${a.length}', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos));
  }

  /// La compra que nació de la carga (28 oct 2026): lo comprado y, a quien ve precios (compras, Dirección, la
  /// presidencia, el Admin), el precio, el descuento, el gasto y el costo de cada línea, los totales y los gastos que van
  /// al COSTO, no a la deuda. Los valores ya vienen escritos del servidor.
  Widget? _compra(Map<String, dynamic> d) {
    final c = aMapa(d['compra_detalle']);
    if (c.isEmpty) return null;
    final lineas = aListaDeMapas(c['lineas']);
    List<(String, String)> pares(dynamic v) => v is List ? [for (final t in v) if (t is List && t.length >= 2) (aTexto(t[0]), aTexto(t[1]))] : const [];
    final totales = pares(c['totales']);
    final gastos = pares(c['gastos']);
    final cabeza = [txt(c, 'estado'), txt(c, 'fecha')].where((x) => x.isNotEmpty).join(' · ');
    return _Bloque(
      titulo: 'La compra ${txt(c, 'ref')}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cabeza.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(cabeza, style: TextStyle(fontSize: 12.5, color: pal.gris))),
          if (txt(c, 'factura').isNotEmpty) _Dato(etiqueta: 'Factura', valor: txt(c, 'factura')),
          for (var i = 0; i < lineas.length; i++) _LineaCompra(l: lineas[i]),
          if (totales.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (var i = 0; i < totales.length; i++) _Total(totales[i], fin: i == totales.length - 1),
          ],
          if (gastos.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Text('GASTOS QUE VAN AL COSTO, NO A LA DEUDA',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.gris)),
            ),
            for (final g in gastos) _Total(g),
          ],
          if (!aBool(d['precios']))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Los precios los ven compras, Dirección y la presidencia.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ),
          if (txt(c, 'notas').isNotEmpty && txt(c, 'notas') != txt(d, 'nota')) Padding(padding: const EdgeInsets.only(top: 8), child: NotaCitada(txt(c, 'notas'))),
        ],
      ),
    );
  }

  /// Los pasos de quien mira, con los botones de la ficha del chat: si son impares, el primero a lo ancho y los demás de
  /// dos en dos, como en la web. Sin ninguno, cerrar: «✓ Listo» si ya terminó, o quién lo hace.
  Widget _pie(Map<String, dynamic> d) {
    final acciones = aListaDeMapas(d['acciones']);
    final filas = <Widget>[];
    if (acciones.isEmpty) {
      final listo = aBool(d['presidencia_hecho']) || const ['procesada', 'procesado'].contains(txt(d, 'estado_clave'));
      filas.add(BotonDelPaso(texto: listo ? '✓ Listo' : 'Lo hace otra persona · Cerrar', estilo: '', grande: true, alTocar: () => Navigator.of(context).pop()));
    } else {
      // La flecha dice «se abre en el sistema»: el flujo nativo de la compra no la lleva.
      Widget boton(Map<String, dynamic> a) => BotonDelPaso(
            texto: _ocupado ? 'Un momento…' : (txt(a, 'enlace').isEmpty || _esCompraNativa(a) ? txt(a, 'etiqueta') : '${txt(a, 'etiqueta')} ↗'),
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

/// Un dato de la hoja: la etiqueta a la izquierda y el valor en negrita a la derecha (`.pf-dato`).
class _Dato extends StatelessWidget {
  const _Dato({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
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

/// Un producto de la solicitud: el nombre y su SKU, y la cantidad a la derecha (la de la carga ya viene dicha:
/// «2 cajas de 12 und.»).
class _Linea extends StatelessWidget {
  const _Linea({required this.l, required this.primera});

  final Map<String, dynamic> l;
  final bool primera;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(border: primera ? null : Border(top: BorderSide(color: pal.borde))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(l, 'producto'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                if (txt(l, 'sku').isNotEmpty) Text(txt(l, 'sku'), style: TextStyle(fontSize: 11.5, color: pal.gris)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text(
              txt(l, 'cantidad'),
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ],
      ),
    );
  }
}

/// Una línea de la compra: el producto, su SKU y lo comprado; con precios, el detalle (precio · descuento · gasto →
/// costo) y el total a la derecha.
class _LineaCompra extends StatelessWidget {
  const _LineaCompra({required this.l});

  final Map<String, dynamic> l;

  @override
  Widget build(BuildContext context) {
    final det = [txt(l, 'precio'), txt(l, 'descuento'), txt(l, 'gasto')].where((x) => x.isNotEmpty).join(' · ');
    final costo = txt(l, 'costo_u');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(l, 'producto'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                Text([txt(l, 'sku'), txt(l, 'cantidad')].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(fontSize: 12, color: pal.gris)),
                if (det.isNotEmpty)
                  Text('$det${costo.isEmpty ? '' : ' → costo $costo'}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.tgAzulTexto)),
              ],
            ),
          ),
          if (txt(l, 'total').isNotEmpty) ...[
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: Text(txt(l, 'total'),
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ],
        ],
      ),
    );
  }
}

/// Un total o un gasto de la compra: el rótulo y su valor; el último total (el de la factura), en grande.
class _Total extends StatelessWidget {
  const _Total(this.t, {this.fin = false});

  final (String, String) t;
  final bool fin;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: fin ? 7 : 3),
      decoration: fin ? BoxDecoration(border: Border(top: BorderSide(color: pal.borde))) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(t.$1, style: TextStyle(fontSize: fin ? 14 : 13, fontWeight: fin ? FontWeight.w800 : FontWeight.w500, color: fin ? pal.tinta : pal.gris))),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 170),
            child: Text(t.$2,
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: fin ? 15 : 13, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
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
