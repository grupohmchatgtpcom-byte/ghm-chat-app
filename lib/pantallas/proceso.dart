import 'dart:async';

import 'package:flutter/material.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/avisos_push.dart';
import '../api/bandeja_avisos.dart';
import '../api/cache_offline.dart';
import '../api/predespacho_offline.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/soportes_pedido.dart';
import '../ui/texto_con_formato.dart' show normalNombre;
import '../ui/reportar_problema_predespacho.dart';
import '../ui/rutas_comun.dart' show pedirMotivoDevolverVerificacion;
import '../ui/traslado_comun.dart';
import 'armar_ruta.dart';
import 'comentarios.dart';
import 'detalle_entrega.dart';
import 'ficha_pedido.dart';
import 'llamada_ruta.dart';
import 'mi_ruta.dart';
import 'paso_pedido.dart';
import 'pos_solicitud.dart';
import 'proceso_cotizacion.dart';
import 'proceso_devoluciones.dart';
import 'proceso_traslado.dart';
import 'rutas_panel.dart';

/// Lo que hace el botón principal de cada pedido o transferencia, según su paso (`ACCION` de la web). Las de una
/// transferencia tienen claves propias (19 nov 2026): las de un pedido irían a `sales-order`, que no la conoce.
const _textoAccion = {
  'autorizar': 'Revisar y aprobar',
  'autorizar_con_carta': 'Aprobar con carta (mora)',
  'verificar_negociacion': '🤝 Verificar negociación',
  'facturar': '🧾 Facturar',
  'reenviar_predespacho': '⚠️ Revisar problema y reenviar',
  'apartar': '📦 Preparar predespacho',
  'verificar': '🔍 Verificar',
  'ruta': '🚚 Asignar chofer',
  'armar_ruta': '🚚 Armar ruta',
  'entregar': '📷 Marcar entregado',
  'entregar_oficina': '🏢 Entregar a cliente por oficina',
  'autorizar_traslado': 'Revisar y autorizar',
  'reenviar_traslado': 'Ver el rechazo y reenviar',
  'facturar_traslado': '🧾 Facturar',
  'apartar_traslado': '📦 Preparar predespacho',
  'verificar_traslado': '🔍 Verificar',
  'devolver_predespacho': '↩ Devolver a predespacho',
  'devolver_traslado': '↩ Devolver a predespacho',
};

/// Quién mueve una transferencia en cada estado, para quien solo mira (`QUIEN_TR` de la web).
const _quienTraslado = {
  'solicitud': 'Dirección',
  'aprobacion': 'Operaciones',
  'facturacion': 'el almacén',
  'pre_despacho': 'logística',
  'logistica': 'logística',
  'ruta': 'el chofer',
};

/// Todo, solo pedidos o solo transferencias: lo que se eligió se recuerda mientras se navega, como en la web
/// (`sessionStorage`), y vuelve a «Todo» al abrir la app.
String _claseElegida = 'todos';

const _clases = [('todos', 'Todo'), ('pedidos', 'Pedidos'), ('traslados', '🔁 Transferencias')];

/// El de Predespacho (7 nov 2026): lo que se retira en oficina se entrega ahí mismo, con la factura firmada.
const _textoEntregarEnPredespacho = '🏢 Entregar (retira en oficina)';

/// Y quién lo hace, para quien solo mira.
const _quien = {
  'pending_auth': 'el gerente',
  'pending_auth_mora': 'el gerente (cliente en mora)',
  'pending_neg': 'quien verifica la negociación',
  'ordered': 'facturación',
  'processed': 'el almacén',
  'apartado': 'logística',
  'verificado': 'logística',
  'ruta': 'el chofer',
};

/// «Proceso de facturación» de Mi panel (`chat/proceso.blade.php`): los pasos del pedido —solicitados, verificación de
/// negociación (7 nov 2026), facturación, predespacho, verificación y ruta— con lo que espera en cada uno, y cada pedido
/// con el botón de su paso. Los pasos los manda el servidor: uno sin la verificación de negociación no la trae.
/// Las fotos del predespacho y de la entrega van con la pantalla del paso.
///
/// Debajo, aparte y sin número, las devoluciones de contado y crédito (27 oct 2026, `inicio['devoluciones']`, null si
/// quien mira no las ve): no son un paso del pedido. Quien SOLO maneja devoluciones entra igual y no ve los pasos.
class ProcesoPantalla extends StatefulWidget {
  const ProcesoPantalla({super.key, required this.api});

  final Api api;

  @override
  State<ProcesoPantalla> createState() => _ProcesoPantallaState();
}

class _ProcesoPantallaState extends State<ProcesoPantalla> with WidgetsBindingObserver {
  Map<String, dynamic>? _inicio;
  String? _error;

  /// La ruta sin atender suena una vez al entrar; después queda en su aviso.
  bool _yaLlamo = false;
  StreamSubscription<RutaRetirada>? _retiradas;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // A quien la llevaba le pasaron una ruta a otro chofer (`ruta_retirada`): sus rutas se ponen al día.
    _retiradas = AvisosPush.instancia.rutasRetiradas.listen((_) {
      if (mounted) _cargar();
    });
    _cargar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retiradas?.cancel();
    super.dispose();
  }

  /// Con la app en el fondo ese aviso no llega a la pantalla: al volver a ella, sus rutas se vuelven a leer.
  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed && mounted && (ModalRoute.of(context)?.isCurrent ?? false)) _cargar();
  }

  int get _uidCola {
    final u = widget.api.cacheOffline?.usuarioActual ?? 0;
    return u > 0 ? u : (ColaPredespachoOffline.enModoPrueba ? 1 : 0);
  }

  AlmacenLocal? get _localCola => widget.api.cacheOffline?.almacen;

  Future<void> _cargar() async {
    if (_uidCola > 0) {
      unawaited(ColaPredespachoOffline.instancia.cargar(_uidCola, local: _localCola));
    }
    if (_inicio == null) {
      final cache = await widget.api.leerCache('/mi-panel/proceso/inicio');
      if (cache != null && mounted && _inicio == null) {
        setState(() => _inicio = cache);
      }
    }
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/proceso/inicio'));
      if (!mounted) return;
      setState(() => _inicio = r);
      final porAtender = esRespuestaOffline(r) ? null : aListaDeMapas(r['mis_rutas']).where((x) => txt(x, 'estado') == 'cerrada').firstOrNull;
      if (porAtender != null && !_yaLlamo) {
        _yaLlamo = true;
        unawaited(_abrirRuta(porAtender));
      }
    } on ApiError catch (e) {
      if (mounted && _inicio == null) {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      }
    }
  }

  Future<void> _abrirRuta(Map<String, dynamic> r) async {
    final id = aInt(r['id']);
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => txt(r, 'estado') == 'cerrada' ? LlamadaRutaPantalla(api: widget.api, rutaId: id) : MiRutaPantalla(api: widget.api, rutaId: id),
    ));
    if (mounted) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final i = _inicio;
    final dev = aMapa(i == null ? null : i['devoluciones']);
    final sinPasos = i == null || aListaDeMapas(i['pasos']).isEmpty;
    final misRutas = aListaDeMapas(i == null ? null : i['mis_rutas']);
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: const Text('Proceso de facturación'), backgroundColor: pal.pantalla(pal.superficie)),
      body: i == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 30),
                children: [
                  if (esRespuestaOffline(i)) BannerDatosOffline(guardadoEn: fechaRespuestaOffline(i), alReintentar: _cargar),
                  _BannerColaPredespacho(api: widget.api, uid: _uidCola, local: _localCola, alSincronizar: _cargar),
                  // Las rutas de quien mira, por lo que les falta: aceptar, cargar o entregar (12 nov 2026). Es lo primero
                  // que tiene que hacer.
                  if (misRutas.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 2, 2, 10),
                      child: Semantics(
                        header: true,
                        child: Text('Tus rutas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.25, letterSpacing: -.18, color: pal.tinta)),
                      ),
                    ),
                    ListaDeRutas(api: widget.api, rutas: misRutas, propias: true, salida: true, alVolver: _cargar),
                  ],
                  Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      sinPasos
                          ? 'Las devoluciones de los clientes: entra para ver lo que espera y hacer lo tuyo.'
                          : 'De la cotización a la entrega: elige un paso para ver lo que espera y hacer lo tuyo.',
                      style: TextStyle(fontSize: 13, color: pal.gris),
                    ),
                  ),
                  LayoutBuilder(builder: (context, caja) {
                    final pasos = aListaDeMapas(i['pasos']);
                    final conteos = aMapa(i['conteos']);
                    final ancho = (caja.maxWidth - 10) / 2;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (var n = 0; n < pasos.length; n++)
                          SizedBox(
                            width: n == pasos.length - 1 && pasos.length.isOdd ? caja.maxWidth : ancho,
                            child: _BotonPaso(
                              numero: n + 1,
                              paso: pasos[n],
                              conteo: aMapa(conteos[txt(pasos[n], 'clave')]),
                              esperan: esperanEnElPaso(pasos[n], aMapa(conteos[txt(pasos[n], 'clave')]), i),
                              alTocar: () async {
                                await Navigator.of(context).push(MaterialPageRoute<void>(
                                  builder: (_) => ProcesoPasoPantalla(api: widget.api, paso: pasos[n], inicio: i),
                                ));
                                if (mounted) _cargar();
                              },
                            ),
                          ),
                      ],
                    );
                  }),
                  if (dev.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: sinPasos ? 0 : 12),
                      child: _BotonDevoluciones(
                        dev: dev,
                        alTocar: () async {
                          await Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => ProcesoDevolucionesPantalla(api: widget.api, dev: dev, inicio: i),
                          ));
                          if (mounted) _cargar();
                        },
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

