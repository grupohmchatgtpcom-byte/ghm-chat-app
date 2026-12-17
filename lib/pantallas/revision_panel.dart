import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart';
import '../ui/ficha_comun.dart';
import '../ui/ficha_sugerencia.dart';
import 'revision_gratis.dart';

// «Revisión gratis» en Mi panel (app 0.9.22, 5 nov 2026), como `chat/revision_panel.blade.php`: las cifras, a quién toca llamar,
// las sugerencias de los clientes (0.9.36), las revisiones, los clientes y las tiendas con su QR. Los permisos los dice el
// servidor en `mi-panel/revision-gratis/inicio`.

const _base = '/mi-panel/revision-gratis';

/// La pestaña de las sugerencias, la del `?tab=sugerencias` de la web: con ella abre el panel desde la ficha del chat.
const pestanaSugerencias = 'sugerencias';

String _textoDe(ApiError e) => e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;

/// «Ver en el panel» de la ficha de una sugerencia: el panel, ya en «Sugerencias». Si quien mira no ve el panel (la ficha le
/// llegó por su grupo), el panel lo dice.
Future<void> abrirSugerenciasDelPanel(BuildContext context, Api api) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => RevisionPanelPantalla(api: api, pestana: pestanaSugerencias)));

class RevisionPanelPantalla extends StatefulWidget {
  const RevisionPanelPantalla({super.key, required this.api, this.pestana = ''});

  final Api api;

  /// La pestaña con que abre ([pestanaSugerencias]); vacía, la primera.
  final String pestana;

  @override
  State<RevisionPanelPantalla> createState() => _RevisionPanelPantallaState();
}

class _RevisionPanelPantallaState extends State<RevisionPanelPantalla> {
  Map<String, dynamic>? _inicio;
  String? _error;

  /// El servidor dijo 403: quien mira no ve el panel.
  bool _sinAcceso = false;

  /// La tienda elegida; 0, todas las de quien mira.
  int _ubicacion = 0;

