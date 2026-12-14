import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../estado/vehiculos_panel_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_equipos_comun.dart' show CaraColaborador;
import '../ui/checkin_piezas.dart';
import '../ui/ficha_cambio_negociacion.dart' show colorDeHex;
import '../ui/ficha_comun.dart';
import '../ui/vehiculos_comun.dart';
import 'checkin_vehiculos.dart';
import 'visor_imagenes.dart';

// «Vehículos» de Mi panel (app 0.9.18, 4 nov 2026), como la página del chat web (`chat/vehiculos_panel.blade.php`): la flota con
// sus avisos, los checkins, la gasolina y el taller, cada vehículo con lo suyo y cada inspección entera. Solo lee: cargar
// combustible sigue en Control de vehículos.
//
// En el vehículo, `combustible` es el TIPO y `gasolina` los litros. Y `km` es el número limpio: `kilometraje` es texto.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _ambar => pal.oscuro(const Color(0xFFB45309));
Color get _verde => pal.oscuro(const Color(0xFF15803D));

const _azulBoton = Color(0xFF1D4ED8);

const _cifras = [FontFeature.tabularFigures()];

Color _colorDe(Map<String, dynamic> m, String clave) => pal.oscuro(colorDeHex(aTexto(m[clave]), _azulBoton));

/// Abrir la inspección o el documento en lo que el teléfono tenga.
Future<void> _abrirDocumento(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(urlDelSitio(url)), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) avisoCorto(context, 'No se pudo abrir el documento.', mal: true);
}

/// Una tarjeta de una lista, que se toca.
Widget _tarjeta({required Key key, required VoidCallback alTocar, required Widget child}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: _papel,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(16),
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
            child: child,
          ),
        ),
      ),
    );

/// El porcentaje con lo que dice debajo.
Widget _pct(int pct, Color color, String debajo) => Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text('$pct %', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color, fontFeatures: _cifras)),
        if (debajo.isNotEmpty) Text(debajo, style: TextStyle(fontSize: 12, color: _gris, fontFeatures: _cifras)),
      ],
    );

/// Una fila de dos lados dentro de una tarjeta.
class _Fila extends StatelessWidget {
  const _Fila({required this.titulo, this.linea = '', this.derecha = '', this.debajoDerecha = '', this.colorDerecha, this.primera = false, this.alTocar, this.fin});

  final String titulo;
  final String linea;
  final String derecha;
  final String debajoDerecha;
  final Color? colorDerecha;
  final bool primera;
  final VoidCallback? alTocar;
  final Widget? fin;

  @override
  Widget build(BuildContext context) {
    final fila = Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(border: primera ? null : Border(top: BorderSide(color: _linea))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: TextStyle(fontSize: 14.5, height: 1.3, fontWeight: FontWeight.w600, color: _tinta)),
                if (linea.isNotEmpty) Text(linea, style: TextStyle(fontSize: 12.5, height: 1.3, color: _gris, fontFeatures: _cifras)),
              ],
            ),
          ),
          if (derecha.isNotEmpty) ...[
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(derecha, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: colorDerecha ?? _tinta, fontFeatures: _cifras)),
                if (debajoDerecha.isNotEmpty) Text(debajoDerecha, style: TextStyle(fontSize: 12, color: _gris, fontFeatures: _cifras)),
              ],
            ),
          ],
          if (fin != null) ...[const SizedBox(width: 8), fin!],
        ],
      ),
    );
    return alTocar == null ? fila : Material(type: MaterialType.transparency, child: InkWell(onTap: alTocar, child: fila));
  }
}

/// Una inspección en una lista. La que quien mira puede seguir lleva «Continuar» a la vista: quien supervisa los borradores
/// no tiene que entrar en cada uno para encontrarlo.
class TarjetaInspeccion extends StatelessWidget {
  const TarjetaInspeccion({super.key, required this.f, required this.alTocar, required this.alContinuar});

  final Map<String, dynamic> f;
  final VoidCallback alTocar;
  final VoidCallback alContinuar;