/// El botón de las devoluciones (`pintarDevInicio` de la web): ancho, sin número de paso, con las abiertas —por
/// verificar, aprobar y procesar— a la derecha y, aparte, las que le tocan a quien mira.
class _BotonDevoluciones extends StatelessWidget {
  const _BotonDevoluciones({required this.dev, required this.alTocar});

  final Map<String, dynamic> dev;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final conteos = aMapa(dev['conteos']);
    final mias = aMapa(dev['mias']);
    final abiertas = aInt(conteos['verificar']) + aInt(conteos['aprobar']) + aInt(conteos['procesar']);
    final toca = aInt(mias['verificar']) + aInt(mias['aprobar']) + aInt(mias['procesar']);
    final tono = aColor(dev['tono']) ?? const Color(0xFFBE123C);
    final titulo = txt(dev, 'titulo').isEmpty ? 'Devoluciones' : txt(dev, 'titulo');
    final tocaTexto = toca > 0 ? 'Te toca${toca == 1 ? '' : 'n'} $toca' : '';
    return Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: alTocar,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.claro(Color(0xFFE7E9EC)))),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: pal.claro(aColor(dev['fondo']) ?? const Color(0xFFFFE4E6)), borderRadius: BorderRadius.circular(13)),
                child: Text(txt(dev, 'ico').isEmpty ? '↩️' : txt(dev, 'ico'), style: const TextStyle(fontSize: 21)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.oscuro(tono))),
                    if (txt(dev, 'ayuda').isNotEmpty) Text(txt(dev, 'ayuda'), style: TextStyle(fontSize: 12, color: pal.gris, height: 1.3)),
                    if (tocaTexto.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Pastilla(tocaTexto, fondo: const Color(0xFFFEF3C7), letra: const Color(0xFF92400E)),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text('$abiertas', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: abiertas > 0 ? pal.tinta : pal.gris2)),
            ],
          ),
        ),
      ),
    );
  }
}

/// El número del botón de un paso, como `esperan` de la web: lo que espera en su primera lista. En Verificación, también lo
/// revisado que aún no tiene ruta; en «Ruta de entrega», a quien ya no le queda ninguna lista, sus rutas. En Facturación
/// y Predespacho no se suma `devueltos` al número principal porque [_BotonPaso] ya muestra la pastilla `↩ N devuelto(s)`,
/// en paridad exacta con `esperan` de la web (`chat/proceso.blade.php`).
int esperanEnElPaso(Map<String, dynamic> paso, Map<String, dynamic> conteo, Map<String, dynamic> inicio) {
  final clave = txt(paso, 'clave');
  var vistas = aListaDeMapas(paso['vistas']);
  final panel = inicio['rutas_panel'];
  if (clave == 'ruta' && panel is Map) {
    final dejar = ((panel['vistas'] as List?) ?? const []).map((v) => '$v').toSet();
    vistas = vistas.where((v) => dejar.contains(txt(v, 'clave'))).toList();
    if (vistas.isEmpty) return aListaDeMapas(inicio['mis_rutas']).length;
  }
  final n = vistas.isEmpty ? 0 : aInt(conteo[txt(vistas.first, 'clave')]);
  return clave == 'verificacion' ? n + aInt(conteo['por_asignar']) : n;
}

class _BotonPaso extends StatelessWidget {
  const _BotonPaso({required this.numero, required this.paso, required this.conteo, required this.esperan, required this.alTocar});

