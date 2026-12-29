import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/avisos_push.dart';
import '../api/bandeja_avisos.dart';
import '../api/hora_servidor.dart';
import '../api/rastreo_ruta.dart';
import '../api/rutas_entrega_offline.dart';
import '../api/voz.dart';
import '../estado/app_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart';
import '../ui/ficha_comun.dart';
import '../ui/mapa_ruta.dart';
import '../ui/rutas_comun.dart';
import '../ui/traslado_comun.dart';
import '../ui/zona_fotos.dart';
import 'cambiar_chofer.dart';
import 'rostro_autoriza.dart';
import 'visor_imagenes.dart';

const _verde = Color(0xFF15803D);
const _rojo = Color(0xFFB91C1C);
const _ambar = Color(0xFFB45309);

const subtituloRostroCarga =
    'Mira de frente a la cámara, sin gorra ni lentes oscuros, y quédate quieto unos segundos para registrar quién está cargando.';

/// Lo que se puede decir de una entrega en calle que no se pudo hacer. «Otro motivo» pide contarlo.
const motivosDeNoEntrega = [
  'Dirección equivocada',
  'No quiso recibirlo',
  'Producto no coincide con factura',
  'Solicitado por Verificación',
  'Otro motivo',
];

/// Motivos cuando el chofer devuelve antes de salir a entregar (`aceptada` / `cargada`).
const motivosDeNoEntregaAlmacen = [
  'Producto no coincide con factura',
  'Mercancía incompleta o dañada',
  'Solicitado por Verificación / Almacén',
  'Otro motivo',
];

bool paradaPendiente(Map<String, dynamic> p) => txt(p, 'estado') == 'pendiente';
bool paradaConDevolucion(Map<String, dynamic> p) => aMapa(p['devolucion']).isNotEmpty;

/// Una transferencia a una tienda, no un pedido de un cliente (19 nov 2026, `Recorrido::detalle`): su cliente es la tienda
/// destino, su número el del traslado y su factura firmada la firma la tienda. Nunca viene en `tipo` (saldría como POP).
bool paradaDeTraslado(Map<String, dynamic> p) => aBool(p['traslado']);

/// Lo que dice el número de la parada: «Factura 1234», o «🔁 Transferencia TR-0012».
String numeroDeParada(Map<String, dynamic> p) =>
    paradaDeTraslado(p) ? '🔁 Transferencia ${txt(p, 'folio')}' : (txt(p, 'factura').isEmpty ? txt(p, 'folio') : 'Factura ${txt(p, 'factura')}');

/// Primero los clientes, por cercanía. Lo que se devuelve va al almacén, así que después; lo ya hecho, al final.
List<Map<String, dynamic>> ordenDelHilo(List<Map<String, dynamic>> lista) {
  final pendientes = lista.where(paradaPendiente).toList();
  return [
    ...pendientes.where((p) => !paradaConDevolucion(p)),
    ...pendientes.where(paradaConDevolucion),
    ...lista.where((p) => !paradaPendiente(p)),
  ];
}

/// El turno de una parada: lo que ya se hizo y su sitio entre lo que falta. Así nunca salta un número.
int turnoDeParada(List<Map<String, dynamic>> lista, Map<String, dynamic> p) {
  bool esElla(Map<String, dynamic> x) => aInt(x['id']) == aInt(p['id']);
  final hechas = lista.where((x) => !paradaPendiente(x)).toList();
  if (!paradaPendiente(p)) return hechas.indexWhere(esElla) + 1;
  return hechas.length + ordenDelHilo(lista).where(paradaPendiente).toList().indexWhere(esElla) + 1;
}

/// La barra encima del mapa, como en una app de viajes.
PreferredSizeWidget barraSobreElMapa(String titulo) {
  return AppBar(
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    leading: Padding(
      padding: const EdgeInsets.all(6),
      child: Material(color: pal.tarjeta, shape: const CircleBorder(), elevation: 3, child: BackButton(color: pal.tinta)),
    ),
    title: Material(
      color: pal.tarjeta,
      elevation: 3,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
      ),
    ),
  );
}

/// ¿Hay algo que pintar en el mapa?
bool rutaConMapa(Map<String, dynamic> ruta) => aMapa(ruta['salida'])['punto'] != null || aListaDeMapas(ruta['lista']).any((p) => p['punto'] != null);

/// Lo que se le pasa a `pintar` de `public/js/mapa_ruta.js`, como `datosDelMapa` de la web. [enfoque]: la parada que se mira.
Map<String, dynamic> datosDelMapa(Map<String, dynamic> ruta, {int? enfoque, Map<String, dynamic>? carro}) {
  final lista = aListaDeMapas(ruta['lista']);
  final sigue = ordenDelHilo(lista).where(paradaPendiente).firstOrNull;
  final mapa = aMapa(ruta['mapa']);
  final salida = aMapa(ruta['salida'])['punto'];
  return {
    'salida': salida == null ? null : {'punto': salida},
    'linea': mapa['linea'] ?? const [],
    'regreso': null,
    'carro': carro,
    'paradas': [
      for (final p in lista)
        if (p['punto'] != null) _marcaDelMapa(lista, p, enfoque == null ? aInt(sigue?['id']) == aInt(p['id']) : enfoque == aInt(p['id'])),
    ],
  };
}

/// Al elegir un cliente se ve solo su camino: él, el carro y la línea hasta él. Lo que se devuelve, de vuelta a la salida.
/// [camino]: lo que contesta `rutas/paradas/{id}/camino`; mientras no llega, solo el punto.
Map<String, dynamic> datosDeParada(Map<String, dynamic> ruta, Map<String, dynamic> p, Map<String, dynamic>? camino, Map<String, dynamic>? carro) {
  final id = aInt(p['id']);
  final d = datosDelMapa(ruta, enfoque: id, carro: carro);
  final dev = paradaConDevolucion(p) && paradaPendiente(p);
  final inicio = camino?['desde'];
  final linea = camino?['linea'];
  return {
    ...d,
    'paradas': [for (final x in (d['paradas'] as List).cast<Map<String, dynamic>>()) if (aInt(x['id']) == id) x],
    'salida': dev ? d['salida'] : (inicio != null && carro == null ? {'punto': inicio, 'nombre': ''} : null),
    'linea': dev ? const [] : (linea ?? const []),
    'regreso': dev ? (linea ?? aMapa(aMapa(ruta['mapa'])['regresos'])['$id']) : null,
    'pasos': camino?['pasos'] ?? const [],
  };
}

/// «150 m» o «2,3 km».
String distanciaDicha(num metros) {
  if (metros >= 1000) return '${cantidadDeRuta((metros / 100).round() / 10)} km';
  final m = (metros / 10).round() * 10;
  return '${m < 10 ? 10 : m} m';
}

/// «3:09 p. m.»
String horaDeLlegada(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${'${t.minute}'.padLeft(2, '0')} ${t.hour < 12 ? 'a. m.' : 'p. m.'}';
}

/// Lo que se dice de un giro. A 60 m se dice sin más; antes, con tiempo para prepararse. Null: ya se dijo.
String? fraseDelGiro(Map<String, dynamic> g, Map<int, int> dicho) {
  final paso = aInt(g['paso']);
  final metros = aInt(g['metros']);
  if (paso < 0) return null;
  final calle = txt(g, 'calle');
  final frase = '${txt(g, 'texto')}${calle.isEmpty ? '' : ' en $calle'}';
  if (metros < 60 && dicho[paso] != 2) {
    dicho[paso] = 2;
    return frase;
  }
  if (metros < 300 && dicho[paso] == null) {
    dicho[paso] = 1;
    return 'En ${distanciaDicha(metros).replaceAll(' m', ' metros')}, ${frase[0].toLowerCase()}${frase.substring(1)}';
  }
  return null;
}

/// «≈ 8 min · 3,9 km».
String textoDeLlegada(int segundos, int metros) {
  final minutos = (segundos / 60).round();
  return '≈ ${minutos < 1 ? 1 : minutos} min · ${cantidadDeRuta((metros / 100).round() / 10)} km';
}

Map<String, dynamic> _marcaDelMapa(List<Map<String, dynamic>> lista, Map<String, dynamic> p, bool on) {
  final estado = txt(p, 'estado');
  final dev = paradaConDevolucion(p) && paradaPendiente(p);
  return {
    'id': aInt(p['id']),
    'punto': p['punto'],
    'nombre': on ? txt(p, 'cliente') : '',
    'clase': switch (estado) {
      'entregada' => 'hecha',
      'devuelta' => 'dev',
      'no_entregada' || 'pospuesta' => 'fallo',
      _ => dev ? 'dev' : (on ? 'sigue' : ''),
    },
    'etiqueta': estado == 'entregada'
        ? '✓'
        : ((estado == 'no_entregada' || estado == 'pospuesta') ? '!' : (dev || estado == 'devuelta' ? '↩' : '${turnoDeParada(lista, p)}')),
  };
}

/// Lo que ya se escribió o se fotografió de una parada: sobrevive a ir atrás, porque nadie repite diez fotos por un toque.
class BorradorDeParada {
  final marcadas = <int>{};
  final fotosCarga = <File>[];
  String notaCarga = '';
  final fotos = <File>[];
  final firmada = <File>[];
  final fotoMotivo = <File>[];
  String nota = '';
  String motivo = '';
  String otro = '';
  String motivoPosponer = 'cerrado';
  final fotosPosponer = <File>[];
  String notaPosponer = '';
}

/// Una línea de texto de un error de la API, con la señal como lo más probable en la calle.
String _textoDelError(ApiError e) => e.sinRed ? '${e.avisoCorto}: lo que tienes aquí no se perdió. Prueba otra vez.' : e.mensaje;

int _uidDeContextoRuta(BuildContext context) {
  try {
    final uid = Provider.of<AppEstado?>(context, listen: false)?.arranque?.usuarioId ?? 0;
    if (uid > 0) return uid;
  } catch (_) {}
  return ColaEntregasRutaOffline.enModoPrueba ? 1 : 0;
}

AlmacenLocal? _localDeContextoRuta(BuildContext context) {
  try {
    return Provider.of<AppEstado?>(context, listen: false)?.local;
  } catch (_) {
    return null;
  }
}

/// La ruta de quien la lleva (`App\Entregas\Recorrido`), como `chat/partials/pf_ruta_js.blade.php`: una cosa a la vez y el
/// botón abajo. La ruta llega de una vez con todo lo que hace falta, porque en la calle la señal es mala.
class MiRutaPantalla extends StatefulWidget {
  const MiRutaPantalla({super.key, required this.api, required this.rutaId, this.identificarCargador});

  final Api api;
  final int rutaId;

  /// Reconocimiento facial al cargar mercancía; las pruebas pueden inyectar un doble.
  final Future<QuienAutoriza?> Function(BuildContext context, int rutaId)? identificarCargador;

  @override
  State<MiRutaPantalla> createState() => _MiRutaPantallaState();
}

class _MiRutaPantallaState extends State<MiRutaPantalla> with WidgetsBindingObserver {
  Map<String, dynamic>? _r;
  String? _error;
  Timer? _reloj;
  Timer? _vigia;
  final _borradores = <int, BorradorDeParada>{};
  final _rostrosCarga = <int, QuienAutoriza>{};
  final _seleccionSalida = <int, bool>{};
  bool _poniendoEnRuta = false;
  final _mapa = ControlDelMapa();
  final _hoja = DraggableScrollableController();
  Map<String, dynamic>? _carroAjeno;
  bool _gpsPreguntado = false;
  StreamSubscription<RutaRetirada>? _retiradas;

  /// Ya se está cerrando porque la ruta pasó a otro: un segundo aviso no la cierra dos veces.
  bool _cerrando = false;
  bool _esCacheOffline = false;
  bool _subiendoColaRuta = false;

  String get _estado => txt(_r ?? const {}, 'estado');
  List<Map<String, dynamic>> get _lista => aListaDeMapas(_rutaEfectiva?['lista']);
  Map<String, dynamic>? get _rutaEfectiva {
    final r = _r;
    if (r == null) return null;
    final uid = _uidDeContextoRuta(context);
    if (uid <= 0) return r;
    return ColaEntregasRutaOffline.instancia.aplicarSobreRuta(uid, r);
  }
  Map<String, dynamic> get _salida => aMapa(_r?['salida']);
  String get _nombreSalida => txt(_salida, 'nombre').isEmpty ? 'el almacén' : txt(_salida, 'nombre');

