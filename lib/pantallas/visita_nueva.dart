import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../api/pos_offline.dart';
import '../api/visitas_offline.dart';
import '../asistencia/reloj_servidor.dart';
import '../estado/app_estado.dart';
import '../estado/visita_estado.dart';
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';
import '../estado/cobro_estado.dart' show ClienteCobro;
import 'cobro.dart';
import 'pos_solicitud.dart';
import '../ui/apariencia.dart';

/// La cámara o la galería del teléfono: la ruta de la foto, o null si no se tomó. Las pruebas ponen la suya.
typedef TomarFotoVisita = Future<String?> Function(ImageSource fuente);

/// La visita a un cliente, paso a paso (el asistente de `rutas/chat`, fase 6): la ubicación es obligatoria y va
/// primero, luego la llegada con la clase de visita, una pantalla por categoría de la plantilla, las fotos, lo que se
/// hizo con el cliente y el cierre. Devuelve true si quedó guardada.
///
/// Su borrador (29 oct 2026) va en el almacén del teléfono y con el usuario de la sesión, si no se dan otros.
Future<bool?> abrirVisita(
  BuildContext context,
  Api api, {
  required int cliente,
  int parada = 0,
  int ruta = 0,
  int conv = 0,
  LeerGps? leerGps,
  AlmacenLocal? local,
  int? miId,
  TomarFotoVisita? tomarFoto,
  ColaVisitasOffline? colaVisitas,
  RelojServidor? relojServidor,
  Map<String, dynamic>? clienteRespaldo,
}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push(MaterialPageRoute<bool>(
    builder: (_) => VisitaPantalla(
      api: api,
      cliente: cliente,
      parada: parada,
      ruta: ruta,
      conv: conv,
      leerGps: leerGps,
      local: local ?? app?.local,
      miId: miId ?? app?.arranque?.usuarioId ?? 0,
      tomarFoto: tomarFoto,
      colaVisitas: colaVisitas ?? app?.colaVisitas,
      relojServidor: relojServidor ?? app?.relojServidor,
      clienteRespaldo: clienteRespaldo,
    ),
  ));
}

const _verde = Color(0xFF13753C);
const _ambar = Color(0xFF93540A);
const _rojo = Color(0xFFB42318);
const _azul = Color(0xFF1D4ED8);
const _fondoOk = Color(0xFFE7F6ED);
const _fondoAviso = Color(0xFFFFF4E2);
const _fondoMal = Color(0xFFFDEEED);
const _fondoInfo = Color(0xFFE9EFF9);

const _meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

/// «22 oct 2026» (`corta` de la web).
String _corta(String ymd) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(ymd);
  return m == null ? ymd : '${int.parse(m.group(3)!)} ${_meses[int.parse(m.group(2)!) - 1]} ${m.group(1)}';
}

class VisitaPantalla extends StatefulWidget {
  const VisitaPantalla({
    super.key,
    required this.api,
    required this.cliente,
    this.parada = 0,
    this.ruta = 0,
    this.conv = 0,
    this.leerGps,
    this.local,
    this.miId = 0,
    this.tomarFoto,
    this.colaVisitas,
    this.relojServidor,
    this.clienteRespaldo,
  });

  final Api api;
  final int cliente;
  final int parada;
  final int ruta;
  final int conv;
  final LeerGps? leerGps;

  /// Dónde va el borrador y de quién es (29 oct 2026): sin los dos, sin borrador, como antes.
  final AlmacenLocal? local;
  final int miId;

  /// La cámara o la galería; null = las del teléfono.
  final TomarFotoVisita? tomarFoto;
  final ColaVisitasOffline? colaVisitas;
  final RelojServidor? relojServidor;
  final Map<String, dynamic>? clienteRespaldo;

  @override
  State<VisitaPantalla> createState() => _VisitaPantallaState();
}

class _VisitaPantallaState extends State<VisitaPantalla> with WidgetsBindingObserver {
  late final VisitaEstado _v = VisitaEstado(
    api: widget.api,
    clienteId: widget.cliente,
    parada: widget.parada,
    rutaId: widget.ruta,
    conv: widget.conv,
    leerGps: widget.leerGps,
    local: widget.local,
    miId: widget.miId,
    colaVisitas: widget.colaVisitas,
    relojServidor: widget.relojServidor,
    clienteRespaldo: widget.clienteRespaldo,
  );
  final _scroll = ScrollController();
  final _historial = <int>[];
  final _controles = <String, TextEditingController>{};
  final _errFactura = <int, String>{};
  final _guardandoFactura = <int>{};
  List<String> _errores = const [];
  bool _marcar = false;
  bool _enDescuento = false;
  bool _convirtiendo = false;
  double _progreso = 0;

  // El descuento especial, mientras se escribe.
  bool _deAplica = false;
  String? _deError;
  bool _deGuardando = false;

