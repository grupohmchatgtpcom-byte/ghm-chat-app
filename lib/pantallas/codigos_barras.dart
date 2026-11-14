import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../reconocer/motor_huellas.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/escaner.dart';
import '../ui/codigo_barras_dibujo.dart';
import '../ui/etiqueta_codigo.dart';
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';
import 'visor_imagenes.dart';

// «Códigos de barras» (app 0.9.32, 10 nov 2026), la herramienta del ⊞ como `chat/codigos_barras.blade.php`: la lista de los
// productos en rojo (sin código), ámbar (con código y sin sus 3 fotos) y verde (listo); y, por producto, su código
// (escanearlo, generar uno o escribirlo) y sus 3 fotos. Lo guarda `CodigosBarrasController::guardar`, el mismo de la web, con
// las rutas del token (`routes/chat_app.php`). El código generado lo da el servidor en `generado`: aquí no se calcula.
//
// La existencia (app 0.9.39, 14 nov 2026, pedido del usuario: «están buscando escanear productos que no tienen existencia»):
// el segmento bajo el buscador (Con existencia | Sin existencia | Todos, `existencia=con|sin|todas`) arranca SIEMPRE en «Con
// existencia», y la cabecera dice cuántos de ellos siguen sin código. Cada fila dice dónde hay (la tienda que más tiene y
// cuántas más; dos desde 600 dp) y la ficha, todas, en «Dónde hay». El segmento no es un filtro: «Quitar» no lo toca y no
// cuenta en el número de «Filtros». Un servidor de antes no lo entiende: la lista llega sin `existencia` y no se dice nada.

const _base = '/codigos-barras';

/// Los filtros de la lista, en el orden de la hoja (la web), con lo que dicen y cómo se llama su lista en `filtros`.
const _clavesFiltro = ['marca', 'categoria', 'referencia', 'tienda'];
const _filtroTitulo = {'marca': 'Marca', 'categoria': 'Categoría', 'referencia': 'Referencia', 'tienda': 'Tienda'};
const _filtroTodas = {'marca': 'Todas las marcas', 'categoria': 'Todas las categorías', 'referencia': 'Todas las referencias', 'tienda': 'Todas las tiendas'};
const _filtroLista = {'marca': 'marcas', 'categoria': 'categorias', 'referencia': 'referencias', 'tienda': 'tiendas'};

/// El segmento de la existencia, en su orden: lo que se manda (`existencia`) y lo que dice.
const _existencias = [('con', 'Con existencia'), ('sin', 'Sin existencia'), ('todas', 'Todos')];

/// De qué son las cifras de la cabecera y del vacío, según la existencia de la lista (`DE_EXIST` de la web).
const _deExistencia = {'con': 'con existencia', 'sin': 'sin existencia', 'todas': 'productos'};

/// Cómo se llama cada color del semáforo (sus chips).
const _nombreDelEstado = {'sin': 'Sin código', 'fotos': 'Faltan fotos', 'con': 'Con código', 'todos': 'Todos'};

/// La existencia que usó el servidor (`filtros.existencia`): con, sin o todas. Vacía si no la dice (uno de antes del 14 nov).
String _existenciaUsada(Map<String, dynamic> respuesta) {
  final e = txt(aMapa(respuesta['filtros']), 'existencia');
  return _deExistencia.containsKey(e) ? e : '';
}

/// Lo que hay en una tienda (`existencia` de la fila o de la ficha): «50», «2,5», o «105 cajas» y «1 caja» donde la tienda
/// cuenta por empaque y el producto tiene caja (`cajas`).
String cantidadEnTienda(Map<String, dynamic> x) {
  final n = cantidad(x['cantidad']);
  if (!aBool(x['cajas'])) return n;
  return '$n ${aNum(x['cantidad']) == 1 ? 'caja' : 'cajas'}';
}