  /// La lleva quien mira. Coordinación también la abre, pero solo para leerla.
  bool get _mia => aBool(_r?['mia']);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RastreoDeRuta.instancia.posicion.addListener(_alMoverseElCarro);
    ColaEntregasRutaOffline.instancia.cambios.addListener(_alCambiarColaRuta);
    // Le cambiaron el chofer a esta ruta con la app delante (`ruta_retirada`): a quien la llevaba ya no le sirve.
    _retiradas = AvisosPush.instancia.rutasRetiradas.listen((r) {
      if (r.ruta == widget.rutaId && _mia) _yaNoEsMia(r.texto, mal: false);
    });
    _cargar();
    // Una devolución puede llegar en plena ruta: la lista se pone al día sola.
    _reloj = Timer.periodic(const Duration(minutes: 1), (_) => _alDia());
  }

  void _alCambiarColaRuta() {
    if (mounted && _r != null) setState(() {});
  }

  @override
  void dispose() {
    _retiradas?.cancel();
    _reloj?.cancel();
    _vigia?.cancel();
    ColaEntregasRutaOffline.instancia.cambios.removeListener(_alCambiarColaRuta);
    RastreoDeRuta.instancia.posicion.removeListener(_alMoverseElCarro);
    WidgetsBinding.instance.removeObserver(this);
    _hoja.dispose();
    super.dispose();
  }

  void _alMoverseElCarro() {
    final c = RastreoDeRuta.instancia.posicion.value;
    if (c != null && _mia) _mapa.moverCarro(c);
  }

  /// Quien lleva la ruta dice por dónde va; quien la mira, pregunta.
  void _seguirCarro() {
    final enCurso = _estado == 'en_curso';
    if (enCurso && _mia) {
      final punto = _lista.map((p) => p['punto']).whereType<List>().firstOrNull;
      unawaited(RastreoDeRuta.instancia.seguir(widget.api, widget.rutaId, cerca: punto == null ? null : [for (final x in punto) (x as num).toDouble()]).then((_) => _pedirGpsSiempre()));
    } else if (_mia) {
      unawaited(RastreoDeRuta.instancia.pararSiEs(widget.rutaId));
    }
    _vigia?.cancel();
    _vigia = null;
    _carroAjeno = _mia ? null : (_r?['posicion'] is Map ? aMapa(_r?['posicion']) : null);
    if (enCurso && !_mia) _vigia = Timer.periodic(const Duration(seconds: 5), (_) => _preguntarPosicion());
  }

  /// Con la app cerrada, el GPS sigue solo si Android lo deja. Se pregunta una vez cada vez que se abre la ruta.
  Future<void> _pedirGpsSiempre() async {
    if (_gpsPreguntado) return;
    _gpsPreguntado = true;
    final p = await RastreoDeRuta.instancia.permisos();
    if (!mounted || (p.siempre && p.bateria)) return;
    final configurar = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Deja el GPS siempre activo'),
        content: Text([
          'Para que vean por dónde vas aunque cierres la app:',
          if (!p.siempre) '• En Ubicación, elige «Permitir todo el tiempo».',
          if (!p.bateria) '• Si te pregunta por la batería, acepta.',
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Configurar')),
        ],
      ),
    );
    if (configurar != true) return;
    if (!p.siempre) await RastreoDeRuta.instancia.pedirSiempre();
    if (!p.bateria) await RastreoDeRuta.instancia.pedirBateria();
  }

  Future<void> _preguntarPosicion() async {
    try {
      final c = aMapa(exigirExito(await widget.api.get('/mi-panel/rutas/${widget.rutaId}/posicion'))['posicion']);
      if (mounted && c.isNotEmpty) {
        _carroAjeno = c;
        // Tarda en llegar lo mismo que el siguiente aviso: así anda seguido, sin saltos.
        _mapa.moverCarro({...c, 'ms': 5000});
      }
    } on ApiError {
      // Se vuelve a preguntar en 5 segundos.
    }
  }

  Map<String, dynamic>? get _carro => _mia ? RastreoDeRuta.instancia.posicion.value : _carroAjeno;

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado != AppLifecycleState.resumed) return;
    _alDia();
    // Con la app en el fondo, el aviso de que la pasaron a otro chofer no llega aquí: la que aún no sale se vuelve a leer.
    if (mounted && _mia && !_cerrando && const ['cerrada', 'aceptada', 'cargada'].contains(_estado)) _cargar(quieto: true);
  }

  void _alDia() {
    if (mounted && _estado == 'en_curso' && (ModalRoute.of(context)?.isCurrent ?? false)) _cargar(quieto: true);
  }

  /// La ruta pasó a otro chofer (12 nov 2026, `App\Entregas\CambioDeChofer`): esta pantalla y lo que tenga encima (recibir
  /// un pedido, una parada) sobran, porque el servidor ya no le deja hacer nada en ella.
  void _yaNoEsMia(String texto, {bool mal = true}) {
    if (!mounted || _cerrando) return;
    _cerrando = true;
    final esta = ModalRoute.of(context);
    // Si ya se está yendo, no hay nada que cerrar: buscarla en la pila la vaciaría entera.
    if (esta == null || !esta.isActive) return;
    final nav = Navigator.of(context);
    avisoCorto(context, texto, mal: mal);
    nav.popUntil((r) => r == esta);
    nav.maybePop();
  }

  Future<void> _cargar({bool quieto = false}) async {
    final uid = _uidDeContextoRuta(context);
    final local = _localDeContextoRuta(context);
    if (uid > 0) {
      await ColaEntregasRutaOffline.instancia.cargar(uid, local: local);
    }
    if (_r == null) {
      final enCache = await widget.api.leerCache('/mi-panel/rutas/${widget.rutaId}');
      if (mounted && enCache != null && enCache['ruta'] is Map) {
        setState(() {
          _r = aMapa(enCache['ruta']);
          _esCacheOffline = true;
          _error = null;
        });
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/rutas/${widget.rutaId}'));
      if (!mounted) return;
      final esOff = r['_offline'] == true;
      setState(() {
        _r = aMapa(r['ruta']);
        _esCacheOffline = esOff;
        _error = null;
      });
      _seguirCarro();
      if (!esOff && uid > 0 && ColaEntregasRutaOffline.instancia.pendientesDeRuta(uid, widget.rutaId).isNotEmpty) {
        unawaited(_subirColaRuta(silencioso: true));
      }
    } on ApiError catch (e) {
      // La llevaba quien mira y ya no la ve: se la pasaron a otro (un 403), o ya no existe (un 404).
      if (mounted && _mia && !e.sinRed && (e.status == 403 || e.status == 404)) {
        _yaNoEsMia(e.mensaje);
        return;
      }
      if (e.sinRed && _r == null) {
        final respaldo = await widget.api.leerCache('/mi-panel/rutas/${widget.rutaId}');
        if (mounted && respaldo != null && respaldo['ruta'] is Map) {
          setState(() {
            _r = aMapa(respaldo['ruta']);
            _esCacheOffline = true;
            _error = null;
          });
          return;
        }
      }
      if (!mounted || quieto) return;
      if (_r == null) {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      } else if (!e.sinRed) {
        avisoCorto(context, _textoDelError(e), mal: true);
      } else {
        setState(() => _esCacheOffline = true);
      }
    }
  }

  Future<void> _subirColaRuta({bool silencioso = false}) async {
    final uid = _uidDeContextoRuta(context);
    if (uid <= 0 || _subiendoColaRuta) return;
    setState(() => _subiendoColaRuta = true);
    try {
      final subidos = await ColaEntregasRutaOffline.instancia.sincronizar(
        widget.api,
        uid,
        local: _localDeContextoRuta(context),
      );
      if (!mounted) return;
      if (subidos > 0) {
        if (!silencioso) avisoCorto(context, 'Se subieron $subidos entrega(s) pendientes.');
        await _cargar(quieto: true);
      } else if (!silencioso) {
        avisoCorto(context, 'Aún no hay señal estable: se subirán solas al reconectar.', mal: true);
      }
    } finally {
      if (mounted) setState(() => _subiendoColaRuta = false);
    }
  }

  Future<void> _atender() async {
    try {
      exigirExito(await widget.api.post('/mi-panel/rutas/${widget.rutaId}/aceptar'));
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, _textoDelError(e), mal: true);
    }
  }

  Future<void> _abrirParada(Map<String, dynamic> p) async {
    final id = aInt(p['id']);
    final borrador = _borradores.putIfAbsent(id, BorradorDeParada.new);
    final enAlmacen = _estado == 'aceptada' && _mia;
    final enCargada = _estado == 'cargada';
    final hecho = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => enAlmacen && paradaPendiente(p) && !aBool(p['cargada']) && !paradaConDevolucion(p)
          ? RecibirPedidoPantalla(
              api: widget.api,
              parada: p,
              borrador: borrador,
              rutaId: widget.rutaId,
              quienCargoInicial: _rostrosCarga[widget.rutaId],
              alCambiarQuienCargo: (q) {
                if (q == null) {
                  _rostrosCarga.remove(widget.rutaId);
                } else {
                  _rostrosCarga[widget.rutaId] = q;
                }
              },
              identificarCargador: widget.identificarCargador,
            )
          : ParadaPantalla(
              api: widget.api,
              ruta: _rutaEfectiva ?? _r!,
              parada: p,
              turno: turnoDeParada(_lista, p),
              total: _lista.length,
              salida: _salida,
              puedeActuar: _estado == 'en_curso' && _mia,
              enAlmacen: enAlmacen,
              enCargada: enCargada,
              mia: _mia,
              arma: aBool((_rutaEfectiva ?? _r)?['arma']),
              carro: _carro,
              borrador: borrador,
            ),
    ));
    if (!mounted) return;
    if (hecho ?? false) {
      _borradores.remove(id);
      HapticFeedback.lightImpact();
    }
    unawaited(_cargar(quieto: !(hecho ?? false)));
  }

  String get _titulo {
    final r = _r;
    if (r != null && !_mia) return _estado == 'cargada' ? 'Cargado · ${txt(r, 'chofer')}' : 'Ruta de ${txt(r, 'chofer')}';
    return switch (_estado) {
      'aceptada' => 'Ve por la mercancía',
      'cargada' => 'Cargado · próxima salida',
      'terminada' => 'Ruta terminada',
      _ => 'Tu ruta',
    };
  }

  void _alTocarMapa(int id) {
    final p = _lista.where((x) => aInt(x['id']) == id).firstOrNull;
    if (p != null) _abrirParada(p);
  }

  Widget _desplazable(List<Widget> hijos, {double arriba = 8}) {
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(padding: EdgeInsets.fromLTRB(14, arriba, 14, 20), children: hijos),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _rutaEfectiva;
    final enAlmacen = _estado == 'aceptada' && _mia;
    final enCargada = _estado == 'cargada';
    final conMapa = r != null && !enAlmacen && !enCargada && rutaConMapa(r);
    final hijos = r == null
        ? const <Widget>[]
        : switch (_estado) {
            'aceptada' when _mia => _almacen(),
            'cargada' => _cargada(),
            'terminada' => _fin(),
            _ => _recorrido(),
          };
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      extendBodyBehindAppBar: conMapa,
      appBar: conMapa ? barraSobreElMapa(_titulo) : AppBar(title: Text(_titulo), backgroundColor: pal.pantalla(pal.superficie)),
      body: r == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : (conMapa
              ? HojaSobreMapa(
                  hoja: _hoja,
                  hijos: hijos,
                  pie: _pie(),
                  alAsentar: _mapa.abajo,
                  mapa: MapaDeRuta(control: _mapa, datos: datosDelMapa(r, carro: _carro), alTocar: _alTocarMapa),
                )
              : _desplazable(hijos)),
      bottomNavigationBar: r == null || conMapa ? null : _pie(),
    );
  }

  /// Pasarle la ruta a otro (quien arma rutas). Hecho, esta pantalla sobra: la ruta ya es de otra persona, y la lista de
  /// debajo se pone al día al volver.
  Future<void> _cambiarChofer() async {
    if (await abrirCambioDeChofer(context, widget.api, widget.rutaId) && mounted) Navigator.of(context).maybePop();
  }

  /// «Asignó Zoar Rollings · 12/11 09:28»: a quien preguntarle. Un servidor de antes del 12 nov 2026 no lo trae.
  Widget? _asigno({bool centrado = false}) {
    final t = asignoDeRuta(_r ?? const {});
    if (t.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(t, key: const ValueKey('mr_asigno'), textAlign: centrado ? TextAlign.center : null, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.gris)),
    );
  }

  List<Widget> _almacen() {
    final mapa = txt(_salida, 'mapa');
    final cuentan = _lista.where((p) => aBool(p['cargada']) || !paradaConDevolucion(p)).toList();
    final hechos = cuentan.where((p) => aBool(p['cargada'])).length;
    final asigno = _asigno();
    return [
      Text(_nombreSalida, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.2, color: pal.tinta)),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Recibe cada pedido: cuando termines, te carga la ruta.', style: TextStyle(fontSize: 14.5, color: pal.gris)),
            if (asigno != null) asigno,
          ],
        ),
      ),
      if (mapa.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OutlinedButton.icon(
            key: const ValueKey('mr_almacen'),
            onPressed: () => abrirEnlace(context, mapa),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            icon: const Icon(Icons.assistant_direction_rounded),
            label: const Text('Cómo llegar', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ),
      Row(
        children: [
          for (var i = 0; i < cuentan.length; i++)
            Expanded(
              child: Container(
                height: 6,
                margin: EdgeInsets.only(left: i == 0 ? 0 : 4),
                decoration: BoxDecoration(color: aBool(cuentan[i]['cargada']) ? _verde : pal.borde, borderRadius: BorderRadius.circular(3)),
              ),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 12),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: '$hechos de ${cuentan.length}', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
            TextSpan(text: cuentan.length == 1 ? ' pedido recibido' : ' pedidos recibidos'),
          ]),
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.gris),
        ),
      ),
      for (final p in _lista) _FilaCarga(parada: p, alTocar: () => _abrirParada(p)),
    ];
  }

  /// Arriba de una ruta ajena (`llevaHtml` de la web): en qué va y quién la asignó y, a quien arma rutas, «Cambiar chofer»
  /// o por qué ya no se puede. Un servidor de antes del 12 nov 2026 no trae nada de esto, y la ruta se ve como antes.
  Widget? _lleva() {
    final r = _r;
    if (r == null || _mia) return null;
    final arma = aBool(r['arma']);
    final asigno = asignoDeRuta(r);
    if (!arma && asigno.isEmpty) return null;
    final noCambia = txt(r, 'no_cambia_por');
    return Container(
      key: const ValueKey('mr_lleva'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SelloDeRuta(ruta: r),
              if (asigno.isNotEmpty) Text(asigno, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.4, color: pal.gris)),
            ],
          ),
          if (arma && noCambia.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: OutlinedButton.icon(
                key: const ValueKey('mr_cambiar_chofer'),
                onPressed: _cambiarChofer,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: const Icon(Icons.swap_horiz_rounded, size: 20),
                label: const Text('Cambiar chofer', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
              ),
            ),
          if (arma && noCambia.isNotEmpty && _estado != 'terminada')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(noCambia, key: const ValueKey('mr_no_cambia'), style: TextStyle(fontSize: 13, height: 1.4, color: pal.gris)),
            ),
        ],
      ),
    );
  }

  List<Widget> _recorrido() {
    final hechas = _lista.where((p) => !paradaPendiente(p)).length;
    final total = _lista.length;
    final lleva = _lleva();
    final uid = _uidDeContextoRuta(context);
    final pendRuta = uid > 0 ? ColaEntregasRutaOffline.instancia.pendientesDeRuta(uid, widget.rutaId) : const <EntregaRutaPendiente>[];
    final errCola = pendRuta.map((x) => x.ultimoError).whereType<String>().where((s) => s.isNotEmpty).firstOrNull;
    return [
      if (lleva != null) lleva,
      if (_esCacheOffline || pendRuta.isNotEmpty)
        Container(
          key: const ValueKey('mr_banner_cola_offline'),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: pal.claro(errCola != null ? const Color(0xFFFEE2E2) : const Color(0xFFFEF3C7)),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: pal.claro(errCola != null ? const Color(0xFFFCA5A5) : const Color(0xFFFCD34D))),
          ),
          child: Row(
            children: [
              Icon(
                pendRuta.isNotEmpty ? Icons.cloud_upload_outlined : Icons.wifi_off_rounded,
                size: 20,
                color: pal.oscuro(errCola != null ? _rojo : _ambar),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pendRuta.isEmpty
                          ? 'Modo sin conexión · puedes entregar y tomar fotos con normalidad'
                          : (pendRuta.length == 1
                              ? '1 parada guardada en el teléfono · se subirá al volver señal'
                              : '${pendRuta.length} paradas guardadas en el teléfono · se subirán al volver señal'),
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(errCola != null ? _rojo : const Color(0xFF92400E))),
                    ),
                    if (errCola != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(errCola, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: pal.oscuro(_rojo))),
                      ),
                  ],
                ),
              ),
              if (pendRuta.isNotEmpty)
                TextButton(
                  onPressed: _subiendoColaRuta ? null : () => _subirColaRuta(),
                  child: Text(_subiendoColaRuta ? 'Subiendo…' : 'Subir ya', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
            ],
          ),
        ),
      _Avance(lista: _lista),
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 12),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: '$hechas de $total', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
            TextSpan(text: total == 1 ? ' parada' : ' paradas'),
          ]),
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.gris),
        ),
      ),
      _Hilo(lista: _lista, salida: _nombreSalida, alTocar: _abrirParada, conSiguiente: true),
    ];
  }

  void _sincronizarSeleccionSalida() {
    for (final p in _lista.where((p) => paradaPendiente(p) && !paradaConDevolucion(p))) {
      _seleccionSalida.putIfAbsent(aInt(p['id']), () => true);
    }
  }

  List<int> _idsSeleccionadosSalida() {
    _sincronizarSeleccionSalida();
    return [
      for (final p in _lista)
        if (paradaPendiente(p) && !paradaConDevolucion(p) && (_seleccionSalida[aInt(p['id'])] ?? true)) aInt(p['id']),
    ];
  }

  Future<void> _ponerEnRutaAhora() async {
    final ids = _idsSeleccionadosSalida();
    if (ids.isEmpty) {
      avisoCorto(context, 'Selecciona al menos un pedido para poner en ruta.', mal: true);
      return;
    }
    setState(() => _poniendoEnRuta = true);
    try {
      final r = exigirExito(await widget.api.post(
        '/mi-panel/rutas/${widget.rutaId}/poner-en-ruta',
        {'paradas': jsonEncode(ids)},
      ));
      if (!mounted) return;
      _seleccionSalida.clear();
      avisoCorto(context, txt(r, 'msg').isEmpty ? '¡En ruta! Ya puedes ir a entregar.' : txt(r, 'msg'));
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, _textoDelError(e), mal: true);
    } finally {
      if (mounted) setState(() => _poniendoEnRuta = false);
    }
  }

  List<Widget> _cargada() {
    _sincronizarSeleccionSalida();
    final pendientes = _lista.where(paradaPendiente).toList();
    final lleva = _lleva();
    final asigno = _mia ? _asigno() : null;
    final chofer = txt(_r ?? const {}, 'chofer');
    return [
      if (lleva != null) lleva,
      Text('⏳ Pendiente para próxima salida', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.2, color: pal.tinta)),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _mia
                  ? 'Estos pedidos quedaron pendientes (cerrado o cliente no contestó) y ya tienes la mercancía cargada. Elige los que vas a sacar ahora y ponlos en ruta.'
                  : 'Pedidos ya cargados con $chofer esperando que los ponga en ruta para su próxima salida.',
              style: TextStyle(fontSize: 14.5, height: 1.35, color: pal.gris),
            ),
            if (asigno != null) asigno,
          ],
        ),
      ),
      for (final p in pendientes)
        _FilaCargadaSalida(
          parada: p,
          mia: _mia,
          salida: _nombreSalida,
          seleccionada: _seleccionSalida[aInt(p['id'])] ?? true,
          alAlternar: _poniendoEnRuta
              ? null
              : () => setState(() {
                    final id = aInt(p['id']);
                    _seleccionSalida[id] = !(_seleccionSalida[id] ?? true);
                  }),
          alAbrir: () => _abrirParada(p),
        ),
    ];
  }

  List<Widget> _fin() {
    int cuenta(String e) => _lista.where((p) => txt(p, 'estado') == e).length;
    final partes = [
      if (cuenta('entregada') > 0) '${cuenta('entregada')} ${cuenta('entregada') == 1 ? 'entregada' : 'entregadas'}',
      if (cuenta('pospuesta') > 0) '${cuenta('pospuesta')} próx. salida',
      if (cuenta('no_entregada') > 0) '${cuenta('no_entregada')} sin entregar',
      if (cuenta('devuelta') > 0) '${cuenta('devuelta')} ${cuenta('devuelta') == 1 ? 'devuelta' : 'devueltas'}',
    ];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 18),
        child: Column(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: pal.claro(const Color(0xFFDCFCE7)), shape: BoxShape.circle),
              child: Icon(Icons.check_rounded, size: 40, color: pal.oscuro(_verde)),
            ),
            const SizedBox(height: 12),
            Text(_mia ? '¡Terminaste la ruta!' : 'Ruta terminada', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 2),
            Text(partes.join(' · '), textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.gris)),
            if (_asigno(centrado: true) case final asigno?) asigno,
          ],
        ),
      ),
      _Hilo(lista: _lista, salida: _nombreSalida, alTocar: _abrirParada, conSiguiente: false),
    ];
  }

  Widget? _pie() {
    if (!_mia && _estado != 'terminada') return null;
    final Widget hijo;
    switch (_estado) {
      case 'aceptada':
        final sig = _lista.where((p) => paradaPendiente(p) && !aBool(p['cargada']) && !paradaConDevolucion(p)).firstOrNull;
        if (sig == null) return null;
        hijo = _BotonGrande(clave: 'mr_recibir', texto: 'Recibir: ${txt(sig, 'cliente')}', color: pal.tinta, letra: pal.tarjeta, alTocar: () => _abrirParada(sig));
      case 'cargada':
        final disponibles = _lista.where((p) => paradaPendiente(p) && !paradaConDevolucion(p)).toList();
        if (disponibles.isEmpty) return null;
        final elegidas = _idsSeleccionadosSalida();
        hijo = _BotonGrande(
          clave: 'mr_poner_en_ruta',
          texto: _poniendoEnRuta ? 'Poniendo en ruta…' : '🚚 Poner en ruta ahora (${elegidas.length})',
          color: _verde,
          alTocar: _poniendoEnRuta || elegidas.isEmpty ? null : _ponerEnRutaAhora,
        );
      case 'terminada':
        hijo = _BotonGrande(clave: 'mr_listo', texto: 'Listo', color: pal.tinta, letra: pal.tarjeta, alTocar: () => Navigator.of(context).maybePop());
      case 'cerrada':
        hijo = _BotonGrande(clave: 'mr_atender', texto: 'Atender', color: _verde, alTocar: _atender);
      default:
        final lista = ordenDelHilo(_lista).where(paradaPendiente).toList();
        if (lista.isEmpty) return null;
        final sig = lista.first;
        final dev = paradaConDevolucion(sig);
        hijo = _BotonGrande(
          clave: 'mr_ir',
          texto: '${dev ? 'Devolver: ' : 'Ir a '}${txt(sig, 'cliente')}',
          color: dev ? _rojo : pal.tinta,
          letra: dev ? Colors.white : pal.tarjeta,
          alTocar: () => _abrirParada(sig),
        );
    }
    return _Pie(child: hijo);
  }
}