  final int numero;
  final Map<String, dynamic> paso;
  final Map<String, dynamic> conteo;
  final int esperan;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final n = esperan;
    final devueltos = aInt(conteo['devueltos']);
    // Un servidor de antes lo manda en «Ruta de entrega», donde es el número del botón.
    final asignar = txt(paso, 'clave') == 'verificacion' ? aInt(conteo['por_asignar']) : 0;
    final tono = aColor(paso['tono']) ?? pal.azulPrimario;
    return Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: alTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 124),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.claro(Color(0xFFE7E9EC)))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: aColor(paso['fondo']) ?? pal.claro(Color(0xFFE0E7FF)), borderRadius: BorderRadius.circular(13)),
                        child: Text(txt(paso, 'ico'), style: const TextStyle(fontSize: 21)),
                      ),
                      Positioned(
                        left: -5,
                        top: -5,
                        child: Container(
                          width: 19,
                          height: 19,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: tono, shape: BoxShape.circle, border: Border.all(color: pal.tarjeta, width: 2)),
                          child: Text('$numero', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text('$n', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: n > 0 ? pal.tinta : pal.gris2)),
                ],
              ),
              const SizedBox(height: 10),
              Text(txt(paso, 'titulo'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.oscuro(tono))),
              Text(txt(paso, 'ayuda'), style: TextStyle(fontSize: 12, color: pal.gris, height: 1.3)),
              if (devueltos > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Pastilla('↩ $devueltos devuelto${devueltos == 1 ? '' : 's'}', fondo: const Color(0xFFFEE2E2), letra: const Color(0xFFB91C1C)),
                ),
              if (asignar > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Pastilla('🚚 $asignar por asignar', fondo: const Color(0xFFDBEAFE), letra: const Color(0xFF1D4ED8)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Abre el Proceso en un paso, con su pestaña, su filtro y su búsqueda: el «Abrir en el Proceso» de la ficha de una
/// transferencia en el chat (`/chat/mi-panel/proceso?paso=…&vista=…&clase=traslados&buscar=…`, el mismo enlace que lee la
/// web al arrancar). Si quien mira no tiene ese paso, el inicio del Proceso.
Future<void> abrirProcesoEn(BuildContext context, Api api, {required String paso, String vista = '', String clase = '', String buscar = ''}) async {
  final navegador = Navigator.of(context);
  final mensajero = ScaffoldMessenger.of(context);
  try {
    final inicio = exigirExito(await api.get('/mi-panel/proceso/inicio'));
    final p = aListaDeMapas(inicio['pasos']).where((x) => txt(x, 'clave') == paso).firstOrNull;
    await navegador.push(MaterialPageRoute<void>(
      builder: (_) => p == null
          ? ProcesoPantalla(api: api)
          : ProcesoPasoPantalla(api: api, paso: p, inicio: inicio, vistaInicial: vista, claseInicial: clase, buscarInicial: buscar),
    ));
  } on ApiError catch (e) {
    mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: no se pudo abrir el Proceso.' : e.mensaje)));
  }
}

/// Las partes de un enlace del Proceso (`AvisoTraslado::ficha`, `proceso`); null si la dirección es de otra cosa.
({String paso, String vista, String clase, String buscar})? enlaceDelProceso(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || !u.path.endsWith('/mi-panel/proceso')) return null;
  final q = u.queryParameters;
  return (paso: q['paso'] ?? '', vista: q['vista'] ?? '', clase: q['clase'] ?? '', buscar: q['buscar'] ?? '');
}

/// Un paso: sus vistas (por hacer, hechos…), la búsqueda, el filtro de fecha y los pedidos de 40 en 40. Con
/// transferencias (`inicio['traslados']`, 0.9.44), también el filtro Todo / Pedidos / Transferencias.
class ProcesoPasoPantalla extends StatefulWidget {
  const ProcesoPasoPantalla({
    super.key,
    required this.api,
    required this.paso,
    required this.inicio,
    this.vistaInicial = '',
    this.claseInicial = '',
    this.buscarInicial = '',
  });

  final Api api;
  final Map<String, dynamic> paso;
  final Map<String, dynamic> inicio;

  /// La pestaña, el filtro y la búsqueda con que abre (el enlace de una ficha del chat). Vacíos, los de siempre.
  final String vistaInicial;
  final String claseInicial;
  final String buscarInicial;

  @override
  State<ProcesoPasoPantalla> createState() => _ProcesoPasoPantallaState();
}

class _ProcesoPasoPantallaState extends State<ProcesoPasoPantalla> {
  late String _vista = _vistaInicial();

  /// Sube para que el panel de rutas vuelva a pedir lo suyo.
  int _panelRutas = 0;
  String _periodo = 'todo';
  DateTimeRange? _rango;
  late final _buscar = TextEditingController(text: widget.buscarInicial.trim());

  /// ¿Quien mira ve transferencias? Entonces la lista las junta con los pedidos y lleva el filtro.
  bool get _traslados => aBool(widget.inicio['traslados']);
  late String _clase = _traslados ? (_clases.any((c) => c.$1 == widget.claseInicial) ? widget.claseInicial : _claseElegida) : 'todos';
  Timer? _esperaBuscar;
  final _pedidos = <Map<String, dynamic>>[];
  bool _hayMas = false;
  bool _cargando = false;
  bool _esOffline = false;
  String _offlineEn = '';
  String? _error;
  Map<String, dynamic> _conteos = const {};
  int _pedido = 0;

  /// Sin ninguna no hay a cuál asignar.
  int _rutasAbiertas = 0;

  int get _uidCola {
    final u = widget.api.cacheOffline?.usuarioActual ?? 0;
    return u > 0 ? u : (ColaPredespachoOffline.enModoPrueba ? 1 : 0);
  }

  AlmacenLocal? get _localCola => widget.api.cacheOffline?.almacen;

  String get _clave => txt(widget.paso, 'clave');
  bool get _esCot => _clave == 'cotizaciones';
  int get _conv => aInt(widget.inicio['conv_propia']);

  /// Sin nada por revisar, quien verifica entra a lo que le falta por asignar; sin nada por facturar o preparar pero
  /// con devueltos, Facturación y Predespacho abren en «devueltos». La pedida por el enlace de una ficha manda, si el paso la tiene.
  String _vistaInicial() {
    final vistas = _vistas;
    if (vistas.isEmpty) return '';
    if (widget.vistaInicial.isNotEmpty && vistas.any((v) => txt(v, 'clave') == widget.vistaInicial)) return widget.vistaInicial;
    final c = aMapa(aMapa(widget.inicio['conteos'])[_clave]);
    bool tiene(String clave) => vistas.any((v) => txt(v, 'clave') == clave);
    if (_clave == 'facturacion' && aInt(c['por_facturar']) == 0 && aInt(c['devueltos']) > 0 && tiene('devueltos')) return 'devueltos';
    if (_clave == 'predespacho' && aInt(c['por_preparar']) == 0 && aInt(c['devueltos']) > 0 && tiene('devueltos')) return 'devueltos';
    if (_clave == 'verificacion' && aInt(c['por_verificar']) == 0 && aInt(c['por_asignar']) > 0 && tiene('por_asignar')) return 'por_asignar';
    return txt(vistas.first, 'clave');
  }

  /// Las pestañas. En «Ruta de entrega», las rutas primero y, de las listas de antes, las que le queden a quien mira
  /// (`App\Entregas\Panel`). Sin panel, el paso se queda como estaba.
  List<Map<String, dynamic>> get _vistas {
    final todas = aListaDeMapas(widget.paso['vistas']);
    final panel = widget.inicio['rutas_panel'];
    if (_clave != 'ruta' || panel is! Map) return todas;
    final dejar = ((panel['vistas'] as List?) ?? const []).map((v) => '$v').toSet();
    return [
      {'clave': 'rutas', 'nombre': 'Rutas'},
      ...todas.where((v) => dejar.contains(txt(v, 'clave'))),
    ];
  }

  @override
  void initState() {
    super.initState();
    _conteos = aMapa(widget.inicio['conteos']);
    if (_uidCola > 0) {
      unawaited(ColaPredespachoOffline.instancia.cargar(_uidCola, local: _localCola));
    }
    _cargar();
  }

  @override
  void dispose() {
    _esperaBuscar?.cancel();
    _buscar.dispose();
    super.dispose();
  }

  String _iso(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  Future<void> _cargar({bool mas = false}) async {
    if (!mas) _esperaBuscar?.cancel();
    final mia = ++_pedido;
    if (_vista == 'rutas') {
      setState(() {
        _cargando = false;
        _panelRutas++;
      });
      return;
    }
    final query = <String, String>{
      'paso': _clave,
      'vista': _vista,
      'desde': '${mas ? _pedidos.length : 0}',
      'periodo': _periodo,
      if (_traslados && !_esCot) 'clase': _clase,
      if (_buscar.text.trim().isNotEmpty) 'buscar': _buscar.text.trim(),
      if (_periodo == 'rango' && _rango != null) ...{'fecha_desde': _iso(_rango!.start), 'fecha_hasta': _iso(_rango!.end)},
    };
    if (!mas && _pedidos.isEmpty) {
      final cache = await widget.api.leerCache('/mi-panel/proceso/datos', query: query);
      if (cache != null && mounted && mia == _pedido && _pedidos.isEmpty) {
        setState(() {
          _pedidos.addAll(aListaDeMapas(cache['pedidos']));
          _hayMas = aBool(cache['hay_mas']);
          _rutasAbiertas = aInt(cache['rutas_abiertas']);
          _esOffline = esRespuestaOffline(cache);
          _offlineEn = fechaRespuestaOffline(cache);
          _conteos = cache['conteos_vista'] is Map<String, dynamic> ? cache['conteos_vista'] as Map<String, dynamic> : aMapa(cache['conteos']);
        });
      }
    }
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/proceso/datos', query: query));
      if (!mounted || mia != _pedido) return;
      setState(() {
        if (!mas) _pedidos.clear();
        _pedidos.addAll(aListaDeMapas(r['pedidos']));
        _hayMas = aBool(r['hay_mas']);
        _rutasAbiertas = aInt(r['rutas_abiertas']);
        _esOffline = esRespuestaOffline(r);
        _offlineEn = fechaRespuestaOffline(r);
        _conteos = r['conteos_vista'] is Map<String, dynamic> ? r['conteos_vista'] as Map<String, dynamic> : aMapa(r['conteos']);
      });
    } on ApiError catch (e) {
      if (e.sinRed && !mas) {
        final respaldo = await _filtrarDesdeCacheBase();
        if (respaldo != null && mounted && mia == _pedido) {
          setState(() {
            _pedidos
              ..clear()
              ..addAll(respaldo.pedidos);
            _hayMas = false;
            _esOffline = true;
            _offlineEn = respaldo.guardadoEn;
            _error = null;
          });
          if (mounted && mia == _pedido) setState(() => _cargando = false);
          return;
        }
      }
      if (mounted && mia == _pedido && _pedidos.isEmpty) {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      }
    }
    if (mounted && mia == _pedido) setState(() => _cargando = false);
  }

  /// Si sin internet buscan texto o cambian el filtro Todo / Pedidos / Transferencias sobre una vista ya descargada,
  /// filtra en memoria sobre la lista base cacheada de ese paso y pestaña.
  Future<({List<Map<String, dynamic>> pedidos, String guardadoEn})?> _filtrarDesdeCacheBase() async {
    final candidatosQuery = <Map<String, String>>[
      {
        'paso': _clave,
        'vista': _vista,
        'desde': '0',
        'periodo': 'todo',
        if (_traslados && !_esCot) 'clase': 'todos',
      },
      {
        'paso': _clave,
        'vista': _vista,
        'desde': '0',
        'periodo': 'todo',
      },
    ];
    Map<String, dynamic>? base;
    for (final q in candidatosQuery) {
      base = await widget.api.leerCache('/mi-panel/proceso/datos', query: q);
      if (base != null) break;
    }
    if (base == null) return null;
    final aguja = normalNombre(_buscar.text.trim());
    final filtrados = <Map<String, dynamic>>[];
    for (final p in aListaDeMapas(base['pedidos'])) {
      final claseItem = txt(p, 'clase');
      if (_traslados && !_esCot) {
        if (_clase == 'pedidos' && claseItem == 'traslado') continue;
        if (_clase == 'traslados' && claseItem != 'traslado') continue;
      }
      if (aguja.isNotEmpty) {
        final tr = aMapa(p['traslado']);
        final pajar = normalNombre([
          txt(p, 'folio'),
          txt(p, 'factura'),
          txt(p, 'cliente'),
          txt(p, 'vendedor'),
          txt(p, 'chofer'),
          txt(p, 'direccion'),
          txt(tr, 'origen'),
          txt(tr, 'destino'),
        ].join(' '));
        if (!pajar.contains(aguja)) continue;
      }
      filtrados.add(p);
    }
    return (pedidos: filtrados, guardadoEn: fechaRespuestaOffline(base));
  }

  Future<void> _elegirPeriodo(String p) async {
    if (p == 'rango') {
      final hoy = DateTime.now();
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(hoy.year - 2),
        lastDate: hoy,
        initialDateRange: _rango ?? DateTimeRange(start: hoy.subtract(const Duration(days: 7)), end: hoy),
      );
      if (r == null) return;
      _rango = r;
    }
    setState(() => _periodo = p);
    _cargar();
  }

  Future<void> _accion(String a, Map<String, dynamic> p) async {
    final esTraslado = txt(p, 'clase') == 'traslado';
    // El POS de venta de la app con el pedido cargado (27 oct 2026), como `abrirPos` de la web: su ficha pasa a
    // Facturado en el chat propio, que es el `CONV` de la web. Un traslado no pasa por el POS: su acción es otra.
    if (a == 'facturar' && !esTraslado) {
      final msg = await abrirFacturarPedido(context, api: widget.api, pedidoId: aInt(p['id']), conv: _conv);
      if (!mounted) return;
      if (msg != null) avisoCorto(context, msg);
      _cargar();
      return;
    }
    if (a == 'armar_ruta' || a == 'sumar_ruta') {
      await _armarRuta(p, existente: a == 'sumar_ruta');
      return;
    }
    if (a == 'cerrar_ruta' || a == 'sacar_ruta') {
      final ruta = aMapa(p['ruta']);
      try {
        final r = exigirExito(await widget.api.post(a == 'cerrar_ruta' ? '/mi-panel/rutas/${aInt(ruta['id'])}/cerrar' : '/mi-panel/rutas/paradas/${aInt(ruta['parada'])}/quitar'));
        if (mounted) avisoCorto(context, txt(r, 'msg').isEmpty ? 'Listo.' : txt(r, 'msg'));
        _cargar();
      } on ApiError catch (e) {
        if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se guardó.' : e.mensaje, mal: true);
      }
      return;
    }
    if (a == 'devolver_verif') {
      final ruta = aMapa(p['ruta']);
      final motivo = await pedirMotivoDevolverVerificacion(
        context,
        folio: txt(p, 'folio'),
        chofer: txt(ruta, 'chofer').isNotEmpty ? txt(ruta, 'chofer') : txt(p, 'chofer'),
        rutaNombre: txt(ruta, 'nombre'),
        esTraslado: esTraslado,
      );
      if (motivo == null || !mounted) return;
      try {
        final r = exigirExito(await widget.api.post(
          '/mi-panel/rutas/paradas/${aInt(ruta['parada'])}/quitar',
          {'motivo': motivo},
        ));
        if (mounted) avisoCorto(context, txt(r, 'msg').isEmpty ? 'Devuelto a verificación.' : txt(r, 'msg'));
        _cargar();
      } on ApiError catch (e) {
        if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se guardó.' : e.mensaje, mal: true);
      }
      return;
    }
    if (esTraslado) {
      await _accionTraslado(a, p);
      return;
    }
    if (a == 'ver_entrega') {
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => DetalleEntregaPantalla(api: widget.api, pedidoId: aInt(p['id']), folio: txt(p, 'folio'), pedido: p, conv: _conv),
      ));
      return;
    }
    final paso = switch (a) {
      'autorizar' || 'autorizar_con_carta' => PasoPedido.autorizar,
      'verificar_negociacion' => PasoPedido.verificarNegociacion,
      'reenviar_predespacho' => PasoPedido.reenviarPredespacho,
      'apartar' => PasoPedido.apartar,
      'verificar' => PasoPedido.verificar,
      'devolver_predespacho' => PasoPedido.devolverPredespacho,
      'ruta' => PasoPedido.ruta,
      'entregar' || 'entregar_oficina' => PasoPedido.entregar,
      _ => null,
    };
    if (paso == null) return;
    // Quien verifica arma la ruta ahí mismo. Un servidor sin rutas no trae «Por asignar» en este paso.
    final conRutas = _vistas.any((v) => txt(v, 'clave') == 'por_asignar');
    var aprobada = false;
    final hecho = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PasoPedidoPantalla(
        api: widget.api,
        paso: paso,
        pedidoId: aInt(p['id']),
        folio: txt(p, 'folio'),
        pedido: p,
        maxPredespacho: aInt(widget.inicio['max_predespacho']) > 0 ? aInt(widget.inicio['max_predespacho']) : 20,
        maxFactura: aInt(widget.inicio['max_factura']) > 0 ? aInt(widget.inicio['max_factura']) : 3,
        maxProblema: leerMaxProblema(widget.inicio['max_problema']),
        motivosProblema: leerMotivosProblema(widget.inicio['motivos_problema']),
        // Contado oficina no lleva ruta: aprobar ya lo deja entregado.
        alAprobarSalida: conRutas && !aBool(p['oficina']) ? () => aprobada = true : null,
      ),
    ));
    if (hecho == true) _cargar();
    if (aprobada && mounted) await _armarRuta(p, recienVerificado: true);
  }

  /// Lo de una transferencia: su hoja (autorizar, reenviar, facturar, preparar, verificar, entregar o solo verla) y su
  /// factura. Como un pedido, verificada su salida se arma su ruta ahí mismo.
  Future<void> _accionTraslado(String a, Map<String, dynamic> p) async {
    final id = aInt(p['id']);
    final folio = txt(p, 'folio');
    if (a == 'factura') {
      await abrirFacturaTraslado(context, widget.api, id: id, folio: folio);
      return;
    }
    final paso = pasoDeTraslado(a);
    if (paso == null) return;
    final conRutas = _vistas.any((v) => txt(v, 'clave') == 'por_asignar');
    var aprobada = false;
    final hecho = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => TrasladoPasoPantalla(
        api: widget.api,
        paso: paso,
        id: id,
        folio: folio,
        fila: p,
        maxFotos: aInt(widget.inicio['max_fotos']) > 0 ? aInt(widget.inicio['max_fotos']) : 10,
        maxPredespacho: aInt(widget.inicio['max_predespacho']) > 0 ? aInt(widget.inicio['max_predespacho']) : 20,
        maxFactura: aInt(widget.inicio['max_factura']) > 0 ? aInt(widget.inicio['max_factura']) : 3,
        maxProblema: leerMaxProblema(widget.inicio['max_problema']),
        motivosProblema: leerMotivosProblema(widget.inicio['motivos_problema']),
        alAprobarSalida: conRutas ? () => aprobada = true : null,
      ),
    ));
    if (hecho == true) _cargar();
    if (aprobada && mounted) await _armarRuta(p, recienVerificado: true);
  }

  Future<void> _armarRuta(Map<String, dynamic> p, {bool recienVerificado = false, bool existente = false}) async {
    final hecho = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ArmarRutaPantalla(api: widget.api, pedidoId: aInt(p['id']), folio: txt(p, 'folio'), recienVerificado: recienVerificado, existente: existente),
    ));
    if (hecho == true) _cargar();
  }

  /// Lo que dice una lista vacía, con lo que hay en ella: cotizaciones, pedidos, transferencias o las dos.
  String _vacio(Map<String, dynamic> vista) {
    final cosa = _esCot
        ? (ninguno: 'Ninguna cotización', hay: 'cotizaciones', las: 'las')
        : (!_traslados || _clase == 'pedidos'
            ? (ninguno: 'Ningún pedido', hay: 'pedidos', las: 'los')
            : (_clase == 'traslados' ? (ninguno: 'Ninguna transferencia', hay: 'transferencias', las: 'las') : (ninguno: 'Nada', hay: 'pedidos ni transferencias', las: 'los')));
    final nombre = txt(vista, 'nombre');
    if (_buscar.text.trim().isNotEmpty) return '${cosa.ninguno} de «$nombre» con «${_buscar.text.trim()}».';
    if (_periodo != 'todo') return 'No hay ${cosa.hay} de esa fecha en «$nombre».';
    if (aBool(vista['hecho'])) return 'Nada todavía. Aquí salen ${cosa.las} de los últimos ${aInt(widget.inicio['dias_hechos'])} días.';
    return 'Todo al día: no hay ${cosa.hay} esperando en «$nombre».';
  }

  /// Todo, solo pedidos o solo transferencias (19 nov 2026, el usuario: «pon un filtro para mejorarlo»). La elegida de
  /// «Transferencias» va en el cian de los traslados, como en la web.
  Widget _filtroClase() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        container: true,
        label: 'Qué se ve',
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (clave, nombre) in _clases)
              ChoiceChip(
                key: ValueKey('proceso_clase_$clave'),
                label: Text(nombre),
                selected: _clase == clave,
                showCheckmark: false,
                // El cian oscuro con letra blanca se lee igual de día y de noche (5,4 : 1).
                selectedColor: clave == 'traslados' ? cianTraslado : null,
                labelStyle: _clase == clave && clave == 'traslados' ? const TextStyle(color: Colors.white, fontWeight: FontWeight.w700) : null,
                onSelected: (_) {
                  if (_clase == clave) return;
                  setState(() => _clase = _claseElegida = clave);
                  _cargar();
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vistas = _vistas;
    final enRutas = _vista == 'rutas';
    final periodos = aListaDeMapas(widget.inicio['periodos']);
    final contar = aMapa(_conteos[_clave]);
    final vista = vistas.where((v) => txt(v, 'clave') == _vista).firstOrNull ?? const <String, dynamic>{};
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: Text('${txt(widget.paso, 'ico')} ${txt(widget.paso, 'titulo')}'),
        backgroundColor: pal.pantalla(pal.superficie),
        bottom: _cargando ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 30),
          children: [
            if (_esOffline) BannerDatosOffline(guardadoEn: _offlineEn, alReintentar: _cargar),
            if (_clave == 'predespacho')
              _BannerColaPredespacho(api: widget.api, uid: _uidCola, local: _localCola, alSincronizar: _cargar),
            if (vistas.length > 1)
              Container(
                padding: const EdgeInsets.all(3),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(color: pal.borde, borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    for (final v in vistas)
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _vista = txt(v, 'clave'));
                            _cargar();
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                            decoration: BoxDecoration(color: txt(v, 'clave') == _vista ? pal.tarjeta : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                            child: Text(
                              '${txt(v, 'nombre')}${aBool(v['hecho']) || contar[txt(v, 'clave')] == null ? '' : ' · ${aInt(contar[txt(v, 'clave')])}'}',
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: txt(v, 'clave') == _vista ? pal.tinta : pal.oscuro(Color(0xFF475569))),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (!enRutas && _traslados && !_esCot) _filtroClase(),
            if (!enRutas) TextField(
              controller: _buscar,
              textInputAction: TextInputAction.search,
              onChanged: (_) {
                _esperaBuscar?.cancel();
                _esperaBuscar = Timer(const Duration(milliseconds: 350), _cargar);
              },
              decoration: InputDecoration(
                // Desde el 9 nov 2026 el servidor busca también por el número de la factura (`ProcesoFacturacion::lista`), desde
                // el 19 nov las transferencias por su número y por sus tiendas (`EnElProceso::lista`), y desde el 27 nov por producto.
                hintText: _esCot
                    ? 'Buscar por cotización, cliente o producto'
                    : (!_traslados
                        ? 'Buscar por pedido, factura, cliente o producto'
                        : (_clase == 'traslados' ? 'Buscar por número, tienda o producto' : 'Pedido, factura, cliente, tienda o producto')),
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
              ),
            ),
            if (!enRutas) SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(top: 8),
                children: [
                  for (final p in periodos)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(txt(p, 'clave') == 'rango' && _periodo == 'rango' && _rango != null
                            ? '${_rango!.start.day}/${_rango!.start.month} – ${_rango!.end.day}/${_rango!.end.month}'
                            : txt(p, 'nombre')),
                        selected: _periodo == txt(p, 'clave'),
                        onSelected: (_) => _elegirPeriodo(txt(p, 'clave')),
                      ),
                    ),
                ],
              ),
            ),
            if (!enRutas) const SizedBox(height: 8),
            if (enRutas)
              PanelDeRutas(key: ValueKey('panel-$_panelRutas'), api: widget.api)
            else if (_error != null && _pedidos.isEmpty)
              CargandoFicha(error: _error, alReintentar: _cargar)
            else if (_pedidos.isEmpty && !_cargando)
              Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  _vacio(vista),
                  key: const ValueKey('proceso_vacio'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: pal.gris, fontSize: 14),
                ),
              )
            else ...[
              for (final p in _pedidos)
                if (txt(p, 'clase') == 'cotizacion')
                  _CotizacionDelProceso(
                    p: p,
                    alVer: () async {
                      final refrescar = await abrirDetalleCotizacionProceso(
                        context,
                        widget.api,
                        cotizacionId: aInt(p['id']),
                        folio: txt(p, 'folio'),
                        fila: p,
                        conv: _conv,
                      );
                      if (refrescar && mounted) _cargar();
                    },
                    alPasar: () async {
                      final msg = await abrirPedidoDesdeCotizacion(
                        context,
                        api: widget.api,
                        cotizacionId: aInt(p['id']),
                        conv: _conv,
                      );
                      if (!mounted) return;
                      if (msg != null) {
                        avisoCorto(context, msg);
                        _cargar();
                      }
                    },
                    alVerPedido: (pid) async {
                      await abrirFichaPedido(context, widget.api, pedidoId: pid, conv: _conv);
                      if (mounted) _cargar();
                    },
                  )
                else if (txt(p, 'clase') == 'traslado')
                  ValueListenableBuilder<int>(
                    valueListenable: ColaPredespachoOffline.instancia.cambios,
                    builder: (context, _, __) => _TrasladoDelProceso(
                      p: p,
                      hayRutasAbiertas: _rutasAbiertas > 0,
                      predespachoOffline: ColaPredespachoOffline.instancia.buscar(_uidCola, esTraslado: true, entidadId: aInt(p['id'])),
                      alAccion: (a) => _accion(a, p),
                    ),
                  )
                else
                  ValueListenableBuilder<int>(
                    valueListenable: ColaPredespachoOffline.instancia.cambios,
                    builder: (context, _, __) => _PedidoDelProceso(
                      p: p,
                      enRuta: _clave == 'ruta' || _vista == 'por_asignar',
                      hayRutasAbiertas: _rutasAbiertas > 0,
                      predespachoOffline: ColaPredespachoOffline.instancia.buscar(_uidCola, esTraslado: false, entidadId: aInt(p['id'])),
                      alAccion: (a) => _accion(a, p),
                      alFicha: () async {
                        await abrirFichaPedido(context, widget.api, pedidoId: aInt(p['id']), conv: _conv, snapshotInicial: p);
                        if (mounted) _cargar();
                      },
                      alComentar: () => abrirComentarios(context, widget.api, tipo: 'pedido', id: aInt(p['id']), titulo: 'Pedido ${txt(p, 'folio')}'),
                    ),
                  ),
              if (_hayMas)
                OutlinedButton(
                  onPressed: _cargando ? null : () => _cargar(mas: true),
                  child: Text(_esCot ? 'Ver más cotizaciones' : (_traslados ? 'Ver más' : 'Ver más pedidos')),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PedidoDelProceso extends StatelessWidget {
  const _PedidoDelProceso({
    required this.p,
    required this.enRuta,
    required this.hayRutasAbiertas,
    this.predespachoOffline,
    required this.alAccion,
    required this.alFicha,
    required this.alComentar,
  });

  final Map<String, dynamic> p;
  final bool enRuta;
  final bool hayRutasAbiertas;
  final PredespachoPendiente? predespachoOffline;
  final void Function(String accion) alAccion;
  final VoidCallback alFicha;
  final VoidCallback alComentar;

  @override
  Widget build(BuildContext context) {
    final acciones = (p['acciones'] is List ? p['acciones'] as List : const []).map(aTexto).toList();
    // `armar_ruta` va detrás de `ruta` para las apps de antes; aquí manda ella.
    final principal = acciones.contains('armar_ruta') ? 'armar_ruta' : acciones.firstOrNull;
    final ruta = p['ruta'] is Map<String, dynamic> ? p['ruta'] as Map<String, dynamic> : null;
    final tipo = txt(p, 'tipo');
    final problema = p['problema'] is Map<String, dynamic> ? p['problema'] as Map<String, dynamic> : null;
    final corregido = p['corregido'] is Map<String, dynamic> ? p['corregido'] as Map<String, dynamic> : null;
    final devuelto = p['devuelto'] is Map<String, dynamic> ? p['devuelto'] as Map<String, dynamic> : null;
    final noEntregado = p['no_entregado'] is Map<String, dynamic> ? p['no_entregado'] as Map<String, dynamic> : null;
    final fotos = aMapa(p['fotos']);
    final fotosMini = aMapa(p['fotos_mini']);
    final estado = txt(p, 'estado');
    final esEntregado = estado == 'despachado' || estado == 'completed' || p['entregado'] != null;
    final quienHace = problema != null
        ? 'facturación'
        : (estado == 'ruta' && tipo == 'pop'
            ? 'el vendedor que lo pidió'
            : (aBool(p['por_direccion']) ? 'Dirección' : _quien[estado]));
    final sellos = <Widget>[
      if (tipo == 'pop') const Pastilla('🎁 POP · no se cobra', fondo: Color(0xFFF3E8FF), letra: Color(0xFF6D28D9)),
      if (tipo == 'comodato') const Pastilla('🤝 Comodato · no se cobra', fondo: Color(0xFFCCFBF1), letra: Color(0xFF0F766E)),
      if (aBool(p['mora'])) const Pastilla('⚠ Cliente en mora', fondo: Color(0xFFFEE2E2), letra: Color(0xFFB91C1C)),
      if (ruta != null) Pastilla('🚚 Ruta · ${txt(ruta, 'nombre')}', fondo: const Color(0xFFDBEAFE), letra: const Color(0xFF1D4ED8)),
      if (aBool(p['oficina']))
        Pastilla(aBool(p['credito_oficina']) ? '🏢 Crédito oficina · retira en oficina' : '🏢 Retira en oficina', fondo: const Color(0xFFDBEAFE), letra: const Color(0xFF1D4ED8)),
      // Crédito oficina (7 nov 2026): espera a Dirección antes de facturarse.
      if (aBool(p['por_direccion'])) const Pastilla('🏛️ Espera a Dirección', fondo: Color(0xFFFEE2E2), letra: Color(0xFFB91C1C)),
      if (txt(p, 'chofer').isNotEmpty) Pastilla('👤 ${txt(p, 'chofer')}', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569)),
      if (txt(p, 'factura').isNotEmpty) Pastilla('🧾 ${txt(p, 'factura')}', fondo: const Color(0xFFDCFCE7), letra: const Color(0xFF15803D)),
      if (predespachoOffline != null)
        Pastilla(
          predespachoOffline!.confirmar ? '⏳ Predespacho listo · por subir' : '💾 Avance guardado offline',
          fondo: predespachoOffline!.confirmar ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
          letra: predespachoOffline!.confirmar ? const Color(0xFF166534) : const Color(0xFF92400E),
        ),
    ];
    final mapa = aBool(p['oficina']) ? '' : txt(p, 'mapa');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: esEntregado
              ? (pal.nocturno ? const Color(0xFF166534) : const Color(0xFFBBF7D0))
              : pal.claro(const Color(0xFFE7E9EC)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(txt(p, 'folio'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
              if (tipo.isNotEmpty)
                const Pastilla('0 al cliente', fondo: Color(0xFFF1F5F9), letra: Color(0xFF475569))
              else
                Text(usd(p['total']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
            ],
          ),
          Padding(padding: const EdgeInsets.only(top: 2), child: Text(txt(p, 'cliente'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta2))),
          Text([txt(p, 'vendedor'), txt(p, 'hace'), txt(p, 'estado_label')].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(fontSize: 12, color: pal.gris)),
          // Cuándo y quién lo entregó (10 nov 2026, como la web): «Entregadas» va por la fecha de la entrega.
          if (esEntregado)
            _SelloEntregado(
              key: ValueKey('proceso_entregado_${aInt(p['id'])}'),
              entregado: aMapa(p['entregado']),
              chofer: txt(p, 'chofer'),
              oficina: aBool(p['oficina']),
            )
          else if (p['entregado'] case final Map<String, dynamic> ent when txt(ent, 'cuando').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '✅ Entregado ${txt(ent, 'cuando')}${txt(ent, 'quien').isEmpty ? '' : ' · ${txt(ent, 'quien')}'}',
                key: ValueKey('proceso_entregado_${aInt(p['id'])}'),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF15803D))),
              ),
            ),
          if (enRuta && !aBool(p['oficina']) && txt(p, 'direccion').isNotEmpty) Text('📍 ${txt(p, 'direccion')}', style: TextStyle(fontSize: 12, color: pal.gris)),
          if (sellos.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: sellos)),
          if (problema != null)
            Recuadro(
              tono: Recuadro.rojo,
              margen: const EdgeInsets.only(top: 8),
              titulo: '⚠ Problema reportado en almacén${txt(problema, 'quien').isEmpty ? '' : ' · ${txt(problema, 'quien')}'}${txt(problema, 'cuando').isEmpty ? '' : ' · ${txt(problema, 'cuando')}'}',
              texto: txt(problema, 'notas'),
              pie: txt(problema, 'problemas').isEmpty ? '' : 'Productos: ${txt(problema, 'problemas')}',
            ),
          if (corregido != null)
            Recuadro(
              tono: Recuadro.verde,
              margen: const EdgeInsets.only(top: 8),
              titulo: '✓ Corregido por Facturación${txt(corregido, 'quien').isEmpty ? '' : ' · ${txt(corregido, 'quien')}'}${txt(corregido, 'cuando').isEmpty ? '' : ' · ${txt(corregido, 'cuando')}'}',
              texto: txt(corregido, 'notas'),
            ),
          if (devuelto != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(color: pal.claro(Color(0xFFFFFBEB)), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFFDE68A))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '↩ Devuelto por logística${txt(devuelto, 'quien').isEmpty ? '' : ' · ${txt(devuelto, 'quien')}'}${txt(devuelto, 'cuando').isEmpty ? '' : ' · ${txt(devuelto, 'cuando')}'}',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF92400E))),
                  ),
                  if (txt(devuelto, 'notas').isNotEmpty) Text(txt(devuelto, 'notas'), style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
                  if (txt(devuelto, 'diferencias').isNotEmpty) Text('Diferencias: ${txt(devuelto, 'diferencias')}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                ],
              ),
            ),
          if (noEntregado != null)
            Recuadro(
              tono: Recuadro.ambar,
              margen: const EdgeInsets.only(top: 8),
              titulo: '⚠ Devuelto por el chofer${txt(noEntregado, 'quien').isEmpty ? '' : ' · ${txt(noEntregado, 'quien')}'}${txt(noEntregado, 'cuando').isEmpty ? '' : ' · ${txt(noEntregado, 'cuando')}'}',
              texto: txt(noEntregado, 'notas'),
            ),
          SoportesDelPedido(
            soportes: aListaDeMapas(p['soportes']),
            fotos: fotos,
            fotosMini: fotosMini,
            entregado: esEntregado,
            esComodato: tipo == 'comodato',
            esPop: tipo == 'pop',
            compacto: true,
            margen: const EdgeInsets.only(top: 8),
          ),
          if (principal == null && ruta == null && !esEntregado && quienHace != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                // Un POP en ruta lo entrega el vendedor que lo pidió (26 oct 2026).
                'Lo hace $quienHace.',
                style: TextStyle(fontSize: 12, color: pal.gris, fontStyle: FontStyle.italic),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (ruta != null && aBool(ruta['tocar'])) ...[
                  FilledButton(
                    key: ValueKey('cerrar-ruta-${aInt(p['id'])}'),
                    onPressed: () => alAccion('cerrar_ruta'),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 40), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                    child: const Text('✓ Cerrar y enviar'),
                  ),
                  OutlinedButton(key: ValueKey('sacar-ruta-${aInt(p['id'])}'), onPressed: () => alAccion('sacar_ruta'), child: const Text('Sacar de la ruta')),
                ],
                if (ruta != null && !aBool(ruta['tocar']) && aBool(ruta['devolver_verif']))
                  OutlinedButton(
                    key: ValueKey('devolver-verif-${aInt(p['id'])}'),
                    onPressed: () => alAccion('devolver_verif'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: pal.claro(const Color(0xFFFFFBEB)),
                      foregroundColor: pal.oscuro(const Color(0xFFB45309)),
                      side: BorderSide(color: pal.claro(const Color(0xFFFDE68A))),
                    ),
                    child: const Text('↩ Devolver a verificación'),
                  ),
                if (principal != null)
                  FilledButton(
                    onPressed: () => alAccion(principal),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 40), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                    child: Text(principal == 'apartar' && devuelto != null
                        ? '📦 Volver a preparar'
                        : (principal == 'ruta' && tipo == 'pop'
                            ? '🎁 Entregar al vendedor'
                            : (principal == 'entregar_oficina' && estado == 'processed' ? _textoEntregarEnPredespacho : (_textoAccion[principal] ?? principal)))),
                  )
                else if (esEntregado)
                  FilledButton(
                    key: ValueKey('ver-entrega-${aInt(p['id'])}'),
                    onPressed: () => alAccion('ver_entrega'),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 40), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                    child: const Text('📦 Ver entrega y fotos'),
                  ),
                // A la vista, sin tener que elegir antes al chofer. Un POP lo lleva quien lo pidió.
                if (principal == 'armar_ruta' && hayRutasAbiertas && tipo != 'pop')
                  OutlinedButton(key: ValueKey('sumar-ruta-${aInt(p['id'])}'), onPressed: () => alAccion('sumar_ruta'), child: const Text('➕ Asignar a ruta existente')),
                if (acciones.contains('devolver_predespacho') && principal != 'devolver_predespacho')
                  OutlinedButton(
                    key: ValueKey('devolver-predespacho-${aInt(p['id'])}'),
                    onPressed: () => alAccion('devolver_predespacho'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: pal.claro(const Color(0xFFFFFBEB)),
                      foregroundColor: pal.oscuro(const Color(0xFFB45309)),
                      side: BorderSide(color: pal.claro(const Color(0xFFFDE68A))),
                    ),
                    child: const Text('↩ Devolver a predespacho'),
                  ),
                OutlinedButton(onPressed: alComentar, child: const Text('💬 Comentar')),
                OutlinedButton(onPressed: alFicha, child: const Text('Ficha')),
                if (txt(p, 'contrato_comodato_url').isNotEmpty)
                  OutlinedButton(
                    key: ValueKey('contrato-comodato-${aInt(p['id'])}'),
                    onPressed: () => abrirEnlace(context, txt(p, 'contrato_comodato_url')),
                    child: const Text('📄 Contrato de comodato'),
                  ),
                if (mapa.isNotEmpty && const ['verificado', 'ruta', 'despachado', 'completed'].contains(estado))
                  OutlinedButton(onPressed: () => abrirEnlace(context, mapa), child: const Text('📍 Mapa')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SelloEntregado extends StatelessWidget {
  const _SelloEntregado({super.key, required this.entregado, required this.chofer, required this.oficina, this.badgeDerecha});

  final Map<String, dynamic> entregado;
  final String chofer;
  final bool oficina;
  final String? badgeDerecha;

  @override
  Widget build(BuildContext context) {
    final cuando = txt(entregado, 'cuando');
    final quien = txt(entregado, 'quien').isNotEmpty ? txt(entregado, 'quien') : chofer;
    final fondo = pal.nocturno ? const Color(0xFF052E16) : const Color(0xFFF0FDF4);
    final borde = pal.nocturno ? const Color(0xFF166534) : const Color(0xFFBBF7D0);
    final verde = pal.oscuro(const Color(0xFF166534));
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(10), border: Border.all(color: borde)),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '✅ Entregado${cuando.isEmpty ? '' : ' $cuando'}${quien.isEmpty ? '' : ' · $quien'}',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: verde),
            ),
          ),
          const SizedBox(width: 6),
          Pastilla(
            badgeDerecha ?? (oficina ? '🏢 Oficina' : '🚚 Ruta'),
            fondo: pal.nocturno ? const Color(0xFF14532D) : const Color(0xFFDCFCE7),
            letra: verde,
          ),
        ],
      ),
    );
  }
}