/// Para buscar sin acentos («categoria» encuentra «Categoría»).
String _sinAcentos(String t) {
  const de = 'áéíóúüñÁÉÍÓÚÜÑ';
  const a = 'aeiouunAEIOUUN';
  final b = StringBuffer();
  for (final c in t.split('')) {
    final i = de.indexOf(c);
    b.write(i < 0 ? c : a[i]);
  }
  return b.toString().toLowerCase();
}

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

  /// Los filtros (10 nov 2026, como la web): marca, categoría, referencia y tienda, con un id o `sin`; vacío = todos.
  /// Y el nombre de lo elegido, para el resumen. No se guardan entre sesiones.
  final Map<String, String> _filtros = {for (final k in _clavesFiltro) k: ''};
  final Map<String, String> _nombresFiltro = {for (final k in _clavesFiltro) k: ''};

  /// El servidor entiende los filtros: su lista trae `filtros`. Uno de antes no: el chip no sale.
  bool _hayFiltros = false;

  /// El segmento (14 nov 2026): `con`, `sin` o `todas`. Arranca SIEMPRE en «Con existencia» y no se guarda. No es un
  /// filtro: «Quitar» no lo toca ni cuenta en el número de «Filtros».
  String _existencia = 'con';

  /// La existencia que usó el servidor en la lista que se VE (`filtros.existencia`): de ella hablan la cabecera, las filas y
  /// el vacío, aunque el segmento ya haya cambiado y la lista nueva no haya llegado. Vacía con un servidor que no la
  /// entiende: entonces nada dice «con existencia».
  String _existenciaVista = '';

  /// La consulta de la lista que se VE (sin la página) y los nombres de sus filtros. «Ver más», «Siguiente sin código», la
  /// cabecera y el vacío siguen ESTA lista y no los controles, que pueden haber cambiado sin que llegara la nueva (un fallo
  /// de red: el segmento marcaba una lista y se veía otra). Vacía hasta que llega la primera.
  Map<String, String> _consultaVista = const {};
  Map<String, String> _nombresVista = const {};
  String get _qVista => _consultaVista['q'] ?? '';

  int get _filtrosPuestos => _filtros.values.where((v) => v.isNotEmpty).length;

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

  /// Lo que piden los controles (el semáforo, el segmento, el buscador y los filtros), sin la página. La existencia va
  /// siempre, como en la web.
  Map<String, String> _consultaDeLosControles() => {
        'estado': _estado,
        'existencia': _existencia,
        if (_buscar.text.trim().isNotEmpty) 'q': _buscar.text.trim(),
        for (final e in _filtros.entries)
          if (e.value.isNotEmpty) e.key: e.value,
      };

  Future<void> _cargar({bool mas = false}) async {
    if (mas && _cargando) return;
    // «Ver más» trae la página siguiente de la lista que se ve; lo demás, lo que piden los controles.
    final consulta = mas ? _consultaVista : _consultaDeLosControles();
    final nombres = mas ? _nombresVista : Map.of(_nombresFiltro);
    final vez = mas ? _vez : ++_vez;
    setState(() {
      _cargando = true;
      if (!mas) _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('$_base/productos', query: {...consulta, 'pagina': '${mas ? _pagina + 1 : 1}'}));
      if (!mounted || vez != _vez) return;
      setState(() {
        _hayFiltros = r['filtros'] is Map;
        _existenciaVista = _existenciaUsada(r);
        _consultaVista = consulta;
        _nombresVista = nombres;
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
      // Con una lista a la vista, se queda, con SU segmento y SU semáforo (no los que no llegaron), y se avisa con
      // «Reintentar», como la web. Sin lista, el error ocupa su lugar con su propio «Reintentar».
      final conLista = !mas && _filas.isNotEmpty;
      setState(() {
        _cargando = false;
        if (conLista) {
          _existencia = _consultaVista['existencia'] ?? _existencia;
          _estado = _consultaVista['estado'] ?? _estado;
        } else if (!mas) {
          _error = _textoDe(e);
        }
      });
      if (mas || conLista) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(_textoDe(e)),
            action: SnackBarAction(label: 'Reintentar', onPressed: () => mas ? _cargar(mas: true) : _reintentar(consulta)),
          ));
      }
    }
  }

  /// «Reintentar» lo que no llegó: el segmento y el semáforo que se pidieron, con la búsqueda y los filtros de ahora.
  void _reintentar(Map<String, String> consulta) {
    if (!mounted) return;
    setState(() {
      _existencia = consulta['existencia'] ?? _existencia;
      _estado = consulta['estado'] ?? _estado;
    });
    _cargar();
  }

  void _alEscribir(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      // Al buscar, en todos los colores, desde cualquiera (como la web): lo que se busca puede tener ya su código, o no.
      if (_buscar.text.trim().isNotEmpty && _estado != 'todos') _estado = 'todos';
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

  /// Pone los filtros y recarga la lista. Devuelve el semáforo ya filtrado (la hoja dice «Ver N…» con él).
  Future<Map<String, dynamic>> _aplicarFiltros(Map<String, String> filtros, Map<String, String> nombres) async {
    setState(() {
      _filtros.addAll(filtros);
      _nombresFiltro.addAll(nombres);
    });
    await _cargar();
    return _conteos;
  }

  Future<void> _abrirFiltros() async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => HojaFiltrosCodigos(
        api: widget.api,
        filtros: Map.of(_filtros),
        nombres: Map.of(_nombresFiltro),
        estado: _estado,
        existencia: _existencia,
        conteos: _conteos,
        q: _buscar.text.trim(),
        aplicar: _aplicarFiltros,
      ),
    );
  }

  void _elegir(String estado) {
    if (estado == _estado) return;
    HapticFeedback.selectionClick();
    setState(() => _estado = estado);
    _cargar();
  }

  /// Otro segmento: recarga la lista (y las opciones de «Filtros», que se piden con él al abrir la hoja). La búsqueda y los
  /// filtros se quedan. También lo usa «Buscar en todos» del vacío.
  void _elegirExistencia(String existencia) {
    if (existencia == _existencia) return;
    HapticFeedback.selectionClick();
    setState(() => _existencia = existencia);
    _cargar();
  }

  /// Abre la ficha; al volver con «Siguiente sin código», la del SIGUIENTE sin código de la lista que se ve, como
  /// `siguiente()` de la web: el que va después del que se guardó y, al acabarse, los de antes. Así uno que se saltó (no
  /// está en esta tienda) no vuelve cada vez. Si en lo cargado no queda ninguno, el primero sin código de esa misma lista
  /// (su segmento, su búsqueda y sus filtros) que no se ha cargado.
  Future<void> _abrir(int id, String nombre) async {
    var actual = (id: id, nombre: nombre);
    // Los que se guardaron desde aquí: la lista de antes de recargar todavía los tiene «sin código».
    final guardados = <int>{};
    while (mounted) {
      final r = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => FichaCodigoPantalla(
            api: widget.api,
            id: actual.id,
            nombre: actual.nombre,
            segmento: _existenciaVista,
            tienda: _consultaVista['tienda'] ?? '',
            conSiguiente: true,
          ),
        ),
      );
      if (!mounted) return;
      // De ESTA lista sale el siguiente (la recarga de abajo la cambia, y el que se guardó ya no estaría para ubicarse).
      final vista = List.of(_filas);
      final consulta = _consultaVista;
      unawaited(_cargar());
      if (r != 'siguiente') return;
      guardados.add(actual.id);
      var sig = _siguienteEn(vista, actual.id, guardados);
      if (sig == null) {
        try {
          final l = exigirExito(await widget.api.get('$_base/productos', query: {...consulta, 'estado': 'sin', 'pagina': '1'}));
          sig = aListaDeMapas(l['filas']).where((x) => !guardados.contains(aInt(x['id']))).firstOrNull;
        } on ApiError catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_textoDe(e))));
          return;
        }
      }
      if (!mounted) return;
      if (sig == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No queda ninguno sin código en esta lista.')));
        return;
      }
      actual = (id: aInt(sig['id']), nombre: txt(sig, 'nombre'));
    }
  }

  /// El primero sin código después de [id] en [filas] y, si no hay, de los de antes (`siguiente()` de la web). Sin los
  /// [guardados]. Null si no queda ninguno.
  static Map<String, dynamic>? _siguienteEn(List<Map<String, dynamic>> filas, int id, Set<int> guardados) {
    final i = filas.indexWhere((f) => aInt(f['id']) == id);
    return [...filas.skip(i + 1), ...filas.take(math.max(0, i))]
        .where((f) => txt(f, 'estado') == 'sin' && aInt(f['id']) != id && !guardados.contains(aInt(f['id'])))
        .firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final hijos = <Widget>[
      _Avance(
        conteos: _conteos,
        existencia: _existenciaVista,
        // De qué es lo que se ve: su búsqueda y sus filtros, los de la lista que llegó.
        de: [
          if (_qVista.isNotEmpty) 'en lo buscado',
          for (final k in _clavesFiltro)
            if ((_consultaVista[k] ?? '').isNotEmpty && (_nombresVista[k] ?? '').isNotEmpty) _nombresVista[k]!,
        ].join(' · '),
      ),
      _buscador(),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: _SegmentoExistencia(actual: _existencia, alElegir: _elegirExistencia),
      ),
      _chips(),
      const SizedBox(height: 6),
    ];
    if (_error != null && _filas.isEmpty) {
      hijos.add(CargandoFicha(error: _error, alReintentar: _cargar));
    } else if (!_cargado) {
      hijos.add(const CargandoFicha());
    } else if (_filas.isEmpty) {
      hijos.addAll(_vacio());
    } else {
      hijos.add(Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 0),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < _filas.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 82, color: pal.rayaSuave),
              _FilaCodigo(f: _filas[i], existencia: _existenciaVista, alTocar: () => _abrir(aInt(_filas[i]['id']), txt(_filas[i], 'nombre'))),
            ],
          ],
        ),
      ));
      hijos.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        // Con sus miles, como la cabecera y el semáforo («Van 60 de 1.891»).
        child: Text('Van ${formatoEntero(_filas.length)} de ${formatoEntero(_total)}',
            key: const ValueKey('cb_van'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris)),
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

  /// La lista vacía, como la web: qué no hay y qué hacer, de la lista que se ve. Con una búsqueda:
  /// - si lo buscado está en otro color del semáforo (los `conteos` cuentan con la búsqueda y no con el color), lo dice y
  ///   ofrece «Ver en Todos»;
  /// - si no, con «Con existencia» o «Sin existencia» puede estar del otro lado: «Buscar en todos» busca en todos los
  ///   productos y en todos los colores.
  /// Los enlaces van en el azul de la web, que se lee con cualquier tema (de día, el acento de algunos no llega a 4,5:1).
  List<Widget> _vacio() {
    final q = _qVista;
    final estado = _consultaVista['estado'] ?? _estado;
    final conFiltros = _clavesFiltro.any((k) => (_consultaVista[k] ?? '').isNotEmpty);
    final todos = aInt(_conteos['todos']);
    final parte = _existenciaVista == 'con' || _existenciaVista == 'sin' ? ' ${_deExistencia[_existenciaVista]}' : '';
    final enOtroColor = q.isNotEmpty && estado != 'todos' && todos > 0;
    final (titulo, debajo) = enOtroColor
        ? ('Nada con «$q» en «${_nombreDelEstado[estado] ?? estado}»', 'Está en otro color del semáforo.')
        : conFiltros && q.isEmpty && todos == 0
            ? ('Ningún producto$parte con estos filtros', 'Cambia alguno o quítalos.')
            : q.isNotEmpty
                ? ('Nada con «$q»$parte${conFiltros ? ' en estos filtros' : ''}', 'Prueba con otra palabra o con el SKU.')
                : todos == 0
                    ? ('No hay productos$parte', '')
                    : switch (estado) {
                        'sin' => ('Todos tienen su código', 'No queda ninguno$parte sin código${conFiltros ? ' con estos filtros' : ''}.'),
                        'fotos' => ('No falta ninguna foto', 'Los que tienen código tienen sus 3 fotos.'),
                        _ => ('No hay productos aquí', ''),
                      };
    final enlace = TextButton.styleFrom(foregroundColor: pal.oscuro(const Color(0xFF1D4ED8)));
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 10),
        child: Column(
          children: [
            Text(titulo, key: const ValueKey('cb_vacio'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: pal.tinta, height: 1.35)),
            if (debajo.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(debajo, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.gris, height: 1.4)),
            ],
          ],
        ),
      ),
      if (enOtroColor)
        Center(
          child: TextButton(
            key: const ValueKey('cb_ver_en_todos'),
            style: enlace,
            onPressed: () => _elegir('todos'),
            child: const Text('Ver en Todos'),
          ),
        )
      else if (q.isNotEmpty && parte.isNotEmpty)
        Center(
          child: TextButton.icon(
            key: const ValueKey('cb_buscar_en_todos'),
            style: enlace,
            onPressed: _buscarEnTodos,
            icon: const Icon(Icons.search_rounded, size: 20),
            label: const Text('Buscar en todos'),
          ),
        ),
      if (conFiltros)
        Center(
          child: TextButton(
            key: const ValueKey('cb_quitar_filtros'),
            style: enlace,
            onPressed: () => _aplicarFiltros({for (final k in _clavesFiltro) k: ''}, {for (final k in _clavesFiltro) k: ''}),
            child: const Text('Quitar los filtros'),
          ),
        ),
      const SizedBox(height: 24),
    ];
  }

  /// «Buscar en todos» del vacío: en todos los productos (el segmento a «Todos») y en todos los colores del semáforo.
  void _buscarEnTodos() {
    HapticFeedback.selectionClick();
    setState(() {
      _existencia = 'todas';
      _estado = 'todos';
    });
    _cargar();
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
      ('sin', _nombreDelEstado['sin']!, aInt(_conteos['sin']), const Color(0xFFDC2626)),
      ('fotos', _nombreDelEstado['fotos']!, aInt(_conteos['fotos']), const Color(0xFFF59E0B)),
      ('con', _nombreDelEstado['con']!, aInt(_conteos['con']), const Color(0xFF16A34A)),
      ('todos', _nombreDelEstado['todos']!, aInt(_conteos['todos']), pal.gris),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // «Filtros» antes del semáforo, separado por una rayita (como la web). Con filtros, borde en tinta y cuántos.
          if (_hayFiltros) ...[
            Badge(
              isLabelVisible: _filtrosPuestos > 0,
              label: Text('$_filtrosPuestos'),
              backgroundColor: pal.tinta,
              textColor: pal.tarjeta,
              child: ActionChip(
                key: const ValueKey('cb_filtros'),
                avatar: Icon(Icons.tune_rounded, size: 18, color: pal.tinta),
                label: const Text('Filtros'),
                side: _filtrosPuestos > 0 ? BorderSide(color: pal.tinta, width: 1.5) : null,
                onPressed: _abrirFiltros,
              ),
            ),
            Container(width: 1, height: 22, color: pal.borde),
          ],
          for (final o in opciones)
            ChoiceChip(
              key: ValueKey('cb_chip_${o.$1}'),
              selected: _estado == o.$1,
              onSelected: (_) => _elegir(o.$1),
              showCheckmark: false,
              avatar: o.$1 == 'todos' ? null : CircleAvatar(radius: 5, backgroundColor: o.$4),
              // Con sus miles, como la cabecera: con la existencia ya son «1.891».
              label: Text('${o.$2} · ${formatoEntero(o.$3)}'),
            ),
        ],
      ),
    );
  }
}