  /// Las sugerencias sin leer, para el número de su pestaña: las de su lista en cuanto se pide (y al marcar una), y hasta
  /// entonces las del resumen (`sugerencias_nuevas`), como la web.
  int? _nuevas;
  int? _nuevasDelResumen;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('$_base/inicio'));
      if (!mounted) return;
      setState(() => _inicio = r);
      // Desde la ficha, a quien ve el panel pero no lo de los clientes (solo las tiendas): se le dice, no se le deja en otra.
      if (widget.pestana == pestanaSugerencias && !aBool(r['ver'])) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) avisoCorto(context, 'No tienes acceso a las sugerencias de los clientes.');
        });
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.status == 403 && !e.sinRed) {
          _sinAcceso = true;
        } else {
          _error = _textoDe(e);
        }
      });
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
        onChanged: (t) => setState(() {
          _ubicacion = t ?? 0;
          // Otra tienda, otro número: lo dicen otra vez el resumen y la lista.
          _nuevas = null;
          _nuevasDelResumen = null;
        }),
      ),
    );
  }

  /// La pestaña, y en «Sugerencias» las sin leer.
  Widget _pestana(String clave, String nombre) {
    final n = clave == pestanaSugerencias ? (_nuevas ?? _nuevasDelResumen ?? 0) : 0;
    if (n <= 0) return Tab(key: ValueKey('rp_tab_$clave'), text: nombre);
    return Tab(
      key: ValueKey('rp_tab_$clave'),
      child: Row(mainAxisSize: MainAxisSize.min, children: [Text(nombre), const SizedBox(width: 6), _NumeroDePestana(n)]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final i = _inicio;
    if (_sinAcceso) {
      return Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          title: const Text('🔧 Revisión gratis'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Center(child: BotonObservacionCheckin(api: widget.api)),
            ),
          ],
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline_rounded, size: 34, color: pal.gris),
                const SizedBox(height: 12),
                Text('No tienes acceso al panel', key: const ValueKey('rp_sin_acceso'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 4),
                Text('Pídele a quien administra los roles el permiso de Revisión gratis.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.35, color: pal.gris)),
              ],
            ),
          ),
        ),
      );
    }
    if (i == null) {
      return Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          title: const Text('🔧 Revisión gratis'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Center(child: BotonObservacionCheckin(api: widget.api)),
            ),
          ],
        ),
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
    // Clave, nombre y vista. «Sugerencias» va después de «Por contactar», como en la web.
    final pestanas = <(String, String, Widget)>[
      if (ver) ...[
        (
          'resumen',
          'Resumen',
          _Resumen(
            key: ValueKey('rp_resumen_$_ubicacion'),
            api: api,
            query: q,
            alDatos: (d) {
              if (d.containsKey('sugerencias_nuevas')) setState(() => _nuevasDelResumen = aInt(d['sugerencias_nuevas']));
            },
          ),
        ),
        (
          'contactar',
          'Por contactar',
          _Lista(
            key: ValueKey('rp_contactar_$_ubicacion'),
            vacio: 'Nadie por contactar. Aquí salen los carros con el cambio vencido o a 7 días.',
            pedir: (cuantas, _) => api.get('$_base/por-contactar', query: {...q, 'desde': '$cuantas'}),
            fila: (f, quitar) => _FilaContactar(api: api, f: f, alContactar: quitar),
          ),
        ),
        (
          pestanaSugerencias,
          'Sugerencias',
          _Sugerencias(key: ValueKey('rp_sugerencias_$_ubicacion'), api: api, query: q, alNuevas: (n) => setState(() => _nuevas = n)),
        ),
        (
          'revisiones',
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
          'clientes',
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
      if (gestionar) ('tiendas', 'Tiendas', _Tiendas(api: api)),
    ];
    // Quien solo cambia las preguntas no tiene pestañas: va directo a lo suyo.
    if (pestanas.isEmpty) {
      return Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          title: const Text('🔧 Revisión gratis'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Center(child: BotonObservacionCheckin(api: widget.api)),
            ),
          ],
        ),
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
    final pedida = pestanas.indexWhere((p) => p.$1 == widget.pestana);
    return DefaultTabController(
      length: pestanas.length,
      initialIndex: pedida < 0 ? 0 : pedida,
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          title: const Text('🔧 Revisión gratis'),
          actions: [
            Padding(
              padding: EdgeInsets.only(right: preguntas != null ? 4 : 10),
              child: Center(child: BotonObservacionCheckin(api: api, soloIcono: preguntas != null)),
            ),
            if (preguntas != null) preguntas,
          ],
          bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final p in pestanas) _pestana(p.$1, p.$2)]),
        ),
        body: Column(
          children: [
            if (ver) _filtro(ubicaciones),
            Expanded(child: TabBarView(children: [for (final p in pestanas) p.$3])),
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
  const _Resumen({super.key, required this.api, required this.query, this.alDatos});

  final Api api;
  final Map<String, String> query;

  /// Lo que llegó: trae `sugerencias_nuevas`, el número de la pestaña de las sugerencias.
  final ValueChanged<Map<String, dynamic>>? alDatos;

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
      if (!mounted) return;
      setState(() => _d = r);
      widget.alDatos?.call(r);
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

// ── Las sugerencias de los clientes ──

/// Lo de «nueva», en ámbar: la pastilla de la fila (#fef3c7 y #92400e, 6:1) y el número de la pestaña (blanco sobre #b45309, 5:1).
const _ambarFondo = Color(0xFFFEF3C7);
const _ambarLetra = Color(0xFF92400E);
const _ambarNumero = Color(0xFFB45309);

/// Las sin leer, en su pestaña.
class _NumeroDePestana extends StatelessWidget {
  const _NumeroDePestana(this.n);

  final int n;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: n == 1 ? '1 nueva' : '$n nuevas',
      child: ExcludeSemantics(
        child: Container(
          key: const ValueKey('rp_sug_nuevas'),
          constraints: const BoxConstraints(minWidth: 20),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: _ambarNumero, borderRadius: BorderRadius.circular(10)),
          child: Text(
            n > 99 ? '99+' : '$n',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, height: 1.3, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ),
      ),
    );
  }
}

/// «Sugerencias» (10 nov 2026 en la web, `vistaSugerencias`; app 0.9.36): lo que escriben los clientes en el buzón de su ficha,
/// en el portal de la tienda, de 25 en 25 y primero las sin leer. «Marcar como leída» cambia esa fila por la que devuelve el
/// servidor, sin volver a pedir la lista.
class _Sugerencias extends StatefulWidget {
  const _Sugerencias({super.key, required this.api, required this.query, required this.alNuevas});

  final Api api;
  final Map<String, String> query;

  /// Cuántas quedan sin leer: el número de la pestaña.
  final ValueChanged<int> alNuevas;

  @override
  State<_Sugerencias> createState() => _SugerenciasState();
}

