import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/escaner.dart';
import '../ui/etiqueta_codigo.dart';
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';
import 'visor_imagenes.dart';

// «Códigos de barras» (app 0.9.33, 10 nov 2026), la herramienta del ⊞ como `chat/codigos_barras.blade.php`: la lista de los
// productos en rojo (sin código), ámbar (con código y sin sus 3 fotos) y verde (listo); y, por producto, su código
// (escanearlo, generar uno o escribirlo) y sus 3 fotos. Lo guarda `CodigosBarrasController::guardar`, el mismo de la web, con
// las rutas del token (`routes/chat_app.php`). El código generado lo da el servidor en `generado`: aquí no se calcula.

const _base = '/codigos-barras';

/// Las 3 fotos, en su orden (`CodigosDeBarras::QUE_FOTO`). No son la foto del catálogo (`products.image`).
const queFotoCodigo = {1: 'De frente', 2: 'Por detrás', 3: 'La etiqueta de cerca'};

String _textoDe(ApiError e) => e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;

/// El semáforo de un producto: rojo sin código, ámbar sin sus 3 fotos, verde listo.
({Color fondo, Color letra, Color punto, String texto}) semaforoCodigo(String estado) => switch (estado) {
      'listo' => (fondo: const Color(0xFFDCFCE7), letra: const Color(0xFF15803D), punto: const Color(0xFF16A34A), texto: 'Listo'),
      'fotos' => (fondo: const Color(0xFFFEF3C7), letra: const Color(0xFFB45309), punto: const Color(0xFFF59E0B), texto: 'Faltan fotos'),
      _ => (fondo: const Color(0xFFFEE2E2), letra: const Color(0xFFB91C1C), punto: const Color(0xFFDC2626), texto: 'Sin código'),
    };

/// Lo que un código de barras puede llevar (`CodigosDeBarras::errorFormato`): de 4 a 48, sin caracteres raros. Null si vale.
String? errorDelCodigo(String codigo) {
  final c = codigo.trim();
  if (c.isEmpty) return 'Escanea el código o escríbelo.';
  if (c.length < 4 || c.length > 48) return 'Un código de barras lleva de 4 a 48 caracteres.';
  if (!RegExp(r'^[0-9A-Za-z\-./ +%$]+$').hasMatch(c)) return 'Ese código lleva caracteres que un código de barras no tiene.';
  return null;
}

Future<void> abrirCodigosBarras(BuildContext context, {required Api api}) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => CodigosBarrasPantalla(api: api)));

/// Una foto pequeña de la lista (sin abrir el visor: tocar la fila abre la ficha).
class MiniaturaProducto extends StatelessWidget {
  const MiniaturaProducto(this.url, {super.key, this.lado = 52});

  final String url;
  final double lado;

  @override
  Widget build(BuildContext context) {
    final hueco = Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      color: pal.claro(const Color(0xFFF1F5F9)),
      child: Icon(Icons.inventory_2_outlined, size: lado * 0.44, color: pal.gris2),
    );
    return Container(
      width: lado,
      height: lado,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: url.isEmpty ? hueco : ColoredBox(color: Colors.white, child: FotoDeRed(urlDelSitio(url), alto: lado, ancho: lado, fit: BoxFit.contain, respaldo: hueco)),
      ),
    );
  }
}

// ── La lista ──

class CodigosBarrasPantalla extends StatefulWidget {
  const CodigosBarrasPantalla({super.key, required this.api});

  final Api api;

  @override
  State<CodigosBarrasPantalla> createState() => _CodigosBarrasPantallaState();
}

class _CodigosBarrasPantallaState extends State<CodigosBarrasPantalla> {
  /// sin, fotos, con o todos. La web arranca en «sin» y al buscar pasa a «todos».
  String _estado = 'sin';
  final _buscar = TextEditingController();
  Timer? _espera;

  List<Map<String, dynamic>> _filas = [];
  Map<String, dynamic> _conteos = const {};
  int _pagina = 0;
  int _total = 0;
  bool _hayMas = false;
  bool _cargando = false;
  bool _cargado = false;
  String? _error;