/// La cabecera (14 nov 2026, como la web): «**1.891** sin código de 2.611 con existencia» —«de M productos» con «Todos» y
/// «de M sin existencia» con «Sin existencia»—, o «M con existencia, todos con código» si no falta ninguno. La barra y su %
/// son lo que ya tiene código. Con búsqueda o filtros, dice además de qué («· en lo buscado · LUBRIPLUS»).
class _Avance extends StatelessWidget {
  const _Avance({required this.conteos, required this.existencia, this.de = ''});

  final Map<String, dynamic> conteos;

  /// La existencia de la lista que se ve: con, sin, todas, o vacía (un servidor que no la entiende: «productos»).
  final String existencia;
  final String de;

  @override
  Widget build(BuildContext context) {
    final todos = aInt(conteos['todos']);
    final con = aInt(conteos['con']);
    final fotos = aInt(conteos['fotos']);
    final sin = aInt(conteos['sin']);
    final parte = todos > 0 ? (con / todos).clamp(0.0, 1.0) : 0.0;
    // El % con un decimal, como la web («27,6 %», «100 %»).
    final milesimas = todos > 0 ? (con * 1000 / todos).round() : 0;
    final pct = '${milesimas ~/ 10}${milesimas % 10 == 0 ? '' : ',${milesimas % 10}'} %';
    final cuales = _deExistencia[existencia] ?? 'productos';
    final grande = TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]);
    final normal = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.gris);
    final (numero, resto) = todos == 0
        ? ('0', existencia == 'con' || existencia == 'sin' ? ' productos $cuales' : ' productos')
        : sin > 0
            ? (formatoEntero(sin), ' sin código de ${formatoEntero(todos)} $cuales')
            : (formatoEntero(todos), ' $cuales, todos con código');
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (conteos.isEmpty)
            // Aún no llega la primera lista: el hueco de la cifra, no un «0» que no es.
            Container(
              key: const ValueKey('cb_avance_cargando'),
              width: 190,
              height: 26,
              decoration: BoxDecoration(color: pal.claro(const Color(0xFFF1F5F9)), borderRadius: BorderRadius.circular(8)),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: numero, style: grande),
                      TextSpan(text: resto, style: normal),
                      if (de.isNotEmpty) TextSpan(text: ' · $de', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta2)),
                    ]),
                    key: const ValueKey('cb_avance'),
                  ),
                ),
                const SizedBox(width: 10),
                // TalkBack oye «27,6 % con código»: justo después de «sin código de…», un % a secas se entendía como lo que
                // falta.
                Semantics(
                  label: '$pct con código',
                  excludeSemantics: true,
                  child: Text(pct,
                      key: const ValueKey('cb_avance_pct'),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta2, fontFeatures: const [FontFeature.tabularFigures()])),
                ),
              ],
            ),
          const SizedBox(height: 10),
          // La barra no habla: Flutter le pone su % redondeado («28%») y TalkBack oía dos distintos.
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(value: parte, minHeight: 10, backgroundColor: pal.claro(const Color(0xFFFEE2E2)), color: const Color(0xFF16A34A)),
            ),
          ),
          // Los que tienen código, por partes; los que no, ya los dice la cifra grande.
          if (con > 0) ...[
            const SizedBox(height: 8),
            Text(
              '${formatoEntero(con - fotos)} listos · ${formatoEntero(fotos)} sin sus fotos',
              style: TextStyle(fontSize: 12.5, color: pal.gris),
            ),
          ],
        ],
      ),
    );
  }
}

