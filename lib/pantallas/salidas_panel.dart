import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/bitacora_estado.dart' show TonoControl, plural;
import '../estado/lavados_salidas_estado.dart';
import '../modelos/util.dart';
import '../ui/control_vehiculo_comun.dart';
import '../ui/ficha_comun.dart' show CargandoFicha;
import '../ui/vistas_del_carro.dart';

// «Salidas» del control diario de vehículo (app 0.9.43, 18 nov 2026): las que se marcan desde el chat con «Marcar salida»
// —el carro, a dónde va y sus 4 fotos— (`App\Vehiculos\Diario\Salida::dia`), día por día con ‹ › (nunca uno que no ha
// llegado) y por carro, en la misma línea de tiempo de la bitácora, con el detalle en la hoja. La web las enseña en su
// bitácora; aquí, además, tienen su pantalla en «Más» para mirar cualquier día de un carro.

class SalidasPanelPantalla extends StatefulWidget {
  const SalidasPanelPantalla({super.key, required this.api, this.hoy = '', this.vehiculos = const [], this.estado, this.ahora});

  final Api api;
  final String hoy;

  /// Los carros del filtro (`vehiculos` del inicio del panel).
  final List<Map<String, dynamic>> vehiculos;

  /// Para las pruebas.
  final SalidasPanelEstado? estado;

  /// El reloj del teléfono (para las pruebas; si no, `DateTime.now`).
  final DateTime Function()? ahora;

  @override
  State<SalidasPanelPantalla> createState() => _SalidasPanelPantallaState();
}

class _SalidasPanelPantallaState extends State<SalidasPanelPantalla> {
  late final SalidasPanelEstado _e = widget.estado ?? SalidasPanelEstado(widget.api, hoy: widget.hoy);
  late final VigiaDelDia _vigia;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.cargar();
    // Abierta pasada la medianoche, el «hoy» pasa solo al día nuevo (como la bitácora).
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

  Future<void> _elegirDia() async {
    final hoy = DateTime.tryParse(_e.hoy) ?? DateTime.now();
    final actual = DateTime.tryParse(_e.fecha) ?? hoy;
    final d = await showDatePicker(
      context: context,
      initialDate: actual.isAfter(hoy) ? hoy : actual,
      firstDate: DateTime(hoy.year - 2),
      lastDate: hoy,
      helpText: 'Ver las salidas del día',
    );
    if (d == null || !mounted) return;
    await _e.irA(d);
  }

