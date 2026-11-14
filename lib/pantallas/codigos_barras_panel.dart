import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/codigo_barras_dibujo.dart';
import '../ui/escaner.dart';
import '../ui/etiqueta_codigo.dart';
import '../ui/ficha_comun.dart';
import 'codigos_barras.dart';
import 'visor_imagenes.dart';

// «Códigos de barras» en Mi panel (app 0.9.32, 10 nov 2026), como `chat/codigos_barras_panel.blade.php`: cuánto va (con
// código, listos, sin sus fotos, sin código, generados y de fábrica), lo de hoy y la semana, quién carga, por marca, y los
// que ya tienen código con su descripción, sus precios y sus fotos. `mi-panel/codigos-barras/datos`, permiso
// `codigos_barras.ver`; el `resumen` llega solo en la página 1.

const _ruta = '/mi-panel/codigos-barras/datos';

const _diasCortos = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];

String _textoDe(ApiError e) => e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;

class CodigosBarrasPanelPantalla extends StatefulWidget {
  const CodigosBarrasPanelPantalla({super.key, required this.api});

  final Api api;

  @override
  State<CodigosBarrasPanelPantalla> createState() => _CodigosBarrasPanelPantallaState();
}

class _CodigosBarrasPanelPantallaState extends State<CodigosBarrasPanelPantalla> {
  Map<String, dynamic>? _resumen;
  List<Map<String, dynamic>> _filas = [];
  int _pagina = 0;
  int _total = 0;
  bool _hayMas = false;
  bool _cargando = false;
  bool _cargado = false;
  String? _error;
  String _marca = '';
  final _buscar = TextEditingController();
  Timer? _espera;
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
      final r = exigirExito(await widget.api.get(_ruta, query: {
        'pagina': '${mas ? _pagina + 1 : 1}',
        if (_buscar.text.trim().isNotEmpty) 'q': _buscar.text.trim(),
        if (_marca.isNotEmpty) 'marca': _marca,
      }));
      if (!mounted || vez != _vez) return;
      setState(() {
        final nuevas = aListaDeMapas(r['filas']);
        _filas = mas ? [..._filas, ...nuevas] : nuevas;
        if (r['resumen'] is Map) _resumen = aMapa(r['resumen']);
        _pagina = aInt(r['pagina']);
        _total = aInt(r['total']);
        _hayMas = aBool(r['hay_mas']);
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
      if (mounted) _cargar();
    });
  }

  Future<void> _buscarConLaCamara() async {
    final l = await leerCodigoDeBarras(context, titulo: 'Busca un producto por su código');
    if (l == null || !mounted) return;
    _buscar.text = l.codigo;
    await _cargar();
  }

  void _filtrarMarca(String marca) {
    HapticFeedback.selectionClick();
    setState(() => _marca = _marca == marca ? '' : marca);
    _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final r = _resumen;
    if (r == null) {
      return Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(title: const Text('🔖 Códigos de barras')),
        body: CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar),
      );
    }
    final hijos = <Widget>[
      _Cifras(r: r),
      _Semana(semana: aListaDeMapas(r['semana']), hoy: aInt(r['hoy'])),
      if (aListaDeMapas(r['quienes']).isNotEmpty) _Quienes(quienes: aListaDeMapas(r['quienes'])),
      if (aListaDeMapas(r['marcas']).isNotEmpty) _Marcas(marcas: aListaDeMapas(r['marcas']), elegida: _marca, alElegir: _filtrarMarca),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
        child: Text(
          _marca.isEmpty ? 'Con código' : 'Con código · $_marca',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: TextField(
          key: const ValueKey('cbp_buscar'),
          controller: _buscar,
          onChanged: _alEscribir,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Buscar por nombre, SKU, marca o código',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: IconButton(tooltip: 'Buscar con la cámara', onPressed: _buscarConLaCamara, icon: const Icon(Icons.qr_code_scanner_rounded)),
            filled: true,
            fillColor: pal.tarjeta,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
          ),
        ),
      ),
    ];
    if (_error != null && _filas.isEmpty) {
      hijos.add(CargandoFicha(error: _error, alReintentar: _cargar));
    } else if (_cargado && _filas.isEmpty) {
      hijos.add(Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
        child: Text(
          _buscar.text.trim().isEmpty && _marca.isEmpty ? 'Todavía ningún producto tiene su código.' : 'Ninguno con código aquí.',
          key: const ValueKey('cbp_vacio'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.5, color: pal.gris),
        ),
      ));
    } else {
      for (final f in _filas) {
        hijos.add(_TarjetaConCodigo(f: f, api: widget.api));
      }
      hijos.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text('Van ${formatoEntero(_filas.length)} de ${formatoEntero(_total)}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris)),
      ));
      if (_hayMas) {
        hijos.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: OutlinedButton(
            key: const ValueKey('cbp_mas'),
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
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.only(bottom: 28), children: hijos),
      ),
    );
  }
}

