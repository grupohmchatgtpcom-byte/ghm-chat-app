import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart';
import '../ui/ficha_comun.dart';
import 'revision_gratis.dart';

// «Revisión gratis» en Mi panel (app 0.9.22, 5 nov 2026), como `chat/revision_panel.blade.php`: las cifras, a quién toca llamar,
// las revisiones, los clientes y las tiendas con su QR. Los permisos los dice el servidor en `mi-panel/revision-gratis/inicio`.

const _base = '/mi-panel/revision-gratis';

String _textoDe(ApiError e) => e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;

class RevisionPanelPantalla extends StatefulWidget {
  const RevisionPanelPantalla({super.key, required this.api});

  final Api api;

  @override
  State<RevisionPanelPantalla> createState() => _RevisionPanelPantallaState();
}

class _RevisionPanelPantallaState extends State<RevisionPanelPantalla> {
  Map<String, dynamic>? _inicio;
  String? _error;

  /// La tienda elegida; 0, todas las de quien mira.
  int _ubicacion = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('$_base/inicio'));
      if (mounted) setState(() => _inicio = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = _textoDe(e));
    }
  }

  Widget _filtro(List<Map<String, dynamic>> ubicaciones) {
    if (ubicaciones.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: DropdownButtonFormField<int>(
        key: const ValueKey('rp_tienda'),
        initialValue: _ubicacion,
        isExpanded: true,
        decoration: decoracionCheckin('Tienda'),
        items: [
          const DropdownMenuItem(value: 0, child: Text('Todas las tiendas')),
          for (final u in ubicaciones) DropdownMenuItem(value: aInt(u['id']), child: Text(txt(u, 'nombre'), overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (t) => setState(() => _ubicacion = t ?? 0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final i = _inicio;
    if (i == null) {
      return Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(title: const Text('🔧 Revisión gratis')),
        body: CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar),
      );
    }
    final ver = aBool(i['ver']);
    final gestionar = aBool(i['gestionar']);
    final ubicaciones = aListaDeMapas(i['ubicaciones']);
    // Las preguntas de cada tienda (6 nov 2026, `revision_gratis.plantilla`), como la pestaña «Preguntas» de la web.
    void abrirPreguntas() => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => PlantillaRevisionPantalla(api: widget.api, ubicaciones: ubicaciones, tienda: _ubicacion)));
    final preguntas = aBool(i['plantilla'])
        ? TextButton.icon(key: const ValueKey('rp_plantilla'), onPressed: abrirPreguntas, icon: const Icon(Icons.edit_note_rounded), label: const Text('Preguntas'))
        : null;
    final q = {if (_ubicacion != 0) 'ubicacion': '$_ubicacion'};
    final api = widget.api;
    final pestanas = <(String, Widget)>[
      if (ver) ...[
        ('Resumen', _Resumen(key: ValueKey('rp_resumen_$_ubicacion'), api: api, query: q)),
        (
          'Por contactar',
          _Lista(
            key: ValueKey('rp_contactar_$_ubicacion'),
            vacio: 'Nadie por contactar. Aquí salen los carros con el cambio vencido o a 7 días.',
            pedir: (cuantas, _) => api.get('$_base/por-contactar', query: {...q, 'desde': '$cuantas'}),
            fila: (f, quitar) => _FilaContactar(api: api, f: f, alContactar: quitar),
          ),
        ),
        (
          'Revisiones',
          _Lista(
            key: ValueKey('rp_visitas_$_ubicacion'),
            buscador: 'Buscar por carro, cliente o cédula',
            vacio: 'Sin revisiones todavía.',
            pedir: (cuantas, b) => api.get('$_base/visitas', query: {...q, 'pagina': '${cuantas ~/ 30 + 1}', if (b.isNotEmpty) 'q': b}),
            fila: (f, _) => FilaDeVisita(x: f, api: api, titulo: '${txt(f, 'carro')} · ${txt(f, 'cliente')}'),
          ),
        ),
        (
          'Clientes',
          _Lista(
            key: ValueKey('rp_clientes_$_ubicacion'),
            buscador: 'Buscar por nombre, cédula o teléfono',
            vacio: 'Sin clientes todavía.',
            pedir: (cuantas, b) => api.get('$_base/clientes', query: {...q, 'desde': '$cuantas', if (b.isNotEmpty) 'q': b}),
            fila: (f, _) => ListTile(
              key: ValueKey('rp_cliente_${aInt(f['id'])}'),
              contentPadding: EdgeInsets.zero,
              title: Text(txt(f, 'nombre'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
              subtitle: Text(
                'Cédula ${txt(f, 'cedula')} · ${aInt(f['carros'])} ${aInt(f['carros']) == 1 ? 'carro' : 'carros'} · ${txt(f, 'ultima')}',
                style: TextStyle(fontSize: 12.5, color: pal.gris),
              ),
              trailing: Icon(Icons.chevron_right_rounded, color: pal.gris),
              onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _ClientePantalla(api: api, id: aInt(f['id'])))),
            ),
          ),
        ),
      ],
      if (gestionar) ('Tiendas', _Tiendas(api: api)),
    ];
    // Quien solo cambia las preguntas no tiene pestañas: va directo a lo suyo.
    if (pestanas.isEmpty) {
      return Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(title: const Text('🔧 Revisión gratis')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: preguntas == null
                ? Text('No tienes permiso para ver Revisión gratis.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.gris))
                : FilledButton.icon(key: const ValueKey('rp_plantilla'), onPressed: abrirPreguntas, icon: const Icon(Icons.edit_note_rounded), label: const Text('Preguntas de la revisión')),
          ),
        ),
      );
    }
    return DefaultTabController(
      length: pestanas.length,
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          title: const Text('🔧 Revisión gratis'),
          actions: [if (preguntas != null) preguntas],
          bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final p in pestanas) Tab(text: p.$1)]),
        ),
        body: Column(
          children: [
            if (ver) _filtro(ubicaciones),
            Expanded(child: TabBarView(children: [for (final p in pestanas) p.$2])),
          ],
        ),
        floatingActionButton: aBool(i['hacer'])
            ? FloatingActionButton.extended(
                key: const ValueKey('rp_nueva'),
                onPressed: () => abrirRevisionGratis(context, api: api),
                backgroundColor: const Color(0xFF15803D),
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Nueva revisión'),
              )
            : null,
      ),
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra(this.titulo, this.n);

  final String titulo;
  final int n;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$n', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
          Text(titulo, style: TextStyle(fontSize: 12.5, color: pal.gris)),
        ],
      ),
    );
  }
}

