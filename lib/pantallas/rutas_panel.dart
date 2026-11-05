import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import 'armar_ruta.dart';
import 'llamada_ruta.dart';
import 'mi_ruta.dart';

const _verde = Color(0xFF15803D);

/// «Ruta de entrega» por chofer (`App\Entregas\Panel`), como `chat/partials/pf_ruta_js.blade.php`: quien ve todo, a los
/// choferes; cada chofer, sus rutas y sus entregas. Va dentro de la lista del paso.
class PanelDeRutas extends StatefulWidget {
  const PanelDeRutas({super.key, required this.api});

  final Api api;

  @override
  State<PanelDeRutas> createState() => _PanelDeRutasState();
}

class _PanelDeRutasState extends State<PanelDeRutas> {
  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/rutas/panel'));
      if (!mounted) return;
      setState(() {
        _d = r;
        _error = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  Future<void> _abrirChofer(Map<String, dynamic> c) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => RutasDeChoferPantalla(api: widget.api, choferId: aInt(c['id']), nombre: txt(c, 'nombre')),
    ));
    if (mounted) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) return CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar);
    if (!aBool(d['todos'])) {
      return ListaDeRutas(
        api: widget.api,
        rutas: aListaDeMapas(d['rutas']),
        propias: true,
        vacio: const ('Aún no tienes rutas', 'Cuando coordinación te cierre una, te llega como una llamada y sale aquí.'),
        alVolver: _cargar,
      );
    }
    final choferes = aListaDeMapas(d['choferes']);
    if (choferes.isEmpty) return const _Vacio(titulo: 'Sin choferes', texto: 'Aquí salen quienes tengan el rol de chofer o una ruta activa.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final c in choferes) _Chofer(chofer: c, alTocar: () => _abrirChofer(c))],
    );
  }
}

/// Las rutas de un chofer, para quien ve a todos.
class RutasDeChoferPantalla extends StatefulWidget {
  const RutasDeChoferPantalla({super.key, required this.api, required this.choferId, required this.nombre});

  final Api api;
  final int choferId;
  final String nombre;

  @override
  State<RutasDeChoferPantalla> createState() => _RutasDeChoferPantallaState();
}

class _RutasDeChoferPantallaState extends State<RutasDeChoferPantalla> {
  List<Map<String, dynamic>>? _rutas;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/rutas/panel', query: {'chofer': '${widget.choferId}'}));
      if (!mounted) return;
      setState(() {
        _rutas = aListaDeMapas(r['rutas']);
        _error = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rutas = _rutas;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(widget.nombre), backgroundColor: pal.pantalla(pal.superficie)),
      body: rutas == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 30),
                children: [
                  ListaDeRutas(
                    api: widget.api,
                    rutas: rutas,
                    propias: false,
                    vacio: const ('Sin rutas', 'No tiene rutas activas ni terminadas en estos días.'),
                    alVolver: _cargar,
                  ),
                ],
              ),
            ),
    );
  }
}

/// Las rutas de alguien: lo activo y lo terminado. [propias]: la que está sin atender abre la llamada.
class ListaDeRutas extends StatelessWidget {
  const ListaDeRutas({super.key, required this.api, required this.rutas, required this.propias, required this.vacio, required this.alVolver});

  final Api api;
  final List<Map<String, dynamic>> rutas;
  final bool propias;
  final (String, String) vacio;
  final VoidCallback alVolver;

  Future<void> _abrir(BuildContext context, Map<String, dynamic> r) async {
    final id = aInt(r['id']);
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => propias && txt(r, 'estado') == 'cerrada' ? LlamadaRutaPantalla(api: api, rutaId: id) : MiRutaPantalla(api: api, rutaId: id),
    ));
    alVolver();
  }

  @override
  Widget build(BuildContext context) {
    if (rutas.isEmpty) return _Vacio(titulo: vacio.$1, texto: vacio.$2);
    final activas = rutas.where((r) => txt(r, 'estado') != 'terminada').toList();
    final hechas = rutas.where((r) => txt(r, 'estado') == 'terminada').toList();
    Widget grupo(String titulo) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
          child: Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (activas.isNotEmpty) grupo('Activas'),
        for (final r in activas) _Fila(ruta: r, alTocar: () => _abrir(context, r)),
        if (hechas.isNotEmpty) grupo('Terminadas'),
        for (final r in hechas) _Fila(ruta: r, alTocar: () => _abrir(context, r)),
      ],
    );
  }
}