  /// La vuelta de la última lista pedida: una respuesta vieja (otro filtro) no pisa la nueva.
  int _vez = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _cargar({bool mas = false}) async {
    if (mas && _cargando) return;
    final vez = mas ? _vez : ++_vez;
    setState(() {
      _cargando = true;
      if (!mas) _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('$_base/productos', query: {
        'estado': _estado,
        'pagina': '${mas ? _pagina + 1 : 1}',
        if (_buscar.text.trim().isNotEmpty) 'q': _buscar.text.trim(),
      }));
      if (!mounted || vez != _vez) return;
      setState(() {
        final nuevas = aListaDeMapas(r['filas']);
        _filas = mas ? [..._filas, ...nuevas] : nuevas;
        _pagina = aInt(r['pagina']);
        _total = aInt(r['total']);
        _hayMas = aBool(r['hay_mas']);
        _conteos = aMapa(r['conteos']);
        _cargando = false;
        _cargado = true;
      });
    } on ApiError catch (e) {
      if (!mounted || vez != _vez) return;
      setState(() {
        _cargando = false;
        if (mas) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_textoDe(e))));
        } else {
          _error = _textoDe(e);
        }
      });
    }
  }

  void _alEscribir(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      if (_buscar.text.trim().isNotEmpty && _estado == 'sin') _estado = 'todos';
      _cargar();
    });
  }

  Future<void> _buscarConLaCamara() async {
    final l = await leerCodigoDeBarras(context, titulo: 'Busca un producto por su código');
    if (l == null || !mounted) return;
    _buscar.text = l.codigo;
    _estado = 'todos';
    await _cargar();
  }

  void _elegir(String estado) {
    if (estado == _estado) return;
    HapticFeedback.selectionClick();
    setState(() => _estado = estado);
    _cargar();
  }

  /// Abre la ficha; al volver con «Siguiente sin código», la del primero que sigue sin código.
  Future<void> _abrir(int id, String nombre) async {
    var actual = (id: id, nombre: nombre);
    while (mounted) {
      final r = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => FichaCodigoPantalla(api: widget.api, id: actual.id, nombre: actual.nombre)),
      );
      if (!mounted) return;
      unawaited(_cargar());
      if (r != 'siguiente') return;
      try {
        final l = exigirExito(await widget.api.get('$_base/productos', query: {'estado': 'sin', 'pagina': '1'}));
        final f = aListaDeMapas(l['filas']).where((x) => aInt(x['id']) != actual.id).firstOrNull;
        if (!mounted) return;
        if (f == null) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('¡Ya no queda ningún producto sin código!')));
          return;
        }
        actual = (id: aInt(f['id']), nombre: txt(f, 'nombre'));
      } on ApiError catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_textoDe(e))));
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hijos = <Widget>[
      _Avance(conteos: _conteos),
      _buscador(),
      _chips(),
      const SizedBox(height: 6),
    ];
    if (_error != null && _filas.isEmpty) {
      hijos.add(CargandoFicha(error: _error, alReintentar: _cargar));
    } else if (!_cargado) {
      hijos.add(const CargandoFicha());
    } else if (_filas.isEmpty) {
      hijos.add(Padding(
        padding: const EdgeInsets.fromLTRB(24, 36, 24, 36),
        child: Text(
          _buscar.text.trim().isNotEmpty
              ? 'Ningún producto con «${_buscar.text.trim()}».'
              : (_estado == 'sin' ? '¡Todos los productos tienen su código!' : 'No hay productos aquí.'),
          key: const ValueKey('cb_vacio'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: pal.gris, height: 1.4),
        ),
      ));
    } else {
      hijos.add(Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 0),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < _filas.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 82, color: pal.rayaSuave),
              _FilaCodigo(f: _filas[i], alTocar: () => _abrir(aInt(_filas[i]['id']), txt(_filas[i], 'nombre'))),
            ],
          ],
        ),
      ));
      hijos.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Text('Van ${_filas.length} de $_total', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris)),
      ));
      if (_hayMas) {
        hijos.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: OutlinedButton(
            key: const ValueKey('cb_mas'),
            onPressed: _cargando ? null : () => _cargar(mas: true),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            child: Text(_cargando ? 'Cargando…' : 'Ver más'),
          ),
        ));
      }
    }
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: const Text('🔖 Códigos de barras')),
      body: RefreshIndicator(
        onRefresh: () => _cargar(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 28),
          children: hijos,
        ),
      ),
    );
  }

  Widget _buscador() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: TextField(
        key: const ValueKey('cb_buscar'),
        controller: _buscar,
        onChanged: _alEscribir,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Buscar por nombre, SKU, marca o código',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: IconButton(
            key: const ValueKey('cb_buscar_camara'),
            tooltip: 'Buscar con la cámara',
            onPressed: _buscarConLaCamara,
            icon: const Icon(Icons.qr_code_scanner_rounded),
          ),
          filled: true,
          fillColor: pal.tarjeta,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
        ),
      ),
    );
  }

  Widget _chips() {
    final opciones = [
      ('sin', 'Sin código', aInt(_conteos['sin']), const Color(0xFFDC2626)),
      ('fotos', 'Faltan fotos', aInt(_conteos['fotos']), const Color(0xFFF59E0B)),
      ('con', 'Con código', aInt(_conteos['con']), const Color(0xFF16A34A)),
      ('todos', 'Todos', aInt(_conteos['todos']), pal.gris),
    ];
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        children: [
          for (final o in opciones)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: ValueKey('cb_chip_${o.$1}'),
                selected: _estado == o.$1,
                onSelected: (_) => _elegir(o.$1),
                showCheckmark: false,
                avatar: o.$1 == 'todos' ? null : CircleAvatar(radius: 5, backgroundColor: o.$4),
                label: Text('${o.$2} · ${o.$3}'),
              ),
            ),
        ],
      ),
    );
  }
}