  @override
  Widget build(BuildContext context) {
    final (titulo, sub) = textoDelDia(_e.fecha, _e.hoy);
    final hijos = <Widget>[
      NavegadorDeDias(
        prefijo: 'sv_dia',
        titulo: titulo,
        sub: sub,
        alAntes: () => _e.moverDia(-1),
        alDespues: _e.puedeAvanzar ? () => _e.moverDia(1) : null,
        alElegir: _elegirDia,
        cargando: _e.cargando && _e.datos != null,
      ),
      const SizedBox(height: 10),
      SelectorDeCarro(key: const ValueKey('sv_vehiculo'), vehiculos: widget.vehiculos, valor: _e.vehiculo, alElegir: _e.elegirVehiculo),
      ..._cuerpo(),
    ];
    return Scaffold(
      backgroundColor: cv.suelo,
      body: SafeArea(
        child: Column(
          children: [
            const CabeceraControl(titulo: 'Salidas', sub: 'A dónde salió cada carro, día por día'),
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

  List<Widget> _cuerpo() {
    // Un fallo de carga se ve siempre: también sobre un día vacío o el de la vez anterior.
    final error = _e.error != null && !_e.cargando ? _e.error : null;
    final aviso = [
      if (error != null) Padding(padding: const EdgeInsets.only(top: 14), child: ErrorTocable(error, alTocar: _e.cargar, conDatos: _e.datos != null)),
    ];
    if (_e.datos == null) {
      return [...aviso, if (error == null) ...[const SizedBox(height: 14), const HuesosDeLista(alto: 84)]];
    }
    final lista = _e.salidas;
    if (lista.isEmpty) {
      final uno = _e.vehiculo > 0;
      return [
        ...aviso,
        const SizedBox(height: 14),
        CajaVacia(
          titulo: _e.esHoy ? (uno ? 'Este carro no ha salido hoy' : 'Ningún carro ha salido hoy') : (uno ? 'Ese día no salió este carro' : 'Ese día no salió ningún carro'),
          texto: 'Las salidas se marcan desde el chat, con la herramienta «Marcar salida»: a dónde va y sus 4 fotos.',
        ),
      ];
    }
    final r = _e.resumen;
    final salidas = aInt(r['salidas']) > 0 ? aInt(r['salidas']) : lista.length;
    return [
      ...aviso,
      TituloControl(plural(salidas, 'salida', 'salidas'), cuenta: aInt(r['carros']) > 0 ? plural(aInt(r['carros']), 'carro', 'carros') : '', arriba: 18),
      for (final (i, s) in lista.indexed)
        FilaDeLinea(
          hora: aTexto(s['hora']),
          tono: TonoControl.azul,
          icono: iconoControl('salir'),
          ultima: i == lista.length - 1,
          tarjeta: tarjetaDeSalida(s, alTocar: () => abrirDetalleSalida(context, widget.api, aInt(s['id']), hoy: _e.hoy), clave: 'sv_salida_${aInt(s['id'])}'),
        ),
    ];
  }
}

/// La tarjeta de una salida en una línea de tiempo: «Salió», el carro, a dónde va, quién la marcó (y su observación) y la
/// primera de sus 4 fotos. La misma en la bitácora y en «Salidas».
Widget tarjetaDeSalida(Map<String, dynamic> s, {required VoidCallback alTocar, required String clave}) {
  final por = aTexto(s['por']).trim(), obs = aTexto(s['observacion']).trim();
  final vistas = vistasDelCarro(s['vistas']);
  final foto = vistas.map((v) => v.foto).firstWhere((u) => u.isNotEmpty, orElse: () => '');
  final linea = [if (por.isNotEmpty) por, if (obs.isNotEmpty) obs].join(' · ');
  return TarjetaDeEvento(
    key: ValueKey(clave),
    que: 'Salió',
    tono: TonoControl.azul,
    vehiculo: aMapa(s['vehiculo']),
    destino: aTexto(s['destino']).trim(),
    linea: linea.isEmpty ? null : TextSpan(text: linea),
    fotos: [if (foto.isNotEmpty) Miniatura(foto, ancho: 52, alto: 52)],
    alTocar: alTocar,
  );
}

/// La hoja de una salida (`verSalida` de la web): a dónde va, en grande; sus 4 fotos en la cuadrícula de las vistas del
/// carro; la observación; quién la marcó y a qué hora.
Future<void> abrirDetalleSalida(BuildContext context, Api api, int id, {String hoy = ''}) =>
    abrirHojaControl<void>(context, builder: (_) => _HojaSalida(api: api, id: id, hoy: hoy));

class _HojaSalida extends StatefulWidget {
  const _HojaSalida({required this.api, required this.id, required this.hoy});

  final Api api;
  final int id;
  final String hoy;

  @override
  State<_HojaSalida> createState() => _HojaSalidaState();
}

class _HojaSalidaState extends State<_HojaSalida> {
  Map<String, dynamic>? _s;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    if (_error != null) setState(() => _error = null);
    try {
      final s = await detalleDeSalida(widget.api, widget.id);
      if (mounted) setState(() => _s = s);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return CargandoFicha(error: _error, alReintentar: _cargar);
    final hora = aTexto(s['hora']);
    final por = aTexto(s['por']).trim(), obs = aTexto(s['observacion']).trim();
    final vistas = vistasDelCarro(s['vistas']);
    return HojaControl(
      titulo: nombreYPlaca(aMapa(s['vehiculo'])),
      sub: 'Salió ${diaRelativo(aTexto(s['fecha']), widget.hoy).toLowerCase()}, $hora',
      hijos: [
        BloqueHoja(
          titulo: 'A dónde va',
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.place_outlined, size: 22, color: cv.acento)),
              const SizedBox(width: 8),
              Expanded(child: Text(aTexto(s['destino']), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: cv.tinta, height: 1.2))),
            ],
          ),
        ),
        if (vistas.any((v) => v.foto.isNotEmpty))
          BloqueHoja(titulo: 'Las 4 fotos de la salida', child: CuadriculaDeVistas(vistas: vistas, titulo: 'Salida', prefijo: 'sv_det')),
        if (obs.isNotEmpty) BloqueHoja(titulo: 'Observación', child: TextoEnCaja(obs)),
        DatosControl([('Marcada por', por.isEmpty ? '—' : por), ('Hora', hora)]),
      ],
    );
  }
}
