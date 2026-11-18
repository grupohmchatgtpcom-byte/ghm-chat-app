import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/bitacora_estado.dart' show TonoControl, plural;
import '../estado/lavados_salidas_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/control_vehiculo_comun.dart';
import '../ui/ficha_comun.dart' show CargandoFicha;
import '../ui/vistas_del_carro.dart';
import 'control_diario.dart' show fechaCorta;

// «Lavado» del control diario de vehículo (app 0.9.43, 18 nov 2026), como la pantalla de la web
// (`chat/checkin_diario_panel.blade.php`, `cargarLavado`): cada carro con el estado de su lavado —vencido, le toca hoy,
// lavándose, pronto o al día, cada 10 días desde su último lavado— y la tira de esos días; y los lavados de 7, 30 o 90
// días, por carro, con su detalle en la hoja (las 4 vistas, antes y después, con `TablaAntesDespues`). El estado de cada
// carro lo decide `Lavado::estado()` en el servidor: aquí solo se pinta.

class LavadosPanelPantalla extends StatefulWidget {
  const LavadosPanelPantalla({super.key, required this.api, this.hoy = '', this.cada = 10, this.vehiculos = const [], this.estado, this.ahora});

  final Api api;
  final String hoy;

  /// Cada cuántos días se lava un carro (`lavado_cada` del inicio del panel).
  final int cada;

  /// Los carros del filtro del historial.
  final List<Map<String, dynamic>> vehiculos;

  /// Para las pruebas.
  final LavadosPanelEstado? estado;

  /// El reloj del teléfono (para las pruebas; si no, `DateTime.now`).
  final DateTime Function()? ahora;

  @override
  State<LavadosPanelPantalla> createState() => _LavadosPanelPantallaState();
}