/// La barra de abajo: la acción a la altura del pulgar.
class _Pie extends StatelessWidget {
  const _Pie({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.tarjeta,
      elevation: 8,
      child: SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(14, 10, 14, 12), child: child)),
    );
  }
}

class _BotonGrande extends StatelessWidget {
  const _BotonGrande({required this.clave, required this.texto, required this.color, required this.alTocar, this.letra = Colors.white});

  final String clave;
  final String texto;
  final Color color;
  final Color letra;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      key: ValueKey(clave),
      onPressed: alTocar,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: letra,
        minimumSize: const Size.fromHeight(56),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
    );
  }
}

/// El avance: un tramo por parada, en el orden en que se recorre. Lo que se devuelve va al final, en rojo.
class _Avance extends StatelessWidget {
  const _Avance({required this.lista});

  final List<Map<String, dynamic>> lista;

  Color _tono(Map<String, dynamic> p) => switch (txt(p, 'estado')) {
        'entregada' => _verde,
        'pospuesta' => const Color(0xFFEA580C),
        'no_entregada' => const Color(0xFFD97706),
        'devuelta' => _rojo,
        _ => paradaConDevolucion(p) ? _rojo : pal.borde,
      };

  @override
  Widget build(BuildContext context) {
    final orden = [...lista.where((p) => !paradaPendiente(p)), ...ordenDelHilo(lista).where(paradaPendiente)];
    return Row(
      children: [
        for (var i = 0; i < orden.length; i++)
          Expanded(
            child: Container(
              height: 6,
              margin: EdgeInsets.only(left: i == 0 ? 0 : 4),
              decoration: BoxDecoration(color: _tono(orden[i]), borderRadius: BorderRadius.circular(3)),
            ),
          ),
      ],
    );
  }
}

/// El hilo: la ruta de arriba abajo, desde el almacén. Hace de mapa mientras no lo haya.
class _Hilo extends StatelessWidget {
  const _Hilo({required this.lista, required this.salida, required this.alTocar, required this.conSiguiente});

  final List<Map<String, dynamic>> lista;
  final String salida;
  final void Function(Map<String, dynamic>) alTocar;
  final bool conSiguiente;