/// Dónde hay de una fila o de la ficha (`existencia`), o null si el servidor no lo manda (uno de antes del 14 nov): no es
/// lo mismo que no tener.
List<Map<String, dynamic>>? _dondeHayDe(Map<String, dynamic> p) => p['existencia'] is List ? aListaDeMapas(p['existencia']) : null;

/// [lista] con la [tienda] elegida en «Filtros» delante, como la trae la fila: `producto/{id}` no la conoce y la manda de
/// la que más tiene a la que menos (`CodigosDeBarras::detalle`).
List<Map<String, dynamic>> _conLaTiendaDelante(List<Map<String, dynamic>> lista, String tienda) {
  final i = tienda.isEmpty ? -1 : lista.indexWhere((x) => aInt(x['id']) == aInt(tienda));
  return i <= 0 ? lista : [lista[i], ...lista.take(i), ...lista.skip(i + 1)];
}

/// La línea «dónde hay» de una fila o de la ficha, o null si no va: el servidor no manda `existencia` ([lista] null) o no
/// hay y la lista es la de «Sin existencia» (ahí todas dirían lo mismo).
Widget? _lineaDonde(List<Map<String, dynamic>>? lista, String existencia, {Key? key, double letra = 12.5}) {
  if (lista == null) return null;
  if (lista.isEmpty && existencia == 'sin') return null;
  return _LineaExistencia(key: key, lista: lista, letra: letra);
}

/// Dónde hay (14 nov 2026, `lineaDonde` de la web): el lugar y «GHMOIL 50 · y 4 más», de la tienda que más tiene (o la
/// elegida en «Tienda»). En el teléfono, una tienda; desde 600 dp, dos. Si no cabe, se encoge solo el nombre de la tienda: lo
/// que hay y «y N más» se ven siempre. Sin existencia, «Sin existencia» en gris.
class _LineaExistencia extends StatelessWidget {
  const _LineaExistencia({super.key, required this.lista, this.letra = 12.5});

  final List<Map<String, dynamic>> lista;
  final double letra;