/// «N de M con código» y su barra.
class _Avance extends StatelessWidget {
  const _Avance({required this.conteos});

  final Map<String, dynamic> conteos;

  @override
  Widget build(BuildContext context) {
    final todos = aInt(conteos['todos']);
    final con = aInt(conteos['con']);
    final fotos = aInt(conteos['fotos']);
    final sin = aInt(conteos['sin']);
    final parte = todos > 0 ? (con / todos).clamp(0.0, 1.0) : 0.0;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: formatoEntero(con), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: pal.tinta)),
              TextSpan(text: ' de ${formatoEntero(todos)} con código', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.gris)),
            ]),
            key: const ValueKey('cb_avance'),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(value: parte, minHeight: 10, backgroundColor: pal.claro(const Color(0xFFFEE2E2)), color: const Color(0xFF16A34A)),
          ),
          const SizedBox(height: 8),
          Text(
            '${formatoEntero(con - fotos)} listos · ${formatoEntero(fotos)} sin sus fotos · ${formatoEntero(sin)} sin código',
            style: TextStyle(fontSize: 12.5, color: pal.gris),
          ),
        ],
      ),
    );
  }
}

class _FilaCodigo extends StatelessWidget {
  const _FilaCodigo({required this.f, required this.alTocar});

  final Map<String, dynamic> f;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final s = semaforoCodigo(txt(f, 'estado'));
    final codigo = txt(f, 'codigo');
    final abajo = [txt(f, 'sku'), txt(f, 'marca')].where((x) => x.isNotEmpty).join(' · ');
    return InkWell(
      key: ValueKey('cb_fila_${aInt(f['id'])}'),
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                MiniaturaProducto(txt(f, 'imagen'), lado: 54),
                Positioned(
                  right: -3,
                  top: -3,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(color: s.punto, shape: BoxShape.circle, border: Border.all(color: pal.tarjeta, width: 2)),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(txt(f, 'nombre'), maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta, height: 1.25)),
                  if (abajo.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(abajo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                  ],
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Flexible(
                        child: codigo.isEmpty
                            ? Pastilla('Sin código', fondo: s.fondo, letra: s.letra)
                            : Text(codigo, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta2, fontFamily: 'monospace', letterSpacing: 0.5)),
                      ),
                      if (codigo.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Pastilla('📷 ${aInt(f['fotos'])}/3', fondo: s.fondo, letra: s.letra),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: pal.gris2),
          ],
        ),
      ),
    );
  }
}