class _LavadosPanelPantallaState extends State<LavadosPanelPantalla> {
  late final LavadosPanelEstado _e = widget.estado ?? LavadosPanelEstado(widget.api, hoy: widget.hoy, cada: widget.cada);
  late final VigiaDelDia _vigia;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.cargar();
    // Abierta pasada la medianoche, cada carro pasa solo al día nuevo («le toca hoy» a vencido), como la bitácora.
    _vigia = VigiaDelDia(
      aLaVista: () => mounted && (ModalRoute.of(context)?.isCurrent ?? true),
      alVolver: () {
        if (!_e.revisarDia(_ahora())) _e.cargar();
      },
      cadaMinuto: () => _e.revisarDia(_ahora()),
    );
  }

  @override
  void dispose() {
    _vigia.cerrar();
    _e.removeListener(_alCambiar);
    _e.cerrar();
    super.dispose();
  }

  DateTime _ahora() => (widget.ahora ?? DateTime.now)();

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  void _verLavado(int id) => abrirDetalleLavado(context, widget.api, id, hoy: _e.hoy);

  @override
  Widget build(BuildContext context) {
    // Un fallo de carga se ve siempre, en las dos vistas: también sobre una lista vacía o la de la vez anterior.
    final error = _e.error != null && !_e.cargando ? _e.error : null;
    final datos = _e.enHistorial ? _e.historial : _e.carros;
    final hijos = <Widget>[
      ChipsDeControl(
        prefijo: 'lv_ver',
        opciones: [for (final (k, nombre) in LavadosPanelEstado.vistas) (clave: k, nombre: nombre, n: 0)],
        elegida: _e.ver,
        alElegir: _e.elegirVer,
      ),
      const SizedBox(height: 12),
      if (_e.enHistorial) ...[
        SelectorDeCarro(key: const ValueKey('lv_vehiculo'), vehiculos: widget.vehiculos, valor: _e.vehiculo, alElegir: _e.elegirVehiculo),
        const SizedBox(height: 14),
      ],
      if (error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: ErrorTocable(error, alTocar: _e.cargar, conDatos: datos != null)),
      ...(_e.enHistorial ? _historial() : _carros()),
    ];
    return Scaffold(
      backgroundColor: cv.suelo,
      body: SafeArea(
        child: Column(
          children: [
            CabeceraControl(titulo: 'Lavado', sub: 'Cada carro, cada ${_e.cada} días'),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _e.cargar,
                child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 32), children: hijos),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Cada carro ─────────────────────────────────────────────

  List<Widget> _carros() {
    // Sin datos: los huecos mientras llegan; si no llegaron, el error de arriba basta.
    if (_e.carros == null) return [if (_e.cargando || _e.error == null) const HuesosDeLista(alto: 92)];
    final lista = _e.carrosOrdenados;
    if (lista.isEmpty) return const [CajaVacia(titulo: 'No hay vehículos activos', texto: 'Se agregan en Control de vehículos.')];
    return [
      _resumen(),
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 14),
        child: Text(
          'Cada carro se lava cada ${_e.cada} días, desde el día de su último lavado. Se hace desde el chat, con la herramienta «Lavado de carro»: 4 fotos antes y 4 después.',
          style: TextStyle(fontSize: 13, color: cv.gris, height: 1.4),
        ),
      ),
      for (final v in lista) _carro(v),
    ];
  }

  Widget _resumen() {
    final r = _e.resumen;
    final total = aInt(r['total']);
    if (total == 0) return const SizedBox.shrink();
    final vencidos = aInt(r['vencidos']), toca = aInt(r['toca']), enCurso = aInt(r['en_curso']), pronto = aInt(r['pronto']), alDia = aInt(r['al_dia']);
    final ya = vencidos + toca, bien = alDia + pronto;
    final chips = [
      if (vencidos > 0) PastillaControl(plural(vencidos, 'vencido', 'vencidos'), TonoControl.rojo),
      if (toca > 0) PastillaControl('$toca le toca hoy', TonoControl.ambar),
      if (enCurso > 0) PastillaControl('$enCurso lavándose', TonoControl.azul),
      if (pronto > 0) PastillaControl('$pronto en 1 o 2 días', TonoControl.ambar),
      if (alDia > 0) PastillaControl('$alDia al día', TonoControl.verde),
    ];
    return CajaControl(
      key: const ValueKey('lv_resumen'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(ya > 0 ? plural(ya, 'carro por lavar ya', 'carros por lavar ya') : 'Todos con su lavado al día',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: cv.tinta)),
              ),
              Text('$bien de $total al día', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: cv.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
          Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: BarraDeAvance(bien / total)),
          Wrap(spacing: 6, runSpacing: 6, children: chips),
        ],
      ),
    );
  }

  /// Un carro: su estado (el icono, el chip y el anillo), el último lavado o el que está en curso, cuándo le toca y la
  /// tira de sus 10 días; y los botones del último lavado y de todos los suyos.
  Widget _carro(Map<String, dynamic> v) {
    final id = aInt(v['id']);
    final estado = aTexto(v['estado']);
    final dias = aInt(v['dias']);
    final c = v['en_curso'] is Map ? aMapa(v['en_curso']) : null;
    final u = v['ultimo'] is Map ? aMapa(v['ultimo']) : null;
    final lavados = aInt(v['lavados']);
    final (tono, icono) = switch (estado) {
      'vencido' => (TonoControl.rojo, 'alerta'),
      'toca' => (TonoControl.ambar, 'reloj'),
      'en_curso' => (TonoControl.azul, 'gota'),
      'pronto' => (TonoControl.ambar, 'reloj'),
      _ => (TonoControl.neutro, 'check'),
    };
    final (chip, tonoChip) = switch (estado) {
      'en_curso' => ('Lavándose', TonoControl.azul),
      'vencido' => ('Vencido hace ${plural(-dias, 'día', 'días')}', TonoControl.rojo),
      'toca' => ('Le toca hoy', TonoControl.ambar),
      'pronto' => ('En ${plural(dias, 'día', 'días')}', TonoControl.ambar),
      _ => ('Al día · en ${plural(dias, 'día', 'días')}', TonoControl.verde),
    };
    final String detalle;
    if (c != null) {
      final por = aTexto(c['por']);
      final cuando = aTexto(c['fecha']) == _e.hoy ? aTexto(c['hora']) : diaCortoConSemana(aTexto(c['fecha']), _e.hoy);
      detalle = 'Lo empezó ${por.isEmpty ? '—' : por} $cuando, faltan las fotos de después';
    } else {
      final ultimo = u != null ? 'Último: ${diaCortoConSemana(aTexto(u['fecha']), _e.hoy)}${aTexto(u['por']).isEmpty ? '' : ' · ${aTexto(u['por'])}'}' : 'Sin lavados todavía';
      detalle = estado == 'toca' ? ultimo : '$ultimo · ${dias < 0 ? 'le tocaba el' : 'le toca el'} ${diaCortoConSemana(aTexto(v['vence']), _e.hoy)}';
    }
    final anillo = switch (estado) { 'vencido' => tonoDe(TonoControl.rojo).borde, 'en_curso' => tonoDe(TonoControl.azul).borde, _ => null };
    return Container(
      key: ValueKey('lv_carro_$id'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(color: cv.papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: anillo ?? cv.linea, width: anillo == null ? 1 : 1.5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // El chip va debajo del nombre y no a su lado: en un teléfono de 360 el nombre se quedaba en la mitad.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconoEnCaja(iconoControl(icono), tono, lado: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _nombre(v),
                    Padding(padding: const EdgeInsets.only(top: 5), child: PastillaControl(chip, tonoChip)),
                    Padding(padding: const EdgeInsets.only(top: 6), child: Text(detalle, style: TextStyle(fontSize: 12.5, color: cv.gris, height: 1.35))),
                    if (estado != 'en_curso') Padding(padding: const EdgeInsets.only(top: 8), child: _Tira(estado: estado, dias: dias, cada: _e.cada)),
                  ],
                ),
              ),
            ],
          ),
          if (u != null || lavados > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  if (u != null) Expanded(child: _boton('lv_ultimo_$id', 'Último lavado', () => _verLavado(aInt(u['id'])))),
                  if (u != null && lavados > 1) const SizedBox(width: 8),
                  if (lavados > 1) Expanded(child: _boton('lv_suyos_$id', 'Sus $lavados lavados', () => _e.lavadosDe(id))),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _boton(String clave, String texto, VoidCallback alTocar) => OutlinedButton(
        key: ValueKey(clave),
        onPressed: alTocar,
        style: OutlinedButton.styleFrom(
          foregroundColor: cv.tinta,
          minimumSize: const Size.fromHeight(44),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          side: BorderSide(color: cv.linea, width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
      );

  Widget _nombre(Map<String, dynamic> v) => Text.rich(
        TextSpan(children: [
          TextSpan(text: aTexto(v['nombre']).isEmpty ? 'Vehículo' : aTexto(v['nombre'])),
          if (aTexto(v['placa']).isNotEmpty) TextSpan(text: '  ${aTexto(v['placa'])}', style: TextStyle(fontSize: 12, letterSpacing: 0.6, color: cv.suave)),
        ]),
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: cv.tinta, height: 1.25),
      );

  // ── Los lavados ────────────────────────────────────────────

  List<Widget> _historial() {
    final h = _e.historial;
    if (h == null) return [if (_e.cargando || _e.error == null) const HuesosDeLista(alto: 132)];
    final lista = _e.lavados;
    if (lista.isEmpty) {
      return [const CajaVacia(titulo: 'Sin lavados en estos días', texto: 'Se hacen desde el chat, con la herramienta «Lavado de carro».')];
    }
    final out = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
        child: Text(
          '${plural(lista.length, 'lavado', 'lavados')} del ${fechaCorta(aTexto(h['desde']))} al ${fechaCorta(aTexto(h['hasta']))}. Toca uno para ver sus 8 fotos.',
          style: TextStyle(fontSize: 13, color: cv.gris, height: 1.4),
        ),
      ),
    ];
    var dia = '';
    for (final l in lista) {
      final f = aTexto(l['fecha']);
      if (f != dia) {
        dia = f;
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(2, 12, 2, 8),
          child: Text(conMayuscula(diaRelativo(f, _e.hoy)), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: cv.suave)),
        ));
      }
      out.add(_lavado(l));
    }
    return out;
  }

  Widget _lavado(Map<String, dynamic> l) {
    final id = aInt(l['id']);
    final v = aMapa(l['vehiculo']);
    final vistas = vistasDelCarro(l['vistas']);
    final p = vistas.isEmpty ? null : vistas.first;
    final obs = aTexto(l['observacion']).trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Apretable(
        key: ValueKey('lv_lavado_$id'),
        escala: 0.985,
        alTocar: () => _verLavado(id),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconoEnCaja(iconoControl('check'), TonoControl.verde, lado: 40),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _nombre(v),
                        Text(
                          [aTexto(l['hora']), if (aTexto(l['por']).isNotEmpty) aTexto(l['por']), 'tardó ${tardo(aInt(l['minutos']))}'].join(' · '),
                          style: TextStyle(fontSize: 12.5, color: cv.gris),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (p != null && (p.antes.isNotEmpty || p.despues.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      Expanded(child: AspectRatio(aspectRatio: 16 / 9, child: Miniatura(p.antes, rotulo: p.antes.isEmpty ? '' : 'Antes', radio: 10))),
                      const SizedBox(width: 6),
                      Expanded(child: AspectRatio(aspectRatio: 16 / 9, child: Miniatura(p.despues, rotulo: p.despues.isEmpty ? '' : 'Después', despues: true, radio: 10))),
                    ],
                  ),
                ),
              if (obs.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: 'Observación: ', style: TextStyle(fontWeight: FontWeight.w700, color: cv.tinta)),
                      TextSpan(text: obs),
                    ]),
                    style: TextStyle(fontSize: 13, color: cv.suave, height: 1.45),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Los días del ciclo de un carro (`.lv-ciclo` de la web): uno por día de los 10, encendidos los que ya pasaron desde su
