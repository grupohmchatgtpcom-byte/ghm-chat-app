import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/avisos_push.dart';
import '../api/bandeja_avisos.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/rutas_comun.dart';
import 'armar_ruta.dart';
import 'cambiar_chofer.dart';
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
  StreamSubscription<RutaRetirada>? _retiradas;

  @override
  void initState() {
    super.initState();
    // A quien la llevaba le pasaron una ruta a otro chofer (`ruta_retirada`): sus rutas se ponen al día.
    _retiradas = AvisosPush.instancia.rutasRetiradas.listen((_) {
      if (mounted) _cargar();
    });
    _cargar();
  }

  @override
  void dispose() {
    _retiradas?.cancel();
    super.dispose();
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

/// Las rutas de un chofer, para quien arma las rutas: el panel solo le enseña los choferes a quien las arma
/// (`Panel::veATodos`), así que aquí siempre se le puede ofrecer «Cambiar chofer».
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
                    cambiar: true,
                    vacio: const ('Sin rutas', 'No tiene rutas activas ni terminadas en estos días.'),
                    alVolver: _cargar,
                  ),
                ],
              ),
            ),
    );
  }
}

/// Las rutas de alguien, agrupadas por lo que les falta (`GruposDeRutas`). [propias]: se le habla a quien las lleva, y la
/// que está sin atender abre la llamada.
class ListaDeRutas extends StatelessWidget {
  const ListaDeRutas({
    super.key,
    required this.api,
    required this.rutas,
    required this.propias,
    required this.alVolver,
    this.vacio,
    this.cambiar = false,
    this.salida = false,
  });

  final Api api;
  final List<Map<String, dynamic>> rutas;
  final bool propias;

  /// Lo que se dice sin ninguna. Null: nada.
  final (String, String)? vacio;
  final VoidCallback alVolver;

  /// Quien mira arma rutas: a la que aún no ha recibido mercancía se le puede cambiar el chofer.
  final bool cambiar;

  /// Dice de dónde sale cada una (el inicio de quien las lleva).
  final bool salida;

  Future<void> _abrir(BuildContext context, Map<String, dynamic> r) async {
    final id = aInt(r['id']);
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => propias && txt(r, 'estado') == 'cerrada' ? LlamadaRutaPantalla(api: api, rutaId: id) : MiRutaPantalla(api: api, rutaId: id),
    ));
    alVolver();
  }

  /// Hecho el cambio, la lista se pone al día: la ruta ya no es de quien la llevaba.
  Future<void> _cambiar(BuildContext context, Map<String, dynamic> r) async {
    if (await abrirCambioDeChofer(context, api, aInt(r['id']))) alVolver();
  }

  @override
  Widget build(BuildContext context) {
    final v = vacio;
    if (rutas.isEmpty) return v == null ? const SizedBox.shrink() : _Vacio(titulo: v.$1, texto: v.$2);
    return GruposDeRutas(
      rutas: rutas,
      tuyas: propias,
      salida: salida,
      alAbrir: (r) => _abrir(context, r),
      alCambiar: cambiar ? (r) => _cambiar(context, r) : null,
    );
  }
}

class _Chofer extends StatelessWidget {
  const _Chofer({required this.chofer, required this.alTocar});

  final Map<String, dynamic> chofer;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final v = aMapa(chofer['vehiculo']);
    final vehiculo = [txt(v, 'nombre'), txt(v, 'placa')].where((x) => x.isNotEmpty).join(' · ');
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
                      // Cuántas tiene de cada cosa, no una ficha por ruta: las señas se ven al abrirlo.
                      Padding(padding: const EdgeInsets.only(top: 4), child: FichasDeRutas(rutas: aListaDeMapas(chofer['rutas']))),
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