Widget _caja({required Widget hijo, EdgeInsets margen = const EdgeInsets.fromLTRB(12, 10, 12, 0), Key? key}) => Container(
      key: key,
      margin: margen,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
      child: hijo,
    );

/// Cuánto va: la barra y las cifras.
class _Cifras extends StatelessWidget {
  const _Cifras({required this.r});

  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) {
    final total = aInt(r['total']);
    final con = aInt(r['con']);
    final parte = total > 0 ? (con / total).clamp(0.0, 1.0) : 0.0;
    final pct = total > 0 ? (con * 100 / total).floor() : 0;
    Widget cifra(String n, String que, Color color) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(n, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: color)),
              Text(que, style: TextStyle(fontSize: 11.5, color: pal.gris, height: 1.2)),
            ],
          ),
        );
    return _caja(
      key: const ValueKey('cbp_cifras'),
      hijo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: formatoEntero(con), style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: pal.tinta)),
                  TextSpan(text: ' de ${formatoEntero(total)} con código', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.gris)),
                ])),
              ),
              Text('$pct %', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF16A34A))),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(value: parte, minHeight: 10, backgroundColor: pal.claro(const Color(0xFFFEE2E2)), color: const Color(0xFF16A34A)),
          ),
          const SizedBox(height: 14),
          // Las cifras arriba: si un rótulo se parte en dos líneas, los números de su fila no bajan.
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            cifra(formatoEntero(aInt(r['listos'])), 'listos', const Color(0xFF16A34A)),
            cifra(formatoEntero(aInt(r['faltan_fotos'])), 'sin sus fotos', const Color(0xFFD97706)),
            cifra(formatoEntero(aInt(r['sin'])), 'sin código', const Color(0xFFDC2626)),
          ]),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            cifra(formatoEntero(aInt(r['de_fabrica'])), 'de fábrica', pal.tinta),
            cifra(formatoEntero(aInt(r['generados'])), 'generados aquí', pal.tinta),
            // De los sin código, los que hay en alguna tienda (14 nov 2026, el «de ellos N con existencia» de la web): son
            // el número del botón de Mi panel. Un servidor de antes no lo manda.
            if (r['sin_con_existencia'] != null)
              cifra(formatoEntero(aInt(r['sin_con_existencia'])), 'sin código con existencia', const Color(0xFFDC2626))
            else
              const Expanded(child: SizedBox()),
          ]),
        ],
      ),
    );
  }
}

/// Lo de hoy y las barras de los últimos 7 días (los códigos nuevos, sin contar los cambios).
class _Semana extends StatelessWidget {
  const _Semana({required this.semana, required this.hoy});

  final List<Map<String, dynamic>> semana;
  final int hoy;

  @override
  Widget build(BuildContext context) {
    final maximo = semana.fold<int>(0, (m, d) => aInt(d['n']) > m ? aInt(d['n']) : m);
    final total = semana.fold<int>(0, (s, d) => s + aInt(d['n']));
    return _caja(
      key: const ValueKey('cbp_semana'),
      hijo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Esta semana', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
              Text('Hoy ${formatoEntero(hoy)} · 7 días ${formatoEntero(total)}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 96,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < semana.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(child: _barra(semana[i], maximo, i == semana.length - 1)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _barra(Map<String, dynamic> d, int maximo, bool esHoy) {
    final n = aInt(d['n']);
    final f = aFecha(d['fecha']);
    final alto = maximo > 0 ? 52.0 * n / maximo : 0.0;
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(n > 0 ? formatoEntero(n) : '', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.tinta2)),
        const SizedBox(height: 3),
        Container(
          height: alto < 3 ? 3 : alto,
          decoration: BoxDecoration(
            color: n == 0 ? pal.claro(const Color(0xFFE2E8F0)) : (esHoy ? const Color(0xFF16A34A) : const Color(0xFF86EFAC)),
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        const SizedBox(height: 5),
        Text(f == null ? '' : _diasCortos[f.weekday - 1], style: TextStyle(fontSize: 11, color: esHoy ? pal.tinta : pal.gris, fontWeight: esHoy ? FontWeight.w800 : FontWeight.w500)),
      ],
    );
  }
}

/// Quién cargó más en los últimos 30 días.
class _Quienes extends StatelessWidget {
  const _Quienes({required this.quienes});