  @override
  Widget build(BuildContext context) {
    final orden = ordenDelHilo(lista);
    final sig = conSiguiente ? orden.where(paradaPendiente).firstOrNull : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Nudo(
          ultimo: orden.isEmpty,
          marca: _Marca(fondo: pal.tarjeta, borde: pal.borde, child: Icon(Icons.warehouse_rounded, size: 15, color: pal.gris)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 14),
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Salida de '),
                TextSpan(text: salida, style: TextStyle(color: pal.tinta)),
              ]),
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.gris),
            ),
          ),
        ),
        for (var i = 0; i < orden.length; i++)
          _Nudo(
            ultimo: i == orden.length - 1,
            marca: _marcaDe(orden[i], identical(orden[i], sig)),
            child: _Tarjeta(parada: orden[i], sigue: identical(orden[i], sig), salida: salida, alTocar: () => alTocar(orden[i])),
          ),
      ],
    );
  }

  Widget _marcaDe(Map<String, dynamic> p, bool sigue) {
    final estado = txt(p, 'estado');
    Widget icono(IconData i, Color c) => Icon(i, size: 16, color: c);
    if (estado == 'entregada') return _Marca(fondo: _verde, borde: _verde, child: icono(Icons.check_rounded, Colors.white));
    if (estado == 'pospuesta') {
      return _Marca(
        fondo: pal.claro(const Color(0xFFFFEDD5)),
        borde: const Color(0xFFEA580C),
        child: icono(Icons.lock_rounded, pal.oscuro(const Color(0xFF9A3412))),
      );
    }
    if (estado == 'no_entregada') return _Marca(fondo: pal.claro(const Color(0xFFFEF3C7)), borde: const Color(0xFFD97706), child: icono(Icons.priority_high_rounded, pal.oscuro(_ambar)));
    if (estado == 'devuelta' || paradaConDevolucion(p)) return _Marca(fondo: _rojo, borde: _rojo, child: icono(Icons.undo_rounded, Colors.white));
    final n = Text(
      '${turnoDeParada(lista, p)}',
      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: sigue ? Colors.white : pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
    );
    return sigue
        ? _Marca(fondo: pal.azulPrimario, borde: pal.azulPrimario, halo: pal.azulPrimario.withValues(alpha: .22), child: n)
        : _Marca(fondo: pal.tarjeta, borde: pal.borde, child: n);
  }
}

class _Nudo extends StatelessWidget {
  const _Nudo({required this.marca, required this.child, required this.ultimo});

  final Widget marca;
  final Widget child;
  final bool ultimo;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 38,
            child: Stack(
              children: [
                if (!ultimo) Positioned(left: 13, top: 24, bottom: 0, width: 2, child: ColoredBox(color: pal.borde)),
                Positioned(left: 0, top: 11, child: marca),
              ],
            ),
          ),
          Expanded(child: Padding(padding: EdgeInsets.only(bottom: ultimo ? 0 : 10), child: child)),
        ],
      ),
    );
  }
}

class _Marca extends StatelessWidget {
  const _Marca({required this.fondo, required this.borde, required this.child, this.halo});