  @override
  Widget build(BuildContext context) {
    if (lista.isEmpty) {
      return Text('Sin existencia', maxLines: 1, style: TextStyle(fontSize: letra, fontWeight: FontWeight.w500, color: pal.gris, height: 1.3));
    }
    final cuantas = math.min(lista.length, MediaQuery.sizeOf(context).width >= 600 ? 2 : 1);
    final resto = lista.length - cuantas;
    final estilo = TextStyle(fontSize: letra, fontWeight: FontWeight.w600, color: pal.tinta2, height: 1.3);
    final cifras = estilo.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final gris = estilo.copyWith(fontWeight: FontWeight.w500, color: pal.gris);
    final tiendas = [for (final x in lista.take(cuantas)) (nombre: txt(x, 'tienda'), cuanto: ' ${cantidadEnTienda(x)}')];
    final mas = resto > 0 ? ' · y $resto más' : '';
    final base = DefaultTextStyle.of(context).style;
    final escala = MediaQuery.textScalerOf(context);
    double medir(String texto, TextStyle s) {
      final p = TextPainter(text: TextSpan(text: texto, style: base.merge(s)), textDirection: TextDirection.ltr, textScaler: escala, maxLines: 1)..layout();
      final ancho = p.width;
      p.dispose();
      return ancho;
    }

    // El lugar crece con la letra del sistema, como el texto que acompaña.
    final icono = escala.scale(letra + 1.5);
    // Lo que no se encoge: el lugar, lo que hay, los « · » y «y N más». Y lo menos que se deja a cada nombre (dos letras).
    final fijo = icono + 3 + tiendas.fold<double>(0, (s, t) => s + medir(t.cuanto, cifras)) + (cuantas - 1) * medir(' · ', estilo) + (mas.isEmpty ? 0 : medir(mas, gris));
    final nombreMinimo = escala.scale(letra) * 2.5;
    // `longestLine`: cortado, mide lo que se ve («DEPÓSI…»), sin dejar hueco antes de lo que hay.
    Text nombre(int i) => Text(tiendas[i].nombre, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, textWidthBasis: TextWidthBasis.longestLine, style: estilo);
    List<Widget> piezas(Widget Function(int i) conNombre) => [
          Icon(Icons.place_outlined, size: icono, color: pal.gris),
          const SizedBox(width: 3),
          for (var i = 0; i < tiendas.length; i++) ...[
            if (i > 0) Text(' · ', style: estilo),
            conNombre(i),
            Text(tiendas[i].cuanto, maxLines: 1, softWrap: false, style: cifras),
          ],
          if (mas.isNotEmpty) Text(mas, maxLines: 1, softWrap: false, style: gris),
        ];

    return Semantics(
      label: 'Hay en ${[for (final x in lista) '${txt(x, 'tienda')} ${cantidadEnTienda(x)}'].join(', ')}',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, caja) {
          if (fijo + nombreMinimo * tiendas.length <= caja.maxWidth) {
            // Lo normal: el nombre que cabe entero va a su medida y se corta primero el más largo (con dos que no caben, los
            // dos a la misma medida). El más largo va siempre en un `Flexible`: si la medida se pasa por un pelo, se corta
            // en vez de desbordarse.
            final anchos = [for (final t in tiendas) medir(t.nombre, estilo)];
            final nivel = _nivelDeCorte(anchos, caja.maxWidth - fijo);
            final masLargo = anchos.indexOf(anchos.reduce(math.max));
            return Row(children: piezas((i) => anchos[i] > nivel || i == masLargo ? Flexible(child: nombre(i)) : nombre(i)));
          }
          // La letra del sistema muy grande en un teléfono angosto: ni lo que hay cabe. Toda la línea un poco más chica, con
          // el nombre en sus dos letras, antes que cortar lo que hay o «y N más».
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: piezas((i) => ConstrainedBox(constraints: BoxConstraints(maxWidth: nombreMinimo), child: nombre(i))),
            ),
          );
        },
      ),
    );
  }
}

/// Hasta dónde llega cada nombre de tienda si no caben todos en [disponible]: los cortos van enteros y los largos se cortan
/// a la misma medida (el nivel). Infinito si caben todos.
double _nivelDeCorte(List<double> anchos, double disponible) {
  if (anchos.fold<double>(0, (s, w) => s + w) <= disponible) return double.infinity;
  final orden = [...anchos]..sort();
  var resto = disponible;
  for (var k = 0; k < orden.length; k++) {
    final parte = resto / (orden.length - k);
    if (orden[k] > parte) return parte;
    resto -= orden[k];
  }
  return resto;
}

/// «Con existencia | Sin existencia | Todos» (14 nov 2026): el segmento de Mi panel, un carril en línea con la elegida en
/// papel (y su sombra, de día). Cada opción toma los 48 dp del carril para el dedo. En el teléfono «Todos» va a su medida y
/// las otras dos se reparten lo demás (`1fr 1fr auto` de la web); desde 480 dp, las tres iguales. Las tres llevan la MISMA
/// letra, la del sistema: si no caben (la letra muy grande en un teléfono angosto), primero se estrecha el relleno, como la
/// web bajo 360 px, y después se achican las tres por igual, antes que cortarse o que una se vea más grande que otra.
class _SegmentoExistencia extends StatelessWidget {
  const _SegmentoExistencia({required this.actual, required this.alElegir});