  final List<Map<String, dynamic>> quienes;

  @override
  Widget build(BuildContext context) {
    final maximo = quienes.fold<int>(1, (m, q) => aInt(q['n']) > m ? aInt(q['n']) : m);
    return _caja(
      hijo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Quién carga · 30 días', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
          const SizedBox(height: 8),
          for (final q in quienes)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Text(txt(q, 'nombre').isEmpty ? 'Sin nombre' : txt(q, 'nombre'), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(value: aInt(q['n']) / maximo, minHeight: 8, backgroundColor: pal.claro(const Color(0xFFF1F5F9)), color: const Color(0xFF0EA5E9)),
                    ),
                  ),
                  SizedBox(width: 44, child: Text(formatoEntero(aInt(q['n'])), textAlign: TextAlign.right, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Por marca: cuántos tienen código de cuántos. Tocar una filtra la lista.
class _Marcas extends StatelessWidget {
  const _Marcas({required this.marcas, required this.elegida, required this.alElegir});

  final List<Map<String, dynamic>> marcas;
  final String elegida;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    return _caja(
      hijo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Por marca', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
          const SizedBox(height: 2),
          Text('Toca una para ver solo las suyas.', style: TextStyle(fontSize: 12, color: pal.gris)),
          const SizedBox(height: 6),
          for (final m in marcas)
            InkWell(
              key: ValueKey('cbp_marca_${txt(m, 'marca')}'),
              onTap: () => alElegir(txt(m, 'marca')),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                decoration: BoxDecoration(
                  color: elegida == txt(m, 'marca') ? pal.claro(const Color(0xFFDCFCE7)) : null,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: Text(txt(m, 'marca'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: aInt(m['total']) > 0 ? aInt(m['con']) / aInt(m['total']) : 0,
                          minHeight: 8,
                          backgroundColor: pal.claro(const Color(0xFFFEE2E2)),
                          color: const Color(0xFF16A34A),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 74,
                      child: Text('${formatoEntero(aInt(m['con']))}/${formatoEntero(aInt(m['total']))}',
                          textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta2)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Un producto con su código: la foto, el código, la descripción, los precios, sus 3 fotos y quién se lo puso.
class _TarjetaConCodigo extends StatelessWidget {
  const _TarjetaConCodigo({required this.f, required this.api});

  final Map<String, dynamic> f;
  final Api api;

  @override
  Widget build(BuildContext context) {
    final s = semaforoCodigo(txt(f, 'estado'));
    final precios = aListaDeMapas(f['precios']);
    final fotos = aListaDeMapas(f['fotos_lista']).where((x) => txt(x, 'url').isNotEmpty).toList();
    final datos = [txt(f, 'sku'), txt(f, 'marca')].where((x) => x.isNotEmpty).join(' · ');
    final origen = switch (txt(f, 'origen')) { 'escaneado' => 'escaneado', 'generado' => 'generado', 'escrito' => 'escrito a mano', _ => '' };
    final quien = [
      if (txt(f, 'cargado_por').isNotEmpty) txt(f, 'cargado_por'),
      if (txt(f, 'cargado_en').isNotEmpty) txt(f, 'cargado_en'),
      if (origen.isNotEmpty) origen,
    ].join(' · ');
    return Container(
      key: ValueKey('cbp_fila_${aInt(f['id'])}'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // Como la web (0.9.34): la hoja del producto con su código grande, sus fotos, sus precios y quién se lo puso.
        onTap: () => verHojaCodigo(context, api: api, fila: f),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MiniaturaProducto(txt(f, 'imagen'), lado: 56),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(txt(f, 'nombre'), maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta, height: 1.25)),
                        if (datos.isNotEmpty) Text(datos, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                      ],
                    ),
                  ),
                ],
              ),
              // El código dibujado, como la web (sobre blanco: se puede leer con un lector desde la pantalla).
              const SizedBox(height: 10),
              Row(
                children: [
                  Flexible(
                    child: Container(
                      key: ValueKey('cbp_codigo_${aInt(f['id'])}'),
                      padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE2E8F0))),
                      child: CodigoBarras(valor: txt(f, 'codigo'), tipo: txt(f, 'tipo'), alto: 46, modulo: 1.5, letra: 12),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Pastilla(aBool(f['interno']) ? 'Generado' : 'De fábrica', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF334155)),
                      const SizedBox(height: 4),
                      Pastilla(s.texto, fondo: s.fondo, letra: s.letra),
                    ],
                  ),
                ],
              ),
              if (txt(f, 'descripcion').isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(txt(f, 'descripcion'), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.tinta2, height: 1.4)),
              ],
              if (precios.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final x in precios)
                      Pastilla(
                        '${txt(x, 'codigo')} ${usd(x['valor'])}',
                        fondo: txt(x, 'clase') == 'mayor' ? const Color(0xFFE0E7FF) : const Color(0xFFF1F5F9),
                        letra: txt(x, 'clase') == 'mayor' ? const Color(0xFF3730A3) : const Color(0xFF334155),
                      ),
                  ],
                ),
              ],
              if (fotos.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var i = 0; i < fotos.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => verImagenes(
                          context,
                          [for (final x in fotos) NetworkImage(urlDelSitio(txt(x, 'url')))],
                          inicial: i,
                          titulo: txt(f, 'nombre'),
                          titulos: [for (final x in fotos) queFotoCodigo[aInt(x['orden'])] ?? ''],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(width: 58, height: 58, child: FotoDeRed(urlDelSitio(txt(fotos[i], 'url')), fit: BoxFit.cover)),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
              if (quien.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(quien, style: TextStyle(fontSize: 11.5, color: pal.gris)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Los nombres cortos de las 3 fotos, como la hoja de la web.
const _fotoCorta = {1: 'Frente', 2: 'Detrás', 3: 'Etiqueta'};

/// «2026-11-10 09:12» → «10/11/2026».
String _fecha(String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  return m == null ? s : '${m[3]}/${m[2]}/${m[1]}';
}

/// La hoja de un producto con su código (0.9.34, como `abrirHoja` de `chat/codigos_barras_panel.blade.php`): el nombre, el
/// código grande dibujado con su tipo y «Etiqueta», sus fotos, la descripción, sus precios y quién le puso el código. Abre con lo
/// de la fila y después pide el producto (`codigos-barras/producto/{id}`) para la descripción entera y las cargas.
Future<void> verHojaCodigo(BuildContext context, {required Api api, required Map<String, dynamic> fila}) {
  HapticFeedback.selectionClick();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _HojaCodigo(api: api, fila: fila),
  );
}

class _HojaCodigo extends StatefulWidget {
  const _HojaCodigo({required this.api, required this.fila});

  final Api api;
  final Map<String, dynamic> fila;

  @override
  State<_HojaCodigo> createState() => _HojaCodigoState();
}

class _HojaCodigoState extends State<_HojaCodigo> {
  Map<String, dynamic>? _producto;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final id = aInt(widget.fila['id']);
    try {
      final r = exigirExito(await widget.api.get('/codigos-barras/producto/$id'));
      final p = aMapa(r['producto']);
      if (mounted && aInt(p['id']) == id) setState(() => _producto = p);
    } on ApiError {
      // La hoja ya tiene lo de la fila.
    }
  }

  Widget _seccion(String titulo, Widget hijo) => Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 10),
            hijo,
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final f = {...widget.fila, ...?_producto};
    final nombre = txt(f, 'nombre');
    final codigo = txt(f, 'codigo');
    final tipo = txt(f, 'tipo');
    final sub = [if (txt(f, 'sku').isNotEmpty) 'SKU ${txt(f, 'sku')}', txt(f, 'marca'), txt(f, 'categoria')].where((x) => x.isNotEmpty).join(' · ');
    final fotos = {
      for (final x in aListaDeMapas(f['fotos_lista']))
        if (txt(x, 'url').isNotEmpty) aInt(x['orden']): txt(x, 'url'),
    };
    final conFoto = [for (final o in _fotoCorta.keys) if (fotos.containsKey(o)) o];
    final precios = aListaDeMapas(f['precios']);
    final cargas = aListaDeMapas(f['cargas']);
    const de = {'escaneado': 'lo escaneó', 'escrito': 'lo escribió', 'generado': 'lo generó'};
    final quien = cargas.isNotEmpty
        ? [
            for (final k in cargas)
              '${txt(k, 'quien').isEmpty ? 'Alguien' : txt(k, 'quien')} ${de[txt(k, 'origen')] ?? 'lo puso'} el ${_fecha(txt(k, 'cuando'))}'
                  '${txt(k, 'antes').isEmpty ? '' : ' (antes era ${txt(k, 'antes')})'}',
          ]
        : [
            txt(f, 'cargado_por').isNotEmpty
                ? '${txt(f, 'cargado_por')}${txt(f, 'cargado_en').isEmpty ? '' : ', el ${_fecha(txt(f, 'cargado_en'))}'}'
                : 'Se cargó en la ficha del producto.',
          ];

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 14, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(nombre, key: const ValueKey('cb_hoja_titulo'), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.22)),
                  ),
                ),
                const SizedBox(width: 10),
                IconButton.filledTonal(
                  key: const ValueKey('cb_hoja_cerrar'),
                  tooltip: 'Cerrar',
                  onPressed: () => Navigator.of(context).pop(),
                  style: IconButton.styleFrom(backgroundColor: pal.superficie, foregroundColor: pal.tinta, minimumSize: const Size(48, 48)),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          if (sub.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
              child: Text(sub, style: TextStyle(fontSize: 14, color: pal.gris)),
            ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // El código, siempre sobre blanco: es para leerlo con un lector, también en modo oscuro.
                  Container(
                    key: const ValueKey('cb_hoja_codigo'),
                    padding: const EdgeInsets.fromLTRB(16, 18, 14, 14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      children: [
                        Center(child: CodigoBarras(valor: codigo, tipo: tipo, alto: 96, modulo: 2.6, letra: 18)),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Text.rich(
                                TextSpan(children: [
                                  TextSpan(text: nombreDelTipo(tipo), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                                  TextSpan(text: ' · ${aBool(f['interno']) ? 'interno' : 'de fábrica'}'),
                                ]),
                                style: const TextStyle(fontSize: 14.5, color: Color(0xFF475569)),
                              ),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey('cb_hoja_etiqueta'),
                              onPressed: () => verEtiquetaCodigo(context, codigo: codigo, nombre: nombre, tipo: tipo),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF0F172A),
                                backgroundColor: const Color(0xFFF8FAFC),
                                side: const BorderSide(color: Color(0xFFE2E8F0)),
                                minimumSize: const Size(0, 46),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              icon: const Icon(Icons.file_download_outlined, size: 20),
                              // El estilo en el texto: un `textStyle` en `styleFrom` pierde la Inter del tema.
                              label: const Text('Etiqueta', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _seccion(
                    'Sus fotos',
                    Row(
                      children: [
                        for (final o in _fotoCorta.keys) ...[
                          if (o > 1) const SizedBox(width: 10),
                          Expanded(
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: _FotoHoja(
                                etiqueta: _fotoCorta[o]!,
                                url: fotos[o],
                                alTocar: fotos[o] == null
                                    ? null
                                    : () => verImagenes(
                                          context,
                                          [for (final x in conFoto) NetworkImage(urlDelSitio(fotos[x]!))],
                                          inicial: conFoto.indexOf(o),
                                          titulo: nombre,
                                          titulos: [for (final x in conFoto) _fotoCorta[x]!],
                                        ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (txt(f, 'descripcion').isNotEmpty)
                    _seccion('Descripción', Text(txt(f, 'descripcion'), style: TextStyle(fontSize: 14.5, color: pal.tinta2, height: 1.45))),
                  _seccion(
                    'Sus precios',
                    precios.isEmpty
                        ? Text('No tiene precios cargados.', style: TextStyle(fontSize: 14.5, color: pal.gris))
                        : Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final x in precios)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: pal.superficie,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: pal.borde),
                                  ),
                                  child: Text.rich(
                                    TextSpan(children: [
                                      TextSpan(text: '${txt(x, 'codigo')} ', style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta2)),
                                      TextSpan(text: usd(x['valor']), style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                                    ]),
                                    style: const TextStyle(fontSize: 14.5, fontFeatures: [FontFeature.tabularFigures()]),
                                  ),
                                ),
                            ],
                          ),
                  ),
                  _seccion(
                    'Quién le puso el código',
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final q in quien)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(q, style: TextStyle(fontSize: 14.5, color: pal.tinta2, height: 1.4)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Una de las 3 fotos de la hoja, con su nombre encima; sin foto, la cámara.
class _FotoHoja extends StatelessWidget {
  const _FotoHoja({required this.etiqueta, required this.url, required this.alTocar});

  final String etiqueta;
  final String? url;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final u = url;
    return Semantics(
      button: alTocar != null,
      label: u == null ? 'Falta la foto $etiqueta' : 'Ver la foto $etiqueta',
      child: GestureDetector(
        onTap: alTocar,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (u != null)
                FotoDeRed(urlDelSitio(u), fit: BoxFit.cover)
              else
                ColoredBox(color: pal.superficie, child: Icon(Icons.photo_camera_outlined, color: pal.gris2, size: 28)),
              Positioned(
                left: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.62), borderRadius: BorderRadius.circular(999)),
                  child: Text(etiqueta, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