  @override
  Widget build(BuildContext context) {
    final firmada = aBool(f['firmada']);
    final linea = [aTexto(f['inspector']), aInt(f['km']) > 0 ? '${conMiles(aInt(f['km']))} km' : ''].where((t) => t.isNotEmpty).join(' · ');
    return _tarjeta(
      key: ValueKey('vp_checkin_${aInt(f['id'])}'),
      alTocar: alTocar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PlacaVehiculo(aTexto(f['placa'])),
                    const SizedBox(height: 3),
                    Text(aTexto(f['vehiculo']), style: TextStyle(fontSize: 15.5, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
                    if (linea.isNotEmpty) Text(linea, style: TextStyle(fontSize: 13, color: _gris, fontFeatures: _cifras)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _pct(aInt(f['pct']), _colorDe(f, 'color'), aTexto(f['estado'])),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Sello(firmada ? 'Firmada' : 'Sin firmar', firmada ? tonoVerde : tonoAmbar),
              const Spacer(),
              Text(aTexto(f['fecha']), style: TextStyle(fontSize: 12.5, color: _gris, fontFeatures: _cifras)),
            ],
          ),
          if (aBool(f['puede_seguir']))
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SizedBox(
                height: 46,
                child: FilledButton(
                  key: ValueKey('vp_continuar_${aInt(f['id'])}'),
                  onPressed: alContinuar,
                  style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text('Continuar', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                      Icon(Icons.chevron_right_rounded, size: 20),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class VehiculosPanelPantalla extends StatefulWidget {
  const VehiculosPanelPantalla({super.key, required this.api, this.estado});

  final Api api;

  /// Para las pruebas.
  final VehiculosPanelEstado? estado;

  @override
  State<VehiculosPanelPantalla> createState() => _VehiculosPanelPantallaState();
}

class _VehiculosPanelPantallaState extends State<VehiculosPanelPantalla> {
  late final VehiculosPanelEstado _e = widget.estado ?? VehiculosPanelEstado(widget.api);
  final _buscar = TextEditingController();

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.abrir();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.cerrar();
    _buscar.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _hacerCheckin() async {
    final hecha = await abrirCheckinVehiculos(context, api: widget.api);
    if (hecha != null) await _e.cargar();
  }

  Future<void> _continuar(Map<String, dynamic> f) async {
    await abrirCheckinVehiculos(context, api: widget.api, vehiculo: aInt(f['vehiculo_id']), checkin: aInt(f['id']));
    await _e.cargar();
  }

  Future<void> _abrirVehiculo(int id) async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => VehiculoPantalla(api: widget.api, id: id)));
    await _e.cargar();
  }

  Future<void> _abrirInspeccion(int id) async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => InspeccionVehiculoPantalla(api: widget.api, id: id)));
    await _e.cargar();
  }

  @override
  Widget build(BuildContext context) {
    final listo = !_e.cargando && _e.error == null;
    return Scaffold(
      backgroundColor: _suelo,
      body: SafeArea(
        child: Column(
          children: [
            cabeceraCheckin(context, titulo: 'Vehículos'),
            Expanded(
              child: _e.cargando
                  ? const CargandoFicha()
                  : _e.error != null
                      ? CargandoFicha(error: _e.error, alReintentar: _e.abrir)
                      : RefreshIndicator(onRefresh: _e.cargar, child: _lista()),
            ),
            if (listo && _e.puedeHacer) botonDePieCheckin(key: const ValueKey('vp_hacer'), texto: 'Hacer un checkin', icono: Icons.checklist_rounded, color: _azulBoton, alTocar: _hacerCheckin),
          ],
        ),
      ),
    );
  }

  Widget _lista() => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          // Solo en la flota: en las otras pestañas empujarían la lista medio teléfono hacia abajo.
          if (_e.tab == 'flota') ..._cifrasDeArriba(),
          if (_e.pestanas.length > 1) _pestanas(),
          ...switch (_e.tab) {
            'checkins' => _checkins(),
            'gasolina' => _gasolina(),
            'taller' => _taller(),
            _ => _flota(),
          },
        ],
      );

  List<Widget> _esqueleto() => [
        for (var k = 0; k < 3; k++) Container(height: 96, margin: const EdgeInsets.only(bottom: 10), decoration: BoxDecoration(color: _linea, borderRadius: BorderRadius.circular(16))),
      ];

  Widget get _falloDeLista => vacioCheckin('No se pudo cargar', 'Revisa la conexión.', reintentar: _e.cargar);

  // ── Las cifras y las pestañas ──────────────────────────────

  List<Widget> _cifrasDeArriba() {
    final r = _e.resumen;
    if (r == null) return const [];
    final vencidas = aInt(r['vencidas']);
    final sinFirmar = aInt(r['sin_firmar']);
    final cifras = <Widget>[
      _cifra(key: const ValueKey('vp_cifra_flota'), numero: '${aInt(r['activos'])}', texto: 'en la flota', alTocar: () => _e.cambiarTab('flota')),
      if (_e.veMantenimiento) _cifra(key: const ValueKey('vp_cifra_vencidas'), numero: '$vencidas', texto: vencidas == 1 ? 'trabajo vencido' : 'trabajos vencidos', urge: vencidas > 0, alTocar: () => _e.cambiarTab('taller')),
      if (_e.veCombustible) _cifra(key: const ValueKey('vp_cifra_litros'), numero: litrosDe(aNum(r['litros_mes'])), texto: 'litros este mes', alTocar: () => _e.cambiarTab('gasolina')),
      if (_e.veCheckins) _cifra(key: const ValueKey('vp_cifra_sin_firmar'), numero: '$sinFirmar', texto: 'checkins sin firmar', alTocar: _e.verSinFirmar),
    ];
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: LayoutBuilder(
          builder: (_, caja) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final c in cifras) SizedBox(width: (caja.maxWidth - 8) / 2, child: c)],
          ),
        ),
      ),
    ];
  }

  Widget _cifra({required Key key, required String numero, required String texto, required VoidCallback alTocar, bool urge = false}) => Material(
        color: _papel,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(14),
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: _linea)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(numero, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 25, height: 1.1, fontWeight: FontWeight.w900, letterSpacing: -0.5, color: urge ? _rojo : _tinta, fontFeatures: _cifras)),
                Row(
                  children: [
                    if (urge) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.error_outline_rounded, size: 14, color: _rojo)),
                    Flexible(child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: urge ? FontWeight.w700 : FontWeight.w600, color: urge ? _rojo : _gris))),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  Widget _pestanas() => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: pal.claro(const Color(0xFFE2E8F0)), borderRadius: BorderRadius.circular(13)),
        child: Row(children: [for (final (clave, texto) in _e.pestanas) Expanded(child: _pestana(clave, texto))]),
      );

  Widget _pestana(String clave, String texto) {
    final on = _e.tab == clave;
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        key: ValueKey('vp_tab_$clave'),
        onTap: () => _e.cambiarTab(clave),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? _papel : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: on ? const [BoxShadow(color: Color(0x1A0F172A), blurRadius: 2, offset: Offset(0, 1))] : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(texto, style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w800 : FontWeight.w700, color: on ? _tinta : _gris)),
          ),
        ),
      ),
    );
  }

  // ── La flota ───────────────────────────────────────────────

  List<Widget> _flota() {
    final fl = _e.flota;
    if (_e.fallo && fl == null) return [_falloDeLista];
    if (fl == null) return _esqueleto();
    final conAlertas = fl.where((v) => aListaDeMapas(v['alertas']).isNotEmpty).length;
    final lista = _e.flotaFiltrada;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: const ValueKey('vp_buscar'),
          controller: _buscar,
          autocorrect: false,
          onChanged: _e.buscar,
          decoration: decoracionCheckin('Placa, marca o chofer', icono: Icons.search_rounded),
        ),
      ),
      tiraCheckin([
        chipCheckin(key: const ValueKey('vp_filtro_todos'), texto: 'Todos', numero: fl.length, on: _e.filtro.isEmpty, alTocar: () => _e.filtrarFlota('')),
        chipCheckin(key: const ValueKey('vp_filtro_alertas'), texto: 'Con avisos', numero: conAlertas, resaltar: true, on: _e.filtro == 'alertas', alTocar: () => _e.filtrarFlota('alertas')),
        for (final (k, t) in _e.tiposDeFlota) chipCheckin(key: ValueKey('vp_filtro_$k'), texto: t, icono: iconoDeVehiculo(k), on: _e.filtro == k, alTocar: () => _e.filtrarFlota(k)),
      ]),
      const SizedBox(height: 2),
      if (lista.isEmpty) vacioCheckin('Ningún vehículo con esos filtros', 'Prueba quitando alguno.'),
      for (final v in lista) _vehiculo(v),
    ];
  }

  Widget _vehiculo(Map<String, dynamic> v) {
    final alertas = aListaDeMapas(v['alertas']);
    final linea = [aTexto(v['responsable']).isEmpty ? 'Sin chofer' : aTexto(v['responsable']), aInt(v['km']) > 0 ? '${conMiles(aInt(v['km']))} km' : ''].where((t) => t.isNotEmpty).join(' · ');
    return _tarjeta(
      key: ValueKey('vp_vehiculo_${aInt(v['id'])}'),
      alTocar: () => _abrirVehiculo(aInt(v['id'])),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconoVehiculo(tipo: aTexto(v['tipo']), lado: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PlacaVehiculo(aTexto(v['placa'])),
                    const SizedBox(height: 3),
                    Text(aTexto(v['nombre']), style: TextStyle(fontSize: 15.5, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (aTexto(v['responsable']).isNotEmpty) ...[
                          CaraColaborador(api: widget.api, foto: aTexto(v['cara']), nombre: aTexto(v['responsable']), lado: 18),
                          const SizedBox(width: 6),
                        ],
                        Expanded(child: Text(linea, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris, fontFeatures: _cifras))),
                      ],
                    ),
                  ],
                ),
              ),
              if (v['ultimo_pct'] != null) ...[const SizedBox(width: 8), _pct(aInt(v['ultimo_pct']), _colorDe(v, 'color_pct'), aTexto(v['ultimo']))],
            ],
          ),
          if (alertas.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final a in alertas.take(2)) Sello(aTexto(a['texto']), aTexto(a['nivel']) == 'mal' ? tonoRojo : tonoAmbar)],
              ),
            ),
        ],
      ),
    );
  }

  // ── Los checkins ───────────────────────────────────────────

  List<Widget> _checkins() {
    final filas = _e.checkins;
    final borrador = aInt(_e.cuentas['borrador']);
    final finalizado = aInt(_e.cuentas['finalizado']);
    final chips = tiraCheckin([
      chipCheckin(key: const ValueKey('vp_flujo_todas'), texto: 'Todas', numero: filas == null ? null : borrador + finalizado, on: _e.flujo.isEmpty, alTocar: () => _e.filtrarFlujo('')),
      chipCheckin(key: const ValueKey('vp_flujo_borrador'), texto: 'Sin firmar', numero: filas == null ? null : borrador, resaltar: true, on: _e.flujo == 'borrador', alTocar: () => _e.filtrarFlujo('borrador')),
      chipCheckin(key: const ValueKey('vp_flujo_finalizado'), texto: 'Firmadas', numero: filas == null ? null : finalizado, on: _e.flujo == 'finalizado', alTocar: () => _e.filtrarFlujo('finalizado')),
    ]);
    if (_e.fallo && filas == null) return [chips, _falloDeLista];
    if (filas == null) return [chips, const SizedBox(height: 2), ..._esqueleto()];
    return [
      chips,
      const SizedBox(height: 2),
      if (filas.isEmpty) vacioCheckin('Ninguna inspección aquí', 'Las que se hagan salen en esta lista.'),
      for (final f in filas) TarjetaInspeccion(f: f, alTocar: () => _abrirInspeccion(aInt(f['id'])), alContinuar: () => _continuar(f)),
      if (_e.mas) Center(child: TextButton(key: const ValueKey('vp_mas'), onPressed: _e.cargandoMas ? null : _e.verMas, child: Text(_e.cargandoMas ? 'Cargando…' : 'Ver más'))),
    ];
  }

  // ── La gasolina ────────────────────────────────────────────

  List<Widget> _gasolina() {
    final g = _e.gasolina;
    final chips = tiraCheckin([
      for (final (k, t) in periodosGasolina) chipCheckin(key: ValueKey('vp_periodo_$k'), texto: t, on: _e.periodo == k, alTocar: () => _e.filtrarPeriodo(k)),
    ]);
    if (_e.fallo && g == null) return [chips, _falloDeLista];
    if (g == null) return [chips, const SizedBox(height: 2), ..._esqueleto()];
    final depositos = aListaDeMapas(g['depositos']);
    final porTipo = aListaDeMapas(g['por_tipo']);
    final porVehiculo = aListaDeMapas(g['por_vehiculo']);
    final movimientos = aListaDeMapas(g['movimientos']);
    final tope = porVehiculo.fold<double>(1, (m, v) => aNum(v['litros']) > m ? aNum(v['litros']) : m);
    return [
      chips,
      const SizedBox(height: 2),
      if (depositos.isNotEmpty) BloqueCheckin(titulo: 'En los depósitos', child: _depositos(depositos)),
      BloqueCheckin(
        titulo: 'Cargado a vehículos',
        lado: Text('${litrosDe(aNum(g['cargado']))} L', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _gris, fontFeatures: _cifras)),
        child: DatosCheckin([
          for (final t in porTipo) (aTexto(t['combustible']), '${litrosDe(aNum(t['litros']))} L'),
          ('Entró a depósitos', '${litrosDe(aNum(g['entrado']))} L'),
        ]),
      ),
      if (porVehiculo.isNotEmpty)
        BloqueCheckin(
          titulo: 'Por vehículo',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final v in porVehiculo) _barraDeVehiculo(v, tope)],
          ),
        ),
      BloqueCheckin(
        titulo: 'Movimientos',
        lado: Text('${movimientos.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _gris, fontFeatures: _cifras)),
        child: movimientos.isEmpty
            ? Text('Sin movimientos en este período.', style: TextStyle(fontSize: 13.5, color: _gris))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final (k, m) in movimientos.indexed) _filaDeMovimiento(m, primera: k == 0)],
              ),
      ),
    ];
  }

  Widget _depositos(List<Map<String, dynamic>> depositos) => LayoutBuilder(
        builder: (_, caja) => Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final d in depositos)
              SizedBox(
                width: (caja.maxWidth - 10) / 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${litrosDe(aNum(d['litros']))} L', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, letterSpacing: -0.3, color: _tinta, fontFeatures: _cifras)),
                    Text(aTexto(d['combustible']), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _gris)),
                    Text(aTexto(d['lugar']), style: TextStyle(fontSize: 12.5, color: _gris)),
                    if (aBool(d['bajo'])) const Padding(padding: EdgeInsets.only(top: 4), child: Sello('Bajo el mínimo', tonoRojo)),
                  ],
                ),
              ),
          ],
        ),
      );

  Widget _barraDeVehiculo(Map<String, dynamic> v, double tope) {
    final litros = aNum(v['litros']);
    final nombre = aTexto(v['placa']).isEmpty ? aTexto(v['vehiculo']) : aTexto(v['placa']);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey('vp_barra_${aInt(v['id'])}'),
        onTap: () => _abrirVehiculo(aInt(v['id'])),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _tinta))),
                  const SizedBox(width: 8),
                  Text('${litrosDe(litros)} L', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: _cifras)),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: (litros / tope).clamp(0.01, 1.0), minHeight: 6, color: _azulBoton, backgroundColor: _linea),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── El taller ──────────────────────────────────────────────

  List<Widget> _taller() {
    final t = _e.taller;
    if (_e.fallo && t == null) return [_falloDeLista];
    if (t == null) return _esqueleto();
    final trabajos = aListaDeMapas(t['trabajos']);
    final hechos = aListaDeMapas(t['hechos']);
    final vencidos = trabajos.where((x) => aTexto(x['estado']) == 'vencido').toList();
    final pendientes = trabajos.where((x) => aTexto(x['estado']) != 'vencido').toList();
    final chips = tiraCheckin([
      chipCheckin(key: const ValueKey('vp_taller_vencido'), texto: 'Vencidos', numero: vencidos.length, resaltar: true, on: _e.tallerVer == 'vencido', alTocar: () => _e.verTaller('vencido')),
      chipCheckin(key: const ValueKey('vp_taller_pendiente'), texto: 'Pendientes', numero: pendientes.length, on: _e.tallerVer == 'pendiente', alTocar: () => _e.verTaller('pendiente')),
      chipCheckin(key: const ValueKey('vp_taller_hecho'), texto: 'Hechos', numero: hechos.length, on: _e.tallerVer == 'hecho', alTocar: () => _e.verTaller('hecho')),
    ]);
    if (_e.tallerVer == 'hecho') {
      return [
        chips,
        const SizedBox(height: 2),
        if (hechos.isEmpty) vacioCheckin('Sin mantenimientos registrados', 'Los que se registren salen aquí.'),
        for (final m in hechos) _trabajo(m, hecho: true),
      ];
    }
    final lista = _e.tallerVer == 'vencido' ? vencidos : pendientes;
    return [
      chips,
      const SizedBox(height: 2),
      if (lista.isEmpty) vacioCheckin(_e.tallerVer == 'vencido' ? 'Nada vencido' : 'Nada pendiente', 'Al día.'),
      for (final x in lista) _trabajo(x),
    ];
  }

  Widget _trabajo(Map<String, dynamic> t, {bool hecho = false}) {
    final linea = (hecho ? [aTexto(t['tipo']), aTexto(t['proveedor']), aInt(t['km']) > 0 ? '${conMiles(aInt(t['km']))} km' : ''] : [aTexto(t['vehiculo']), aTexto(t['tipo'])]).where((x) => x.isNotEmpty).join(' · ');
    return _tarjeta(
      key: ValueKey('vp_trabajo_${hecho ? 'h' : 't'}${aInt(t['id'])}'),
      alTocar: () => _abrirVehiculo(aInt(t['vehiculo_id'])),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(alignment: Alignment.centerLeft, child: PlacaVehiculo(aTexto(t['placa']))),
          const SizedBox(height: 3),
          Text(aTexto(t['titulo']), style: TextStyle(fontSize: 15.5, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
          if (linea.isNotEmpty) Text(linea, style: TextStyle(fontSize: 13, color: _gris, fontFeatures: _cifras)),
          const SizedBox(height: 8),
          Row(
            children: [
              if (hecho) const Sello('Hecho', tonoVerde) else Sello(aTexto(t['estado_texto']), aTexto(t['estado']) == 'vencido' ? tonoRojo : tonoAmbar),
              const Spacer(),
              Text(aTexto(t['fecha']), style: TextStyle(fontSize: 12.5, color: _gris, fontFeatures: _cifras)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Un movimiento de combustible.
Widget _filaDeMovimiento(Map<String, dynamic> m, {required bool primera}) => _Fila(
      primera: primera,
      titulo: aTexto(m['tipo_texto']),
      linea: [aTexto(m['fecha']), aTexto(m['placa']), aTexto(m['lugar'])].where((t) => t.isNotEmpty).join(' · '),
      derecha: '${aBool(m['entra']) ? '+' : '−'}${litrosDe(aNum(m['litros']))} L',
      debajoDerecha: aTexto(m['combustible']),
    );

/// Un vehículo: quién lo lleva, sus avisos y lo suyo por apartados.
class VehiculoPantalla extends StatefulWidget {
  const VehiculoPantalla({super.key, required this.api, required this.id});

  final Api api;
  final int id;

  @override
  State<VehiculoPantalla> createState() => _VehiculoPantallaState();
}

class _VehiculoPantallaState extends State<VehiculoPantalla> {
  Map<String, dynamic>? _v;
  String? _error;
  String _ver = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final d = await widget.api.get('/mi-panel/vehiculos/${widget.id}');
      if (mounted) setState(() => _v = d);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
    }
  }

  Future<void> _hacerCheckin() async {
    final hecha = await abrirCheckinVehiculos(context, api: widget.api, vehiculo: widget.id);
    if (hecha != null) await _cargar();
  }

  Future<void> _abrirInspeccion(int id) async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => InspeccionVehiculoPantalla(api: widget.api, id: id)));
    await _cargar();
  }

  Future<void> _continuar(Map<String, dynamic> f) async {
    await abrirCheckinVehiculos(context, api: widget.api, vehiculo: widget.id, checkin: aInt(f['id']));
    await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    final titulo = v == null ? 'Vehículo' : (aTexto(v['placa']).isEmpty ? aTexto(v['nombre']) : aTexto(v['placa']));
    return Scaffold(
      backgroundColor: _suelo,
      body: SafeArea(
        child: Column(
          children: [
            cabeceraCheckin(context, titulo: titulo),
            Expanded(child: v != null ? _detalle(v) : CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)),
            if (v != null && aBool(v['puede_hacer'])) botonDePieCheckin(key: const ValueKey('vp_hacer_vehiculo'), texto: 'Hacer checkin', icono: Icons.checklist_rounded, color: _azulBoton, alTocar: _hacerCheckin),
          ],
        ),
      ),
    );
  }

  Widget _detalle(Map<String, dynamic> v) {
    final partes = <(String, String)>[
      if (v['checkins'] is List) ...[('checkins', 'Checkins'), ('km', 'Kilometraje')],
      if (v['gasolina'] is Map) ('gasolina', 'Gasolina'),
      if (v['planificacion'] is List) ('taller', 'Taller'),
      ('bordo', 'A bordo'),
    ];
    final ver = partes.any((p) => p.$1 == _ver) ? _ver : partes.first.$1;
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          _cabeza(v),
          for (final a in aListaDeMapas(v['alertas'])) _alerta(a),
          tiraCheckin([
            for (final (k, t) in partes) chipCheckin(key: ValueKey('vp_parte_$k'), texto: t, on: ver == k, alTocar: () => setState(() => _ver = k)),
          ]),
          const SizedBox(height: 2),
          ...switch (ver) {
            'checkins' => _checkins(v),
            'km' => _km(v),
            'gasolina' => _gasolina(v),
            'taller' => _taller(v),
            _ => _aBordo(v),
          },
        ],
      ),
    );
  }

  Widget _cabeza(Map<String, dynamic> v) {
    final sub = [aTexto(v['tipo_nombre']), aTexto(v['color']), aTexto(v['anio']), aTexto(v['combustible'])].where((t) => t.isNotEmpty).join(' · ');
    final km = aInt(v['km']);
    final chofer = aTexto(v['responsable']);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: fondoDeCabeceraVehiculo, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PlacaVehiculo(aTexto(v['placa']), sobreOscuro: true),
          const SizedBox(height: 8),
          Text(aTexto(v['nombre']), style: const TextStyle(fontSize: 19, height: 1.2, fontWeight: FontWeight.w800, color: Colors.white)),
          if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, style: const TextStyle(fontSize: 13.5, color: Color(0xD1FFFFFF)))),
          const SizedBox(height: 12),
          km > 0
              ? Text.rich(
                  TextSpan(
                    text: conMiles(km),
                    style: const TextStyle(fontSize: 34, height: 1, fontWeight: FontWeight.w900, letterSpacing: -0.7, color: Colors.white, fontFeatures: _cifras),
                    children: const [TextSpan(text: ' km', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0, color: Color(0xCCFFFFFF)))],
                  ),
                )
              : const Text('Sin lectura del odómetro', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xCCFFFFFF))),
          const SizedBox(height: 10),
          Row(
            children: [
              if (chofer.isNotEmpty) ...[CaraColaborador(api: widget.api, foto: aTexto(v['cara']), nombre: chofer, lado: 28), const SizedBox(width: 8)],
              Expanded(child: Text(chofer.isEmpty ? 'Sin chofer asignado' : chofer, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _alerta(Map<String, dynamic> a) {
    final mal = aTexto(a['nivel']) == 'mal';
    final tono = mal ? tonoRojo : tonoAmbar;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(color: pal.claro(tono.fondo), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: mal ? _rojo : _ambar),
          const SizedBox(width: 8),
          Expanded(child: Text(aTexto(a['texto']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: mal ? _rojo : _ambar))),
        ],
      ),
    );
  }

  List<Widget> _checkins(Map<String, dynamic> v) {
    final filas = aListaDeMapas(v['checkins']);
    final diario = aListaDeMapas(v['diario']);
    return [
      if (filas.isEmpty) vacioCheckin('Sin inspecciones', 'Todavía nadie ha inspeccionado este vehículo.'),
      for (final f in filas) TarjetaInspeccion(f: f, alTocar: () => _abrirInspeccion(aInt(f['id'])), alContinuar: () => _continuar(f)),
      if (diario.isNotEmpty)
        BloqueCheckin(
          titulo: 'Revisión diaria',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (k, d) in diario.indexed)
                _Fila(
                  primera: k == 0,
                  titulo: aTexto(d['fecha']),
                  linea: [aTexto(d['hora']), aTexto(d['por'])].where((t) => t.isNotEmpty).join(' · '),
                  derecha: aInt(d['alertas']) > 0 ? '${aInt(d['alertas'])} ${aInt(d['alertas']) == 1 ? 'aviso' : 'avisos'}' : 'Sin novedad',
                ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _km(Map<String, dynamic> v) {
    final filas = aListaDeMapas(v['km_historial']);
    if (filas.isEmpty) return [vacioCheckin('Sin lecturas', 'Salen de las inspecciones y los mantenimientos.')];
    return [
      BloqueCheckin(
        titulo: 'Lecturas del odómetro',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (k, x) in filas.indexed)
              _Fila(
                primera: k == 0,
                titulo: aTexto(x['fecha']),
                linea: aTexto(x['origen']),
                derecha: '${conMiles(aInt(x['km']))} km',
                debajoDerecha: x['recorrido'] == null ? '' : '+${conMiles(aInt(x['recorrido']))} km',
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _gasolina(Map<String, dynamic> v) {
    final c = aMapa(v['gasolina']);
    final movimientos = aListaDeMapas(c['movimientos']);
    return [
      BloqueCheckin(child: DatosCheckin([('Este mes', '${litrosDe(aNum(c['litros_mes']))} L'), ('En total', '${litrosDe(aNum(c['litros_total']))} L')])),
      if (movimientos.isEmpty) vacioCheckin('Sin cargas registradas', 'Las que se registren salen aquí.'),
      if (movimientos.isNotEmpty)
        BloqueCheckin(
          titulo: 'Últimas cargas',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final (k, m) in movimientos.indexed) _filaDeMovimiento(m, primera: k == 0)],
          ),
        ),
    ];
  }

  List<Widget> _taller(Map<String, dynamic> v) {
    final plan = aListaDeMapas(v['planificacion']);
    final hechos = aListaDeMapas(v['mantenimientos']);
    return [
      if (plan.isEmpty) vacioCheckin('Nada pendiente', 'Sin trabajos planificados.'),
      for (final t in plan)
        BloqueCheckin(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(aTexto(t['titulo']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _tinta)),
                    Text([aTexto(t['tipo']), aTexto(t['fecha'])].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(fontSize: 12.5, color: _gris, fontFeatures: _cifras)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Sello(aTexto(t['estado_texto']), aTexto(t['estado']) == 'vencido' ? tonoRojo : tonoAmbar),
            ],
          ),
        ),
      if (hechos.isNotEmpty)
        BloqueCheckin(
          titulo: 'Lo que se le ha hecho',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (k, m) in hechos.indexed)
                _Fila(
                  primera: k == 0,
                  titulo: aTexto(m['titulo']),
                  linea: [aTexto(m['fecha']), aTexto(m['tipo']), aTexto(m['proveedor'])].where((x) => x.isNotEmpty).join(' · '),
                  derecha: aInt(m['km']) > 0 ? '${conMiles(aInt(m['km']))} km' : '',
                ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _aBordo(Map<String, dynamic> v) {
    final fechas = [('Seguro', aTexto(v['seguro'])), ('Circulación', aTexto(v['circulacion']))].where((x) => x.$2.isNotEmpty).toList();
    final herramientas = aListaDeMapas(v['herramientas']);
    final documentos = aListaDeMapas(v['documentos']);
    final observaciones = aTexto(v['observaciones']);
    if (fechas.isEmpty && herramientas.isEmpty && documentos.isEmpty && observaciones.isEmpty) {
      return [vacioCheckin('Nada registrado', 'Herramientas y documentos se cargan en Control de vehículos.')];
    }
    return [
      if (fechas.isNotEmpty) BloqueCheckin(titulo: 'Vencimientos', child: DatosCheckin(fechas)),
      if (herramientas.isNotEmpty)
        BloqueCheckin(
          titulo: 'Herramientas',
          lado: Text('${herramientas.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _gris)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (k, x) in herramientas.indexed)
                _Fila(
                  primera: k == 0,
                  titulo: aTexto(x['nombre']),
                  linea: 'Cantidad: ${aInt(x['cantidad'])}',
                  derecha: aTexto(x['estado']),
                  colorDerecha: aBool(x['mal']) ? _rojo : null,
                  alTocar: aTexto(x['foto']).isEmpty ? null : () => verImagenes(context, [NetworkImage(urlDelSitio(aTexto(x['foto'])))], titulo: aTexto(x['nombre'])),
                ),
            ],
          ),
        ),
      if (documentos.isNotEmpty)
        BloqueCheckin(
          titulo: 'Documentos',
          lado: Text('${documentos.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _gris)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (k, x) in documentos.indexed)
                _Fila(
                  primera: k == 0,
                  titulo: aTexto(x['titulo']),
                  linea: aTexto(x['vence']).isEmpty ? '' : 'Vence el ${aTexto(x['vence'])}',
                  alTocar: aTexto(x['url']).isEmpty ? null : () => _abrirDocumento(context, aTexto(x['url'])),
                  fin: aTexto(x['url']).isEmpty ? null : Icon(Icons.chevron_right_rounded, color: _gris),
                ),
            ],
          ),
        ),
      if (observaciones.isNotEmpty) BloqueCheckin(titulo: 'Observaciones', child: Text(observaciones, style: TextStyle(fontSize: 14, height: 1.4, color: _tinta))),
    ];
  }
}

/// Una inspección entera. Se abre también desde su ficha, aunque el módulo no se la deje ver a quien mira
/// (`CheckinVehiculosChatController::checkin` pregunta a `QuienVeLaFicha`).
class InspeccionVehiculoPantalla extends StatefulWidget {
  const InspeccionVehiculoPantalla({super.key, required this.api, required this.id});

  final Api api;
  final int id;

  @override
  State<InspeccionVehiculoPantalla> createState() => _InspeccionVehiculoPantallaState();
}

class _InspeccionVehiculoPantallaState extends State<InspeccionVehiculoPantalla> {
  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final d = await widget.api.get('/mi-panel/vehiculos/checkins/${widget.id}');
      if (mounted) setState(() => _d = d);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
    }
  }

  Future<void> _continuar(Map<String, dynamic> d) async {
    final hecha = await abrirCheckinVehiculos(context, api: widget.api, vehiculo: aInt(d['vehiculo_id']), checkin: aInt(d['id']));
    if (hecha != null) await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      backgroundColor: _suelo,
      body: SafeArea(
        child: Column(
          children: [
            cabeceraCheckin(
              context,
              titulo: d == null ? 'Inspección' : 'Inspección ${aTexto(d['codigo'])}',
              subtitulo: d == null ? '' : [aTexto(d['placa']), aTexto(d['fecha'])].where((t) => t.isNotEmpty).join(' · '),
            ),
            Expanded(child: d != null ? _detalle(d) : CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)),
            if (d != null && aBool(d['puede_seguir']))
              botonDePieCheckin(key: const ValueKey('vp_continuar'), texto: 'Continuar la inspección', icono: Icons.checklist_rounded, color: _azulBoton, alTocar: () => _continuar(d)),
          ],
        ),
      ),
    );
  }

  /// Las fotos de toda la inspección, para pasarlas una tras otra en el visor.
  List<Map<String, dynamic>> _conFoto(Map<String, dynamic> d) => [
        for (final s in aListaDeMapas(d['secciones']))
          for (final r in aListaDeMapas(s['filas']))
            if (aTexto(r['foto']).isNotEmpty) r,
      ];

  Widget _detalle(Map<String, dynamic> d) {
    final conFoto = _conFoto(d);
    final pct = aInt(d['pct']);
    final color = _colorDe(d, 'color');
    final datos = [
      ('Vehículo', aTexto(d['vehiculo'])),
      ('Kilometraje', aInt(d['km']) > 0 ? '${conMiles(aInt(d['km']))} km' : ''),
      ('Inspector', aTexto(d['inspector'])),
      ('Fecha', '${aTexto(d['fecha'])} ${aTexto(d['hora'])}'.trim()),
    ].where((x) => x.$2.isNotEmpty).toList();
    final comentario = aTexto(d['comentario']);
    final reparaciones = aListaDeMapas(d['reparaciones']);
    final docs = aListaDeMapas(d['docs']);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        BloqueCheckin(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text('$pct %', style: TextStyle(fontSize: 40, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.1, color: color, fontFeatures: _cifras)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Sello(aTexto(d['estado']), tonoGris),
                        const SizedBox(height: 3),
                        Text('${aInt(d['total'])} de ${aInt(d['maximo'])} puntos', style: TextStyle(fontSize: 13.5, color: _gris, fontFeatures: _cifras)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: (pct / 100).clamp(0.0, 1.0), minHeight: 8, color: color, backgroundColor: _linea)),
            ],
          ),
        ),
        _firma(d),
        if (datos.isNotEmpty) BloqueCheckin(child: DatosCheckin(datos)),
        if (comentario.isNotEmpty) BloqueCheckin(titulo: 'Comentario', child: Text(comentario, style: TextStyle(fontSize: 14, height: 1.4, color: _tinta))),
        if (reparaciones.isNotEmpty)
          BloqueCheckin(
            titulo: 'Para el taller',
            lado: Text('${reparaciones.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _gris)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (k, r) in reparaciones.indexed)
                  _Fila(primera: k == 0, titulo: aTexto(r['titulo']), linea: [aTexto(r['tipo']), aTexto(r['fecha']), aTexto(r['descripcion'])].where((t) => t.isNotEmpty).join(' · ')),
              ],
            ),
          ),
        for (final s in aListaDeMapas(d['secciones'])) _SeccionInspeccion(s: s, conFoto: conFoto),
        if (docs.isNotEmpty)
          BloqueCheckin(
            titulo: 'Documentos y herramientas',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (k, x) in docs.indexed)
                  _Fila(primera: k == 0, titulo: aTexto(x['titulo']), linea: aTexto(x['obs']), derecha: aBool(x['estaba']) ? 'A bordo' : 'No estaba', colorDerecha: aBool(x['estaba']) ? _verde : _rojo),
              ],
            ),
          ),
      ],
    );
  }

  Widget _firma(Map<String, dynamic> d) {
    final firmada = aBool(d['firmada']);
    final firma = d['firma'] is Map<String, dynamic> ? aMapa(d['firma']) : null;
    final fotos = aInt(d['faltan_fotos']);
    final notas = aInt(d['faltan_obs']);
    final falta = [
      if (fotos > 0) '$fotos ${fotos == 1 ? 'foto' : 'fotos'}',
      if (notas > 0) '$notas ${notas == 1 ? 'observación' : 'observaciones'}',
    ];
    return BloqueCheckin(
      titulo: 'Firma del chofer',
      lado: Sello(firmada ? 'Firmada' : 'Sin firmar', firmada ? tonoVerde : tonoAmbar),
      child: firma != null && aBool(firma['imagen'])
          ? Semantics(
              button: true,
              label: 'Ver la firma',
              child: GestureDetector(
                onTap: () => verImagenes(context, [NetworkImage(urlDelSitio(aTexto(firma['url'])))], titulo: 'Firma del chofer'),
                child: Container(
                  height: 96,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _linea)),
                  child: FotoDeRed(urlDelSitio(aTexto(firma['url'])), fit: BoxFit.contain),
                ),
              ),
            )
          : firma != null
              ? _Fila(primera: true, titulo: 'Documento firmado', alTocar: () => _abrirDocumento(context, aTexto(firma['url'])), fin: Icon(Icons.chevron_right_rounded, color: _gris))
              : Text(
                  firmada ? 'Firmada, sin archivo a la vista.' : (falta.isEmpty ? 'Está lista para firmar.' : 'Para firmarla faltan ${falta.join(' y ')}.'),
                  style: TextStyle(fontSize: 13.5, height: 1.35, color: _gris),
                ),
    );
  }
}