class _Barras extends StatelessWidget {
  const _Barras({required this.titulo, required this.filas, required this.valor, required this.vacio});

  final String titulo;
  final List<Map<String, dynamic>> filas;
  final int Function(Map<String, dynamic>) valor;
  final String vacio;

  @override
  Widget build(BuildContext context) {
    final tope = filas.fold<int>(1, (m, f) => valor(f) > m ? valor(f) : m);
    return BloqueCheckin(
      titulo: titulo,
      child: filas.isEmpty
          ? Text(vacio, style: TextStyle(fontSize: 13, color: pal.gris))
          : Column(
              children: [
                for (final f in filas)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(txt(f, 'titulo'), style: TextStyle(fontSize: 13, color: pal.tinta))),
                            Text('${valor(f)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta)),
                          ],
                        ),
                        const SizedBox(height: 3),
                        ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 6, value: valor(f) / tope)),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Resumen extends StatefulWidget {
  const _Resumen({super.key, required this.api, required this.query});

  final Api api;
  final Map<String, String> query;

  @override
  State<_Resumen> createState() => _ResumenState();
}

class _ResumenState extends State<_Resumen> with AutomaticKeepAliveClientMixin {
  static const _periodos = {'hoy': 'Hoy', 'semana': 'Semana', 'mes': 'Mes', 'anio': 'Año'};

