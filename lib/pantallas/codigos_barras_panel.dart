import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/escaner.dart';
import '../ui/ficha_comun.dart';
import 'codigos_barras.dart';
import 'visor_imagenes.dart';

// «Códigos de barras» en Mi panel (app 0.9.33, 10 nov 2026), como `chat/codigos_barras_panel.blade.php`: cuánto va (con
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
        child: Text('Van ${_filas.length} de $_total', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris)),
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
          Row(children: [
            cifra(formatoEntero(aInt(r['listos'])), 'listos', const Color(0xFF16A34A)),
            cifra(formatoEntero(aInt(r['faltan_fotos'])), 'sin sus fotos', const Color(0xFFD97706)),
            cifra(formatoEntero(aInt(r['sin'])), 'sin código', const Color(0xFFDC2626)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            cifra(formatoEntero(aInt(r['de_fabrica'])), 'de fábrica', pal.tinta),
            cifra(formatoEntero(aInt(r['generados'])), 'generados aquí', pal.tinta),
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
        onTap: () => Navigator.of(context).push<String>(
          MaterialPageRoute(builder: (_) => FichaCodigoPantalla(api: api, id: aInt(f['id']), nombre: txt(f, 'nombre'))),
        ),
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
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Flexible(
                              child: Text(txt(f, 'codigo'), maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFamily: 'monospace', letterSpacing: 0.6)),
                            ),
                            const SizedBox(width: 6),
                            Pastilla(aBool(f['interno']) ? 'Generado' : 'De fábrica', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF334155)),
                            const SizedBox(width: 4),
                            Pastilla(s.texto, fondo: s.fondo, letra: s.letra),
                          ],
                        ),
                      ],
                    ),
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