  /// Mientras sale «Tienes una visita a medias», detrás no gira nada.
  bool _preguntando = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _v.addListener(_alCambiar);
    _v.deLaPantalla = _borradorDeLaPantalla;
    _abrir();
  }

  /// Con una visita a medias de este cliente (29 oct 2026), primero la pregunta de siempre; luego se carga. Sin
  /// borrador, se carga ya, como antes.
  Future<void> _abrir() async {
    final b = _v.borrador == null ? null : await _v.leerBorrador();
    if (!mounted) return;
    if (b != null) {
      setState(() => _preguntando = true);
      final seguir = await preguntarSiSeguirBorrador(context, titulo: 'una visita');
      if (!mounted) return;
      setState(() => _preguntando = false);
      if (seguir) {
        _v.seguirBorrador(b);
      } else {
        _v.descartarBorrador();
      }
    }
    _v.activarBorrador();
    await _v.cargar();
  }

  /// Lo de la pantalla que va en el borrador: el camino de «Atrás» y lo escrito (aún sin guardar) en las observaciones
  /// de las facturas vencidas.
  Map<String, dynamic> _borradorDeLaPantalla() => {
        'historial': [for (final i in _historial) if (i >= 0 && i < _v.pasos.length) _v.pasos[i]],
        'facturas': {
          for (final f in _v.facturasVencidas)
            if ((_controles['fv-${f.id}']?.text ?? '').trim().isNotEmpty) '${f.id}': _controles['fv-${f.id}']!.text,
        },
      };

  void _restaurarPantalla(Map<String, dynamic> p) {
    final camino = p['historial'] is List ? (p['historial'] as List).map((k) => _v.pasos.indexOf(aTexto(k))) : const <int>[];
    _historial
      ..clear()
      ..addAll(camino.where((i) => i >= 0 && i < _v.paso));
    for (final e in aMapa(p['facturas']).entries) {
      _control('fv-${e.key}', '').text = aTexto(e.value);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _v.removeListener(_alCambiar);
    _v.dispose();
    for (final c in _controles.values) {
      c.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _alCambiar() {
    // Al seguir un borrador, lo suyo de la pantalla llega con la visita ya montada.
    final guardado = _v.tomarPantallaGuardada();
    if (guardado != null) _restaurarPantalla(guardado);
    if (mounted) setState(() {});
  }

  /// Al volver de Ajustes la ubicación se vuelve a pedir sola, y al volver del navegador (un pedido o un cobro hecho en
  /// la web) se trae lo que quedó registrado en la visita. Al irse (la cámara, el navegador), lo pendiente del borrador
  /// se guarda ya: Android puede cerrar la app mientras tanto.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _v.guardarBorradorYa();
      return;
    }
    if (_v.datos == null) return;
    if (!_v.hayGps && _v.geo.estado != 'buscando') _v.pedirUbicacion(pedirPermiso: false);
    if (_v.clavePaso == 'acciones' || _v.clavePaso == 'cierre') _v.refrescarComprobantes();
  }

  TextEditingController _control(String clave, String inicial) => _controles.putIfAbsent(clave, () => TextEditingController(text: inicial));

  void _limpiar() {
    _errores = const [];
    _marcar = false;
    _enDescuento = false;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _siguiente() {
    _historial.add(_v.paso);
    _limpiar();
    _v.siguiente();
  }

  void _irA(String clave) {
    _historial.add(_v.paso);
    _limpiar();
    _v.irA(clave);
  }

  Future<void> _empezar(String clase) async {
    final antes = _v.paso;
    await _v.empezar(clase);
    if (_v.paso != antes) _historial.add(antes);
    _limpiar();
    _alCambiar();
  }

  void _atras() {
    if (_enDescuento) {
      setState(() => _enDescuento = false);
      return;
    }
    if (_historial.isEmpty) {
      _salir();
      return;
    }
    _limpiar();
    _v.paso = _historial.removeLast();
    _v.cambio();
  }

  Future<void> _salir() async {
    if (_v.guardada || _v.paso == 0 || _v.datos == null) {
      Navigator.of(context).pop(false);
      return;
    }
    final guarda = _v.borrador != null && _v.valeLaPena;
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Salir de la visita?'),
        content: Text(guarda
            ? 'Lo que llenaste queda guardado en este teléfono: si vuelves a abrir la visita de este cliente desde este chat, puedes seguirla (el pedido o cobro que ya hiciste también quedan).'
            : 'Lo que llenaste aquí no se guarda (el pedido o cobro que ya hiciste sí quedan).'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Seguir en la visita')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Salir')),
        ],
      ),
    );
    if (si == true && mounted) Navigator.of(context).pop(false);
  }

  void _mostrarErrores(List<String> e) {
    setState(() {
      _errores = e;
      _marcar = true;
    });
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  String get _etiquetaPaso {
    final k = _v.clavePaso;
    if (k.startsWith('cat')) return 'Evaluación: ${_v.cats[int.parse(k.substring(3))].nombre}';
    return const {'ubicacion': 'Ubicación', 'llegada': 'Llegada', 'fotos': 'Fotos', 'acciones': 'Pedido, cotización o cobro', 'cierre': 'Cierre'}[k] ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final cargada = _v.datos != null && _v.pasos.isNotEmpty;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _atras();
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.fondo,
          surfaceTintColor: Colors.white,
          foregroundColor: pal.tinta,
          titleSpacing: 0,
          leading: IconButton(tooltip: 'Atrás', onPressed: _atras, icon: const Icon(Icons.arrow_back_rounded)),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(cargada ? aTexto(_v.cliente['nombre']) : 'Visita', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              if (cargada) Text('Paso ${_v.paso + 1} de ${_v.pasos.length} · $_etiquetaPaso', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ],
          ),
          actions: [IconButton(tooltip: 'Cerrar la visita', onPressed: _salir, icon: const Icon(Icons.close_rounded))],
          bottom: cargada
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(8),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                    child: Row(
                      children: [
                        for (var i = 0; i < _v.pasos.length; i++)
                          Expanded(
                            child: Container(
                              height: 3,
                              margin: const EdgeInsets.symmetric(horizontal: 1.5),
                              decoration: BoxDecoration(
                                color: i < _v.paso ? _verde : (i == _v.paso ? azulGhm : pal.borde),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              : null,
        ),
        body: !cargada
            ? (_preguntando ? const SizedBox.shrink() : CargandoFicha(error: _v.error, alReintentar: _v.error == null ? null : _v.cargar))
            : ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                children: [
                  if (_v.modoOffline)
                    const _Aviso(
                      '📡 Sin conexión: puedes hacer la visita completa (GPS y fotos); se guardará con la hora real y subirá sola al volver internet.',
                      tono: _Tono.aviso,
                    ),
                  if (_errores.isNotEmpty) _CajaErrores(_errores),
                  ..._cuerpo(),
                ],
              ),
        bottomNavigationBar: cargada ? _pie() : null,
      ),
    );
  }

  List<Widget> _cuerpo() {
    final k = _v.clavePaso;
    if (k == 'ubicacion') return _pasoUbicacion();
    if (k == 'llegada') return _pasoLlegada();
    if (k.startsWith('cat')) return _pasoCategoria(int.parse(k.substring(3)));
    if (k == 'fotos') return _pasoFotos();
    if (k == 'acciones') return _enDescuento ? _pasoDescuento() : _pasoAcciones();
    return _pasoCierre();
  }

  Widget _pie() {
    final k = _v.clavePaso;
    final cancelar = OutlinedButton(onPressed: _salir, child: const Text('Cancelar'));
    final atras = OutlinedButton(onPressed: _atras, child: const Text('‹ Atrás'));
    Widget? principal;
    Widget izquierda = atras;
    String? nota;
    if (k == 'ubicacion') {
      izquierda = cancelar;
      if (!_v.hayGps) {
        nota = 'Activa la ubicación para continuar';
      } else if (_v.confirmo == null) {
        nota = 'Contesta para continuar';
      } else {
        principal = _Boton('Continuar ›', _siguiente);
      }
    } else if (k == 'llegada') {
      izquierda = cancelar;
    } else if (k.startsWith('cat')) {
      principal = _Boton('Siguiente ›', () => _pasarCategoria(int.parse(k.substring(3))));
    } else if (k == 'fotos') {
      principal = _Boton(_v.tipo == 'no_estaba' ? 'Ir al cierre ›' : 'Siguiente ›', _pasarFotos);
    } else if (k == 'acciones') {
      principal = _enDescuento
          ? _Boton(_deGuardando ? 'Guardando…' : 'Guardar descuento', _deGuardando ? null : _guardarDescuento)
          : _Boton('Ir al cierre ›', _siguiente);
    } else {
      principal = _Boton(
        _v.guardando ? (_progreso > 0 && _progreso < 1 ? '⏳ Subiendo ${(_progreso * 100).round()} %' : '⏳ Guardando…') : '💾 Guardar visita',
        _v.guardando ? null : _guardar,
        color: _verde,
      );
    }
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
        child: Row(
          children: [
            izquierda,
            const SizedBox(width: 10),
            if (nota != null) Expanded(child: Text(nota, style: TextStyle(fontSize: 13, color: pal.gris))),
            if (principal != null) Expanded(child: principal),
          ],
        ),
      ),
    );
  }

  // ── Paso: ubicación ──

  List<Widget> _pasoUbicacion() {
    final c = _v.cliente;
    final ficha = _Ficha(children: [
      _Dato('Cliente', aTexto(c['nombre'])),
      if (aTexto(c['direccion']).isNotEmpty) _Dato('Dirección', aTexto(c['direccion'])),
    ]);
    if (!_v.hayGps) {
      return [
        const _Titulo('📍 Activa la ubicación para empezar la visita'),
        const _Parrafo('La visita se registra con el lugar donde estás. Sin la ubicación del teléfono no se puede hacer.'),
        ficha,
        _cajaGps(),
      ];
    }
    final tiene = aBool(c['tiene_ubicacion']);
    return [
      const _Titulo('📍 ¿Estás en la ubicación de este cliente?'),
      _Parrafo(tiene
          ? 'Se comparará con la dirección que ya tiene guardada para dejar constancia de dónde se hizo la visita.'
          : 'Todavía no tiene dirección guardada. Si estás en su local, puedes dejarla fija con el botón de abajo.'),
      ficha,
      _cajaGps(),
      if (!tiene)
        _Opcion(
          icono: '📌',
          titulo: '¿Registrar la ubicación del cliente como ubicación fija?',
          texto: _v.guardarUbicacion
              ? 'Marcado: esta ubicación queda como su dirección de visita.'
              : 'Estás en su local y quieres dejar esta dirección fija. Desde la próxima visita se comprueba contra ella.',
          elegida: _v.guardarUbicacion,
          alTocar: _v.registrarUbicacionFija,
        ),
      _Opcion(
        icono: '✅',
        titulo: 'Sí, estoy aquí',
        texto: tiene ? 'Se comprueba contra su dirección guardada.' : 'Queda constancia, pero no se fija ninguna dirección.',
        elegida: _v.confirmo == true,
        alTocar: () => _v.contestarUbicacion(true),
      ),
      _Opcion(
        icono: '🚫',
        titulo: 'No, estoy en otro sitio',
        texto: 'Se registra con tu ubicación actual, sin guardarla como dirección del cliente.',
        elegida: _v.confirmo == false,
        alTocar: () => _v.contestarUbicacion(false),
      ),
      ..._detalleUbicacion(),
    ];
  }

  List<Widget> _detalleUbicacion() {
    if (_v.confirmo == null) return const [];
    if (_v.confirmo == false) {
      return const [_Aviso('No se fija como dirección del cliente. La visita queda registrada con tu ubicación actual.')];
    }
    if (aBool(_v.cliente['tiene_ubicacion'])) {
      final m = _v.metrosAlCliente();
      if (m == null) return const [_Aviso('Sin ubicación del teléfono todavía: no se puede comprobar si estás en la dirección del cliente.')];
      return [
        m <= _v.radio
            ? _Aviso('✅ Estás en la dirección del cliente (a $m m).', tono: _Tono.ok)
            : _Aviso('⚠️ Estás a $m m de la dirección guardada. La visita se registra igual, pero queda anotado que no se hizo en la dirección del cliente.'),
      ];
    }
    return [
      _v.guardarUbicacion
          ? const _Aviso('📍 Se guardará esta ubicación como la dirección fija de visita de este cliente.', tono: _Tono.ok)
          : const _Aviso('📍 Este cliente sigue sin dirección guardada. Si estás en su local, usa el botón de arriba.'),
      if (_v.guardarUbicacion && !aBool(_v.cliente['tiene_entrega'])) _entrega(),
    ];
  }

  /// ¿Esta misma es la dirección de entrega? Solo se pregunta cuando hay una de visita que ofrecerle.
  Widget _entrega() {
    if (_v.esEntrega == true) return const _Aviso('🚚 Se guardará también como dirección de entrega.', tono: _Tono.ok);
    if (_v.esEntrega == null) {
      return _Ficha(children: [
        Text('🚚 ¿Esta es la dirección de entrega de este cliente?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
        const SizedBox(height: 8),
        Row(
          children: [
            FilledButton(
              onPressed: () async {
                // Se pregunta otra vez a propósito: es a donde irá el camión, y un toque sin querer no debería fijarla.
                final si = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('¿Guardar como dirección de entrega?'),
                    content: const Text('¿Seguro que quieres guardar esta ubicación como la DIRECCIÓN DE ENTREGA del cliente?\n\n'
                        'Es a donde se le llevará la mercancía. Si no estás seguro, elige «No» y pídele la dirección.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('No')),
                      TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Sí, guardarla')),
                    ],
                  ),
                );
                if (si == true) _v.contestarEntrega(true);
              },
              style: FilledButton.styleFrom(backgroundColor: azulGhm),
              child: const Text('Sí'),
            ),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: () => _v.contestarEntrega(false), child: const Text('No')),
          ],
        ),
      ]);
    }
    return _Ficha(children: [
      Text('🚚 Pídele la dirección de entrega y pégala aquí', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
      const SizedBox(height: 4),
      Text(
        'El enlace de Google Maps del punto de entrega. Si no la tiene a mano, sigue igual: se le vuelve a pedir en la próxima visita y el cliente queda marcado como pendiente.',
        style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _control('link_entrega', _v.linkEntrega),
        keyboardType: TextInputType.url,
        decoration: _decoracion('https://maps.google.com/?q=...'),
        onChanged: (t) {
          _v.linkEntrega = t;
          _v.borradorPronto();
        },
      ),
    ]);
  }

  Widget _cajaGps() {
    final g = _v.geo;
    final (Color fondo, Color letra, String titulo, String? texto) = switch (g.estado) {
      'ok' => (_fondoOk, _verde, '📍 Ubicación registrada${g.precision != null ? ' (±${g.precision} m)' : ''}', null),
      'pedir' => (_fondoMal, _rojo, '📍 Falta darle permiso de ubicación a la app.', 'Toca «Activar ubicación» y, en la ventanita del teléfono, elige «Permitir».'),
      'denegada' => (_fondoMal, _rojo, '⚠️ La ubicación está bloqueada para la app en este teléfono.', 'Desde aquí no se puede activar: lo hace el teléfono. Así:'),
      'apagado' => (_fondoMal, _rojo, '⚠️ La ubicación del teléfono está apagada.', 'Enciéndela: baja la barra de arriba y toca 📍 Ubicación, o usa el botón.'),
      'fallo' => (_fondoMal, _rojo, '⚠️ No se pudo obtener la ubicación.', 'Si estás bajo techo, acércate a una puerta o ventana.'),
      _ => (const Color(0xFFF1F5F9), pal.gris, '📡 Obteniendo ubicación…', null),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(letra))),
          if (texto != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(texto, style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35))),
          if (g.estado == 'denegada') ...[
            const SizedBox(height: 6),
            Text('1. Toca «Abrir ajustes de la app».\n2. Permisos → Ubicación → «Permitir solo mientras se usa la app».\n3. Vuelve aquí: la visita sigue sola.',
                style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.45)),
          ],
          if (g.estado == 'pedir')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: FilledButton(onPressed: () => _v.pedirUbicacion(), style: FilledButton.styleFrom(backgroundColor: azulGhm), child: const Text('📍 Activar ubicación')),
            ),
          if (g.estado == 'denegada')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: FilledButton(onPressed: () => Geolocator.openAppSettings(), style: FilledButton.styleFrom(backgroundColor: azulGhm), child: const Text('Abrir ajustes de la app')),
            ),
          if (g.estado == 'apagado')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: FilledButton(onPressed: () => Geolocator.openLocationSettings(), style: FilledButton.styleFrom(backgroundColor: azulGhm), child: const Text('Encender la ubicación')),
            ),
          if (const ['denegada', 'apagado', 'fallo'].contains(g.estado))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(onPressed: () => _v.pedirUbicacion(pedirPermiso: false), child: const Text('🔄 Reintentar')),
            ),
        ],
      ),
    );
  }

  // ── Paso: llegada ──

  List<Widget> _pasoLlegada() {
    final c = _v.cliente;
    final u = _v.datos?['ultima'] is Map ? aMapa(_v.datos!['ultima']) : null;
    String vacio(String s) => s.isEmpty ? '—' : s;
    final resumen = _resumenUbicacion();
    return [
      _Titulo('📍 Llegaste a ${aTexto(c['nombre'])}'),
      const _Parrafo('Confirma la llegada y empieza la evaluación. Si el cliente no está, ciérrala directo con una nota.'),
      _Ficha(children: [
        Row(children: [Expanded(child: _Dato('CI / RIF', vacio(aTexto(c['ci'])))), Expanded(child: _Dato('Código', vacio(aTexto(c['codigo']))))]),
        Row(children: [Expanded(child: _Dato('Zona', vacio(aTexto(c['zona'])))), Expanded(child: _Dato('Vendedor', vacio(aTexto(c['vendedor']))))]),
        if (aTexto(c['direccion']).isNotEmpty) _Dato('Dirección', aTexto(c['direccion'])),
        if (aTexto(c['mobile']).isNotEmpty)
          GestureDetector(
            onTap: () => abrirEnlace(context, 'tel:${aTexto(c['mobile'])}'),
            child: _Dato('Teléfono', '📞 ${aTexto(c['mobile'])}', color: _azul),
          ),
      ]),
      if (u != null)
        _Aviso('La última vez fue el ${aTexto(u['fecha'])} (${aTexto(u['hace'])})${u['porcentaje'] != null ? ', con ${aInt(u['porcentaje'])}%' : ''}. Lo de ahora queda como visita nueva.', tono: _Tono.info),
      if (aTexto(_v.datos?['aviso_plantilla']).isNotEmpty) _Aviso(aTexto(_v.datos?['aviso_plantilla'])),
      _cajaGps(),
      if (resumen != null) resumen,
      if (_v.comprobantes.isNotEmpty) ...[
        Padding(padding: EdgeInsets.only(top: 4, bottom: 6), child: Text('🧾 Ya registrado en esta visita', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta))),
        ..._comprobantes(),
      ],
      const SizedBox(height: 6),
      _Opcion(icono: '✅', titulo: 'Iniciar visita con evaluación', texto: 'La visita de siempre: checklist, fotos y porcentaje.', alTocar: () => _empezar('evaluacion')),
      _Opcion(
        icono: '📝',
        titulo: 'Iniciar visita sin evaluación',
        texto: 'Sin repetir el checklist: una foto deja constancia de que lo visitaste. Puedes cobrar y tomar pedido igual.',
        alTocar: () => _empezar('sin_evaluacion'),
      ),
      _Opcion(icono: '🚫', titulo: 'No está presente / cerrado', texto: 'Pide una foto del local y la ubicación para dejarlo demostrado.', alTocar: () => _empezar('no_estaba')),
    ];
  }

  Widget? _resumenUbicacion() {
    if (_v.confirmo == null) return null;
    if (_v.confirmo == false) return const _Aviso('📍 Dijiste que no estás en la dirección del cliente.');
    if (aBool(_v.cliente['tiene_ubicacion'])) {
      final m = _v.metrosAlCliente();
      if (m == null) return null;
      return m <= _v.radio ? _Aviso('📍 En la dirección del cliente (a $m m).', tono: _Tono.ok) : _Aviso('📍 A $m m de su dirección: quedará anotado.');
    }
    return _v.guardarUbicacion
        ? const _Aviso('📍 Se guardará esta ubicación como su dirección de visita.', tono: _Tono.ok)
        : const _Aviso('📍 Este cliente sigue sin dirección guardada.');
  }

  // ── Pasos: una categoría por paso ──

  List<Widget> _pasoCategoria(int ci) {
    final cat = _v.cats[ci];
    return [
      Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: azulGhm, shape: BoxShape.circle),
            child: Text('${ci + 1}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(cat.nombre, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta))),
        ],
      ),
      const SizedBox(height: 6),
      _Parrafo('${cat.items.length} ${cat.items.length == 1 ? 'pregunta' : 'preguntas'}. Con fotos, cada una lleva su observación.'),
      for (var ii = 0; ii < cat.items.length; ii++) _pregunta(ci, ii, cat.items[ii]),
    ];
  }

  Widget _pregunta(int ci, int ii, ItemVisita it) {
    final falta = _marcar && _v.faltaEn(it);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: falta ? _rojo : pal.borde, width: falta ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(it.texto, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta, height: 1.3)),
          const SizedBox(height: 8),
          ...switch (it.tipo) {
            'puntuacion' => _puntuacion(ci, ii, it, falta),
            'si_no' => _siNo(ci, ii, it),
            _ => [_checklist(it)],
          },
        ],
      ),
    );
  }

  List<Widget> _puntuacion(int ci, int ii, ItemVisita it, bool falta) {
    return [
      Row(
        children: [
          IconButton.filledTonal(
            tooltip: 'Restar',
            onPressed: it.puntos > 0
                ? () {
                    it.puntos--;
                    _v.cambio();
                  }
                : null,
            icon: const Icon(Icons.remove_rounded),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: '${it.puntos}', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: pal.tinta)),
                TextSpan(text: ' / ${it.puntosMax}', style: TextStyle(fontSize: 14, color: pal.gris)),
              ]),
              textAlign: TextAlign.center,
            ),
          ),
          IconButton.filledTonal(
            tooltip: 'Sumar',
            onPressed: it.puntos < it.puntosMax
                ? () {
                    it.puntos++;
                    _v.cambio();
                  }
                : null,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _control('obs-$ci-$ii', it.observacion),
        textCapitalization: TextCapitalization.sentences,
        decoration: _decoracion('Observación (obligatoria)', mal: falta && it.observacion.trim().isEmpty),
        onChanged: (t) {
          it.observacion = t;
          if (_marcar) _v.cambio();
          _v.borradorPronto();
        },
      ),
    ];
  }

  List<Widget> _siNo(int ci, int ii, ItemVisita it) {
    Widget boton(String r, String texto) {
      final on = it.respuesta == r;
      return Expanded(
        child: Padding(
          padding: EdgeInsets.only(right: r == 'si' ? 6 : 0, left: r == 'no' ? 6 : 0),
          child: on
              ? FilledButton(onPressed: () {}, style: FilledButton.styleFrom(backgroundColor: r == 'si' ? _verde : _rojo), child: Text(texto))
              : OutlinedButton(
                  onPressed: () {
                    it.respuesta = r;
                    _v.cambio();
                  },
                  child: Text(texto),
                ),
        ),
      );
    }

    return [
      Row(children: [boton('si', 'Sí'), boton('no', 'No')]),
      if (it.esFacturaVencida) ..._facturasVencidas(),
      for (final cp in it.camposVisibles) ...[
        const SizedBox(height: 10),
        Text(cp.label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta2)),
        const SizedBox(height: 4),
        TextField(
          controller: _control('campo-$ci-$ii-${it.respuesta}-${cp.label}', it.valores[cp.label] ?? ''),
          keyboardType: cp.tipo == 'number' ? const TextInputType.numberWithOptions(decimal: true) : (cp.tipo == 'textarea' ? TextInputType.multiline : TextInputType.text),
          maxLines: cp.tipo == 'textarea' ? 3 : 1,
          minLines: cp.tipo == 'textarea' ? 2 : 1,
          decoration: _decoracion('', mal: _marcar && (it.valores[cp.label] ?? '').trim().isEmpty),
          onChanged: (t) {
            it.valores[cp.label] = t;
            if (_marcar) _v.cambio();
            _v.borradorPronto();
          },
        ),
      ],
    ];
  }

  Widget _checklist(ItemVisita it) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final o in it.opciones)
          FilterChip(
            label: Text(o.nombre),
            selected: o.seleccionada,
            showCheckmark: true,
            selectedColor: _fondoInfo,
            onSelected: (s) {
              o.seleccionada = s;
              _v.cambio();
            },
          ),
      ],
    );
  }

  List<Widget> _facturasVencidas() {
    final fv = _v.facturasVencidas;
    if (fv.isEmpty) {
      return [Padding(padding: EdgeInsets.only(top: 10), child: Text('✅ El sistema no tiene facturas vencidas de este cliente.', style: TextStyle(fontSize: 13, color: pal.oscuro(_verde))))];
    }
    final m = _v.moneda;
    final debe = fv.fold<double>(0, (a, f) => a + f.saldo);
    return [
      const SizedBox(height: 10),
      Text('🧾 ${fv.length} ${fv.length == 1 ? 'factura vencida' : 'facturas vencidas'} · debe $m ${formatoMonto(debe)}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(_rojo))),
      for (final f in fv) _facturaVencida(f, m),
    ];
  }

  Widget _facturaVencida(FacturaVencida f, String m) {
    final ctl = _control('fv-${f.id}', '');
    final falta = _marcar && f.obsVisita.isEmpty;
    final guardando = _guardandoFactura.contains(f.id);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: pal.claro(Color(0xFFFFFBFA)), borderRadius: BorderRadius.circular(12), border: Border.all(color: falta ? _rojo : pal.claro(Color(0xFFF5C2BE)))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('${f.tipo} ${f.numero}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta))),
              Pastilla('${f.diasVencidos} ${f.diasVencidos == 1 ? 'día' : 'días'} vencida', fondo: _fondoMal, letra: _rojo),
            ],
          ),
          const SizedBox(height: 4),
          Text('Total $m ${formatoMonto(f.total)} · Abonado $m ${formatoMonto(f.pagado)}', style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
          Text('Debe $m ${formatoMonto(f.saldo)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(_rojo))),
          Text('Emitida el ${_corta(f.fecha)}${f.vence.isEmpty ? '' : ' · venció el ${_corta(f.vence)}'}', style: TextStyle(fontSize: 12, color: pal.gris)),
          for (final o in f.observaciones)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aTexto(o['texto']), style: TextStyle(fontSize: 13, color: pal.tinta)),
                  Text('${aTexto(o['usuario'])} · ${aTexto(o['fecha'])}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                ],
              ),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: ctl,
            maxLength: 1000,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: _decoracion('Observación de esta factura (obligatoria)', mal: falta),
            onChanged: (_) {
              if (_errFactura.containsKey(f.id)) setState(() => _errFactura.remove(f.id));
              _v.borradorPronto();
            },
          ),
          if ((_errFactura[f.id] ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_errFactura[f.id]!, style: TextStyle(fontSize: 12.5, color: pal.oscuro(_rojo))),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              onPressed: guardando ? null : () => _guardarFactura(f),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(guardando ? 'Guardando…' : 'Guardar observación')),
            ),
          ),
        ],
      ),
    );
  }

  Future<bool> _guardarFactura(FacturaVencida f) async {
    final ctl = _control('fv-${f.id}', '');
    setState(() => _guardandoFactura.add(f.id));
    final error = await _v.guardarObsFactura(f, ctl.text);
    if (!mounted) return false;
    setState(() {
      _guardandoFactura.remove(f.id);
      if (error == null) {
        _errFactura.remove(f.id);
        ctl.clear();
      } else {
        _errFactura[f.id] = error;
      }
    });
    if (error == null) avisoCorto(context, 'Observación guardada');
    return error == null;
  }

  /// «Siguiente» no deja atrás una observación escrita sin guardar, ni pasa con la categoría a medias.
  Future<void> _pasarCategoria(int ci) async {
    for (final f in _v.facturasVencidas) {
      if (_control('fv-${f.id}', '').text.trim().isNotEmpty && !await _guardarFactura(f)) return;
    }
    if (!mounted) return;
    final fallos = _v.revisarCategoria(ci);
    if (fallos.isNotEmpty) {
      _mostrarErrores(['Completa esta parte para seguir:', ...fallos]);
      return;
    }
    _siguiente();
  }

  // ── Paso: fotos ──

  List<Widget> _pasoFotos() {
    final (titulo, texto) = switch (_v.tipo) {
      'no_estaba' => ('Foto del local cerrado', 'Hace falta al menos una foto que demuestre que el cliente no está o está cerrado.'),
      'sin_evaluacion' => ('Foto de la visita', 'Hace falta al menos una foto: es la constancia de que lo visitaste. Se comprime sola.'),
      _ => ('Fotos de la visita', 'Hace falta al menos una para seguir con la evaluación. Se comprimen solas.'),
    };
    return [
      _Titulo('📸 $titulo'),
      _Parrafo(texto),
      LayoutBuilder(
        builder: (context, caja) {
          final lado = (caja.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < _v.fotos.length; i++) SizedBox(width: lado, height: lado, child: _hueco(i)),
            ],
          );
        },
      ),
    ];
  }

  Widget _hueco(int i) {
    final f = _v.fotos[i];
    final falta = _marcar && !_v.hayFotos;
    if (f == null) {
      return Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: falta ? _rojo : pal.borde, width: falta ? 1.5 : 1)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _elegirFoto(i),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('📷', style: TextStyle(fontSize: 28)),
              Text('Foto ${i + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta)),
              Text('Tomar / subir', style: TextStyle(fontSize: 11.5, color: pal.gris)),
            ],
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.file(f, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: pal.claro(Color(0xFFEEF1F5))))),
        Positioned(
          top: 6,
          right: 6,
          child: Material(
            color: Colors.black54,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () {
                _v.fotos[i] = null;
                _v.cambio();
              },
              child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.close_rounded, size: 18, color: Colors.white)),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _elegirFoto(int i) async {
    final fuente = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Text('📷', style: TextStyle(fontSize: 22)), title: const Text('Tomar foto'), onTap: () => Navigator.of(c).pop(ImageSource.camera)),
            ListTile(leading: const Text('🖼️', style: TextStyle(fontSize: 22)), title: const Text('Elegir de la galería'), onTap: () => Navigator.of(c).pop(ImageSource.gallery)),
          ],
        ),
      ),
    );
    if (fuente == null || !mounted) return;
    // Lo escrito queda guardado antes de la foto, por si la app se cierra mientras (con la galería aún puede pasar).
    _v.guardarBorradorYa();
    try {
      final tomar = widget.tomarFoto;
      // Comprimida como en la web (1280 px, calidad 65): un 4G flojo sube cuatro así sin sufrir.
      final String? ruta;
      if (tomar != null) {
        ruta = await tomar(fuente);
      } else {
        ruta = (await pedirFoto(context, fuente, lado: 1280, calidad: 65))?.path;
      }
      if (ruta == null || !mounted) return;
      _errores = const [];
      // En el borrador va una copia: la de la cámara está en la caché, que Android vacía.
      await _v.ponerFoto(i, ruta);
    } on PlatformException {
      if (mounted) avisoCorto(context, fuente == ImageSource.camera ? 'No se pudo abrir la cámara.' : 'No se pudo abrir la galería.', mal: true);
    }
  }

  void _pasarFotos() {
    if (!_v.hayFotos) {
      _mostrarErrores([_v.tipo == 'no_estaba' ? 'Toma al menos una foto del local para seguir.' : 'Toma al menos una foto de la visita para seguir.']);
      return;
    }
    if (_v.tipo == 'no_estaba') {
      _irA('cierre');
    } else {
      _siguiente();
    }
  }

  // ── Paso: pedido, cotización o cobro ──

  List<Widget> _pasoAcciones() {
    final d = _v.datos!;
    final nombre = aTexto(_v.cliente['nombre']);
    return [
      const _Titulo('🛒 ¿Se hizo algo con el cliente?'),
      const _Parrafo('Lo que registres aquí queda como comprobante de esta visita. Si no hubo nada, sigue al cierre.'),
      _Opcion(
        icono: '🛒',
        titulo: 'Pedido o cotización',
        texto: 'Arma un pedido o una cotización en la app con este cliente (también funciona sin señal).',
        alTocar: _elegirPedidoOCotizacion,
      ),
      _Opcion(
        icono: '📦',
        titulo: 'Solicitud de POP',
        texto: 'Arma una solicitud de material POP a 0 para el cliente desde la app (también funciona sin señal).',
        alTocar: () => _abrirSolicitudPopEnVisita(aTexto(d['url_pedido_pop']), nombre),
      ),
      if (aTexto(d['url_cobro']).isNotEmpty || _v.clienteId > 0)
        _Opcion(
          icono: '💵',
          titulo: 'Cobrar',
          texto: 'Registra el cobro en la app con este cliente puesto (también funciona sin señal).',
          alTocar: () => _abrirCobroEnVisita(aTexto(d['url_cobro']), nombre),
        ),
      if (_v.descuento != null)
        _Opcion(
          icono: '🏷️',
          titulo: 'Descuento especial',
          texto: _textoDescuento(_v.descuento!),
          alTocar: () => setState(() {
            _enDescuento = true;
            _deAplica = aBool(_v.descuento!['aplica']);
            _deError = null;
            final de = _v.descuento!;
            _controles['de-contado']?.dispose();
            _controles['de-credito']?.dispose();
            _controles['de-contado'] = TextEditingController(text: aNum(de['contado']) > 0 ? '${de['contado']}'.replaceAll('.', ',') : '');
            final credito = de['credito'] ?? (aNum(de['contado']) > 0 ? de['contado'] : null);
            _controles['de-credito'] = TextEditingController(text: credito == null ? '' : '$credito'.replaceAll('.', ','));
          }),
        ),
      Row(
        children: [
          Expanded(child: Text('🧾 Registrado en esta visita', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta))),
          TextButton.icon(onPressed: _v.refrescarComprobantes, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Actualizar')),
        ],
      ),
      if (_v.comprobantes.isEmpty) const _Parrafo('Todavía nada. Lo que registres aquí o en el navegador sale abajo al volver.'),
      ..._comprobantes(),
      if ((_v.descuentoAplicado ?? '').isNotEmpty) _Aviso('✅ ${_v.descuentoAplicado}', tono: _Tono.ok),
    ];
  }

  Future<void> _abrirCobroEnVisita(String urlWeb, String nombre) async {
    final cli = _v.cliente;
    final cid = aInt(cli['id']) > 0 ? aInt(cli['id']) : widget.cliente;
    final loc = widget.local ?? context.read<AppEstado?>()?.local;
    final uid = widget.miId > 0 ? widget.miId : (context.read<AppEstado?>()?.arranque?.usuarioId ?? 0);
    if (loc != null && uid > 0 && cid > 0) {
      final inicial = ClienteCobro(
        id: cid,
        nombre: nombre.isEmpty ? 'Cliente #$cid' : nombre,
        empresa: nombre,
        rif: aTexto(cli['ci']),
        telefono: aTexto(cli['mobile']),
        deuda: 0,
        enRevision: 0,
        vendedor: aTexto(cli['vendedor']),
        reciente: true,
      );
      final enviado = await abrirCobro(
        context,
        api: widget.api,
        local: loc,
        miId: uid,
        conv: widget.conv,
        clienteInicial: inicial,
      );
      if (enviado != null && mounted) {
        await _v.refrescarComprobantes();
      }
      return;
    }
    if (urlWeb.isNotEmpty) {
      await _enLaWeb(urlWeb, 'Cobrar · $nombre');
    }
  }

  Future<void> _elegirPedidoOCotizacion() async {
    final d = _v.datos;
    final urlWeb = d == null ? '' : aTexto(d['url_pedido']);
    final nombre = aTexto(_v.cliente['nombre']);
    final accion = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: Text('Pedido o cotización · $nombre', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
              ),
              ListTile(
                leading: const Text('🛒', style: TextStyle(fontSize: 22)),
                title: const Text('Nuevo pedido en la app', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Funciona con o sin internet · cliente ya elegido'),
                onTap: () => Navigator.of(c).pop('pedido'),
              ),
              ListTile(
                leading: const Text('📄', style: TextStyle(fontSize: 22)),
                title: const Text('Cotización en la app', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Funciona con o sin internet · cliente ya elegido'),
                onTap: () => Navigator.of(c).pop('cotizacion'),
              ),
              if (urlWeb.isNotEmpty)
                ListTile(
                  leading: const Text('🌐', style: TextStyle(fontSize: 22)),
                  title: const Text('Abrir POS en el navegador web'),
                  onTap: () => Navigator.of(c).pop('web'),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || accion == null) return;
    if (accion == 'web') {
      await _enLaWeb(urlWeb, 'Pedido o cotización · $nombre');
      return;
    }
    final clientePos = _v.cliente.isEmpty ? null : PosOffline.normalizarClienteParaPos(_v.cliente);
    final future = accion == 'cotizacion'
        ? abrirCotizacionPos(context, api: widget.api, conv: widget.conv, clienteInicial: clientePos)
        : abrirPedidoPos(context, api: widget.api, conv: widget.conv, clienteInicial: clientePos);
    final msg = await future;
    if (msg != null && mounted) {
      avisoCorto(context, msg);
      await _v.refrescarComprobantes();
    }
  }

  Future<void> _abrirSolicitudPopEnVisita(String urlWeb, String nombre) async {
    final clientePos = _v.cliente.isEmpty ? null : PosOffline.normalizarClienteParaPos(_v.cliente);
    final msg = await abrirSolicitudMaterial(
      context,
      api: widget.api,
      tipo: 'pop',
      conv: widget.conv,
      clienteInicial: clientePos,
    );
    if (msg != null && mounted) {
      avisoCorto(context, msg);
      await _v.refrescarComprobantes();
    } else if (!mounted && urlWeb.isEmpty) {
      return;
    }
  }

  Future<void> _enLaWeb(String url, String titulo) async {
    final abrir = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(titulo, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 6),
              Text(
                'Esto se hace en el sistema web: se abre en el navegador con tu sesión. Lo que guardes ahí queda en esta visita; '
                'al volver a la app sale abajo, en «Registrado en esta visita».',
                style: TextStyle(fontSize: 13.5, color: pal.tinta2, height: 1.4),
              ),
              const SizedBox(height: 14),
              FilledButton(onPressed: () => Navigator.of(c).pop(true), style: FilledButton.styleFrom(backgroundColor: azulGhm), child: const Text('Abrir en el navegador')),
            ],
          ),
        ),
      ),
    );
    if (abrir == true && mounted) await abrirEnlace(context, url);
  }

  String _textoDescuento(Map<String, dynamic> de) {
    if (aBool(de['aplica']) && aBool(de['vigente'])) {
      return 'Vigente: contado ${porcentaje(aNum(de['contado']))}, crédito ${porcentaje(aNum(de['credito'] ?? de['contado']))} hasta el ${aTexto(de['hasta'])}.';
    }
    if (aBool(de['aplica']) && aTexto(de['hasta']).isNotEmpty) return 'Venció el ${aTexto(de['hasta'])}: ponlo otra vez para renovarlo ${aInt(de['dias'])} días.';
    return 'Ponle al cliente su descuento al contado y a crédito (en BCV).';
  }

  List<Widget> _comprobantes() {
    return [
      for (final c in _v.comprobantes)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${aBool(c['pop']) ? '📦' : (const {'pedido': '🛒', 'cotizacion': '📄', 'cobro': '💵'}[aTexto(c['tipo'])] ?? '🧾')} ${aTexto(c['folio'])}',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta),
                    ),
                  ),
                  Text(aBool(c['pop']) ? 'Costo ${formatoMonto(aNum(c['costo']))}' : formatoMonto(aNum(c['total'])), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  if (aTexto(c['estado']).isNotEmpty) Pastilla(aTexto(c['estado']), fondo: _fondoInfo, letra: _azul),
                  if (aTexto(aMapa(c['negociacion'])['base']).isNotEmpty)
                    Expanded(child: Padding(padding: const EdgeInsets.only(left: 8), child: Text('🤝 ${aTexto(aMapa(c['negociacion'])['base'])}', style: TextStyle(fontSize: 12, color: pal.gris)))),
                ],
              ),
              if (aTexto(c['tipo']) == 'cotizacion' && c['vigente'] != false)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton(onPressed: _convirtiendo ? null : () => _convertir(aInt(c['id'])), child: Text(_convirtiendo ? 'Convirtiendo…' : 'Pasar a pedido')),
                ),
            ],
          ),
        ),
    ];
  }

  Future<void> _convertir(int id) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Pasar a pedido?'),
        content: const Text('El cliente aceptó la cotización. Se convertirá en un pedido con un folio nuevo.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Pasar a pedido')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    setState(() => _convirtiendo = true);
    try {
      final msg = await _v.convertirCotizacion(id);
      if (mounted) avisoCorto(context, msg);
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? 'Sin conexión.' : e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _convirtiendo = false);
    }
  }

  // ── El descuento especial (solo a los gerentes) ──

  List<Widget> _pasoDescuento() {
    final de = _v.descuento ?? const <String, dynamic>{};
    String? tope(dynamic t) => t == null ? null : 'máx. ${porcentaje(aNum(t))}';
    return [
      const _Titulo('🏷️ Descuento especial'),
      _Parrafo(
          'Lo pone el gerente en su visita y vale ${aInt(de['dias'])} días desde hoy. Es en BCV: si pagan en divisa aplica el descuento general. No puede pasar del «+ de gerentes» del Descuento del día.'),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: _deAplica,
        onChanged: (v) => setState(() => _deAplica = v ?? false),
        title: const Text('Este cliente aplica descuento especial', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
        controlAffinity: ListTileControlAffinity.leading,
      ),
      _filaPct('Descuento al contado', 'de-contado', tope(de['tope_contado'])),
      _filaPct('Descuento a crédito', 'de-credito', tope(de['tope_credito'])),
      if (_deError != null) _Aviso(_deError!, tono: _Tono.mal),
    ];
  }

  Widget _filaPct(String titulo, String clave, String? tope) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(child: Text(titulo, style: TextStyle(fontSize: 14, color: pal.tinta))),
          SizedBox(
            width: 90,
            child: TextField(
              controller: _control(clave, ''),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.end,
              decoration: _decoracion('0').copyWith(suffixText: '%'),
            ),
          ),
          if (tope != null) Padding(padding: const EdgeInsets.only(left: 8), child: Text(tope, style: TextStyle(fontSize: 12, color: pal.gris))),
        ],
      ),
    );
  }

  Future<void> _guardarDescuento() async {
    double leer(String clave) => double.tryParse(_control(clave, '').text.trim().replaceAll(',', '.')) ?? 0;
    setState(() {
      _deGuardando = true;
      _deError = null;
    });
    final error = await _v.guardarDescuento(aplica: _deAplica, contado: leer('de-contado'), credito: leer('de-credito'));
    if (!mounted) return;
    setState(() {
      _deGuardando = false;
      _deError = error;
      if (error == null) _enDescuento = false;
    });
    if (error == null) avisoCorto(context, _deAplica ? '✅ Descuento aplicado' : 'Descuento quitado');
  }

  // ── Paso: cierre ──

  List<Widget> _pasoCierre() {
    final m = _v.puntuar();
    final puntua = m.maximo > 0;
    final tono = m.pct >= 70 ? _verde : (m.pct >= 40 ? _ambar : _rojo);
    final resultados = {...resultadosVisita, if (_v.tipo == 'sin_evaluacion') 'sin_evaluacion': '📝 Sin evaluación'};
    return [
      const _Titulo('✅ Cerrar la visita'),
      _Parrafo(_v.sinEvaluar ? 'Sin evaluación: cuenta qué pasó en la nota.' : (puntua ? 'Revisa el marcador y di cómo terminó.' : 'Revisa lo registrado y di cómo terminó.')),
      if (!_v.sinEvaluar)
        _Ficha(children: [
          if (puntua) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${m.puntos}', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: pal.tinta)),
                Text(' / ${m.maximo} pts', style: TextStyle(fontSize: 14, color: pal.gris)),
                const Spacer(),
                Text('${m.pct}%', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: pal.oscuro(tono))),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: m.pct / 100, minHeight: 8, color: tono, backgroundColor: pal.claro(Color(0xFFEEF1F5))),
            ),
          ] else ...[
            Text('✅ Evaluación respondida', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
            Text('Esta plantilla no tiene preguntas puntuables, así que no lleva porcentaje.', style: TextStyle(fontSize: 13, color: pal.gris)),
          ],
          const SizedBox(height: 8),
          Text(
            '${_v.hayFotos ? '📸 ${_v.nFotos} ${_v.nFotos == 1 ? 'foto' : 'fotos'}' : '⚠️ Falta la foto: vuelve al paso de las fotos.'}${_v.hayGps ? ' · 📍 con ubicación' : ' · sin ubicación'}',
            style: TextStyle(fontSize: 12.5, color: pal.gris),
          ),
        ]),
      if (_v.comprobantes.isNotEmpty) ...[
        Padding(padding: EdgeInsets.only(top: 6, bottom: 6), child: Text('🧾 En esta visita', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta))),
        ..._comprobantes(),
      ],
      const SizedBox(height: 8),
      Text('¿Cómo terminó? *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final r in resultados.entries)
            ChoiceChip(
              label: Text(r.value),
              selected: _v.resultado == r.key,
              selectedColor: _fondoInfo,
              onSelected: (_) {
                _v.resultado = r.key;
                _v.cambio();
              },
            ),
        ],
      ),
      const SizedBox(height: 14),
      Text('Nota de la visita (opcional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)),
      const SizedBox(height: 6),
      TextField(
        controller: _control('nota', _v.nota),
        minLines: 2,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        decoration: _decoracion(_v.tipo == 'no_estaba' ? 'Qué pasó: el cliente no estaba, estaba cerrado, etc.' : 'Comentario sobre la visita…'),
        onChanged: (t) {
          _v.nota = t;
          _v.borradorPronto();
        },
      ),
      const SizedBox(height: 14),
      Text('Observación general (opcional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)),
      const SizedBox(height: 6),
      TextField(
        controller: _control('observacion', _v.observacion),
        minLines: 2,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        decoration: _decoracion('Acuerdos comerciales, incidencias, compromisos…'),
        onChanged: (t) {
          _v.observacion = t;
          _v.borradorPronto();
        },
      ),
    ];
  }

  Future<void> _guardar() async {
    final fallos = _v.faltaParaGuardar();
    if (fallos.isNotEmpty) {
      _mostrarErrores(fallos);
      return;
    }
    setState(() {
      _errores = const [];
      _progreso = 0;
    });
    try {
      final r = await _v.guardar(alProgreso: (p) {
        if (mounted) setState(() => _progreso = p);
      });
      if (!mounted) return;
      if (aBool(r['encolada_offline'])) {
        avisoCorto(context, '📥 ${aTexto(r['msg'])}');
      } else {
        final msg = aTexto(r['msg']).isEmpty ? 'Visita registrada.' : aTexto(r['msg']);
        avisoCorto(context, '✅ $msg${aInt(r['ficha_chat']) > 0 ? ' La ficha quedó en el chat.' : ''}');
      }
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (mounted) _mostrarErrores([e.sinRed ? 'Sin conexión: la visita no se guardó. Inténtalo otra vez.' : e.mensaje]);
    }
  }
}