  String _periodo = 'mes';
  Map<String, dynamic>? _d;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('$_base/datos', query: {...widget.query, 'periodo': _periodo}));
      if (mounted) setState(() => _d = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = _textoDe(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final d = _d;
    if (d == null) return CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar);
    int total(Map<String, dynamic> f) => aInt(f['n']);
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
        children: [
          Wrap(
            spacing: 6,
            children: [
              for (final p in _periodos.entries)
                ChoiceChip(
                  key: ValueKey('rp_periodo_${p.key}'),
                  label: Text(p.value),
                  selected: _periodo == p.key,
                  onSelected: (_) {
                    setState(() => _periodo = p.key);
                    _cargar();
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2,
            children: [
              _Cifra('Visitas', aInt(d['visitas'])),
              _Cifra('Cambios de aceite', aInt(d['cambios'])),
              _Cifra('Carros nuevos', aInt(d['carros_nuevos'])),
              _Cifra('Por contactar', aInt(d['por_contactar'])),
              _Cifra('Entradas al portal', aInt(d['entradas'])),
              _Cifra('Escaneos del QR', aInt(d['escaneos'])),
            ],
          ),
          const SizedBox(height: 10),
          _Barras(titulo: 'Lo que más se encuentra', filas: aListaDeMapas(d['puntos']), valor: (f) => aInt(f['atencion']) + aInt(f['cambiar']), vacio: 'Nada en este período.'),
          _Barras(titulo: 'Por tienda', filas: aListaDeMapas(d['tiendas']), valor: total, vacio: 'Sin visitas en este período.'),
          _Barras(titulo: 'Aceites usados', filas: aListaDeMapas(d['aceites']), valor: total, vacio: 'Sin cambios en este período.'),
        ],
      ),
    );
  }
}

/// Una lista que pagina por cuántas filas ya tiene (`por-contactar`, `clientes`) o por página (`visitas`, 30 por vez).
class _Lista extends StatefulWidget {
  const _Lista({super.key, required this.pedir, required this.fila, required this.vacio, this.buscador = ''});

  final Future<Map<String, dynamic>> Function(int cuantas, String buscar) pedir;

  /// La fila, y cómo quitarla de la lista.
  final Widget Function(Map<String, dynamic> f, VoidCallback quitar) fila;
  final String vacio;

  /// La pista del buscador. Vacía: no lleva.
  final String buscador;

  @override
  State<_Lista> createState() => _ListaState();
}

class _ListaState extends State<_Lista> with AutomaticKeepAliveClientMixin {
  final _filas = <Map<String, dynamic>>[];
  final _buscar = TextEditingController();
  Timer? _espera;
  bool _mas = false;
  bool _cargando = true;
  String? _error;
  int _pedido = 0;

  @override
  bool get wantKeepAlive => true;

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
    final mio = ++_pedido;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.pedir(mas ? _filas.length : 0, _buscar.text.trim()));
      if (!mounted || mio != _pedido) return;
      setState(() {
        if (!mas) _filas.clear();
        _filas.addAll(aListaDeMapas(r['filas']));
        _mas = aBool(r['mas']);
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted || mio != _pedido) return;
      setState(() {
        _error = _textoDe(e);
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
        children: [
          if (widget.buscador.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                controller: _buscar,
                textInputAction: TextInputAction.search,
                onChanged: (_) {
                  _espera?.cancel();
                  _espera = Timer(const Duration(milliseconds: 350), _cargar);
                },
                decoration: decoracionCheckin(widget.buscador, icono: Icons.search_rounded),
              ),
            ),
          if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: TextStyle(fontSize: 13.5, color: pal.gris))),
          if (_filas.isEmpty && !_cargando && _error == null) Padding(padding: const EdgeInsets.all(24), child: Text(widget.vacio, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris))),
          for (final f in _filas) widget.fila(f, () => setState(() => _filas.remove(f))),
          if (_cargando) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          if (_mas && !_cargando) OutlinedButton(key: const ValueKey('rp_mas'), onPressed: () => _cargar(mas: true), child: const Text('Ver más')),
        ],
      ),
    );
  }
}

class _FilaContactar extends StatelessWidget {
  const _FilaContactar({required this.api, required this.f, required this.alContactar});