/// «2 de 5 entregas · 1 sin entregar».
String cuentaDeRuta(Map<String, dynamic> r) {
  final paradas = aInt(r['paradas']);
  final entregas = paradas == 1 ? 'entrega' : 'entregas';
  final devueltas = aInt(r['devueltas']);
  return [
    aInt(r['hechas']) > 0 ? '${aInt(r['entregadas'])} de $paradas $entregas' : '$paradas $entregas',
    if (aInt(r['no_entregadas']) > 0) '${aInt(r['no_entregadas'])} sin entregar',
    if (devueltas > 0) '$devueltas ${devueltas == 1 ? 'devuelta' : 'devueltas'}',
  ].join(' · ');
}

class _Fila extends StatelessWidget {
  const _Fila({required this.ruta, required this.alTocar});

  final Map<String, dynamic> ruta;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final hecha = txt(ruta, 'estado') == 'terminada';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('rp_ruta_${aInt(ruta['id'])}'),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(txt(ruta, hecha ? 'fecha' : 'nombre'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                      Text(cuentaDeRuta(ruta), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.gris)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: pal.gris),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chofer extends StatelessWidget {
  const _Chofer({required this.chofer, required this.alTocar});

  final Map<String, dynamic> chofer;
  final VoidCallback alTocar;

  Widget _pastilla(Map<String, dynamic> r) {
    final (fondo, letra) = switch (txt(r, 'estado')) {
      'cerrada' => (const Color(0xFFFEF3C7), const Color(0xFF92400E)),
      'aceptada' => (const Color(0xFFDBEAFE), const Color(0xFF1D4ED8)),
      'en_curso' => (const Color(0xFFDCFCE7), const Color(0xFF166534)),
      _ => (const Color(0xFFF1F5F9), const Color(0xFF475569)),
    };
    final cuanto = txt(r, 'estado') == 'en_curso' ? '${aInt(r['hechas'])}/${aInt(r['paradas'])}' : '${aInt(r['paradas'])}';
    return Pastilla('${txt(r, 'nombre')} · $cuanto', fondo: pal.claro(fondo), letra: pal.oscuro(letra));
  }

  @override
  Widget build(BuildContext context) {
    final v = aMapa(chofer['vehiculo']);
    final vehiculo = [txt(v, 'nombre'), txt(v, 'placa')].where((x) => x.isNotEmpty).join(' · ');
    final rutas = aListaDeMapas(chofer['rutas']);
    final hoy = aInt(chofer['hoy']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('rp_chofer_${aInt(chofer['id'])}'),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                FotoPersona(foto: txt(chofer, 'foto'), nombre: txt(chofer, 'nombre')),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(txt(chofer, 'nombre'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                      Text(vehiculo.isEmpty ? 'Sin vehículo asignado' : vehiculo, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: rutas.isEmpty
                              ? [Pastilla('Sin ruta activa', fondo: pal.claro(const Color(0xFFF1F5F9)), letra: pal.oscuro(const Color(0xFF475569)))]
                              : [for (final r in rutas) _pastilla(r)],
                        ),
                      ),
                    ],
                  ),
                ),
                if (hoy > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, right: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$hoy', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.1, color: pal.oscuro(_verde))),
                        Text('hoy', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris)),
                      ],
                    ),
                  ),
              ],
            ),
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
      padding: const EdgeInsets.all(28),
      child: Column(
        children: [
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
          const SizedBox(height: 4),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.gris)),
        ],
      ),
    );
  }
}