  final Color fondo;
  final Color borde;
  final Color? halo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final h = halo;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fondo,
        shape: BoxShape.circle,
        border: Border.all(color: borde, width: 2),
        boxShadow: h == null ? null : [BoxShadow(color: h, spreadRadius: 4)],
      ),
      child: child,
    );
  }
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.parada, required this.sigue, required this.salida, required this.alTocar});

  final Map<String, dynamic> parada;
  final bool sigue;
  final String salida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final p = parada;
    final hecha = !paradaPendiente(p);
    final dev = paradaConDevolucion(p) && !hecha;
    final km = p['km'];
    final direccion = txt(p, 'direccion');
    final Color fondo = hecha ? Colors.transparent : (dev ? pal.claro(const Color(0xFFFEF2F2)) : pal.tarjeta);
    final Color linea = hecha ? Colors.transparent : (dev ? const Color(0xFFFCA5A5) : (sigue ? pal.azulPrimario : pal.borde));
    return Material(
      color: fondo,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: linea, width: sigue ? 1.5 : 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('mr_parada_${aInt(p['id'])}'),
        onTap: alTocar,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: hecha ? 10 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(txt(p, 'cliente'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.25, color: pal.tinta))),
                  if (km != null && !hecha && !dev)
                    Padding(
                      padding: const EdgeInsets.only(left: 8, top: 2),
                      child: Text('${cantidadDeRuta(km)} km', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris)),
                    ),
                ],
              ),
              if (!hecha)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(direccion.isEmpty ? 'Sin dirección' : direccion, style: TextStyle(fontSize: 13.5, color: pal.gris)),
                ),
              if (hecha || dev || paradaDeTraslado(p) || txt(p, 'tipo').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: hecha
                      ? _SelloDeParada(estado: txt(p, 'estado'), hora: txt(p, 'hecho'))
                      : (dev
                          ? Pastilla('Devolución: regrésalo a $salida', fondo: pal.claro(const Color(0xFFFEE2E2)), letra: pal.oscuro(const Color(0xFF991B1B)))
                          // Una transferencia a una tienda (19 nov 2026), no un pedido de un cliente.
                          : (paradaDeTraslado(p)
                              ? const ChipTraslado()
                              : Pastilla(txt(p, 'tipo').toUpperCase(), fondo: pal.claro(const Color(0xFFEDE9FE)), letra: pal.oscuro(const Color(0xFF6D28D9))))),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelloDeParada extends StatelessWidget {
  const _SelloDeParada({required this.estado, required this.hora});

  final String estado;
  final String hora;

  @override
  Widget build(BuildContext context) {
    final cuando = hora.isEmpty ? '' : ' · $hora';
    return switch (estado) {
      'entregada' => Pastilla('Entregada$cuando', fondo: pal.claro(const Color(0xFFDCFCE7)), letra: pal.oscuro(const Color(0xFF166534))),
      'pospuesta' => Pastilla('🔒 Pendiente próx. salida$cuando', fondo: pal.claro(const Color(0xFFFFEDD5)), letra: pal.oscuro(const Color(0xFF9A3412))),
      'devuelta' => Pastilla('Devuelta$cuando', fondo: pal.claro(const Color(0xFFFEE2E2)), letra: pal.oscuro(const Color(0xFF991B1B))),
      _ => Pastilla('No se pudo entregar$cuando', fondo: pal.claro(const Color(0xFFFEF3C7)), letra: pal.oscuro(const Color(0xFF92400E))),
    };
  }
}

/// Una cantidad con coma y sin decimales de sobra: 24, 2,5.
String cantidadDeRuta(dynamic n) {
  final v = num.tryParse('$n') ?? 0;
  return (v == v.truncate() ? '${v.toInt()}' : '$v').replaceAll('.', ',');
}

/// Un monto con sus dos decimales y coma: 321,50.
String _dinero(dynamic n) => (num.tryParse('$n') ?? 0).toStringAsFixed(2).replaceAll('.', ',');

class _FilaCargadaSalida extends StatelessWidget {
  const _FilaCargadaSalida({
    required this.parada,
    required this.mia,
    required this.salida,
    required this.seleccionada,
    required this.alAlternar,
    required this.alAbrir,
  });

  final Map<String, dynamic> parada;
  final bool mia;
  final String salida;
  final bool seleccionada;
  final VoidCallback? alAlternar;
  final VoidCallback alAbrir;

  @override
  Widget build(BuildContext context) {
    final p = parada;
    final id = aInt(p['id']);
    final dev = paradaConDevolucion(p);
    final lineas = aListaDeMapas(p['lineas']).length;
    final factura = numeroDeParada(p);
    final direccion = txt(p, 'direccion');
    if (!mia || dev) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: dev ? pal.claro(const Color(0xFFFEF2F2)) : pal.tarjeta,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: dev ? const Color(0xFFFCA5A5) : pal.borde)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('mr_parada_$id'),
            onTap: alAbrir,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(txt(p, 'cliente'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                        Text('$factura · $lineas ${lineas == 1 ? 'producto' : 'productos'}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.gris)),
                        if (direccion.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(direccion, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: dev
                              ? Pastilla('↩ Devolución pedida: regrésalo a $salida', fondo: pal.claro(const Color(0xFFFEE2E2)), letra: pal.oscuro(const Color(0xFF991B1B)))
                              : Pastilla('📦 Ya cargado', fondo: pal.claro(const Color(0xFFFFEDD5)), letra: pal.oscuro(const Color(0xFF9A3412))),
                        ),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: seleccionada ? _verde : pal.borde, width: seleccionada ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Checkbox(
              key: ValueKey('mr_chk_salida_$id'),
              value: seleccionada,
              activeColor: _verde,
              onChanged: alAlternar == null ? null : (_) => alAlternar!(),
            ),
            Expanded(
              child: InkWell(
                key: ValueKey('mr_parada_$id'),
                onTap: alAbrir,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(txt(p, 'cliente'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                            Text('$factura · $lineas ${lineas == 1 ? 'producto' : 'productos'}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.gris)),
                            if (direccion.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(direccion, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                              ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: pal.gris),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TarjetaQuienCargo extends StatelessWidget {
  const _TarjetaQuienCargo({required this.nombre, required this.cargo, this.fotoUrl = '', this.fotoBytes});

  final String nombre;
  final String cargo;
  final String fotoUrl;
  final Uint8List? fotoBytes;

  @override
  Widget build(BuildContext context) {
    final url = fotoUrl.isEmpty ? '' : urlDelSitio(fotoUrl);
    final tieneFoto = fotoBytes != null || url.isNotEmpty;
    final avatar = Container(
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFDCFCE7)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.claro(const Color(0xFF86EFAC))),
      ),
      clipBehavior: Clip.antiAlias,
      child: fotoBytes != null
          ? Image.memory(fotoBytes!, fit: BoxFit.cover, width: 54, height: 54)
          : (url.isNotEmpty
              ? FotoDeRed(url, ancho: 54, alto: 54, respaldo: Icon(Icons.person_rounded, size: 28, color: pal.oscuro(_verde)))
              : Icon(Icons.person_rounded, size: 28, color: pal.oscuro(_verde))),
    );
    return Row(
      children: [
        GestureDetector(
          key: const ValueKey('mr_quien_cargo_foto'),
          onTap: !tieneFoto
              ? null
              : () => verImagenes(
                    context,
                    [fotoBytes != null ? MemoryImage(fotoBytes!) : NetworkImage(url)],
                    titulo: nombre,
                  ),
          child: avatar,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(nombre, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
              if (cargo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(cargo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.gris)),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text('✓ Reconocido por su rostro', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(_verde))),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Un pedido por recibir en el almacén.
class _FilaCarga extends StatelessWidget {
  const _FilaCarga({required this.parada, required this.alTocar});

  final Map<String, dynamic> parada;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final p = parada;
    final cargada = aBool(p['cargada']);
    final dev = paradaConDevolucion(p) && !cargada && paradaPendiente(p);
    final lineas = aListaDeMapas(p['lineas']).length;
    final factura = numeroDeParada(p);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: dev ? pal.claro(const Color(0xFFFEF2F2)) : pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: dev ? const Color(0xFFFCA5A5) : pal.borde)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('mr_carga_${aInt(p['id'])}'),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(txt(p, 'cliente'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                      Text('$factura · $lineas ${lineas == 1 ? 'producto' : 'productos'}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.gris)),
                      if (dev)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Pastilla('Devolución pedida: no lo cargues', fondo: pal.claro(const Color(0xFFFEE2E2)), letra: pal.oscuro(const Color(0xFF991B1B))),
                        ),
                    ],
                  ),
                ),
                if (cargada)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Pastilla('Recibido', fondo: pal.claro(const Color(0xFFDCFCE7)), letra: pal.oscuro(const Color(0xFF166534))),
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

class _Productos extends StatelessWidget {
  const _Productos({required this.lineas});

  final List<Map<String, dynamic>> lineas;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < lineas.length; i++) ...[
          if (i > 0) Divider(height: 16, color: pal.borde),
          Row(
            children: [
              _FotoProducto(url: txt(lineas[i], 'imagen')),
              const SizedBox(width: 10),
              Expanded(child: Text(txt(lineas[i], 'producto'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.tinta))),
              const SizedBox(width: 8),
              Text(
                '${cantidadDeRuta(lineas[i]['cantidad'])} ${txt(lineas[i], 'unidad')}',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _FotoProducto extends StatelessWidget {
  const _FotoProducto({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final hueco = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10)),
      child: Icon(Icons.inventory_2_outlined, size: 22, color: pal.gris),
    );
    if (url.isEmpty) return hueco;
    return ClipRRect(borderRadius: BorderRadius.circular(10), child: FotoDeRed(urlDelSitio(url), ancho: 48, alto: 48, respaldo: hueco));
  }
}

/// Una parada: quién es, cómo llegar y qué se le lleva. La que tiene una devolución no se entrega: vuelve adonde salió.
class ParadaPantalla extends StatefulWidget {
  const ParadaPantalla({
    super.key,
    required this.api,
    required this.ruta,
    required this.parada,
    required this.turno,
    required this.total,
    required this.salida,
    required this.puedeActuar,
    required this.enAlmacen,
    this.enCargada = false,
    required this.mia,
    this.arma = false,
    required this.carro,
    required this.borrador,
  });

  final Api api;
  final Map<String, dynamic> ruta;
  final Map<String, dynamic> parada;
  final int turno;
  final int total;
  final Map<String, dynamic> salida;
  final bool puedeActuar;

  /// Todavía se está recibiendo la mercancía: lo que tiene una devolución ni se carga.
  final bool enAlmacen;

  /// Mercancía ya cargada esperando próxima salida (`estado == 'cargada'`).
  final bool enCargada;

  /// La lleva quien mira: solo él navega.
  final bool mia;

  /// Quien mira tiene permiso de armar/verificar rutas (coordinación).
  final bool arma;

  /// Por dónde va, al abrir.
  final Map<String, dynamic>? carro;
  final BorradorDeParada borrador;

  @override
  State<ParadaPantalla> createState() => _ParadaPantallaState();
}

class _ParadaPantallaState extends State<ParadaPantalla> {
  bool _ocupado = false;
  final _mapa = ControlDelMapa();
  final _hoja = DraggableScrollableController();
  Map<String, dynamic>? _camino;
  bool _navegando = false;
  bool _suelto = false;
  bool _conVoz = true;
  Map<String, dynamic>? _guia;
  final _dicho = <int, int>{};

  Map<String, dynamic>? get _carro => widget.mia ? (RastreoDeRuta.instancia.posicion.value ?? widget.carro) : widget.carro;
  bool get _conMapa => !widget.enAlmacen && !widget.enCargada && _p['punto'] != null;

  @override
  void initState() {
    super.initState();
    RastreoDeRuta.instancia.posicion.addListener(_alMoverse);
    if (_conMapa && !_hecha) _pedirCamino(_carro);
  }

  @override
  void dispose() {
    RastreoDeRuta.instancia.posicion.removeListener(_alMoverse);
    if (_navegando) unawaited(VozDeRuta.callar());
    _hoja.dispose();
    super.dispose();
  }

  void _alMoverse() {
    final c = RastreoDeRuta.instancia.posicion.value;
    if (c != null && widget.mia) _mapa.moverCarro(c);
  }

  void _hablar(String texto) {
    if (_conVoz) unawaited(VozDeRuta.decir(texto));
  }

  Future<void> _pedirCamino(Map<String, dynamic>? desde) async {
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/rutas/paradas/${aInt(_p['id'])}/camino', query: {
        if (desde != null) 'lat': '${desde['lat']}',
        if (desde != null) 'lng': '${desde['lng']}',
      }));
      if (mounted) setState(() => _camino = r);
    } on ApiError {
      // Sin el camino el punto del cliente sigue en el mapa, y «Google Maps» lleva igual.
    }
  }

  void _navegar() {
    if (RastreoDeRuta.instancia.posicion.value == null) {
      avisoCorto(context, 'No tengo tu ubicación: activa el GPS del teléfono para navegar.', mal: true);
      return;
    }
    _dicho.clear();
    setState(() {
      _navegando = true;
      _suelto = false;
      _guia = null;
    });
    _hoja.animateTo(HojaSobreMapa.baja, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
    _mapa.navegar(true);
    _hablar('Vamos a ${txt(_p, 'cliente')}');
  }

  void _salirDeNavegacion() {
    _mapa.navegar(false);
    unawaited(VozDeRuta.callar());
    _hoja.animateTo(HojaSobreMapa.media, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
    setState(() {
      _navegando = false;
      _suelto = false;
      _guia = null;
    });
  }

  /// La indicación que toca. Al llegar la ficha sube sola, con el botón de entregar a mano.
  void _alGuiar(Map<String, dynamic> g) {
    if (!_navegando || !mounted) return;
    if (aInt(g['total']) < 60) {
      _salirDeNavegacion();
      _hablar('Llegaste');
      avisoCorto(context, '¡Llegaste!');
      return;
    }
    setState(() => _guia = g);
    final frase = fraseDelGiro(g, _dicho);
    if (frase != null) _hablar(frase);
  }

  int get _segundosQueFaltan {
    final total = aInt(_camino?['metros']);
    final falta = aInt(_guia?['total']);
    return total > 0 ? falta * aInt(_camino?['segundos']) ~/ total : falta ~/ 8;
  }

  Map<String, dynamic> get _p => widget.parada;
  bool get _hecha => !paradaPendiente(_p);
  bool get _dev => paradaConDevolucion(_p) && !_hecha;
  String get _nombreSalida => txt(widget.salida, 'nombre').isEmpty ? 'el almacén' : txt(widget.salida, 'nombre');

  Future<void> _ir(Widget pantalla) async {
    final hecho = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => pantalla));
    if (mounted && (hecho ?? false)) Navigator.of(context).pop(true);
  }

  Future<void> _devuelto() async {
    setState(() => _ocupado = true);
    try {
      exigirExito(await widget.api.post('/mi-panel/rutas/paradas/${aInt(_p['id'])}/devuelta'));
      if (!mounted) return;
      avisoCorto(context, 'Devuelta.');
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisoCorto(context, _textoDelError(e), mal: true);
    }
  }

  Future<void> _sacarDeRutaCoordinacion() async {
    if (_ocupado) return;
    final motivo = await pedirMotivoDevolverVerificacion(
      context,
      folio: numeroDeParada(_p),
      chofer: txt(widget.ruta, 'chofer'),
      rutaNombre: nombreDeRuta(widget.ruta),
      esTraslado: paradaDeTraslado(_p),
    );
    if (motivo == null || !mounted) return;
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.api.post('/mi-panel/rutas/paradas/${aInt(_p['id'])}/quitar', {'motivo': motivo}));
      if (!mounted) return;
      avisoCorto(context, txt(r, 'msg').isEmpty ? 'Devuelto a verificación.' : txt(r, 'msg'));
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisoCorto(context, _textoDelError(e), mal: true);
    }
  }

  List<String> _fotos(String etapa) => [for (final u in (aMapa(_p['fotos'])[etapa] as List?) ?? const []) '$u'];

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final lineas = aListaDeMapas(p['lineas']);
    final direccion = txt(p, 'direccion');
    final factura = _fotos('factura');
    final conMapa = _conMapa;
    final puedeNavegar = widget.mia && widget.puedeActuar && conMapa;
    final telefono = txt(p, 'telefono').replaceAll(RegExp(r'[^\d+]'), '');
    final mapa = _dev ? txt(widget.salida, 'mapa') : txt(p, 'mapa');
    final meta = [
      numeroDeParada(p),
      if (paradaDeTraslado(p)) 'a la tienda' else if (txt(p, 'tipo').isNotEmpty) '0 al cliente' else '\$${_dinero(p['total'])}',
    ].join(' · ');
    final hijos = <Widget>[
          if (_dev)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: _rojo, borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Devolución pedida', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    widget.enAlmacen ? 'No lo cargues: se queda en $_nombreSalida.' : 'No lo entregues: regrésalo a $_nombreSalida.',
                    style: const TextStyle(color: Color(0xFFFEE2E2), fontSize: 14),
                  ),
                  if (txt(aMapa(p['devolucion']), 'motivo').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(txt(aMapa(p['devolucion']), 'motivo'), style: const TextStyle(color: Color(0xFFFEE2E2), fontSize: 14)),
                    ),
                ],
              ),
            ),
          Text(txt(p, 'cliente'), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.2, color: pal.tinta)),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(direccion.isEmpty ? 'Sin dirección' : direccion, style: TextStyle(fontSize: 14.5, color: pal.gris)),
          ),
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(meta, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris))),
          if (aInt(_camino?['metros']) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                textoDeLlegada(aInt(_camino?['segundos']), aInt(_camino?['metros'])),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF6D28D9))),
              ),
            ),
          if (_hecha) Padding(padding: const EdgeInsets.only(top: 8), child: Align(alignment: Alignment.centerLeft, child: _SelloDeParada(estado: txt(p, 'estado'), hora: txt(p, 'hecho')))),
          const SizedBox(height: 14),
          if (!_hecha)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  _Accion(clave: 'mr_llamar', icono: Icons.call_rounded, texto: 'Llamar', alTocar: telefono.isEmpty ? null : () => abrirEnlace(context, 'tel:$telefono')),
                  const SizedBox(width: 8),
                  if (puedeNavegar) ...[
                    _Accion(clave: 'mr_navegar', icono: Icons.navigation_rounded, texto: 'Navegar', fuerte: true, alTocar: _navegar),
                    const SizedBox(width: 8),
                  ],
                  _Accion(
                    clave: 'mr_llegar',
                    icono: Icons.assistant_direction_rounded,
                    texto: _dev ? 'Al almacén' : (puedeNavegar ? 'Google Maps' : 'Cómo llegar'),
                    alTocar: mapa.isEmpty ? null : () => abrirEnlace(context, mapa),
                  ),
                  const SizedBox(width: 8),
                  _Accion(
                    clave: 'mr_factura',
                    icono: Icons.receipt_long_rounded,
                    texto: 'Factura',
                    alTocar: factura.isEmpty ? null : () => verImagenes(context, [for (final u in factura) NetworkImage(urlDelSitio(u))], titulo: 'Factura'),
                  ),
                ],
              ),
            ),
          BloqueCheckin(
            titulo: _hecha ? 'Lo que llevaba' : 'Lo que llevas',
            lado: Text('${lineas.length} ${lineas.length == 1 ? 'producto' : 'productos'}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
            child: _Productos(lineas: lineas),
          ),
          if (txt(aMapa(p['quien_cargo']), 'nombre').isNotEmpty)
            BloqueCheckin(
              titulo: '👤 Quién cargó la mercancía',
              child: _TarjetaQuienCargo(
                nombre: txt(aMapa(p['quien_cargo']), 'nombre'),
                cargo: txt(aMapa(p['quien_cargo']), 'cargo'),
                fotoUrl: txt(aMapa(p['quien_cargo']), 'foto'),
              ),
            ),
          if (_hecha && txt(p, 'motivo').isNotEmpty) BloqueCheckin(titulo: 'Qué pasó', child: Text(txt(p, 'motivo'), style: TextStyle(color: pal.tinta))),
          if (_hecha)
            for (final (etapa, titulo) in const [
              ('entregado', 'La entrega'),
              ('firmada', 'Factura firmada'),
              ('cliente_ausente', 'Cerrado / No contestó'),
              ('no_entrega', 'Lo que pasó'),
            ])
              if (_fotos(etapa).isNotEmpty) BloqueCheckin(titulo: titulo, child: _FotosHechas(urls: _fotos(etapa), titulo: titulo)),
          if (aBool(p['cargada'])) ...[
            if (_fotos('carga').isNotEmpty) BloqueCheckin(titulo: 'La mercancía', child: _FotosHechas(urls: _fotos('carga'), titulo: 'La mercancía')),
            if (!_hecha && _fotos('cliente_ausente').isNotEmpty)
              BloqueCheckin(titulo: 'Cerrado / No contestó', child: _FotosHechas(urls: _fotos('cliente_ausente'), titulo: 'Cerrado / No contestó')),
          ],
          if (aBool(p['_cola_offline']) && (p['_fotos_locales'] is List) && (p['_fotos_locales'] as List).isNotEmpty)
            BloqueCheckin(
              titulo: '⏳ Fotos guardadas en el teléfono (por subir)',
              child: SizedBox(
                height: 86,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final rutaLocal in (p['_fotos_locales'] as List).map(aTexto).where((s) => s.isNotEmpty))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.file(
                            File(rutaLocal),
                            width: 80,
                            height: 80,
                            fit: BoxFit.cover,
                            errorBuilder: (ctx, err, st) => Container(
                              width: 80,
                              height: 80,
                              color: pal.superficie,
                              child: Icon(Icons.image_outlined, color: pal.gris),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    ];
    final choferPuedeDevolverCargada = widget.mia && (widget.enCargada || (widget.enAlmacen && aBool(p['cargada']))) && !_dev;
    final coordPuedeSacar = !widget.mia && widget.arma && !_hecha && txt(widget.ruta, 'estado') != 'terminada';
    final mostrarPie = !_hecha &&
        !_navegando &&
        (widget.puedeActuar || ((widget.enAlmacen || widget.enCargada) && widget.mia && _dev) || choferPuedeDevolverCargada || coordPuedeSacar);
    final pie = mostrarPie ? _pie() : null;
    final titulo = 'Parada ${widget.turno} de ${widget.total}';
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      extendBodyBehindAppBar: conMapa,
      appBar: conMapa ? (_navegando ? null : barraSobreElMapa(titulo)) : AppBar(title: Text(titulo), backgroundColor: pal.pantalla(pal.superficie)),
      body: conMapa
          ? HojaSobreMapa(
              hoja: _hoja,
              hijos: hijos,
              pie: pie,
              alAsentar: _mapa.abajo,
              mapa: MapaDeRuta(
                control: _mapa,
                datos: datosDeParada(widget.ruta, p, _camino, _carro),
                alGuiar: _alGuiar,
                alSoltar: () => setState(() => _suelto = true),
                alDesviarse: (lat, lng) => _pedirCamino({'lat': lat, 'lng': lng}),
              ),
              encima: !_navegando
                  ? null
                  : Positioned.fill(
                      child: _PanelDeNavegacion(
                        guia: _guia,
                        cliente: txt(p, 'cliente'),
                        segundos: _segundosQueFaltan,
                        conVoz: _conVoz,
                        suelto: _suelto,
                        telefono: telefono,
                        alSalir: _salirDeNavegacion,
                        alCambiarVoz: () {
                          setState(() => _conVoz = !_conVoz);
                          if (!_conVoz) unawaited(VozDeRuta.callar());
                        },
                        alCentrar: () {
                          setState(() => _suelto = false);
                          _mapa.centrar();
                        },
                      ),
                    ),
            )
          : ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 20), children: hijos),
      bottomNavigationBar: conMapa ? null : pie,
    );
  }

  Widget _pie() {
    if (widget.mia && _dev) {
      final texto = widget.enAlmacen ? 'No lo cargué' : 'Ya lo devolví';
      return _Pie(child: _BotonGrande(clave: 'mr_devuelto', texto: _ocupado ? 'Enviando…' : texto, color: _rojo, alTocar: _ocupado ? null : _devuelto));
    }
    if (!widget.mia && widget.arma && !_hecha && txt(widget.ruta, 'estado') != 'terminada') {
      return _Pie(
        child: OutlinedButton(
          key: const ValueKey('mr_sacar_verif'),
          onPressed: _ocupado ? null : _sacarDeRutaCoordinacion,
          style: OutlinedButton.styleFrom(
            backgroundColor: pal.claro(const Color(0xFFFEF2F2)),
            foregroundColor: pal.oscuro(_rojo),
            side: const BorderSide(color: Color(0xFFFCA5A5)),
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: Text(
            _ocupado ? 'Devolviendo…' : '↩ Devolver a verificación',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ),
      );
    }
    if (widget.mia && !widget.puedeActuar) {
      return _Pie(
        child: OutlinedButton(
          key: const ValueKey('mr_no'),
          onPressed: _ocupado
              ? null
              : () => _ir(NoEntregadaPantalla(
                    api: widget.api,
                    parada: _p,
                    borrador: widget.borrador,
                    rutaId: aInt(widget.ruta['id']),
                    enCalle: false,
                  )),
          style: OutlinedButton.styleFrom(
            foregroundColor: pal.oscuro(_rojo),
            side: const BorderSide(color: Color(0xFFFCA5A5)),
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: const Text(
            '↩ Devolver a verificación',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ),
      );
    }
    final esTraslado = paradaDeTraslado(_p);
    return _Pie(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BotonGrande(
            clave: 'mr_llegue',
            texto: '✓ Llegué, entregar',
            color: _verde,
            alTocar: () => _ir(EntregaParadaPantalla(api: widget.api, parada: _p, borrador: widget.borrador, rutaId: aInt(widget.ruta['id']))),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: OutlinedButton(
                  key: const ValueKey('mr_posponer'),
                  onPressed: () => _ir(PosponerParadaPantalla(api: widget.api, parada: _p, borrador: widget.borrador, rutaId: aInt(widget.ruta['id']))),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: pal.claro(const Color(0xFFFFFBEB)),
                    foregroundColor: pal.oscuro(_ambar),
                    side: BorderSide(color: pal.claro(const Color(0xFFFCD34D))),
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('🔒 Cerrado / No contesta', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: esTraslado ? 3 : 2,
                child: OutlinedButton(
                  key: const ValueKey('mr_no'),
                  onPressed: () => _ir(NoEntregadaPantalla(api: widget.api, parada: _p, borrador: widget.borrador, rutaId: aInt(widget.ruta['id']), enCalle: true)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: pal.oscuro(_rojo),
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(
                    esTraslado ? '↩ Devolver a verificación' : 'Otro problema',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Navegar, como un navegador de carro: la indicación arriba, el tiempo abajo y la voz a mano.
class _PanelDeNavegacion extends StatelessWidget {
  const _PanelDeNavegacion({
    required this.guia,
    required this.cliente,
    required this.segundos,
    required this.conVoz,
    required this.suelto,
    required this.telefono,
    required this.alSalir,
    required this.alCambiarVoz,
    required this.alCentrar,
  });

  static const _morado = Color(0xFF4C1D95);

  final Map<String, dynamic>? guia;
  final String cliente;
  final int segundos;
  final bool conVoz;
  final bool suelto;
  final String telefono;
  final VoidCallback alSalir;
  final VoidCallback alCambiarVoz;
  final VoidCallback alCentrar;

  IconData _flecha(String icono) => switch (icono) {
        'izq' => Icons.turn_left_rounded,
        'der' => Icons.turn_right_rounded,
        'izq_suave' => Icons.turn_slight_left_rounded,
        'der_suave' => Icons.turn_slight_right_rounded,
        'vuelta' => Icons.u_turn_left_rounded,
        'redoma' => Icons.roundabout_right_rounded,
        'llegada' => Icons.flag_rounded,
        _ => Icons.straight_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final g = guia;
    final calle = g == null ? cliente : (txt(g, 'calle').isEmpty ? txt(g, 'texto') : txt(g, 'calle'));
    final detalle = g == null ? '' : 'En ${distanciaDicha(aInt(g['metros']))}${txt(g, 'calle').isEmpty ? '' : ' · ${txt(g, 'texto')}'}';
    final luego = g == null ? '' : txt(g, 'luego');
    final arriba = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        Positioned(
          top: arriba + 10,
          left: 10,
          right: 10,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: _morado,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 4))],
                ),
                child: Row(
                  children: [
                    Icon(_flecha(g == null ? 'recto' : txt(g, 'icono')), size: 48, color: Colors.white),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(calle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800, height: 1.15)),
                          if (detalle.isNotEmpty) Text(detalle, style: const TextStyle(color: Color(0xFFDDD6FE), fontSize: 14, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (luego.isNotEmpty)
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                  decoration: const BoxDecoration(color: Color(0xFF3B1578), borderRadius: BorderRadius.vertical(bottom: Radius.circular(14))),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Luego', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 8),
                      Icon(_flecha(luego), size: 24, color: Colors.white),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Positioned(
          right: 12,
          bottom: 112,
          child: FloatingActionButton.small(
            key: const ValueKey('mr_voz'),
            heroTag: null,
            backgroundColor: Colors.white,
            foregroundColor: _morado,
            tooltip: conVoz ? 'Apagar la voz' : 'Encender la voz',
            onPressed: alCambiarVoz,
            child: Icon(conVoz ? Icons.volume_up_rounded : Icons.volume_off_rounded),
          ),
        ),
        if (suelto)
          Positioned(
            left: 12,
            bottom: 112,
            child: FloatingActionButton.extended(
              key: const ValueKey('mr_centrar'),
              heroTag: null,
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF6D28D9),
              onPressed: alCentrar,
              label: const Text('Centrar', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Material(
            color: pal.tarjeta,
            elevation: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    IconButton.outlined(key: const ValueKey('mr_salir_nav'), tooltip: 'Salir de la navegación', onPressed: alSalir, icon: const Icon(Icons.close_rounded)),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            g == null ? '…' : '${(segundos / 60).round() < 1 ? 1 : (segundos / 60).round()} min',
                            style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, height: 1.15, color: pal.oscuro(_verde)),
                          ),
                          if (g != null)
                            Text(
                              '${distanciaDicha(aInt(g['total']))} · ${horaDeLlegada(DateTime.now().add(Duration(seconds: segundos)))}',
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.gris),
                            ),
                        ],
                      ),
                    ),
                    if (telefono.isEmpty)
                      const SizedBox(width: 48)
                    else
                      IconButton.outlined(tooltip: 'Llamar al cliente', onPressed: () => abrirEnlace(context, 'tel:$telefono'), icon: const Icon(Icons.call_rounded)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Accion extends StatelessWidget {
  const _Accion({required this.clave, required this.icono, required this.texto, required this.alTocar, this.fuerte = false});

  final String clave;
  final IconData icono;
  final String texto;
  final VoidCallback? alTocar;

  /// La acción principal: lleva el morado del mapa.
  final bool fuerte;

  @override
  Widget build(BuildContext context) {
    final on = alTocar != null;
    return Expanded(
      child: Material(
        color: fuerte ? const Color(0xFF7C3AED) : (on ? pal.tarjeta : Colors.transparent),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey(clave),
          onTap: alTocar,
          child: SizedBox(
            height: 72,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icono, size: 24, color: fuerte ? Colors.white : (on ? pal.azulPrimario : pal.gris2)),
                const SizedBox(height: 4),
                Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: fuerte ? Colors.white : (on ? pal.tinta : pal.gris))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FotosHechas extends StatelessWidget {
  const _FotosHechas({required this.urls, required this.titulo});

  final List<String> urls;
  final String titulo;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 86,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (var i = 0; i < urls.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () => verImagenes(context, [for (final u in urls) NetworkImage(urlDelSitio(u))], inicial: i, titulo: titulo),
                child: ClipRRect(borderRadius: BorderRadius.circular(10), child: FotoDeRed(urlDelSitio(urls[i]), ancho: 80, alto: 80)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Recibir la mercancía de un pedido, como el predespacho: marcar lo que se lleva y foto de la mercancía. La factura ya la
/// fotografió el almacén. Con el último pedido la ruta sale sola.
class RecibirPedidoPantalla extends StatefulWidget {
  const RecibirPedidoPantalla({
    super.key,
    required this.api,
    required this.parada,
    required this.borrador,
    this.rutaId = 0,
    this.quienCargoInicial,
    this.alCambiarQuienCargo,
    this.identificarCargador,
    this.maxFotos = 10,
  });

  final Api api;
  final Map<String, dynamic> parada;
  final BorradorDeParada borrador;
  final int rutaId;
  final QuienAutoriza? quienCargoInicial;
  final ValueChanged<QuienAutoriza?>? alCambiarQuienCargo;
  final Future<QuienAutoriza?> Function(BuildContext context, int rutaId)? identificarCargador;
  final int maxFotos;

  @override
  State<RecibirPedidoPantalla> createState() => _RecibirPedidoPantallaState();
}

class _RecibirPedidoPantallaState extends State<RecibirPedidoPantalla> {
  late final _nota = TextEditingController(text: widget.borrador.notaCarga);
  late QuienAutoriza? _quienCargo = widget.quienCargoInicial;
  bool _ocupado = false;
  double? _progreso;

  BorradorDeParada get _b => widget.borrador;
  List<Map<String, dynamic>> get _lineas => aListaDeMapas(widget.parada['lineas']);
  int get _rutaId => widget.rutaId > 0 ? widget.rutaId : aInt(widget.parada['ruta_id']);

  @override
  void dispose() {
    _b.notaCarga = _nota.text;
    _nota.dispose();
    super.dispose();
  }

  void _marcar(int id) => setState(() => _b.marcadas.contains(id) ? _b.marcadas.remove(id) : _b.marcadas.add(id));

  void _marcarTodo() {
    final todas = _lineas.map((l) => aInt(l['id'])).toSet();
    setState(() {
      if (_b.marcadas.containsAll(todas)) {
        _b.marcadas.clear();
      } else {
        _b.marcadas.addAll(todas);
      }
    });
  }

  Future<void> _escanearRostro() async {
    if (_ocupado) return;
    final propio = widget.identificarCargador;
    final q = propio != null
        ? await propio(context, _rutaId)
        : await identificarQuienAutoriza(
            context,
            api: widget.api,
            rutaRostro: '/mi-panel/rutas/$_rutaId/rostro-carga',
            titulo: 'Quién carga la mercancía',
            subtitulo: subtituloRostroCarga,
          );
    if (q == null || !mounted) return;
    setState(() => _quienCargo = q);
    widget.alCambiarQuienCargo?.call(q);
    avisoCorto(context, 'Cargando: ${q.nombre}${q.cargo.isEmpty ? '' : ' (${q.cargo})'}.');
  }

  static bool _esErrorDeRostro(String mensaje) =>
      RegExp(r'rostro|facial|identificaci[oó]n|venci[oó]', caseSensitive: false).hasMatch(mensaje);

  Future<void> _recibir() async {
    final quien = _quienCargo;
    if (quien == null || quien.token.trim().isEmpty) {
      avisoCorto(context, 'Falta identificar con el rostro a quien está cargando la mercancía.', mal: true);
      return;
    }
    final faltan = _lineas.where((l) => !_b.marcadas.contains(aInt(l['id']))).length;
    if (faltan > 0) {
      avisoCorto(context, 'Faltan $faltan producto(s) por marcar como recibidos.', mal: true);
      return;
    }
    if (_b.fotosCarga.isEmpty) {
      avisoCorto(context, 'Falta la foto de la mercancía: mínimo 1.', mal: true);
      return;
    }
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.api.enviarConArchivos(
        '/mi-panel/rutas/paradas/${aInt(widget.parada['id'])}/cargada',
        campos: {
          'lineas': jsonEncode({for (final l in _lineas) '${aInt(l['id'])}': {'ok': 1}}),
          'notas': _nota.text.trim(),
          'rostro_token': quien.token,
        },
        archivos: [
          for (var i = 0; i < _b.fotosCarga.length; i++) (campo: 'fotos[]', archivo: _b.fotosCarga[i], nombre: 'foto${i + 1}.jpg', tipo: null),
        ],
        alProgreso: (p) {
          if (mounted) setState(() => _progreso = p);
        },
      ));
      if (!mounted) return;
      avisoCorto(context, txt(r, 'msg').isEmpty ? 'Recibido.' : txt(r, 'msg'));
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      final limpiarRostro = !e.sinRed && _esErrorDeRostro(e.mensaje);
      if (limpiarRostro) {
        widget.alCambiarQuienCargo?.call(null);
      }
      setState(() {
        if (limpiarRostro) _quienCargo = null;
        _ocupado = false;
        _progreso = null;
      });
      avisoCorto(context, _textoDelError(e), mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lineas = _lineas;
    final todas = lineas.isNotEmpty && lineas.every((l) => _b.marcadas.contains(aInt(l['id'])));
    final marcadas = lineas.where((l) => _b.marcadas.contains(aInt(l['id']))).length;
    final quien = _quienCargo;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text('Recibir · ${txt(widget.parada, 'cliente')}'), backgroundColor: pal.pantalla(pal.superficie)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
        children: [
          BloqueCheckin(
            titulo: '👤 Quién carga la mercancía',
            lado: Text('obligatorio', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
            child: quien == null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Identifica frente a la cámara a quien está cargando la mercancía (debe estar registrado en Biometría de RRHH).',
                        style: TextStyle(fontSize: 13.5, height: 1.35, color: pal.gris),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        key: const ValueKey('mr_rostro_carga'),
                        onPressed: _ocupado ? null : _escanearRostro,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.photo_camera_front_rounded),
                        label: const Text('Identificar con el rostro', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _TarjetaQuienCargo(
                        nombre: quien.nombre,
                        cargo: quien.cargo,
                        fotoUrl: quien.fotoUrl,
                        fotoBytes: quien.foto,
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: const ValueKey('mr_rostro_cambiar'),
                        onPressed: _ocupado ? null : _escanearRostro,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.cameraswitch_rounded, size: 18),
                        label: const Text('Cambiar persona / Tomar otra vez', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
          ),
          BloqueCheckin(
            titulo: 'Productos',
            lado: Text('$marcadas de ${lineas.length}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const ValueKey('mr_todo'),
                    onPressed: _ocupado ? null : _marcarTodo,
                    child: Text(todas ? 'Desmarcar todo' : 'Marcar todo', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                for (final l in lineas)
                  InkWell(
                    key: ValueKey('mr_linea_${aInt(l['id'])}'),
                    onTap: _ocupado ? null : () => _marcar(aInt(l['id'])),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Checkbox(value: _b.marcadas.contains(aInt(l['id'])), activeColor: _verde, onChanged: _ocupado ? null : (_) => _marcar(aInt(l['id']))),
                          _FotoProducto(url: txt(l, 'imagen')),
                          const SizedBox(width: 10),
                          Expanded(child: Text(txt(l, 'producto'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.tinta))),
                          const SizedBox(width: 8),
                          Text('${cantidadDeRuta(l['cantidad'])} ${txt(l, 'unidad')}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          BloqueCheckin(
            titulo: 'Fotos de la mercancía',
            lado: Text('mínimo 1 · máximo ${widget.maxFotos}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
            child: ZonaFotos(clave: 'carga', titulo: 'La mercancía', lista: _b.fotosCarga, max: widget.maxFotos, ocupado: _ocupado, alCambiar: () => setState(() {})),
          ),
          BloqueCheckin(
            titulo: 'Observación (opcional)',
            child: TextField(
              key: const ValueKey('mr_nota_carga'),
              controller: _nota,
              enabled: !_ocupado,
              minLines: 2,
              maxLines: 5,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: decoracionCheckin('Lo que haga falta saber'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _Pie(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_ocupado) Padding(padding: const EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(value: _progreso)),
            _BotonGrande(clave: 'mr_recibido', texto: _ocupado ? 'Enviando…' : 'Marcar recibido', color: _verde, alTocar: _ocupado ? null : _recibir),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const ValueKey('mr_devolver_carga'),
              onPressed: _ocupado
                  ? null
                  : () async {
                      final nav = Navigator.of(context);
                      final hecho = await nav.push<bool>(
                        MaterialPageRoute<bool>(
                          builder: (_) => NoEntregadaPantalla(
                            api: widget.api,
                            parada: widget.parada,
                            borrador: widget.borrador,
                            rutaId: _rutaId,
                            enCalle: false,
                          ),
                        ),
                      );
                      if (mounted && (hecho ?? false)) nav.pop(true);
                    },
              style: OutlinedButton.styleFrom(
                foregroundColor: pal.oscuro(_rojo),
                side: const BorderSide(color: Color(0xFFFCA5A5)),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('↩ Devolver a verificación', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Entregar: de 1 a 10 fotos, la factura firmada y la observación, por la puerta de siempre del pedido.
class EntregaParadaPantalla extends StatefulWidget {
  const EntregaParadaPantalla({
    super.key,
    required this.api,
    required this.parada,
    required this.borrador,
    this.rutaId = 0,
    this.maxFotos = 10,
  });

  final Api api;
  final Map<String, dynamic> parada;
  final BorradorDeParada borrador;
  final int rutaId;
  final int maxFotos;

  @override
  State<EntregaParadaPantalla> createState() => _EntregaParadaPantallaState();
}

class _EntregaParadaPantallaState extends State<EntregaParadaPantalla> {
  late final _nota = TextEditingController(text: widget.borrador.nota);
  bool _ocupado = false;
  double? _progreso;

  BorradorDeParada get _b => widget.borrador;

  @override
  void dispose() {
    _b.nota = _nota.text;
    _nota.dispose();
    super.dispose();
  }

  Future<void> _entregar() async {
    if (_b.fotos.isEmpty) {
      avisoCorto(context, 'Falta la foto de la entrega: mínimo 1.', mal: true);
      return;
    }
    if (_b.firmada.isEmpty) {
      avisoCorto(
        context,
        paradaDeTraslado(widget.parada) ? 'Falta la foto de la factura del traslado firmada por la tienda: es obligatoria.' : 'Falta la foto de la factura firmada: es obligatoria.',
        mal: true,
      );
      return;
    }
    final uid = _uidDeContextoRuta(context);
    final localCtx = _localDeContextoRuta(context);
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.api.enviarConArchivos(
        '/mi-panel/proceso/${aInt(widget.parada['pedido'])}/entregar',
        campos: {'notas': _nota.text.trim()},
        archivos: [
          (campo: 'foto_firmada', archivo: _b.firmada.first, nombre: 'firmada.jpg', tipo: null),
          for (var i = 0; i < _b.fotos.length; i++) (campo: 'fotos[]', archivo: _b.fotos[i], nombre: 'foto${i + 1}.jpg', tipo: null),
        ],
        alProgreso: (p) {
          if (mounted) setState(() => _progreso = p);
        },
      ));
      if (!mounted) return;
      avisoCorto(context, txt(r, 'msg').isEmpty ? 'Entregado.' : txt(r, 'msg'));
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (e.sinRed) {
        if (uid > 0) {
          final paradaId = aInt(widget.parada['id']);
          final copiadasFirmada = await ColaEntregasRutaOffline.instancia.copiarFotos(
            uid,
            paradaId: paradaId,
            prefijo: 'firmada',
            archivos: [_b.firmada.first],
          );
          final copiadasEntrega = await ColaEntregasRutaOffline.instancia.copiarFotos(
            uid,
            paradaId: paradaId,
            prefijo: 'entrega',
            archivos: _b.fotos,
          );
          final pos = RastreoDeRuta.instancia.posicion.value;
          final ahora = HoraServidor.ahora();
          await ColaEntregasRutaOffline.instancia.encolar(
            EntregaRutaPendiente(
              usuarioId: uid,
              rutaId: widget.rutaId > 0 ? widget.rutaId : aInt(widget.parada['ruta_id']),
              paradaId: paradaId,
              pedidoId: aInt(widget.parada['pedido']),
              esTraslado: paradaDeTraslado(widget.parada),
              cliente: txt(widget.parada, 'cliente'),
              documento: numeroDeParada(widget.parada),
              accion: 'entregar',
              notas: _nota.text.trim(),
              fotoFirmada: copiadasFirmada.isEmpty ? _b.firmada.first.path : copiadasFirmada.first,
              fotos: copiadasEntrega,
              lat: pos?['lat'] == null ? null : aNum(pos!['lat']),
              lng: pos?['lng'] == null ? null : aNum(pos!['lng']),
              horaHecho: horaDeLlegada(ahora),
              creadoEnIso: ahora.toIso8601String(),
              timestampMs: ahora.millisecondsSinceEpoch,
            ),
            local: localCtx,
          );
          if (!mounted) return;
          avisoCorto(context, '📥 Sin señal: entrega y fotos guardadas en el teléfono. Se subirán solas al reconectar.');
          Navigator.of(context).pop(true);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _ocupado = false;
        _progreso = null;
      });
      avisoCorto(context, _textoDelError(e), mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text('Entregar a ${txt(widget.parada, 'cliente')}'), backgroundColor: pal.pantalla(pal.superficie)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
        children: [
          BloqueCheckin(
            titulo: 'Fotos de la entrega',
            lado: Text('mínimo 1 · máximo ${widget.maxFotos}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
            child: ZonaFotos(clave: 'entrega', titulo: 'Fotos de la entrega', lista: _b.fotos, max: widget.maxFotos, ocupado: _ocupado, alCambiar: () => setState(() {})),
          ),
          BloqueCheckin(
            titulo: paradaDeTraslado(widget.parada) ? 'Factura del traslado firmada por la tienda' : 'Factura firmada por el cliente',
            lado: Text('obligatoria', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
            child: ZonaFotos(clave: 'firmada', titulo: 'Factura firmada', lista: _b.firmada, max: 1, ocupado: _ocupado, alCambiar: () => setState(() {})),
          ),
          BloqueCheckin(
            titulo: 'Observación (opcional)',
            child: TextField(
              key: const ValueKey('mr_nota'),
              controller: _nota,
              enabled: !_ocupado,
              minLines: 2,
              maxLines: 5,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: decoracionCheckin('Lo que haga falta saber'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _Pie(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_ocupado) Padding(padding: const EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(value: _progreso)),
            _BotonGrande(clave: 'mr_entregado', texto: _ocupado ? 'Enviando…' : 'Marcar entregado', color: _verde, alTocar: _ocupado ? null : _entregar),
          ],
        ),
      ),
    );
  }
}

const motivosPosponer = <(String, String, String)>[
  ('cerrado', '🔒 El lugar estaba cerrado', 'Local cerrado o santamaría abajo al llegar'),
  ('no_contesta', '📵 El cliente no contestó', 'No atendió llamadas ni salió a recibir'),
];

/// Lugar cerrado o cliente no contesta: envía soporte fotográfico directo al grupo del vendedor y queda cargado con el
/// chofer para una próxima salida, sin volver a Verificación.
class PosponerParadaPantalla extends StatefulWidget {
  const PosponerParadaPantalla({
    super.key,
    required this.api,
    required this.parada,
    required this.borrador,
    this.rutaId = 0,
    this.maxFotos = 3,
  });

  final Api api;
  final Map<String, dynamic> parada;
  final BorradorDeParada borrador;
  final int rutaId;
  final int maxFotos;

  @override
  State<PosponerParadaPantalla> createState() => _PosponerParadaPantallaState();
}

class _PosponerParadaPantallaState extends State<PosponerParadaPantalla> {
  late final _nota = TextEditingController(text: widget.borrador.notaPosponer);
  bool _ocupado = false;
  double? _progreso;

  BorradorDeParada get _b => widget.borrador;

  @override
  void initState() {
    super.initState();
    if (_b.motivoPosponer != 'cerrado' && _b.motivoPosponer != 'no_contesta') {
      _b.motivoPosponer = 'cerrado';
    }
  }

  @override
  void dispose() {
    _b.notaPosponer = _nota.text;
    _nota.dispose();
    super.dispose();
  }

  Future<void> _posponer() async {
    final tipo = _b.motivoPosponer;
    if (tipo != 'cerrado' && tipo != 'no_contesta') {
      avisoCorto(context, 'Selecciona si el lugar estaba cerrado o el cliente no contestó.', mal: true);
      return;
    }
    if (_b.fotosPosponer.isEmpty) {
      avisoCorto(context, 'Falta la foto de soporte: mínimo 1.', mal: true);
      return;
    }
    final uid = _uidDeContextoRuta(context);
    final localCtx = _localDeContextoRuta(context);
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.api.enviarConArchivos(
        '/mi-panel/rutas/paradas/${aInt(widget.parada['id'])}/posponer',
        campos: {
          'motivo_tipo': tipo,
          'notas': _nota.text.trim(),
        },
        archivos: [
          for (var i = 0; i < _b.fotosPosponer.length; i++)
            (campo: 'fotos[]', archivo: _b.fotosPosponer[i], nombre: 'soporte${i + 1}.jpg', tipo: null),
        ],
        alProgreso: (p) {
          if (mounted) setState(() => _progreso = p);
        },
      ));
      if (!mounted) return;
      avisoCorto(
        context,
        txt(r, 'msg').isEmpty ? 'Quedó cargado para tu próxima salida y se envió el soporte al grupo del vendedor.' : txt(r, 'msg'),
      );
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (e.sinRed) {
        if (uid > 0) {
          final paradaId = aInt(widget.parada['id']);
          final copiadas = await ColaEntregasRutaOffline.instancia.copiarFotos(
            uid,
            paradaId: paradaId,
            prefijo: 'posponer',
            archivos: _b.fotosPosponer,
          );
          final pos = RastreoDeRuta.instancia.posicion.value;
          final ahora = HoraServidor.ahora();
          await ColaEntregasRutaOffline.instancia.encolar(
            EntregaRutaPendiente(
              usuarioId: uid,
              rutaId: widget.rutaId > 0 ? widget.rutaId : aInt(widget.parada['ruta_id']),
              paradaId: paradaId,
              pedidoId: aInt(widget.parada['pedido']),
              esTraslado: paradaDeTraslado(widget.parada),
              cliente: txt(widget.parada, 'cliente'),
              documento: numeroDeParada(widget.parada),
              accion: 'posponer',
              motivoTipo: tipo,
              notas: _nota.text.trim(),
              fotos: copiadas,
              lat: pos?['lat'] == null ? null : aNum(pos!['lat']),
              lng: pos?['lng'] == null ? null : aNum(pos!['lng']),
              horaHecho: horaDeLlegada(ahora),
              creadoEnIso: ahora.toIso8601String(),
              timestampMs: ahora.millisecondsSinceEpoch,
            ),
            local: localCtx,
          );
          if (!mounted) return;
          avisoCorto(context, '📥 Sin señal: soporte guardado en el teléfono. Se enviará al grupo del vendedor al reconectar.');
          Navigator.of(context).pop(true);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _ocupado = false;
        _progreso = null;
      });
      avisoCorto(context, _textoDelError(e), mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: const Text('Cerrado / No contesta'), backgroundColor: pal.pantalla(pal.superficie)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFFFFBEB)),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: pal.claro(const Color(0xFFFDE68A))),
            ),
            child: Text(
              '📦 Queda cargado contigo para una próxima salida. No vuelve a Verificación y se enviará el soporte fotográfico directo al grupo del vendedor.',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.35, color: pal.oscuro(const Color(0xFF92400E))),
            ),
          ),
          BloqueCheckin(
            titulo: '¿Qué ocurrió en el lugar?',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (clave, titulo, sub) in motivosPosponer)
                  InkWell(
                    key: ValueKey('mr_posponer_$clave'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: _ocupado ? null : () => setState(() => _b.motivoPosponer = clave),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(
                              _b.motivoPosponer == clave ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                              color: _b.motivoPosponer == clave ? const Color(0xFFD97706) : pal.gris2,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                                const SizedBox(height: 2),
                                Text(sub, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          BloqueCheckin(
            titulo: 'Fotos de soporte',
            lado: Text('mínimo 1 · máximo ${widget.maxFotos}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
            child: ZonaFotos(
              clave: 'posponer',
              titulo: 'Cerrado / No contesta',
              lista: _b.fotosPosponer,
              max: widget.maxFotos,
              ocupado: _ocupado,
              alCambiar: () => setState(() {}),
            ),
          ),
          BloqueCheckin(
            titulo: 'Observación para el vendedor (opcional)',
            child: TextField(
              key: const ValueKey('mr_nota_posponer'),
              controller: _nota,
              enabled: !_ocupado,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: decoracionCheckin('Lo que el vendedor deba saber'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _Pie(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_ocupado) Padding(padding: const EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(value: _progreso)),
            _BotonGrande(
              clave: 'mr_posponer_enviar',
              texto: _ocupado ? 'Enviando…' : '📨 Enviar soporte al vendedor y guardar',
              color: const Color(0xFFD97706),
              alTocar: _ocupado ? null : _posponer,
            ),
          ],
        ),
      ),
    );
  }
}

/// No se pudo entregar o se devuelve desde almacén/carga: vuelve a Verificación › Por asignar.
class NoEntregadaPantalla extends StatefulWidget {
  const NoEntregadaPantalla({
    super.key,
    required this.api,
    required this.parada,
    required this.borrador,
    this.rutaId = 0,
    this.enCalle = true,
  });

  final Api api;
  final Map<String, dynamic> parada;
  final BorradorDeParada borrador;
  final int rutaId;
  final bool enCalle;

  @override
  State<NoEntregadaPantalla> createState() => _NoEntregadaPantallaState();
}

class _NoEntregadaPantallaState extends State<NoEntregadaPantalla> {
  late final _otro = TextEditingController(text: widget.borrador.otro);
  bool _ocupado = false;

  BorradorDeParada get _b => widget.borrador;
  List<String> get _motivos => widget.enCalle ? motivosDeNoEntrega : motivosDeNoEntregaAlmacen;
  bool get _esOtro => _b.motivo == _motivos.last;
  bool get _esTraslado => paradaDeTraslado(widget.parada);

  @override
  void initState() {
    super.initState();
    if (!_motivos.contains(_b.motivo)) {
      _b.motivo = '';
    }
  }

  @override
  void dispose() {
    _b.otro = _otro.text;
    _otro.dispose();
    super.dispose();
  }

  Future<void> _avisar() async {
    final motivo = _esOtro ? _otro.text.trim() : _b.motivo;
    if (motivo.isEmpty) {
      avisoCorto(context, _esOtro ? 'Cuenta qué pasó.' : 'Elige qué pasó.', mal: true);
      return;
    }
    if (widget.enCalle && _b.fotoMotivo.isEmpty) {
      avisoCorto(context, 'Falta la foto de lo que pasó: es obligatoria.', mal: true);
      return;
    }
    final uid = _uidDeContextoRuta(context);
    final localCtx = _localDeContextoRuta(context);
    final paradaId = aInt(widget.parada['id']);
    setState(() => _ocupado = true);
    try {
      final Map<String, dynamic> r;
      if (_b.fotoMotivo.isEmpty) {
        r = exigirExito(await widget.api.post(
          '/mi-panel/rutas/paradas/$paradaId/no-entregada',
          {'motivo': motivo},
        ));
      } else {
        r = exigirExito(await widget.api.enviarConArchivos(
          '/mi-panel/rutas/paradas/$paradaId/no-entregada',
          campos: {'motivo': motivo},
          archivos: [(campo: 'foto', archivo: _b.fotoMotivo.first, nombre: 'foto.jpg', tipo: null)],
        ));
      }
      if (!mounted) return;
      avisoCorto(
        context,
        txt(r, 'msg').isNotEmpty ? txt(r, 'msg') : (_esTraslado ? 'Devuelta a verificación.' : 'Coordinación ya lo sabe.'),
      );
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (e.sinRed) {
        if (uid > 0) {
          final copiadas = _b.fotoMotivo.isEmpty
              ? const <String>[]
              : await ColaEntregasRutaOffline.instancia.copiarFotos(
                  uid,
                  paradaId: paradaId,
                  prefijo: 'no_entregada',
                  archivos: [_b.fotoMotivo.first],
                );
          final pos = RastreoDeRuta.instancia.posicion.value;
          final ahora = HoraServidor.ahora();
          await ColaEntregasRutaOffline.instancia.encolar(
            EntregaRutaPendiente(
              usuarioId: uid,
              rutaId: widget.rutaId > 0 ? widget.rutaId : aInt(widget.parada['ruta_id']),
              paradaId: paradaId,
              pedidoId: aInt(widget.parada['pedido']),
              esTraslado: _esTraslado,
              cliente: txt(widget.parada, 'cliente'),
              documento: numeroDeParada(widget.parada),
              accion: 'no_entregada',
              motivo: motivo,
              fotos: copiadas,
              lat: pos?['lat'] == null ? null : aNum(pos!['lat']),
              lng: pos?['lng'] == null ? null : aNum(pos!['lng']),
              horaHecho: horaDeLlegada(ahora),
              creadoEnIso: ahora.toIso8601String(),
              timestampMs: ahora.millisecondsSinceEpoch,
            ),
            local: localCtx,
          );
          if (!mounted) return;
          avisoCorto(context, '📥 Sin señal: reporte guardado en el teléfono. Se enviará a coordinación al reconectar.');
          Navigator.of(context).pop(true);
          return;
        }
      }
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisoCorto(context, _textoDelError(e), mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tituloBarra = _esTraslado ? 'Devolver a verificación' : 'Devolver a coordinación';
    final textoBoton = _ocupado
        ? 'Enviando…'
        : (_esTraslado ? '↩ Devolver transferencia a verificación' : '↩ Devolver pedido a coordinación');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(tituloBarra), backgroundColor: pal.pantalla(pal.superficie)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
        children: [
          if (widget.enCalle)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Material(
                color: pal.claro(const Color(0xFFFFFBEB)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: pal.claro(const Color(0xFFFCD34D))),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('mr_atajo_posponer'),
                  onTap: _ocupado
                      ? null
                      : () async {
                          final nav = Navigator.of(context);
                          final hecho = await nav.push<bool>(
                            MaterialPageRoute<bool>(
                              builder: (_) => PosponerParadaPantalla(
                                api: widget.api,
                                parada: widget.parada,
                                borrador: widget.borrador,
                                rutaId: widget.rutaId,
                              ),
                            ),
                          );
                          if (mounted && (hecho ?? false)) nav.pop(true);
                        },
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '🔒 ¿El lugar estaba cerrado o el cliente no contestó?',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF92400E))),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Toca aquí para dejarlo cargado para tu próxima salida y avisar al vendedor →',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.underline,
                            color: pal.oscuro(_ambar),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            Container(
              key: const ValueKey('mr_aviso_devolver_almacen'),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFEFF6FF)),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
              ),
              child: Text(
                _esTraslado
                    ? '↩ Esta transferencia volverá a Verificación › Por asignar para reasignar chofer o devolverla a predespacho.'
                    : '↩ Este pedido volverá a Verificación › Por asignar para reasignar chofer o devolverlo a predespacho.',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.35, color: pal.oscuro(const Color(0xFF1E40AF))),
              ),
            ),
          BloqueCheckin(
            titulo: '¿Qué pasó?',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final m in _motivos)
                  InkWell(
                    key: ValueKey('mr_motivo_$m'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: _ocupado ? null : () => setState(() => _b.motivo = m),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Row(
                        children: [
                          Icon(
                            _b.motivo == m ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                            color: _b.motivo == m ? pal.azulPrimario : pal.gris2,
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(m, style: TextStyle(fontSize: 15, color: pal.tinta))),
                        ],
                      ),
                    ),
                  ),
                if (_esOtro)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextField(
                      key: const ValueKey('mr_otro'),
                      controller: _otro,
                      enabled: !_ocupado,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: 300,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: decoracionCheckin('Cuéntalo'),
                    ),
                  ),
              ],
            ),
          ),
          BloqueCheckin(
            titulo: 'Foto de lo que pasó',
            lado: Text(widget.enCalle ? 'obligatoria' : 'opcional', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
            child: ZonaFotos(clave: 'motivo', titulo: 'Lo que pasó', lista: _b.fotoMotivo, max: 1, ocupado: _ocupado, alCambiar: () => setState(() {})),
          ),
        ],
      ),
      bottomNavigationBar: _Pie(
        child: _BotonGrande(
          clave: 'mr_no_enviar',
          texto: textoBoton,
          color: _rojo,
          alTocar: _ocupado ? null : _avisar,
        ),
      ),
    );
  }
}