/// último lavado; en ámbar si le toca pronto u hoy, todo en rojo si venció.
class _Tira extends StatelessWidget {
  const _Tira({required this.estado, required this.dias, required this.cada});

  final String estado;
  final int dias;
  final int cada;

  @override
  Widget build(BuildContext context) {
    final n = cada < 1 ? 10 : cada;
    final pasados = (n - dias).clamp(0, n);
    final encendido = pal.claro(switch (estado) {
      'vencido' => const Color(0xFFFCA5A5),
      'pronto' || 'toca' => const Color(0xFFFCD34D),
      _ => const Color(0xFF86EFAC),
    });
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Row(
          children: [
            for (var k = 0; k < n; k++)
              Expanded(
                child: Container(
                  height: 4,
                  margin: EdgeInsets.only(right: k < n - 1 ? 2 : 0),
                  decoration: BoxDecoration(color: estado == 'vencido' || k < pasados ? encendido : cv.linea, borderRadius: BorderRadius.circular(2)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// La hoja de un lavado terminado (`verLavado` de la web): las 4 vistas con su antes y su después lado a lado, la
/// observación, quién lo hizo, cuándo empezó y terminó, cuánto tardó y cuándo le toca el próximo.
Future<void> abrirDetalleLavado(BuildContext context, Api api, int id, {String hoy = ''}) =>
    abrirHojaControl<void>(context, builder: (_) => _HojaLavado(api: api, id: id, hoy: hoy));

class _HojaLavado extends StatefulWidget {
  const _HojaLavado({required this.api, required this.id, required this.hoy});

  final Api api;
  final int id;
  final String hoy;

  @override
  State<_HojaLavado> createState() => _HojaLavadoState();
}

class _HojaLavadoState extends State<_HojaLavado> {
  Map<String, dynamic>? _l;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    if (_error != null) setState(() => _error = null);
    try {
      final l = await detalleDeLavado(widget.api, widget.id);
      if (mounted) setState(() => _l = l);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    if (l == null) return CargandoFicha(error: _error, alReintentar: _cargar);
    final fecha = aTexto(l['fecha']), hora = aTexto(l['hora']);
    final inicio = aMapa(l['inicio']);
    final empezo = aTexto(l['empezo']).trim(), por = aTexto(l['por']).trim();
    final obs = aTexto(l['observacion']).trim();
    final proximo = aTexto(l['proximo']);
    return HojaControl(
      titulo: nombreYPlaca(aMapa(l['vehiculo'])),
      sub: 'Lavado ${diaRelativo(fecha, widget.hoy).toLowerCase()}, $hora',
      hijos: [
        BloqueHoja(titulo: 'Antes y después', child: TablaAntesDespues(vistas: vistasDelCarro(l['vistas']), titulo: 'Lavado', prefijo: 'lv_det')),
        if (obs.isNotEmpty) BloqueHoja(titulo: 'Observación', child: TextoEnCaja(obs)),
        DatosControl([
          ('Lavado por', empezo.isNotEmpty ? '$empezo lo empezó · ${por.isEmpty ? '—' : por} lo terminó' : (por.isEmpty ? '—' : por)),
          ('Empezó', '${aTexto(inicio['fecha']).isEmpty || aTexto(inicio['fecha']) == fecha ? '' : '${fechaCorta(aTexto(inicio['fecha']))}, '}${aTexto(inicio['hora'])}'),
          ('Terminó', '$hora · tardó ${tardo(aInt(l['minutos']))}'),
          if (proximo.isNotEmpty) ('El próximo', diaRelativo(proximo, widget.hoy)),
        ]),
      ],
    );
  }
}