/// Una transferencia en la lista (`tarjetaTraslado` de la web, 19 nov 2026): su número con la etiqueta cian, de dónde sale y
/// a dónde llega, quién la pidió, lo que se torció (rechazada o devuelta), sus fotos y el botón de su paso. «Detalle» abre su
/// hoja sin nada que hacer (en la web, «Ver en Transferencias», que con el token no se abre). Nunca lleva el `tipo` de un
/// pedido: saldría como POP o «0 al cliente».
class _TrasladoDelProceso extends StatelessWidget {
  const _TrasladoDelProceso({required this.p, required this.hayRutasAbiertas, this.predespachoOffline, required this.alAccion});

  final Map<String, dynamic> p;
  final bool hayRutasAbiertas;
  final PredespachoPendiente? predespachoOffline;
  final void Function(String accion) alAccion;

  @override
  Widget build(BuildContext context) {
    final t = aMapa(p['traslado']);
    final id = aInt(p['id']);
    final folio = txt(p, 'folio');
    final acciones = (p['acciones'] is List ? p['acciones'] as List : const []).map(aTexto).toList();
    final principal = acciones.firstOrNull;
    final ruta = p['ruta'] is Map<String, dynamic> ? p['ruta'] as Map<String, dynamic> : null;
    final rechazo = aMapa(t['rechazo']);
    final esAlmacen = txt(rechazo, 'origen') == 'almacen';
    final devuelto = aMapa(p['devuelto']);
    final noEntregado = aMapa(p['no_entregado']);
    final estado = txt(p, 'estado');
    final esEntregado = const ['entregado', 'final', 'completed'].contains(estado) || p['entregado'] != null;
    final origen = txt(t, 'origen');
    final destino = txt(t, 'destino');
    final lineas = aInt(t['lineas']);
    final sub = [
      if (txt(p, 'vendedor').isNotEmpty) 'Pidió ${txt(p, 'vendedor')}',
      txt(p, 'hace'),
      if (lineas > 0) '$lineas producto${lineas == 1 ? '' : 's'}',
      txt(p, 'estado_label'),
    ].where((x) => x.isNotEmpty).join(' · ');
    final direccion = txt(p, 'direccion');
    final lugar = direccion.isNotEmpty && const ['logistica', 'ruta'].contains(estado) ? (direccion.startsWith(destino) ? direccion : '$destino · $direccion') : '';
    final quien = principal == null && rechazo.isEmpty && ruta == null && !esEntregado ? _quienTraslado[estado] : null;
    final chips = <Widget>[
      if (txt(p, 'chofer').isNotEmpty) Pastilla('👤 ${txt(p, 'chofer')}', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569)),
      if (ruta != null) Pastilla('🚚 Ruta · ${txt(ruta, 'nombre')}', fondo: const Color(0xFFDBEAFE), letra: const Color(0xFF1D4ED8)),
      if (predespachoOffline != null)
        Pastilla(
          predespachoOffline!.confirmar ? '⏳ Predespacho listo · por subir' : '💾 Avance guardado offline',
          fondo: predespachoOffline!.confirmar ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
          letra: predespachoOffline!.confirmar ? const Color(0xFF166534) : const Color(0xFF92400E),
        ),
    ];
    final estiloBoton = FilledButton.styleFrom(minimumSize: const Size(0, 40), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)));
    return Semantics(
      container: true,
      label: 'Transferencia $folio de $origen a $destino',
      child: Container(
        key: ValueKey('proceso_traslado_$id'),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: pal.tarjeta,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: esEntregado
                ? (pal.nocturno ? const Color(0xFF166534) : const Color(0xFFBBF7D0))
                : pal.claro(const Color(0xFFE7E9EC)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // El número entero, la etiqueta y el valor: el número solo se corta si de verdad no cabe (con un relleno en medio
            // se repartían el espacio y «TR2026/0044» salía como «TR2026…» en un teléfono de 360).
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text(folio, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
                      const SizedBox(width: 8),
                      const ChipTraslado(),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(usd(p['total']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
            Padding(padding: const EdgeInsets.only(top: 4), child: RutaDeTraslado(origen: origen, destino: destino)),
            if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, style: TextStyle(fontSize: 12, color: pal.gris))),
            if (esEntregado)
              _SelloEntregado(
                key: ValueKey('proceso_traslado_entregado_$id'),
                entregado: aMapa(p['entregado']),
                chofer: txt(p, 'chofer'),
                oficina: false,
                badgeDerecha: '🔁 Transferencia',
              )
            else if (p['entregado'] case final Map<String, dynamic> ent when txt(ent, 'cuando').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('✅ Entregado ${txt(ent, 'cuando')}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF15803D)))),
              ),
            if (lugar.isNotEmpty) Text('📍 $lugar', style: TextStyle(fontSize: 12, color: pal.gris)),
            if (chips.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: chips)),
            if (rechazo.isNotEmpty)
              Recuadro(
                tono: Recuadro.rojo,
                margen: const EdgeInsets.only(top: 8),
                titulo: '${esAlmacen ? '⚠ Devuelta por almacén' : '✕ Rechazada'}${txt(rechazo, 'quien').isEmpty ? '' : ' · ${txt(rechazo, 'quien')}'}${txt(rechazo, 'cuando').isEmpty ? '' : ' · ${txt(rechazo, 'cuando')}'}',
                texto: txt(rechazo, 'motivo'),
              ),
            if (devuelto.isNotEmpty)
              Recuadro(
                tono: Recuadro.ambar,
                margen: const EdgeInsets.only(top: 8),
                titulo: '↩ Devuelto por logística${txt(devuelto, 'quien').isEmpty ? '' : ' · ${txt(devuelto, 'quien')}'}${txt(devuelto, 'cuando').isEmpty ? '' : ' · ${txt(devuelto, 'cuando')}'}',
                texto: txt(devuelto, 'notas'),
                pie: txt(devuelto, 'diferencias').isEmpty ? '' : 'No cuadra: ${txt(devuelto, 'diferencias')}',
              ),
            if (noEntregado.isNotEmpty)
              Recuadro(
                tono: Recuadro.ambar,
                margen: const EdgeInsets.only(top: 8),
                titulo: '⚠ Devuelto por el chofer${txt(noEntregado, 'quien').isEmpty ? '' : ' · ${txt(noEntregado, 'quien')}'}${txt(noEntregado, 'cuando').isEmpty ? '' : ' · ${txt(noEntregado, 'cuando')}'}',
                texto: txt(noEntregado, 'notas'),
              ),
            SoportesDelPedido(
              soportes: aListaDeMapas(p['soportes']),
              fotos: aMapa(p['fotos']),
              fotosMini: aMapa(p['fotos_mini']),
              entregado: esEntregado,
              esTraslado: true,
              compacto: true,
              margen: const EdgeInsets.only(top: 8),
            ),
            if (quien != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Lo hace $quien.', style: TextStyle(fontSize: 12, color: pal.gris, fontStyle: FontStyle.italic)),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  // La ruta, como la de un pedido: mientras está abierta, quien arma rutas la cierra o le saca la transferencia.
                  if (ruta != null && aBool(ruta['tocar'])) ...[
                    FilledButton(key: ValueKey('cerrar-ruta-$id'), onPressed: () => alAccion('cerrar_ruta'), style: estiloBoton, child: const Text('✓ Cerrar y enviar')),
                    OutlinedButton(key: ValueKey('sacar-ruta-$id'), onPressed: () => alAccion('sacar_ruta'), child: const Text('Sacar de la ruta')),
                  ],
                  if (ruta != null && !aBool(ruta['tocar']) && aBool(ruta['devolver_verif']))
                    OutlinedButton(
                      key: ValueKey('devolver-verif-$id'),
                      onPressed: () => alAccion('devolver_verif'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: pal.claro(const Color(0xFFFFFBEB)),
                        foregroundColor: pal.oscuro(const Color(0xFFB45309)),
                        side: BorderSide(color: pal.claro(const Color(0xFFFDE68A))),
                      ),
                      child: const Text('↩ Devolver a verificación'),
                    ),
                  if (principal != null)
                    FilledButton(
                      key: ValueKey('proceso_traslado_accion_$id'),
                      onPressed: () => alAccion(principal),
                      style: estiloBoton,
                      child: Text(principal == 'apartar_traslado' && devuelto.isNotEmpty
                          ? '📦 Volver a preparar'
                          : (principal == 'reenviar_traslado' && esAlmacen
                              ? '⚠️ Ver problema y reenviar'
                              : (_textoAccion[principal] ?? principal))),
                    )
                  else if (esEntregado)
                    FilledButton(
                      key: ValueKey('ver-entrega-traslado-$id'),
                      onPressed: () => alAccion('ver_entrega'),
                      style: estiloBoton,
                      child: const Text('📦 Ver entrega y fotos'),
                    ),
                  if (principal == 'armar_ruta' && hayRutasAbiertas)
                    OutlinedButton(key: ValueKey('sumar-ruta-$id'), onPressed: () => alAccion('sumar_ruta'), child: const Text('➕ Asignar a ruta existente')),
                  if (acciones.contains('devolver_traslado') && principal != 'devolver_traslado')
                    OutlinedButton(
                      key: ValueKey('devolver-traslado-$id'),
                      onPressed: () => alAccion('devolver_traslado'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: pal.claro(const Color(0xFFFFFBEB)),
                        foregroundColor: pal.oscuro(const Color(0xFFB45309)),
                        side: BorderSide(color: pal.claro(const Color(0xFFFDE68A))),
                      ),
                      child: const Text('↩ Devolver a predespacho'),
                    ),
                  OutlinedButton(key: ValueKey('proceso_traslado_ver_$id'), onPressed: () => alAccion('ver'), child: const Text('Detalle')),
                  if (txt(p, 'factura_url').isNotEmpty)
                    OutlinedButton(key: ValueKey('proceso_traslado_factura_$id'), onPressed: () => alAccion('factura'), child: const Text('🧾 Factura')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta de una cotización en el peldaño «Cotizaciones» (`tarjetaCotizacion` de `proceso.blade.php`).
class _CotizacionDelProceso extends StatelessWidget {
  const _CotizacionDelProceso({
    required this.p,
    required this.alVer,
    required this.alPasar,
    required this.alVerPedido,
  });

  final Map<String, dynamic> p;
  final VoidCallback alVer;
  final VoidCallback alPasar;
  final ValueChanged<int> alVerPedido;

  @override
  Widget build(BuildContext context) {
    final id = aInt(p['id']);
    final vigente = aBool(p['vigente']);
    final pedidoConv = aMapa(p['pedido_convertido']);
    final lineas = aInt(p['lineas_count']);
    final tienda = txt(p, 'tienda');
    final cotUrl = urlDelSitio(txt(p, 'cotizacion_url'));
    final sub = [
      txt(p, 'vendedor'),
      txt(p, 'hace'),
      if (lineas > 0) '$lineas producto${lineas == 1 ? '' : 's'}',
    ].where((x) => x.isNotEmpty).join(' · ');
    final estiloBoton = FilledButton.styleFrom(
      minimumSize: const Size(0, 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    );
    return Container(
      key: ValueKey('proceso_cotizacion_$id'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: !vigente
              ? (pal.nocturno ? const Color(0xFF166534) : const Color(0xFFBBF7D0))
              : pal.claro(const Color(0xFFE7E9EC)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(txt(p, 'folio'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta))),
              Text(usd(p['total']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
          Padding(padding: const EdgeInsets.only(top: 2), child: Text(txt(p, 'cliente'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta2))),
          if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, style: TextStyle(fontSize: 12, color: pal.gris))),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (vigente)
                  const Pastilla('📄 Cotización vigente', fondo: Color(0xFFE0F2FE), letra: Color(0xFF0369A1))
                else
                  Pastilla(
                    '✅ ${pedidoConv.isNotEmpty ? 'Pasó a pedido ${txt(pedidoConv, 'folio')}' : 'Convertida'}',
                    fondo: const Color(0xFFDCFCE7),
                    letra: const Color(0xFF15803D),
                  ),
                if (tienda.isNotEmpty)
                  Pastilla('🏬 $tienda', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                FilledButton(
                  key: ValueKey('proceso_cot_ver_$id'),
                  onPressed: alVer,
                  style: estiloBoton,
                  child: const Text('📄 Ver cotización'),
                ),
                if (cotUrl.isNotEmpty)
                  OutlinedButton(
                    key: ValueKey('proceso_cot_imprimir_$id'),
                    onPressed: () => abrirEnlace(context, cotUrl),
                    child: const Text('🖨️ Imprimir'),
                  ),
                if (aBool(p['puede_pasar']))
                  OutlinedButton(
                    key: ValueKey('proceso_cot_pasar_$id'),
                    onPressed: alPasar,
                    child: const Text('📝 Pasar a pedido'),
                  ),
                if (aInt(pedidoConv['id']) > 0)
                  OutlinedButton(
                    key: ValueKey('proceso_cot_pedido_$id'),
                    onPressed: () => alVerPedido(aInt(pedidoConv['id'])),
                    child: Text('Ver pedido ${txt(pedidoConv, 'folio')}'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BannerColaPredespacho extends StatefulWidget {
  const _BannerColaPredespacho({
    required this.api,
    required this.uid,
    required this.local,
    required this.alSincronizar,
  });

  final Api api;
  final int uid;
  final AlmacenLocal? local;
  final VoidCallback alSincronizar;

  @override
  State<_BannerColaPredespacho> createState() => _BannerColaPredespachoState();
}

class _BannerColaPredespachoState extends State<_BannerColaPredespacho> {
  bool _subiendo = false;

  Future<void> _subir() async {
    if (_subiendo || widget.uid <= 0) return;
    setState(() => _subiendo = true);
    try {
      final n = await ColaPredespachoOffline.instancia.sincronizar(
        widget.api,
        widget.uid,
        local: widget.local,
      );
      if (!mounted) return;
      if (n > 0) {
        avisoCorto(context, '✓ Se sincronizaron $n predespacho(s).');
        widget.alSincronizar();
      } else {
        final rem = ColaPredespachoOffline.instancia.pendientesDe(widget.uid);
        final err = rem.map((x) => x.ultimoError).whereType<String>().firstOrNull;
        avisoCorto(
          context,
          err != null && err.isNotEmpty ? err : 'Aún sin conexión para subir los predespachos.',
          mal: true,
        );
      }
    } finally {
      if (mounted) setState(() => _subiendo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.uid <= 0) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: ColaPredespachoOffline.instancia.cambios,
      builder: (context, _, __) {
        final cola = ColaPredespachoOffline.instancia.pendientesDe(widget.uid);
        if (cola.isEmpty) return const SizedBox.shrink();
        final confirmados = cola.where((x) => x.confirmar).length;
        final borradores = cola.length - confirmados;
        final resumen = [
          if (confirmados > 0) '$confirmados listo${confirmados == 1 ? '' : 's'} para enviar',
          if (borradores > 0) '$borradores avance${borradores == 1 ? '' : 's'} guardado${borradores == 1 ? '' : 's'}',
        ].join(' · ');
        return Container(
          key: const ValueKey('banner_cola_predespacho_offline'),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: pal.nocturno ? const Color(0xFF064E3B) : const Color(0xFFECFDF5),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pal.nocturno ? const Color(0xFF059669) : const Color(0xFFA7F3D0)),
          ),
          child: Row(
            children: [
              const Text('📦', style: TextStyle(fontSize: 20)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Predespacho sin conexión ($resumen)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: pal.nocturno ? const Color(0xFFD1FAE5) : const Color(0xFF065F46),
                      ),
                    ),
                    Text(
                      'Se subirán automáticamente con sus fotos al volver la señal.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: pal.nocturno ? const Color(0xFFA7F3D0) : const Color(0xFF047857),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: _subiendo ? null : _subir,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                child: Text(_subiendo ? 'Subiendo…' : 'Subir ahora', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );
      },
    );
  }
}