  final String actual;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _carril);

  Widget _carril(BuildContext context, BoxConstraints caja) {
    final iguales = MediaQuery.sizeOf(context).width >= 480;
    final letraSistema = MediaQuery.textScalerOf(context).scale(14);
    final base = DefaultTextStyle.of(context).style.merge(TextStyle(fontSize: letraSistema, fontWeight: FontWeight.w700));
    double medir(String t) {
      final p = TextPainter(text: TextSpan(text: t, style: base), textDirection: TextDirection.ltr, maxLines: 1)..layout();
      final ancho = p.width;
      p.dispose();
      return ancho;
    }

    final textos = {for (final o in _existencias) o.$1: medir(o.$2)};
    final largo = math.max(textos['con']!, textos['sin']!);
    // Lo que pide el carril con un relleno dado (el del papel, a cada lado, y los 3 dp del carril).
    double pide(double relleno) => iguales
        ? 3 * (textos.values.reduce(math.max) + 2 * (relleno + 3))
        : textos['todas']! + 2 * (relleno + 3) + 2 * (largo + 2 * (relleno + 3));
    final relleno = pide(10) <= caja.maxWidth ? 10.0 : 6.0;
    final bordes = 6 * (relleno + 3);
    // El factor justo para que quepan las tres. El tope de abajo no se toca en un teléfono de verdad (la Inter a 200 % en
    // 320 dp da 0,5): con uno más alto, «Todos» (a su medida) quedaba más grande que las otras dos.
    final factor = pide(relleno) <= caja.maxWidth ? 1.0 : ((caja.maxWidth - bordes) / (pide(relleno) - bordes)).clamp(0.2, 1.0);
    final letra = letraSistema * factor;

    Widget opcion((String, String) o) {
      final si = o.$1 == actual;
      final boton = MergeSemantics(
        child: Semantics(
          button: true,
          selected: si,
          inMutuallyExclusiveGroup: true,
          child: InkWell(
            key: ValueKey('cb_existencia_${o.$1}'),
            onTap: () => alElegir(o.$1),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                height: 42,
                padding: EdgeInsets.symmetric(horizontal: relleno),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  // Del mismo papel transparente, no de negro: al cambiar no pasa por gris.
                  color: si ? pal.tarjeta : pal.tarjeta.withValues(alpha: 0),
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: si && !pal.nocturno
                      ? const [BoxShadow(color: Color(0x1F0F172A), blurRadius: 3, offset: Offset(0, 1)), BoxShadow(color: Color(0x0F0F172A), blurRadius: 1, offset: Offset(0, 1))]
                      : null,
                ),
                // La letra ya va medida (la del sistema, o la que cabe): el `FittedBox` solo cuida un redondeo.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    o.$2,
                    maxLines: 1,
                    softWrap: false,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(fontSize: letra, fontWeight: FontWeight.w700, color: si ? pal.tinta : pal.oscuro(const Color(0xFF475569))),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return iguales || o.$1 != 'todas' ? Expanded(child: boton) : boton;
    }

    return Semantics(
      container: true,
      label: 'Existencia',
      child: Material(
        key: const ValueKey('cb_existencia'),
        color: pal.claro(const Color(0xFFE2E8F0)),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Row(children: [for (final o in _existencias) opcion(o)]),
      ),
    );
  }
}

class _FilaCodigo extends StatelessWidget {
  const _FilaCodigo({required this.f, required this.existencia, required this.alTocar});

  final Map<String, dynamic> f;

  /// La existencia de la lista: con «Sin existencia», la fila no dice que no hay.
  final String existencia;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final s = semaforoCodigo(txt(f, 'estado'));
    final codigo = txt(f, 'codigo');
    final abajo = [txt(f, 'sku'), txt(f, 'marca')].where((x) => x.isNotEmpty).join(' · ');
    final donde = _lineaDonde(_dondeHayDe(f), existencia, key: ValueKey('cb_donde_${aInt(f['id'])}'));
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
                  if (donde != null) ...[const SizedBox(height: 3), donde],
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
  const FichaCodigoPantalla({
    super.key,
    required this.api,
    required this.id,
    this.nombre = '',
    this.segmento = '',
    this.tienda = '',
    this.conSiguiente = false,
  });

  final Api api;
  final int id;
  final String nombre;

  /// El segmento de la lista desde donde se abrió (con, sin o todas), para que su línea de dónde hay siga la regla de la
  /// fila (con «Sin existencia» no dice que no hay); vacío si se abrió desde otro lado (la ficha del chat).
  final String segmento;

  /// La tienda elegida en «Filtros» de esa lista (su id; vacío, ninguna): va delante en dónde hay, como en la fila.
  final String tienda;

  /// Hay una lista detrás que sabe abrir el siguiente (la de la herramienta): «¡Listo!» ofrece «Siguiente sin código».
  /// Desde la ficha del chat no hay a dónde ir: solo «Volver».
  final bool conSiguiente;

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

  /// Dónde salió el soporte de lo guardado (las Reglas, `soporte.grupos`); vacío si no salió.
  String _soporte = '';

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

  /// Dónde hay, con la tienda elegida en la lista delante (como en su fila); null si el servidor no lo manda.
  List<Map<String, dynamic>>? get _donde {
    final lista = _dondeHayDe(_p ?? const {});
    return lista == null ? null : _conLaTiendaDelante(lista, widget.tienda);
  }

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
    final escrito = await showDialog<String>(context: context, builder: (_) => const _DialogoCodigo());
    if (escrito == null || !mounted) return;
    await _ponerCodigo(escrito, formato: '', origen: 'escrito');
  }

  /// Ya tiene código: confirmar antes de cambiarlo y elegir cómo.
  Future<void> _cambiarCodigo() async {
    final como = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => SafeArea(
        top: false,
        child: SingleChildScrollView(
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
    // Las fotos que se suben, para su huella después de guardar (la ficha las olvida al guardarse).
    final nuevas = [for (final e in _fotos.entries) (orden: e.key, ruta: e.value.path)];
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
      final soporte = aMapa(r['soporte']);
      final grupos = [if (soporte['grupos'] is List) for (final g in soporte['grupos'] as List) if (aTexto(g).trim().isNotEmpty) aTexto(g).trim()];
      _soporte = aBool(soporte['enviado']) && grupos.isNotEmpty ? 'Soporte en «${grupos.join('», «')}»' : '';
      final hecho = aMapa(r['producto']);
      // La huella de cada foto nueva, para «📷 Reconocer» (12 nov 2026, como `trasGuardarCodigos` de la web): con el motor
      // del conteo, después y sin estorbar. Si falla, la prepara el Admin.
      if (nuevas.isNotEmpty && hecho.isNotEmpty) unawaited(mandarHuellasDeFotos(widget.api, widget.id, nuevas, hecho));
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
        _aviso([txt(r, 'msg').isEmpty ? 'Guardado.' : txt(r, 'msg'), if (_soporte.isNotEmpty) _soporte].join(' · '));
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
      isScrollControlled: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => SafeArea(
        top: false,
        child: SingleChildScrollView(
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
              if (_soporte.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_soporte, key: const ValueKey('cb_soporte'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: pal.gris)),
                ),
              const SizedBox(height: 16),
              if (widget.conSiguiente) ...[
                FilledButton.icon(
                  key: const ValueKey('cb_siguiente'),
                  onPressed: () => Navigator.of(h).pop('siguiente'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  icon: const Icon(Icons.skip_next_rounded),
                  label: const Text('Siguiente sin código'),
                ),
                const SizedBox(height: 8),
                TextButton(onPressed: () => Navigator.of(h).pop('lista'), child: const Text('Volver a la lista')),
              ] else
                FilledButton(
                  key: const ValueKey('cb_volver'),
                  onPressed: () => Navigator.of(h).pop('lista'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  child: const Text('Volver'),
                ),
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
                  // Con un servidor de antes no llega `existencia`: no se dice nada (no es lo mismo que no tener).
                  if (_donde case final donde?) ...[const SizedBox(height: 12), _dondeHay(donde)],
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
    final donde = _lineaDonde(_donde, widget.segmento, key: const ValueKey('cb_donde_ficha'), letra: 13.5);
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
                if (donde != null) ...[const SizedBox(height: 4), donde],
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

  /// El código dibujado (sobre blanco, para que se pueda leer con un lector) y su número, que se puede copiar.
  Widget _codigoGrande(String codigo, String debajo, {String tipo = ''}) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: pal.claro(const Color(0xFFF8FAFC)), borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              key: const ValueKey('cb_dibujo'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
              child: Center(child: CodigoBarras(valor: codigo, tipo: tipo, alto: 64, modulo: 2.2, conTexto: false)),
            ),
            const SizedBox(height: 8),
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
        ..add(_codigoGrande(nuevo, _reemplazar ? '$de · cambia el ${txt(p, 'codigo')}' : de, tipo: _generar ? 'EAN13' : tipoDeFormato(_formato, nuevo)))
        ..add(const SizedBox(height: 8))
        ..add(Wrap(spacing: 8, runSpacing: 4, children: [
          if (_generar)
            OutlinedButton.icon(
              key: const ValueKey('cb_etiqueta'),
              onPressed: () => verEtiquetaCodigo(context, codigo: nuevo, nombre: txt(p, 'nombre'), tipo: 'EAN13'),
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
        ..add(_codigoGrande(txt(p, 'codigo'), '${nombreDelTipo(txt(p, 'tipo'))} · ${interno ? 'generado aquí' : 'de fábrica'}', tipo: txt(p, 'tipo')))
        ..add(const SizedBox(height: 8))
        ..add(Wrap(spacing: 8, runSpacing: 4, children: [
          if (interno && esEan13(txt(p, 'codigo')))
            OutlinedButton.icon(
              key: const ValueKey('cb_etiqueta'),
              onPressed: () => verEtiquetaCodigo(context, codigo: txt(p, 'codigo'), nombre: txt(p, 'nombre'), tipo: txt(p, 'tipo')),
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
          // El estilo en el texto: un `textStyle` en `styleFrom` pierde la Inter del tema.
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          icon: const Icon(Icons.qr_code_scanner_rounded),
          label: const Text('Escanear su código', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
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

  /// «Dónde hay» (14 nov 2026, como la web): todas sus tiendas, de la que más tiene a la que menos, con la elegida en
  /// «Tienda» delante (la pone la app: el servidor no la sabe en `producto/{id}`), cada una a la izquierda y lo que hay a
  /// la derecha.
  Widget _dondeHay(List<Map<String, dynamic>> lista) {
    const cifras = [FontFeature.tabularFigures()];
    return _caja(key: const ValueKey('cb_donde_hay'), hijos: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(child: Text('Dónde hay', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
          if (lista.length > 1) Text('en ${lista.length} tiendas', style: TextStyle(fontSize: 12.5, color: pal.gris, fontFeatures: cifras)),
        ],
      ),
      if (lista.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('No tiene existencia en ninguna tienda.', style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.35)),
        )
      else ...[
        const SizedBox(height: 2),
        for (var i = 0; i < lista.length; i++) ...[
          if (i > 0) Divider(height: 1, color: pal.rayaSuave),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: Text(txt(lista[i], 'tienda'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.tinta2, height: 1.3))),
                const SizedBox(width: 12),
                Text(cantidadEnTienda(lista[i]), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: cifras)),
              ],
            ),
          ),
        ],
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
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: listo ? const Color(0xFF16A34A) : null),
              icon: _guardando
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check_rounded),
              label: Text(_guardando ? 'Guardando…' : (_pendiente ? 'Guardar' : 'Nada por guardar'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}

/// «Escríbelo a mano»: el código, con lo que un código de barras puede llevar.
class _DialogoCodigo extends StatefulWidget {
  const _DialogoCodigo();

  @override
  State<_DialogoCodigo> createState() => _DialogoCodigoState();
}

class _DialogoCodigoState extends State<_DialogoCodigo> {
  final _texto = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  void _usar() {
    final e = errorDelCodigo(_texto.text);
    if (e != null) {
      setState(() => _error = e);
      return;
    }
    Navigator.of(context).pop(_texto.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Escribe el código'),
      content: TextField(
        key: const ValueKey('cb_escribir'),
        controller: _texto,
        autofocus: true,
        maxLength: 48,
        textCapitalization: TextCapitalization.characters,
        decoration: InputDecoration(hintText: 'Los números debajo de las barras', errorText: _error),
        onSubmitted: (_) => _usar(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(key: const ValueKey('cb_escribir_ok'), onPressed: _usar, child: const Text('Usar este')),
      ],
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

/// La hoja «Filtros» (10 nov 2026, como la web): cuatro filas (Marca, Categoría, Referencia, Tienda) que dicen «Todas» o lo
/// elegido; tocar una abre su lista en la misma hoja, con «‹» para volver. Elegir aplica ya (recarga la lista detrás) y
/// vuelve al resumen; el «atrás» del teléfono también vuelve al resumen antes de cerrar. Las opciones
/// (`codigos-barras/filtros`) cuentan con la búsqueda, con los OTROS filtros puestos y con la existencia del segmento (cada
/// tienda, con la suya). «Quitar» no toca el segmento: no es un filtro.
class HojaFiltrosCodigos extends StatefulWidget {
  const HojaFiltrosCodigos({
    super.key,
    required this.api,
    required this.filtros,
    required this.nombres,
    required this.estado,
    required this.existencia,
    required this.conteos,
    required this.q,
    required this.aplicar,
  });

  final Api api;
  final Map<String, String> filtros;
  final Map<String, String> nombres;
  final String estado;

  /// El segmento de la lista (con, sin o todas).
  final String existencia;
  final Map<String, dynamic> conteos;
  final String q;
  final Future<Map<String, dynamic>> Function(Map<String, String> filtros, Map<String, String> nombres) aplicar;

  @override
  State<HojaFiltrosCodigos> createState() => _HojaFiltrosCodigosState();
}

class _HojaFiltrosCodigosState extends State<HojaFiltrosCodigos> {
  late final Map<String, String> _f = Map.of(widget.filtros);
  late final Map<String, String> _n = Map.of(widget.nombres);
  late Map<String, dynamic> _conteos = widget.conteos;
  Map<String, dynamic>? _opciones;
  String? _error;
  bool _aplicando = false;

  /// La lista abierta (marca, categoria…); null, el resumen.
  String? _abierta;
  final _buscar = TextEditingController();

  @override
  void initState() {
    super.initState();
    _cargarOpciones();
  }

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _cargarOpciones() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('$_base/filtros', query: {
        'existencia': widget.existencia,
        if (widget.q.isNotEmpty) 'q': widget.q,
        for (final e in _f.entries)
          if (e.value.isNotEmpty) e.key: e.value,
      }));
      if (mounted) setState(() => _opciones = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.status == 404 ? 'Los filtros todavía no están en el sistema.' : _textoDe(e));
    }
  }

  Future<void> _elegir(String clave, String id, String nombre) async {
    HapticFeedback.selectionClick();
    setState(() {
      _f[clave] = id;
      _n[clave] = id.isEmpty ? '' : nombre;
      // Otra categoría: la referencia de la anterior ya no vale.
      if (clave == 'categoria') {
        _f['referencia'] = '';
        _n['referencia'] = '';
      }
      _abierta = null;
      _buscar.clear();
      _aplicando = true;
    });
    final c = await widget.aplicar(Map.of(_f), Map.of(_n));
    if (!mounted) return;
    setState(() {
      _conteos = c;
      _aplicando = false;
    });
    await _cargarOpciones();
  }

  Future<void> _quitar() async {
    setState(() {
      for (final k in _clavesFiltro) {
        _f[k] = '';
        _n[k] = '';
      }
      _aplicando = true;
    });
    final c = await widget.aplicar(Map.of(_f), Map.of(_n));
    if (!mounted) return;
    setState(() {
      _conteos = c;
      _aplicando = false;
    });
    await _cargarOpciones();
  }

  String get _textoVer {
    final todos = aInt(_conteos['todos']);
    if (todos == 0) return 'Ningún producto con estos filtros';
    final (n, que) = switch (widget.estado) {
      'fotos' => (aInt(_conteos['fotos']), 'sin sus 3 fotos'),
      'con' => (aInt(_conteos['con']), 'con código'),
      'todos' => (todos, 'productos'),
      _ => (aInt(_conteos['sin']), 'sin código'),
    };
    return 'Ver ${formatoEntero(n)} $que';
  }

  @override
  Widget build(BuildContext context) {
    final abierta = _abierta;
    final opciones = abierta == null ? const <Map<String, dynamic>>[] : aListaDeMapas((_opciones ?? const {})[_filtroLista[abierta]]);
    final alta = abierta != null && opciones.length > 8;
    return PopScope(
      canPop: abierta == null,
      onPopInvokedWithResult: (hecho, _) {
        if (!hecho) setState(() => _abierta = null);
      },
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: alta ? MediaQuery.sizeOf(context).height * 0.82 : null,
          child: abierta == null ? _resumen() : _lista(abierta, opciones, alta),
        ),
      ),
    );
  }

  Widget _resumen() {
    final puestos = _f.values.where((v) => v.isNotEmpty).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Filtros', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.tinta)),
          const SizedBox(height: 8),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(_error!, key: const ValueKey('cbf_error'), style: TextStyle(fontSize: 14, color: pal.gris)),
            ),
          for (final k in _clavesFiltro)
            ListTile(
              key: ValueKey('cbf_fila_$k'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: Text(_filtroTitulo[k]!, style: TextStyle(fontSize: 15, color: pal.tinta)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 190),
                    child: Text(
                      _f[k]!.isEmpty ? 'Todas' : _n[k]!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _f[k]!.isEmpty ? pal.gris : pal.tinta),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: pal.gris2),
                ],
              ),
              onTap: _opciones == null ? null : () => setState(() => _abierta = k),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (puestos > 0) ...[
                OutlinedButton(
                  key: const ValueKey('cbf_quitar'),
                  onPressed: _aplicando ? null : _quitar,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
                  child: const Text('Quitar'),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: FilledButton(
                  key: const ValueKey('cbf_ver'),
                  onPressed: _aplicando ? null : () => Navigator.of(context).pop(),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  child: Text(_aplicando ? 'Buscando…' : _textoVer, textAlign: TextAlign.center),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _lista(String clave, List<Map<String, dynamic>> opciones, bool alta) {
    final buscado = _sinAcentos(_buscar.text.trim());
    final visibles = buscado.isEmpty ? opciones : opciones.where((o) => _sinAcentos('${txt(o, 'nombre')} ${txt(o, 'categoria')}').contains(buscado)).toList();
    final elegido = _f[clave]!;
    final conCategoria = clave == 'referencia' && _f['categoria']!.isEmpty;
    final filas = <Widget>[
      _Opcion(
        key: ValueKey('cbf_op_${clave}_todas'),
        titulo: _filtroTodas[clave]!,
        elegida: elegido.isEmpty,
        alTocar: () => _elegir(clave, '', ''),
      ),
      for (final o in visibles)
        _Opcion(
          key: ValueKey('cbf_op_${clave}_${txt(o, 'id')}'),
          titulo: conCategoria && txt(o, 'categoria').isNotEmpty ? '${txt(o, 'categoria')} · ${txt(o, 'nombre')}' : txt(o, 'nombre'),
          debajo: aInt(o['sin']) == 0
              ? '${formatoEntero(aInt(o['n']))} ${aInt(o['n']) == 1 ? 'producto' : 'productos'} · todos con código'
              : '${formatoEntero(aInt(o['n']))} ${aInt(o['n']) == 1 ? 'producto' : 'productos'} · ${formatoEntero(aInt(o['sin']))} sin código',
          verde: aInt(o['sin']) == 0,
          elegida: elegido == txt(o, 'id'),
          alTocar: () => _elegir(clave, txt(o, 'id'), txt(o, 'nombre')),
        ),
    ];
    return Column(
      mainAxisSize: alta ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              key: const ValueKey('cbf_volver'),
              tooltip: 'Volver',
              onPressed: () => setState(() {
                _abierta = null;
                _buscar.clear();
              }),
              icon: const Icon(Icons.chevron_left_rounded, size: 28),
            ),
            Text(_filtroTitulo[clave]!, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
          ],
        ),
        if (opciones.length > 8)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: TextField(
              key: const ValueKey('cbf_buscar'),
              controller: _buscar,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Buscar',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        if (alta)
          Expanded(child: ListView(padding: const EdgeInsets.only(bottom: 12), children: filas))
        else
          Flexible(child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 12), children: filas)),
      ],
    );
  }
}

class _Opcion extends StatelessWidget {
  const _Opcion({super.key, required this.titulo, this.debajo = '', this.verde = false, required this.elegida, required this.alTocar});

  final String titulo;
  final String debajo;
  final bool verde;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: alTocar,
      title: Text(titulo, style: TextStyle(fontSize: 15, fontWeight: elegida ? FontWeight.w800 : FontWeight.w600, color: pal.tinta)),
      subtitle: debajo.isEmpty ? null : Text(debajo, style: TextStyle(fontSize: 12.5, color: verde ? pal.oscuro(const Color(0xFF15803D)) : pal.gris)),
      trailing: elegida ? Icon(Icons.check_rounded, color: pal.tinta) : null,
    );
  }
}