// ── La ficha de un producto ──

class FichaCodigoPantalla extends StatefulWidget {
  const FichaCodigoPantalla({super.key, required this.api, required this.id, this.nombre = ''});

  final Api api;
  final int id;
  final String nombre;

  @override
  State<FichaCodigoPantalla> createState() => _FichaCodigoPantallaState();
}

class _FichaCodigoPantallaState extends State<FichaCodigoPantalla> {
  Map<String, dynamic>? _p;
  String? _error;

  /// El código por guardar (escaneado, escrito o el generado), con su formato y su origen.
  String? _nuevo;
  String _formato = '';
  String _origen = '';
  bool _generar = false;
  bool _reemplazar = false;

  /// Las fotos nuevas, por su orden (1, 2, 3).
  final Map<int, XFile> _fotos = {};

  bool _guardando = false;
  double _progreso = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('$_base/producto/${widget.id}'));
      if (mounted) setState(() => _p = aMapa(r['producto']));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = _textoDe(e));
    }
  }

  bool get _pendiente => _nuevo != null || _fotos.isNotEmpty;

  bool get _tieneCodigo => txt(_p ?? const {}, 'codigo').isNotEmpty;

  /// Las fotos que ya tiene en el servidor, por su orden.
  Map<int, String> get _enServidor => {
        for (final f in aListaDeMapas((_p ?? const {})['fotos_lista']))
          if (txt(f, 'url').isNotEmpty) aInt(f['orden']): txt(f, 'url'),
      };

  /// Las que faltan: ni en el servidor ni tomadas.
  List<int> get _faltan => [for (final o in queFotoCodigo.keys) if (!_enServidor.containsKey(o) && !_fotos.containsKey(o)) o];

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  /// Pone el código por guardar y abre la cámara en la primera foto que falte (como la web).
  Future<void> _ponerCodigo(String codigo, {required String formato, required String origen, bool generar = false}) async {
    final c = codigo.trim();
    if (!generar) {
      final e = errorDelCodigo(c);
      if (e != null) {
        _aviso(e);
        return;
      }
    }
    if (c == txt(_p!, 'codigo')) {
      _aviso('Es el mismo código que ya tiene.');
      return;
    }
    setState(() {
      _nuevo = c;
      _formato = formato;
      _origen = origen;
      _generar = generar;
      _reemplazar = _tieneCodigo;
    });
    await _tomarLasQueFaltan();
  }

  Future<void> _escanear() async {
    final l = await leerCodigoDeBarras(context);
    if (l == null || !mounted) return;
    await _ponerCodigo(l.codigo, formato: l.formato, origen: 'escaneado');
  }

  Future<void> _generarUno() async {
    final g = txt(_p!, 'generado');
    if (g.isEmpty) return;
    await _ponerCodigo(g, formato: 'EAN_13', origen: 'generado', generar: true);
  }

  Future<void> _escribir() async {
    final texto = TextEditingController();
    String? error;
    final escrito = await showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, poner) => AlertDialog(
          title: const Text('Escribe el código'),
          content: TextField(
            key: const ValueKey('cb_escribir'),
            controller: texto,
            autofocus: true,
            maxLength: 48,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(hintText: 'Los números debajo de las barras', errorText: error),
            onSubmitted: (_) {
              final e = errorDelCodigo(texto.text);
              if (e != null) {
                poner(() => error = e);
              } else {
                Navigator.of(d).pop(texto.text.trim());
              }
            },
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancelar')),
            FilledButton(
              key: const ValueKey('cb_escribir_ok'),
              onPressed: () {
                final e = errorDelCodigo(texto.text);
                if (e != null) {
                  poner(() => error = e);
                } else {
                  Navigator.of(d).pop(texto.text.trim());
                }
              },
              child: const Text('Usar este'),
            ),
          ],
        ),
      ),
    );
    texto.dispose();
    if (escrito == null || !mounted) return;
    await _ponerCodigo(escrito, formato: '', origen: 'escrito');
  }

  /// Ya tiene código: confirmar antes de cambiarlo y elegir cómo.
  Future<void> _cambiarCodigo() async {
    final como = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Text('Cambiar el código ${txt(_p!, 'codigo')}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('El POS dejará de encontrarlo por el código de ahora.', style: TextStyle(fontSize: 13.5, color: pal.gris)),
            ),
            ListTile(leading: const Icon(Icons.qr_code_scanner_rounded), title: const Text('Escanear otro'), onTap: () => Navigator.of(h).pop('escanear')),
            if (!aBool(_p!['interno']))
              ListTile(leading: const Icon(Icons.auto_awesome_rounded), title: const Text('Generar uno interno'), onTap: () => Navigator.of(h).pop('generar')),
            ListTile(leading: const Icon(Icons.keyboard_rounded), title: const Text('Escribirlo a mano'), onTap: () => Navigator.of(h).pop('escribir')),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (como) {
      case 'escanear':
        await _escanear();
      case 'generar':
        await _generarUno();
      case 'escribir':
        await _escribir();
    }
  }

  Future<void> _tomarLasQueFaltan() async {
    final faltan = _faltan;
    if (faltan.isEmpty || !mounted) return;
    final tomadas = await tomarFotosEnSerie(context, [for (final o in faltan) queFotoCodigo[o]!]);
    if (tomadas == null || !mounted) return;
    setState(() {
      for (var i = 0; i < tomadas.length && i < faltan.length; i++) {
        _fotos[faltan[i]] = tomadas[i];
      }
    });
  }

  Future<void> _tocarFoto(int orden) async {
    final nueva = _fotos[orden];
    final url = _enServidor[orden];
    if (nueva == null && url == null) {
      final x = await tomarFotoEnLaApp(context, calidad: 85);
      if (x != null && mounted) setState(() => _fotos[orden] = x);
      return;
    }
    final que = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.zoom_in_rounded), title: const Text('Ver la foto'), onTap: () => Navigator.of(h).pop('ver')),
            ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Tomarla otra vez'), onTap: () => Navigator.of(h).pop('otra')),
            if (nueva != null)
              ListTile(leading: const Icon(Icons.undo_rounded), title: const Text('Quitar la nueva'), onTap: () => Navigator.of(h).pop('quitar')),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (que) {
      case 'ver':
        await verImagenes(context, [if (nueva != null) FileImage(File(nueva.path)) else NetworkImage(urlDelSitio(url!))], titulo: queFotoCodigo[orden] ?? '');
      case 'otra':
        final x = await tomarFotoEnLaApp(context, calidad: 85);
        if (x != null && mounted) setState(() => _fotos[orden] = x);
      case 'quitar':
        setState(() => _fotos.remove(orden));
    }
  }

  Future<void> _guardar() async {
    final p = _p;
    if (p == null || _guardando) return;
    if (_nuevo == null && !_tieneCodigo) {
      _aviso('Escanea su código o genera uno.');
      return;
    }
    final faltan = _faltan;
    if (faltan.isNotEmpty) {
      _aviso('Faltan fotos: ${faltan.map((o) => queFotoCodigo[o]!.toLowerCase()).join(', ')}.');
      return;
    }
    if (!_pendiente) return;
    setState(() {
      _guardando = true;
      _progreso = 0;
    });
    final nuevo = _nuevo;
    try {
      final r = exigirExito(await widget.api.enviarConArchivos(
        '$_base/producto/${widget.id}',
        campos: {
          if (nuevo != null && !_generar) ...{'codigo': nuevo, 'formato': _formato, 'origen': _origen},
          if (_generar) 'generar': '1',
          if (_reemplazar) 'reemplazar': '1',
        },
        archivos: [
          for (final e in _fotos.entries) (campo: 'fotos[${e.key}]', archivo: File(e.value.path), nombre: 'foto_${e.key}.jpg', tipo: 'image/jpeg'),
        ],
        alProgreso: (x) {
          if (mounted) setState(() => _progreso = x);
        },
      ));
      if (!mounted) return;
      final hecho = aMapa(r['producto']);
      setState(() {
        if (hecho.isNotEmpty) _p = hecho;
        _nuevo = null;
        _generar = false;
        _reemplazar = false;
        _formato = '';
        _origen = '';
        _fotos.clear();
        _guardando = false;
      });
      HapticFeedback.mediumImpact();
      if (txt(_p!, 'estado') == 'listo') {
        await _listo();
      } else {
        _aviso(txt(r, 'msg').isEmpty ? 'Guardado.' : txt(r, 'msg'));
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(e.status == 409 ? 'No se guardó el código' : 'No se pudo guardar'),
          content: Text(_textoDe(e)),
          actions: [FilledButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Entendido'))],
        ),
      );
      // Si el código ya era de otro o alguien lo cambió mientras tanto, la ficha vuelve a lo que hay (las fotos se quedan).
      if (e.status == 409 && mounted) {
        setState(() {
          _nuevo = null;
          _generar = false;
          _reemplazar = false;
        });
        await _cargar();
      }
    }
  }

  Future<void> _listo() async {
    final r = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('✅', textAlign: TextAlign.center, style: TextStyle(fontSize: 40)),
              const SizedBox(height: 6),
              Text('¡Listo!', key: const ValueKey('cb_listo'), textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 4),
              Text('Tiene su código y sus 3 fotos.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.gris)),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('cb_siguiente'),
                onPressed: () => Navigator.of(h).pop('siguiente'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                icon: const Icon(Icons.skip_next_rounded),
                label: const Text('Siguiente sin código'),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: () => Navigator.of(h).pop('lista'), child: const Text('Volver a la lista')),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (r == 'siguiente') {
      Navigator.of(context).pop('siguiente');
    } else if (r == 'lista') {
      Navigator.of(context).pop('guardado');
    }
  }

  Future<bool> _descartar() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Salir sin guardar?'),
        content: const Text('Se pierden el código y las fotos que no guardaste.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Seguir aquí')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Salir')),
        ],
      ),
    );
    return si == true;
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return PopScope(
      canPop: !_pendiente && !_guardando,
      onPopInvokedWithResult: (hecho, _) async {
        if (hecho || _guardando) return;
        final salir = await _descartar();
        if (!salir || !mounted) return;
        Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(title: Text(widget.nombre.isEmpty ? 'Producto' : widget.nombre, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: p == null
            ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
            : ListView(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                children: [
                  _cabecera(p),
                  const SizedBox(height: 12),
                  _pasoCodigo(p),
                  const SizedBox(height: 12),
                  _pasoFotos(),
                  if (aListaDeMapas(p['precios']).isNotEmpty) ...[const SizedBox(height: 12), _precios(p)],
                  if (aListaDeMapas(p['cargas']).isNotEmpty) ...[const SizedBox(height: 12), _cargas(p)],
                ],
              ),
        bottomNavigationBar: p == null ? null : _barraGuardar(),
      ),
    );
  }

  Widget _caja({required List<Widget> hijos, Key? key}) => Container(
        key: key,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos),
      );

  Widget _titulo(String numero, String texto, {bool hecho = false}) => Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: hecho ? const Color(0xFF16A34A) : pal.claro(const Color(0xFFE2E8F0))),
            child: hecho
                ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                : Text(numero, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(texto, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: pal.tinta))),
        ],
      );

  Widget _cabecera(Map<String, dynamic> p) {
    final s = semaforoCodigo(txt(p, 'estado'));
    final datos = [
      if (txt(p, 'sku').isNotEmpty) 'SKU ${txt(p, 'sku')}',
      txt(p, 'marca'),
      txt(p, 'categoria'),
    ].where((x) => x.isNotEmpty).join(' · ');
    return _caja(hijos: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FotoProducto(txt(p, 'imagen'), lado: 72, nombre: txt(p, 'nombre')),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(p, 'nombre'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.25)),
                if (datos.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(datos, style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.3)),
                ],
                const SizedBox(height: 7),
                Pastilla(s.texto, fondo: s.fondo, letra: s.letra, grande: true),
              ],
            ),
          ),
        ],
      ),
      if (txt(p, 'descripcion').isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(txt(p, 'descripcion'), maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.4)),
      ],
    ]);
  }

  Widget _codigoGrande(String codigo, String debajo) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: pal.claro(const Color(0xFFF8FAFC)), borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(codigo, key: const ValueKey('cb_codigo'), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: pal.tinta, fontFamily: 'monospace', letterSpacing: 1.2)),
            const SizedBox(height: 2),
            Text(debajo, style: TextStyle(fontSize: 12.5, color: pal.gris)),
          ],
        ),
      );

  Widget _pasoCodigo(Map<String, dynamic> p) {
    final nuevo = _nuevo;
    final hijos = <Widget>[_titulo('1', 'Su código', hecho: nuevo != null || _tieneCodigo), const SizedBox(height: 12)];
    if (nuevo != null) {
      final de = _generar
          ? 'Generado aquí (EAN-13 interno) · falta guardarlo'
          : (_origen == 'escaneado' ? 'Escaneado · falta guardarlo' : 'Escrito a mano · falta guardarlo');
      hijos
        ..add(_codigoGrande(nuevo, _reemplazar ? '$de · cambia el ${txt(p, 'codigo')}' : de))
        ..add(const SizedBox(height: 8))
        ..add(Wrap(spacing: 8, runSpacing: 4, children: [
          if (_generar)
            OutlinedButton.icon(
              key: const ValueKey('cb_etiqueta'),
              onPressed: () => verEtiquetaCodigo(context, codigo: nuevo, nombre: txt(p, 'nombre')),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Ver la etiqueta'),
            ),
          TextButton.icon(
            key: const ValueKey('cb_deshacer'),
            onPressed: _guardando
                ? null
                : () => setState(() {
                      _nuevo = null;
                      _generar = false;
                      _reemplazar = false;
                    }),
            icon: const Icon(Icons.undo_rounded),
            label: const Text('Deshacer'),
          ),
        ]));
    } else if (_tieneCodigo) {
      final interno = aBool(p['interno']);
      hijos
        ..add(_codigoGrande(txt(p, 'codigo'), '${txt(p, 'tipo')} · ${interno ? 'generado aquí' : 'de fábrica'}'))
        ..add(const SizedBox(height: 8))
        ..add(Wrap(spacing: 8, runSpacing: 4, children: [
          if (interno && esEan13(txt(p, 'codigo')))
            OutlinedButton.icon(
              key: const ValueKey('cb_etiqueta'),
              onPressed: () => verEtiquetaCodigo(context, codigo: txt(p, 'codigo'), nombre: txt(p, 'nombre')),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Ver la etiqueta'),
            ),
          TextButton.icon(
            key: const ValueKey('cb_cambiar'),
            onPressed: _guardando ? null : _cambiarCodigo,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Cambiar el código'),
          ),
        ]));
    } else {
      hijos.addAll([
        FilledButton.icon(
          key: const ValueKey('cb_escanear'),
          onPressed: _escanear,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          icon: const Icon(Icons.qr_code_scanner_rounded),
          label: const Text('Escanear su código'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('cb_generar'),
                onPressed: txt(p, 'generado').isEmpty ? null : _generarUno,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text('Generar uno'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('cb_a_mano'),
                onPressed: _escribir,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.keyboard_rounded),
                label: const Text('A mano'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text('Sin código de fábrica, «Generar uno» le da uno interno para imprimir y pegar.', style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35)),
      ]);
    }
    return _caja(key: const ValueKey('cb_paso_codigo'), hijos: hijos);
  }

  Widget _pasoFotos() {
    final servidor = _enServidor;
    final faltan = _faltan;
    return _caja(key: const ValueKey('cb_paso_fotos'), hijos: [
      _titulo('2', 'Sus 3 fotos', hecho: faltan.isEmpty),
      const SizedBox(height: 4),
      Text('Para reconocerlo: de frente, por detrás y la etiqueta de cerca.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
      const SizedBox(height: 12),
      Row(
        children: [
          for (final o in queFotoCodigo.keys) ...[
            if (o > 1) const SizedBox(width: 8),
            Expanded(child: _HuecoFoto(orden: o, nueva: _fotos[o], url: servidor[o], alTocar: () => _tocarFoto(o))),
          ],
        ],
      ),
      if (faltan.isNotEmpty) ...[
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('cb_tomar_faltan'),
          onPressed: _guardando ? null : _tomarLasQueFaltan,
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(faltan.length == 1 ? 'Tomar la que falta' : 'Tomar las ${faltan.length} que faltan'),
        ),
      ],
    ]);
  }

  Widget _precios(Map<String, dynamic> p) {
    final precios = aListaDeMapas(p['precios']);
    return _caja(hijos: [
      Text('Precios', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final x in precios)
            Pastilla(
              '${txt(x, 'codigo')} ${usd(x['valor'])}',
              fondo: txt(x, 'clase') == 'mayor' ? const Color(0xFFE0E7FF) : const Color(0xFFF1F5F9),
              letra: txt(x, 'clase') == 'mayor' ? const Color(0xFF3730A3) : const Color(0xFF334155),
              grande: true,
            ),
        ],
      ),
    ]);
  }

  Widget _cargas(Map<String, dynamic> p) {
    final cargas = aListaDeMapas(p['cargas']);
    return _caja(hijos: [
      Text('Quién le puso el código', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
      const SizedBox(height: 6),
      for (final k in cargas)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '${txt(k, 'cuando')} · ${txt(k, 'quien').isEmpty ? 'Alguien' : txt(k, 'quien')} · ${txt(k, 'origen')}: '
            '${txt(k, 'antes').isEmpty ? '' : '${txt(k, 'antes')} → '}${txt(k, 'codigo')}',
            style: TextStyle(fontSize: 12.5, color: pal.tinta2, height: 1.35),
          ),
        ),
    ]);
  }

  Widget _barraGuardar() {
    final listo = (_nuevo != null || _tieneCodigo) && _faltan.isEmpty;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.rayaSuave))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_guardando && _fotos.isNotEmpty) ...[
              LinearProgressIndicator(value: _progreso > 0 ? _progreso : null, minHeight: 4),
              const SizedBox(height: 8),
            ],
            FilledButton.icon(
              key: const ValueKey('cb_guardar'),
              onPressed: !_pendiente || _guardando ? null : _guardar,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: listo ? const Color(0xFF16A34A) : null,
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              icon: _guardando
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check_rounded),
              label: Text(_guardando ? 'Guardando…' : (_pendiente ? 'Guardar' : 'Nada por guardar')),
            ),
          ],
        ),
      ),
    );
  }
}