  final Api api;
  final Map<String, dynamic> f;
  final VoidCallback alContactar;

  Future<void> _marcar(BuildContext context) async {
    final nota = TextEditingController();
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Ya lo contactaste?'),
        content: TextField(controller: nota, maxLength: 200, decoration: const InputDecoration(hintText: 'Nota (opcional)')),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Todavía no')),
          FilledButton(key: const ValueKey('rp_contactado_si'), onPressed: () => Navigator.of(d).pop(true), child: const Text('Sí')),
        ],
      ),
    );
    final texto = nota.text.trim();
    nota.dispose();
    if (si != true || !context.mounted) return;
    try {
      exigirExito(await api.post('$_base/contactar/${aInt(f['id'])}', {'nota': texto}));
      alContactar();
    } on ApiError catch (e) {
      if (context.mounted) avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = aMapa(f['proximo']);
    final telefono = txt(f, 'telefono');
    final whatsapp = txt(f, 'whatsapp');
    return BloqueCheckin(
      titulo: '${txt(f, 'carro')} ${aInt(f['anio']) == 0 ? '' : aInt(f['anio'])}'.trim(),
      lado: Text(txt(p, 'texto'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: colorDeProximo(txt(p, 'estado')))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(txt(f, 'cliente'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
          Text('${txt(f, 'tienda')} · último cambio ${txt(f, 'ultimo')}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (whatsapp.isNotEmpty) OutlinedButton(onPressed: () => abrirEnlace(context, 'https://wa.me/$whatsapp'), child: const Text('WhatsApp')),
              if (telefono.isNotEmpty) OutlinedButton(onPressed: () => abrirEnlace(context, 'tel:$telefono'), child: const Text('Llamar')),
              FilledButton(key: ValueKey('rp_contactar_${aInt(f['id'])}'), onPressed: () => _marcar(context), child: const Text('Ya lo contacté')),
            ],
          ),
        ],
      ),
    );
  }
}

class _ClientePantalla extends StatefulWidget {
  const _ClientePantalla({required this.api, required this.id});

  final Api api;
  final int id;

  @override
  State<_ClientePantalla> createState() => _ClientePantallaState();
}

class _ClientePantallaState extends State<_ClientePantalla> {
  Map<String, dynamic>? _c;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('$_base/clientes/${widget.id}'));
      if (mounted) setState(() => _c = aMapa(r['cliente']));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = _textoDe(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final compra = c == null ? const <String, dynamic>{} : aMapa(c['compra']);
    // Su historial en tus tiendas (6 nov 2026, `Compras::historialDe`); de un servidor de antes, solo la última compra.
    final compras = c == null ? const <String, dynamic>{} : aMapa(c['compras']);
    final telefono = c == null ? '' : txt(c, 'telefono');
    final whatsapp = c == null ? '' : txt(c, 'whatsapp');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(c == null ? 'Cliente' : txt(c, 'nombre'))),
      body: c == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                BloqueCheckin(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Cédula ${txt(c, 'cedula')}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                      if (telefono.isNotEmpty) Text(telefono, style: TextStyle(fontSize: 13, color: pal.gris)),
                      if (telefono.isNotEmpty) const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        children: [
                          if (whatsapp.isNotEmpty) OutlinedButton(onPressed: () => abrirEnlace(context, 'https://wa.me/$whatsapp'), child: const Text('WhatsApp')),
                          if (telefono.isNotEmpty) OutlinedButton(onPressed: () => abrirEnlace(context, 'tel:$telefono'), child: const Text('Llamar')),
                        ],
                      ),
                    ],
                  ),
                ),
                if (aInt(compras['total']) > 0)
                  BloqueCheckin(titulo: 'Compras · ${aInt(compras['total'])}', child: ComprasDelCliente(compras: compras, tope: 3))
                else if (compra.isNotEmpty)
                  BloqueCheckin(
                    titulo: 'Lo último que compró · ${txt(compra, 'fecha')}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final l in aListaDeMapas(compra['lineas'])) Text('${txt(l, 'cantidad')} · ${txt(l, 'nombre')}', style: TextStyle(fontSize: 13, color: pal.tinta)),
                        if (aInt(compra['mas']) > 0) Text('y ${aInt(compra['mas'])} más', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      ],
                    ),
                  ),
                for (final v in aListaDeMapas(c['vehiculos']))
                  BloqueCheckin(
                    titulo: '${txt(v, 'titulo')} ${aInt(v['anio'])}',
                    lado: Text(txt(aMapa(v['estado']), 'texto'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: colorDeEstado(txt(aMapa(v['estado']), 'estado')))),
                    child: Column(children: [for (final x in aListaDeMapas(v['historial'])) FilaDeVisita(x: x, api: widget.api)]),
                  ),
              ],
            ),
    );
  }
}