class _SugerenciasState extends State<_Sugerencias> with AutomaticKeepAliveClientMixin {
  final _filas = <Map<String, dynamic>>[];
  final _marcando = <int>{};
  bool _cargando = true;
  bool _cargandoMas = false;
  bool _mas = false;
  ApiError? _fallo;
  int _nuevas = 0;
  int _pedido = 0;

  /// Desde dónde pide «Ver más». Son las que ya hay, menos las que se marcaron aquí: el servidor ya las pone con las leídas,
  /// y pedir desde todas se saltaría las que subieron. Lo que llega repetido no se agrega.
  int _siguiente = 0;

  /// Con una tienda elegida, el `nuevas` de «Marcar leída» es el de TODAS (`Buzon::nuevas` sin tienda): aquí se descuenta.
  bool get _filtrada => widget.query.containsKey('ubicacion');

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final mio = ++_pedido;
    setState(() {
      _cargando = true;
      _fallo = null;
    });
    try {
      final r = exigirExito(await widget.api.get('$_base/sugerencias', query: {...widget.query, 'desde': '0'}));
      if (!mounted || mio != _pedido) return;
      final filas = aListaDeMapas(r['filas']);
      setState(() {
        _filas
          ..clear()
          ..addAll(filas);
        _siguiente = filas.length;
        _mas = aBool(r['mas']);
        _nuevas = aInt(r['nuevas']);
        _cargando = false;
      });
      widget.alNuevas(_nuevas);
    } on ApiError catch (e) {
      if (!mounted || mio != _pedido) return;
      setState(() {
        _fallo = e;
        _cargando = false;
      });
      // Con la lista a la vista (al tirar hacia abajo), se queda y se avisa.
      if (_filas.isNotEmpty) avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Future<void> _verMas() async {
    if (_cargandoMas) return;
    final mio = _pedido;
    final desde = _siguiente;
    setState(() => _cargandoMas = true);
    try {
      final r = exigirExito(await widget.api.get('$_base/sugerencias', query: {...widget.query, 'desde': '$desde'}));
      if (!mounted || mio != _pedido) return;
      final llegaron = aListaDeMapas(r['filas']);
      final ya = {for (final f in _filas) aInt(f['id'])};
      setState(() {
        _filas.addAll(llegaron.where((f) => !ya.contains(aInt(f['id']))));
        _siguiente = desde + llegaron.length;
        _mas = aBool(r['mas']);
        _cargandoMas = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _cargandoMas = false);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Future<void> _marcar(Map<String, dynamic> f) async {
    final id = aInt(f['id']);
    if (_marcando.contains(id)) return;
    setState(() => _marcando.add(id));
    try {
      final r = exigirExito(await widget.api.post('$_base/sugerencias/$id/leida'));
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() {
        _marcando.remove(id);
        final i = _filas.indexWhere((x) => aInt(x['id']) == id);
        if (i < 0) return;
        final eraNueva = !aBool(_filas[i]['leida']);
        _filas[i] = r['fila'] is Map ? aMapa(r['fila']) : {..._filas[i], 'leida': true};
        if (!eraNueva) return;
        if (_siguiente > 0) _siguiente--;
        _nuevas = r.containsKey('nuevas') && !_filtrada ? aInt(r['nuevas']) : (_nuevas > 0 ? _nuevas - 1 : 0);
      });
      widget.alNuevas(_nuevas);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _marcando.remove(id));
      avisoCorto(context, e.sinRed ? 'Sin conexión: no se marcó. Inténtalo de nuevo.' : e.mensaje, mal: true);
    }
  }

  Widget _falloDe(ApiError e) {
    if (e.status == 403 && !e.sinRed) {
      return vacioCheckin('No tienes acceso a las sugerencias', 'Pídele a quien administra los roles el permiso de Revisión gratis.');
    }
    if (e.sinRed) return vacioCheckin('Sin conexión', 'Las sugerencias no llegaron. Revisa la señal e inténtalo de nuevo.', reintentar: _cargar);
    return vacioCheckin('No se pudieron cargar las sugerencias', e.mensaje, reintentar: _cargar);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final fallo = _fallo;
    final hijos = <Widget>[
      if (_cargando && _filas.isEmpty)
        for (var k = 0; k < 2; k++) _HuesoSugerencia()
      else if (fallo != null && _filas.isEmpty)
        _falloDe(fallo)
      else if (_filas.isEmpty)
        vacioCheckin('Todavía no hay sugerencias', 'Aquí salen las que escriban los clientes en el buzón de su ficha, en el portal de la tienda.')
      else ...[
        for (final f in _filas)
          _FilaSugerencia(key: ValueKey('rp_sug_${aInt(f['id'])}'), f: f, marcando: _marcando.contains(aInt(f['id'])), alMarcar: () => _marcar(f)),
        if (_mas)
          OutlinedButton(
            key: const ValueKey('rp_sug_mas'),
            onPressed: _cargandoMas ? null : _verMas,
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(_cargandoMas ? 'Cargando…' : 'Ver más'),
          ),
      ],
    ];
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        key: const ValueKey('rp_sug_lista'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
        children: hijos,
      ),
    );
  }
}

/// Una sugerencia: quién y si es nueva, de qué tienda y cuándo, lo que escribió, su cédula y sus carros, y cómo responderle. La
/// leída se apaga: su recuadro pasa al gris, pierde «Nueva» y dice quién la leyó.
class _FilaSugerencia extends StatelessWidget {
  const _FilaSugerencia({super.key, required this.f, required this.marcando, required this.alMarcar});