/// Una sección de la inspección, que se pliega. Abierta de entrada si algo salió mal.
class _SeccionInspeccion extends StatefulWidget {
  const _SeccionInspeccion({required this.s, required this.conFoto});

  final Map<String, dynamic> s;
  final List<Map<String, dynamic>> conFoto;

  @override
  State<_SeccionInspeccion> createState() => _SeccionInspeccionState();
}

class _SeccionInspeccionState extends State<_SeccionInspeccion> {
  late bool _abierta = aListaDeMapas(widget.s['filas']).any((r) => aTexto(r['resultado']) == 'NO' || (aTexto(r['resultado']).isEmpty && r['puntos'] != null && aInt(r['puntos']) <= 5));

  Color _colorDePuntos(int p) => p >= 8 ? _verde : (p == 0 ? _rojo : _ambar);

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final filas = aListaDeMapas(s['filas']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(14), border: Border.all(color: _linea)),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              expanded: _abierta,
              child: InkWell(
                key: ValueKey('vp_seccion_${aTexto(s['seccion'])}'),
                onTap: () => setState(() => _abierta = !_abierta),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: Row(
                    children: [
                      Expanded(child: Text(aTexto(s['seccion']), style: TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w800, color: _tinta))),
                      const SizedBox(width: 8),
                      Text('${aInt(s['obtenidos'])} de ${aInt(s['maximo'])}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gris, fontFeatures: _cifras)),
                      AnimatedRotation(
                        turns: _abierta ? 0.25 : 0,
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOut,
                        child: Icon(Icons.chevron_right_rounded, color: _gris),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: _abierta
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [for (final r in filas) _respuesta(r)],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }

  Widget _respuesta(Map<String, dynamic> r) {
    final resultado = aTexto(r['resultado']);
    final obs = aTexto(r['obs']);
    final foto = aTexto(r['foto']);
    final Widget? nota = resultado.isNotEmpty
        ? Text(resultado == 'NO' ? 'No' : 'Sí', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: resultado == 'NO' ? _rojo : _verde))
        : (r['puntos'] != null ? Text('${aInt(r['puntos'])}/10', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _colorDePuntos(aInt(r['puntos'])), fontFeatures: _cifras)) : null);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: _linea))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(aTexto(r['pregunta']), style: TextStyle(fontSize: 14, height: 1.3, color: _tinta))),
              if (nota != null) ...[const SizedBox(width: 10), nota],
            ],
          ),
          if (obs.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(obs, style: TextStyle(fontSize: 13, height: 1.35, color: _gris))),
          if (foto.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  button: true,
                  label: 'Ver la foto de ${aTexto(r['pregunta'])}',
                  child: GestureDetector(
                    onTap: () => verImagenes(
                      context,
                      [for (final x in widget.conFoto) NetworkImage(urlDelSitio(aTexto(x['foto'])))],
                      inicial: widget.conFoto.indexOf(r),
                      titulo: 'Fotos de la inspección',
                      titulos: [for (final x in widget.conFoto) aTexto(x['pregunta'])],
                    ),
                    child: ClipRRect(borderRadius: BorderRadius.circular(10), child: FotoDeRed(urlDelSitio(foto), alto: 96, ancho: 96)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