InputDecoration _decoracion(String pista, {bool mal = false}) => InputDecoration(
      hintText: pista.isEmpty ? null : pista,
      isDense: true,
      filled: true,
      fillColor: pal.tarjeta,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: mal ? _rojo : pal.borde, width: mal ? 1.5 : 1)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: mal ? _rojo : azulGhm, width: 1.5)),
    );

class _Boton extends StatelessWidget {
  const _Boton(this.texto, this.alTocar, {this.color = azulGhm});

  final String texto;
  final VoidCallback? alTocar;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: alTocar,
      style: FilledButton.styleFrom(backgroundColor: color, minimumSize: const Size.fromHeight(44)),
      child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(texto, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.25)));
}

class _Parrafo extends StatelessWidget {
  const _Parrafo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(texto, style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.4)));
}

class _Ficha extends StatelessWidget {
  const _Ficha({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato(this.titulo, this.valor, {Color? color}) : _color = color;

  final String titulo;
  final String valor;
  final Color? _color;

  /// Si no se dio, el de la paleta del modo (un valor por defecto no puede leerla).
  Color get color => _color ?? pal.tinta;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.4, color: pal.gris)),
          Text(valor, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(color))),
        ],
      ),
    );
  }
}

enum _Tono { aviso, ok, mal, info }