class _HuecoFoto extends StatelessWidget {
  const _HuecoFoto({required this.orden, required this.nueva, required this.url, required this.alTocar});

  final int orden;
  final XFile? nueva;
  final String? url;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final que = queFotoCodigo[orden] ?? '';
    final hay = nueva != null || url != null;
    final Widget foto;
    if (nueva case final x?) {
      foto = Image.file(File(x.path), fit: BoxFit.cover, gaplessPlayback: true);
    } else if (url case final u?) {
      foto = FotoDeRed(urlDelSitio(u), fit: BoxFit.cover);
    } else {
      foto = Center(child: Icon(Icons.add_a_photo_outlined, size: 28, color: pal.gris));
    }
    return Semantics(
      button: true,
      label: hay ? 'Foto «$que»' : 'Tomar la foto «$que»',
      child: GestureDetector(
        key: ValueKey('cb_foto_$orden'),
        onTap: alTocar,
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFF1F5F9)),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: hay ? const Color(0xFF16A34A) : pal.borde, width: hay ? 2 : 1),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    foto,
                    if (nueva != null)
                      Positioned(
                        left: 4,
                        top: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xCC16A34A), borderRadius: BorderRadius.circular(99)),
                          child: const Text('Nueva', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text('$orden. $que', textAlign: TextAlign.center, maxLines: 2, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.tinta2, height: 1.2)),
          ],
        ),
      ),
    );
  }
}