class _Tiendas extends StatefulWidget {
  const _Tiendas({required this.api});

  final Api api;

  @override
  State<_Tiendas> createState() => _TiendasState();
}

class _TiendasState extends State<_Tiendas> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>>? _tiendas;
  String? _error;
  int _ocupada = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('$_base/tiendas'));
      if (mounted) setState(() => _tiendas = aListaDeMapas(r['tiendas']));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = _textoDe(e));
    }
  }

  Future<void> _guardar(int id, Map<String, String> campos) async {
    setState(() => _ocupada = id);
    try {
      final r = exigirExito(await widget.api.post('$_base/tiendas/$id', campos));
      if (!mounted) return;
      setState(() {
        _tiendas = aListaDeMapas(r['tiendas']);
        _ocupada = 0;
      });
      if (txt(r, 'aviso').isNotEmpty) avisoCorto(context, txt(r, 'aviso'), mal: true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _ocupada = 0);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Future<void> _telefono(int id, String actual) async {
    final c = TextEditingController(text: actual);
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Teléfono de la tienda'),
        content: TextField(controller: c, keyboardType: TextInputType.phone, maxLength: 30, decoration: const InputDecoration(hintText: 'El que ve el cliente en el portal')),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Guardar')),
        ],
      ),
    );
    final texto = c.text.trim();
    c.dispose();
    if (si == true && mounted) await _guardar(id, {'telefono': texto});
  }

  Widget _tienda(Map<String, dynamic> t) {
    final id = aInt(t['id']);
    final p = aMapa(t['portal']);
    final ocupada = _ocupada == id;
    if (p.isEmpty) {
      return BloqueCheckin(
        titulo: txt(t, 'nombre'),
        child: FilledButton(key: ValueKey('rp_crear_$id'), onPressed: ocupada ? null : () => _guardar(id, const {}), child: Text(ocupada ? 'Creando…' : 'Crear portal y QR')),
      );
    }
    final qr = txt(p, 'qr');
    return BloqueCheckin(
      titulo: txt(t, 'nombre'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: ValueKey('rp_activo_$id'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Portal abierto'),
            value: aBool(p['activo']),
            onChanged: ocupada ? null : (v) => _guardar(id, {'activo': v ? '1' : '0'}),
          ),
          Text('${aInt(p['escaneos'])} escaneos · ${aInt(p['entradas'])} entradas', style: TextStyle(fontSize: 12.5, color: pal.gris)),
          if (qr.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Center(child: FotoDeRed(urlDelSitio(qr), alto: 150, ancho: 150, fit: BoxFit.contain))),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton(onPressed: ocupada ? null : () => _telefono(id, txt(p, 'telefono')), child: Text(txt(p, 'telefono').isEmpty ? 'Poner teléfono' : txt(p, 'telefono'))),
              OutlinedButton(onPressed: () => abrirEnlace(context, txt(p, 'url')), child: const Text('Abrir portal')),
              OutlinedButton(onPressed: () => abrirEnlace(context, urlDelSitio('/chat/mi-panel/revision-gratis/tiendas/$id/cartel')), child: const Text('Cartel')),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l = _tiendas;
    if (l == null) return CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar);
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 90), children: [for (final t in l) _tienda(t)]),
    );
  }
}