class _Aviso extends StatelessWidget {
  const _Aviso(this.texto, {this.tono = _Tono.aviso});

  final String texto;
  final _Tono tono;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = switch (tono) {
      _Tono.ok => (_fondoOk, _verde),
      _Tono.mal => (_fondoMal, _rojo),
      _Tono.info => (_fondoInfo, _azul),
      _Tono.aviso => (_fondoAviso, _ambar),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(12)),
      child: Text(texto, style: TextStyle(fontSize: 13.5, color: pal.oscuro(letra), fontWeight: FontWeight.w600, height: 1.35)),
    );
  }
}

class _CajaErrores extends StatelessWidget {
  const _CajaErrores(this.errores);

  final List<String> errores;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: _fondoMal, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.claro(Color(0xFFF5C2BE)))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final e in errores) Text(e, style: TextStyle(fontSize: 13.5, color: pal.oscuro(_rojo), height: 1.4, fontWeight: FontWeight.w600))],
      ),
    );
  }
}

/// Una de las opciones grandes del asistente (`.opcion`): icono, título y explicación, y marcada si es la elegida.
class _Opcion extends StatelessWidget {
  const _Opcion({required this.icono, required this.titulo, required this.texto, required this.alTocar, this.elegida = false});

  final String icono;
  final String titulo;
  final String texto;
  final VoidCallback alTocar;
  final bool elegida;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: elegida ? _fondoInfo : pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: elegida ? azulGhm : pal.borde, width: elegida ? 2 : 1)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(icono, style: const TextStyle(fontSize: 24)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.25)),
                      const SizedBox(height: 3),
                      Text(texto, style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35)),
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