  final Map<String, dynamic> f;
  final bool marcando;
  final VoidCallback alMarcar;

  @override
  Widget build(BuildContext context) {
    final id = aInt(f['id']);
    final leida = aBool(f['leida']);
    final cliente = txt(f, 'cliente').isEmpty ? 'Cliente' : txt(f, 'cliente');
    final donde = [txt(f, 'tienda'), cuandoDeSugerencia(f)].where((x) => x.isNotEmpty).join(' · ');
    final datos = datosDeSugerencia(f);
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final gris = TextStyle(fontSize: 12.5, height: 1.35, color: pal.gris);
    return BloqueCheckin(
      child: AnimatedSize(
        duration: quieto ? Duration.zero : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(cliente, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.25, color: pal.tinta))),
                if (!leida)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 1),
                    child: Pastilla('Nueva', key: ValueKey('rp_sug_nueva_$id'), fondo: _ambarFondo, letra: _ambarLetra, grande: true),
                  ),
              ],
            ),
            if (donde.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(donde, style: gris)),
            TextoDeSugerencia(texto: txt(f, 'texto'), lineas: 5, leida: leida, clave: 'rp_sug_$id'),
            if (datos.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(datos, style: gris)),
            if (leida)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Icon(Icons.done_all_rounded, size: 16, color: pal.gris),
                    const SizedBox(width: 6),
                    Expanded(child: Text(txt(f, 'leida_txt').isEmpty ? 'Leída' : txt(f, 'leida_txt'), style: gris.copyWith(fontWeight: FontWeight.w600))),
                  ],
                ),
              ),
            AccionesDeSugerencia(s: f, clave: 'rp_sug_$id', alto: 48, radio: 12, quieta: leida),
            if (!leida)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton.icon(
                  key: ValueKey('rp_sug_leida_$id'),
                  onPressed: marcando ? null : alMarcar,
                  style: FilledButton.styleFrom(
                    backgroundColor: pal.claro(const Color(0xFFF1F5F9)),
                    foregroundColor: pal.tinta,
                    disabledBackgroundColor: pal.claro(const Color(0xFFF1F5F9)),
                    disabledForegroundColor: pal.gris,
                    side: BorderSide(color: pal.borde),
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: marcando
                      ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: pal.gris))
                      : const Icon(Icons.done_rounded, size: 18),
                  label: Text(
                    marcando ? 'Marcando…' : 'Marcar como leída',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    semanticsLabel: marcando ? 'Marcando como leída' : 'Marcar como leída la sugerencia de $cliente',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Mientras llegan: la forma de una sugerencia, quieta (sin ruedas girando en medio de la lista).
class _HuesoSugerencia extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final hueso = pal.claro(const Color(0xFFE2E8F0));
    Widget barra(double ancho, double alto, {double radio = 6}) => FractionallySizedBox(
          widthFactor: ancho,
          alignment: Alignment.centerLeft,
          child: Container(height: alto, decoration: BoxDecoration(color: hueso, borderRadius: BorderRadius.circular(radio))),
        );
    return Semantics(
      label: 'Cargando las sugerencias',
      child: BloqueCheckin(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            barra(0.5, 16),
            const SizedBox(height: 8),
            barra(0.68, 11),
            const SizedBox(height: 14),
            barra(1, 72, radio: 10),
            const SizedBox(height: 14),
            Row(children: [Expanded(child: barra(1, 44, radio: 12)), const SizedBox(width: 8), Expanded(child: barra(1, 44, radio: 12))]),
          ],
        ),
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
