import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../estado/app_estado.dart';
import '../modelos/observaciones.dart' show SeccionObs, TipoObs;
import '../modelos/tareas.dart' show PersonaTarea;
import '../modelos/util.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';
import '../ui/apariencia.dart';

/// La cámara o la galería del teléfono: las rutas de las fotos (hasta [libres]), o ninguna. Las pruebas ponen las suyas.
typedef TomarFotosObservacion = Future<List<String>> Function(ImageSource fuente, int libres);

/// La clave del borrador de una observación (29 oct 2026): uno por persona y por chat desde el que se abre.
String claveBorradorObservacion(int miId, int conv) => 'u${miId}_borrador_observacion_c$conv';

/// Lo que devuelve: el texto para el aviso al guardarla, o null si se cerró sin guardar. Su borrador va en el almacén
/// del teléfono y con el usuario de la sesión, si no se dan otros.
Future<String?> abrirObservacionNueva(
  BuildContext context, {
  required Api api,
  required int conv,
  AlmacenLocal? local,
  int? miId,
  TomarFotosObservacion? tomarFotos,
  bool desdeChat = true,
  bool directa = false,
  bool mostrarTitulo = false,
  List<PersonaTarea> desarrolladores = const [],
  List<SeccionObs> secciones = const [],
  int? seccionInicial,
  String claseInicial = 'solicitud',
}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(
    builder: (_) => ObservacionNuevaPantalla(
      api: api,
      conv: conv,
      local: local ?? app?.local,
      miId: miId ?? app?.arranque?.usuarioId ?? 0,
      tomarFotos: tomarFotos,
      desdeChat: desdeChat,
      directa: directa,
      mostrarTitulo: mostrarTitulo,
      desarrolladores: desarrolladores,
      secciones: secciones,
      seccionInicial: seccionInicial,
      claseInicial: claseInicial,
    ),
  ));
}

/// «Observación / Sugerencia» (fase 6 + flujo Jira + Secciones 2 dic 2026):
/// soporta sugerencias tradicionales, sugerencias generales sin tipos configurados (`puede_sugerir_general`),
/// secciones con flujo directo o con aprobación, tareas directas (`directa: true`) y observaciones ligeras.
class ObservacionNuevaPantalla extends StatefulWidget {
  const ObservacionNuevaPantalla({
    super.key,
    required this.api,
    required this.conv,
    this.local,
    this.miId = 0,
    this.tomarFotos,
    this.desdeChat = true,
    this.directa = false,
    this.mostrarTitulo = false,
    this.desarrolladores = const [],
    this.secciones = const [],
    this.seccionInicial,
    this.claseInicial = 'solicitud',
  });

  final Api api;
  final int conv;

  /// Escrita desde la herramienta del chat: su ficha queda en ese chat. Desde Mi panel, no.
  final bool desdeChat;

  /// Modo tarea directa (entra directo a «Hacer» sin aprobación previa).
  final bool directa;

  /// Muestra el campo opcional de título breve (flujo Jira).
  final bool mostrarTitulo;

  /// Responsables disponibles para asignar (respaldo si no vienen por sección).
  final List<PersonaTarea> desarrolladores;

  /// Secciones activas donde se puede crear la observación.
  final List<SeccionObs> secciones;
  final int? seccionInicial;
  final String claseInicial;

  /// Dónde va el borrador y de quién es: sin los dos, sin borrador, como antes.
  final AlmacenLocal? local;
  final int miId;

  /// La cámara o la galería; null = las del teléfono.
  final TomarFotosObservacion? tomarFotos;

  @override
  State<ObservacionNuevaPantalla> createState() => _ObservacionNuevaPantallaState();
}

class _ObservacionNuevaPantallaState extends State<ObservacionNuevaPantalla> {
  Map<String, dynamic>? _datos;
  String? _errorCarga;
  String? _error;
  bool _enviando = false;
  final String _claveEnvio = 'app-${DateTime.now().microsecondsSinceEpoch}';
  int? _seccionId;
  int? _tipo;
  int? _categoria;
  int? _asignadoA;
  late String _clase = widget.claseInicial == 'observacion' ? 'observacion' : 'solicitud';
  String _destinoTipo = 'usuario';
  int? _destinatarioUserId;
  String _prioridad = 'media';
  List<SeccionObs> _seccionesServidor = const [];

  List<SeccionObs> get _secciones => widget.secciones.isNotEmpty ? widget.secciones : _seccionesServidor;

  SeccionObs? get _seccionActual {
    final secs = _secciones;
    if (secs.isEmpty) return null;
    for (final s in secs) {
      if (s.id == _seccionId) return s;
    }
    return secs.first;
  }

  List<PersonaTarea> get _usuariosDestino =>
      aListaDeMapas(_datos?['usuarios_destino']).map(PersonaTarea.fromJson).where((p) => p.id > 0).toList();

  bool get _esModoObs => _usaFlujoDepartamento && _clase == 'observacion';

  bool get _usaDirecta {
    if (_esModoObs || widget.desdeChat) return false;
    final s = _seccionActual;
    if (s != null) return s.puedeCrearDirecta && (s.requiereAprobacion || s.puedeAsignarAlCrear);
    return widget.directa;
  }

  bool get _entraDirecto {
    if (_esModoObs) return false;
    final s = _seccionActual;
    if (s != null) return !s.requiereAprobacion || s.puedeCrearDirecta;
    return widget.directa;
  }

  bool get _puedeAsignar {
    if (_esModoObs || widget.desdeChat) return false;
    final s = _seccionActual;
    if (s != null) return _entraDirecto && s.puedeAsignarAlCrear;
    return widget.directa;
  }

  List<PersonaTarea> get _responsablesActuales {
    final s = _seccionActual;
    if (s != null) return s.responsables;
    return widget.desarrolladores;
  }
  final _desc = TextEditingController();
  final _fotos = <File>[];
  final _picker = ImagePicker();

  // ── El borrador (solo para sugerencias/observaciones normales, no tareas directas) ──
  late final Borrador? _borrador = !widget.directa && widget.local != null && widget.miId > 0
      ? Borrador(widget.local, clave: claveBorradorObservacion(widget.miId, widget.conv))
      : null;

  /// Las opciones del servidor guardadas en el borrador que se siguió: sin red, se abre con ellas.
  Map<String, dynamic>? _datosGuardados;

  /// El primer tipo, el que sale elegido solo: otro elegido ya es algo que guardar.
  int? _tipoPorDefecto;
  bool _vivo = false;
  bool _escrito = false;
  bool _enviada = false;
  bool _preguntando = false;
  Future<void>? _descartando;

  @override
  void initState() {
    super.initState();
    if (widget.secciones.isNotEmpty) {
      final init = widget.seccionInicial;
      _seccionId = (init != null && widget.secciones.any((s) => s.id == init)) ? init : widget.secciones.first.id;
    }
    _abrir();
  }

  @override
  void dispose() {
    // Sin enviar, lo pendiente se guarda ya, sin esperar el medio segundo.
    final b = _borrador;
    if (b != null) {
      if (_debeGuardar()) unawaited(b.guardar(_datosDelBorrador()));
      b.cerrar();
    }
    _desc.dispose();
    super.dispose();
  }

  /// Con una observación a medias en este chat, primero la pregunta de siempre; luego se cargan las opciones. Sin
  /// borrador, se cargan ya, como antes.
  Future<void> _abrir() async {
    final b = _borrador == null ? null : await _leerBorrador();
    if (!mounted) return;
    if (b != null) {
      setState(() => _preguntando = true);
      final seguir = await preguntarSiSeguirBorrador(context, titulo: 'una observación');
      if (!mounted) return;
      setState(() {
        _preguntando = false;
        if (seguir) _restaurar(b);
      });
      if (!seguir) _descartando = _borrador!.descartar();
    }
    _vivo = true;
    await _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _errorCarga = null);
    try {
      final d = exigirExito(await widget.api.get('/observaciones/escribir'));
      if (!mounted) return;
      setState(() => _ponerDatos(d));
    } on ApiError catch (e) {
      if (!mounted) return;
      // Sin red y siguiendo un borrador: con las opciones que se guardaron. Al enviar, el servidor lo mira todo.
      final guardados = _datosGuardados;
      if (e.sinRed && guardados != null) {
        setState(() => _ponerDatos(guardados));
        return;
      }
      setState(() => _errorCarga = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  /// Las opciones (del servidor o del borrador). Lo elegido que en ellas ya no esté se suelta; sin nada elegido, el
  /// primer tipo, como siempre.
  void _ponerDatos(Map<String, dynamic> d) {
    _datos = d;
    final secsSrv = [for (final s in aListaDeMapas(d['secciones_crear'])) SeccionObs.fromJson(s)];
    if (secsSrv.isNotEmpty) _seccionesServidor = secsSrv;
    final secs = _secciones;
    if (secs.isNotEmpty && (_seccionId == null || !secs.any((s) => s.id == _seccionId))) {
      final init = widget.seccionInicial;
      _seccionId = (init != null && secs.any((s) => s.id == init)) ? init : secs.first.id;
    }
    final tipos = aListaDeMapas(d['tipos']);
    _tipoPorDefecto = tipos.isEmpty ? null : aInt(tipos.first['id']);
    if (!tipos.any((t) => aInt(t['id']) == _tipo)) {
      _tipo = _tipoPorDefecto;
      _categoria = null;
    }
    if (_usaFlujoDepartamento) {
      if (_categoria != null && !_tiposDeSeccion.any((c) => c.id == _categoria)) {
        _categoria = null;
      }
    } else if (_categoria != null && !_categoriasDisponibles.any((c) => aInt(c['id']) == _categoria)) {
      _categoria = null;
    }
    if (_fotos.length > _maxFotos) _fotos.removeRange(_maxFotos, _fotos.length);
  }

  List<Map<String, dynamic>> get _tipos => aListaDeMapas(_datos?['tipos']);
  Map<String, dynamic> get _tipoActual => _tipos.where((t) => aInt(t['id']) == _tipo).firstOrNull ?? const {};

  bool get _usaFlujoDepartamento {
    if (aBool(_datos?['tipo_obligatorio'])) return true;
    final sec = _seccionActual;
    if (sec != null && sec.tipos.isNotEmpty) return true;
    return false;
  }

  List<TipoObs> get _tiposDeSeccion {
    final sec = _seccionActual;
    if (sec != null && sec.tipos.isNotEmpty) return sec.tipos;
    if (sec != null) {
      final cats = aListaDeMapas(_datos?['categorias']);
      return [
        for (final c in cats)
          if (aInt(c['seccion_id']) == sec.id) TipoObs.fromJson(c),
      ].where((t) => t.id > 0).toList();
    }
    return const [];
  }

  List<Map<String, dynamic>> get _categoriasDisponibles {
    final delTipo = aListaDeMapas(_tipoActual['categorias']);
    return delTipo.isNotEmpty ? delTipo : aListaDeMapas(_datos?['categorias']);
  }

  int get _maxFotos => aInt(_datos?['max_fotos']) > 0 ? aInt(_datos?['max_fotos']) : 4;
  bool get _puedeSugerirGeneral => widget.directa || aBool(_datos?['puede_sugerir_general']) || widget.secciones.isNotEmpty;
  bool get _tieneFormulario => _tipos.isNotEmpty || _puedeSugerirGeneral;

  // ── El borrador ──

  /// El guardado, si hay uno que valga la pena (uno vacío o caducado se borra sin preguntar).
  Future<Map<String, dynamic>?> _leerBorrador() async {
    final b = _borrador!;
    final d = await b.leer();
    if (d == null) return null;
    if (d['vale'] != true) {
      _descartando = b.descartar();
      return null;
    }
    return d;
  }

  /// «Seguir»: lo elegido, lo escrito y las fotos que sigan en el teléfono. Lo elegido se vuelve a mirar contra las
  /// opciones al cargarlas.
  void _restaurar(Map<String, dynamic> b) {
    final d = aMapa(b['datos']);
    _datosGuardados = d.isEmpty ? null : d;
    if (b['seccion_id'] is num) _seccionId = aInt(b['seccion_id']);
    _tipo = b['tipo'] is num ? aInt(b['tipo']) : null;
    _categoria = b['categoria'] is num ? aInt(b['categoria']) : null;
    if (aTexto(b['prioridad']).isNotEmpty) _prioridad = aTexto(b['prioridad']);
    _desc.text = aTexto(b['descripcion']);
    final rutas = b['fotos'] is List ? (b['fotos'] as List).map(aTexto) : const <String>[];
    _fotos
      ..clear()
      ..addAll(Borrador.queExisten(rutas).map(File.new));
    _escrito = true;
  }

  /// Algo tocado que no se debe perder (el tipo que sale solo y la prioridad media no cuentan).
  bool get _valeLaPena =>
      _desc.text.trim().isNotEmpty ||
      _fotos.isNotEmpty ||
      _categoria != null ||
      _prioridad != 'media' ||
      (_tipo != null && _tipo != _tipoPorDefecto);

  bool _debeGuardar() {
    if (!_vivo || _datos == null || _enviada) return false;
    if (_valeLaPena) _escrito = true;
    // Uno ya escrito se sigue guardando aunque se vacíe: si no, al volver saldría lo que se borró.
    return _escrito;
  }

  Map<String, dynamic> _datosDelBorrador() => {
        'vale': _valeLaPena,
        'datos': _datos,
        'seccion_id': _seccionId,
        'tipo': _tipo,
        'categoria': _categoria,
        'prioridad': _prioridad,
        'descripcion': _desc.text,
        'fotos': [for (final f in _fotos) f.path],
      };

  /// Guarda el borrador dentro de medio segundo (los cambios seguidos se juntan).
  void _guardarPronto() {
    final b = _borrador;
    if (b != null && _debeGuardar()) b.guardarPronto(_datosDelBorrador);
  }

  /// Un cambio del formulario: se repinta y se guarda.
  void _cambiar(VoidCallback cambio) {
    setState(cambio);
    _guardarPronto();
  }

  /// La foto copiada a la carpeta del borrador: la cámara la deja en la caché, que Android vacía. Si no se puede, la
  /// original, como antes.
  Future<String> _copiar(String ruta) async {
    final b = _borrador;
    if (b == null) return ruta;
    try {
      // Un «Empezar otro» que todavía borra la carpeta se llevaría la copia nueva.
      final d = _descartando;
      if (d != null) await d;
      return await b.copiar(ruta);
    } catch (_) {
      return ruta;
    }
  }

  Future<void> _agregarFoto(ImageSource fuente) async {
    if (_fotos.length >= _maxFotos) {
      avisoCorto(context, 'Como máximo $_maxFotos fotos.');
      return;
    }
    // Con la cámara abierta Android a veces cierra la app: lo que había queda guardado antes.
    final b = _borrador;
    if (b != null && _debeGuardar()) unawaited(b.guardar(_datosDelBorrador()));
    try {
      final libres = _maxFotos - _fotos.length;
      final tomar = widget.tomarFotos;
      final List<String> rutas;
      if (tomar != null) {
        rutas = await tomar(fuente, libres);
      } else if (fuente == ImageSource.gallery) {
        final xs = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 65, limit: libres > 1 ? libres : null);
        rutas = [for (final x in xs) x.path];
      } else {
        final x = await pedirFoto(context, fuente, lado: 1600, calidad: 65);
        rutas = [if (x != null) x.path];
      }
      if (rutas.isEmpty || !mounted) return;
      final copias = <String>[];
      for (final r in rutas.take(libres)) {
        copias.add(await _copiar(r));
      }
      if (!mounted) return;
      _cambiar(() => _fotos.addAll(copias.map(File.new)));
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.', mal: true);
    }
  }

  Future<void> _enviar() async {
    FocusScope.of(context).unfocus();
    final desc = _desc.text.trim();
    final usaDepto = _usaFlujoDepartamento;
    final esObs = _esModoObs;
    final esGeneral = !widget.directa && (usaDepto || (_tipos.isEmpty && _puedeSugerirGeneral));
    String? error;
    if (esObs) {
      if (_destinoTipo == 'usuario' && (_destinatarioUserId == null || _destinatarioUserId! <= 0)) {
        error = 'Selecciona el colaborador al que va dirigida la observación.';
      } else if (_destinoTipo == 'departamento' && _seccionActual == null) {
        error = 'Selecciona el departamento destinatario.';
      } else if (desc.isEmpty) {
        error = 'Escribe la observación antes de enviarla.';
      }
    } else if (usaDepto) {
      if (_categoria == null) {
        error = 'Selecciona el tipo de observación: es obligatorio.';
      } else if (desc.isEmpty) {
        error = 'Escribe la observación antes de enviarla.';
      }
    } else {
      if (!widget.directa && !esGeneral && _tipo == null) {
        error = 'Elige de qué tipo es.';
      } else if (desc.isEmpty) {
        error = 'Escribe la observación antes de enviarla.';
      }
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final sec = _seccionActual;
      final usaDirecta = _usaDirecta;
      final String ruta;
      final Map<String, String> campos;
      if (esObs) {
        ruta = '/mi-panel/observaciones/observacion';
        campos = <String, String>{
          'clase': 'observacion',
          'destino_tipo': _destinoTipo,
          if (_destinoTipo == 'usuario' && _destinatarioUserId != null) 'destinatario_user_id': '$_destinatarioUserId',
          if (_destinoTipo == 'departamento' && sec != null) 'seccion_id': '${sec.id}',
          if (_destinoTipo == 'departamento' && _categoria != null) 'categoria_id': '$_categoria',
          'prioridad': _prioridad,
          'descripcion': desc,
          'clave_envio': _claveEnvio,
          if (widget.desdeChat) 'desde_chat': '1',
          if (widget.desdeChat) 'conversacion_id': '${widget.conv}',
        };
      } else {
        ruta = usaDirecta
            ? '/mi-panel/observaciones/directa'
            : (esGeneral ? '/mi-panel/observaciones/sugerencia' : '/observaciones/crear');
        campos = <String, String>{
          if (usaDepto) 'clase': 'solicitud',
          if (sec != null) 'seccion_id': '${sec.id}',
          if (!usaDepto && _tipo != null) 'tipo_id': '$_tipo',
          'categoria_id': _categoria?.toString() ?? '',
          'prioridad': _prioridad,
          'descripcion': desc,
          'clave_envio': _claveEnvio,
          if (_puedeAsignar && _asignadoA != null && _asignadoA! > 0) 'asignado_a': '$_asignadoA',
          if (!usaDirecta && widget.desdeChat) 'desde_chat': '1',
          if (!usaDirecta && widget.desdeChat) 'conversacion_id': '${widget.conv}',
        };
      }
      final r = exigirExito(await widget.api.enviarConFotos(
        ruta,
        campos: campos,
        fotos: _fotos,
        nombres: [for (var i = 0; i < _fotos.length; i++) 'observacion-${i + 1}.jpg'],
      ));
      // Enviada: fuera el borrador y las copias de sus fotos (ya subieron). Si falla, se queda.
      _enviada = true;
      final b = _borrador;
      if (b != null) {
        b.cerrar();
        unawaited(b.descartar());
      }
      if (!mounted) return;
      final msgSrv = aTexto(r['msg']);
      if (esObs) {
        Navigator.of(context).pop(msgSrv.isNotEmpty ? msgSrv : 'Observación enviada al destinatario.');
        return;
      }
      if (widget.directa) {
        Navigator.of(context).pop(msgSrv.isNotEmpty ? msgSrv : 'Observación creada y enviada a Hacer.');
        return;
      }
      if (esGeneral) {
        Navigator.of(context).pop(msgSrv.isNotEmpty ? msgSrv : 'Observación enviada a aprobación de Dirección.');
        return;
      }
      final en = aTexto(r['ficha_en']);
      if (aBool(r['es_directa']) || _entraDirecto) {
        Navigator.of(context).pop('Observación creada directamente en Hacer.${en.isEmpty ? '' : ' Su ficha quedó en $en.'}');
        return;
      }
      Navigator.of(context).pop('Observación enviada. Ya les llegó a quienes corresponde.${en.isEmpty ? '' : ' Su ficha quedó en $en.'}');
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = e.sinRed ? 'Sin conexión: no se envió. Revisa tu internet y vuelve a intentarlo.' : e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _datos;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.tinta,
        title: const Text('Nueva observación', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      ),
      body: d == null
          ? (_preguntando ? const SizedBox.shrink() : CargandoFicha(error: _errorCarga, alReintentar: _errorCarga == null ? null : _cargar))
          : !_tieneFormulario
              ? Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.edit_off_rounded, size: 46, color: pal.gris2),
                        SizedBox(height: 10),
                        Text('No puedes escribir observaciones todavía',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: pal.tinta)),
                        SizedBox(height: 6),
                        Text('No estás en la lista de autores de ningún tipo activo. Pídele a quien administra Observaciones que te añada.',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.gris, height: 1.4)),
                      ],
                    ),
                  ),
                )
              : GestureDetector(onTap: () => FocusScope.of(context).unfocus(), child: _formulario()),
      bottomNavigationBar: d == null || !_tieneFormulario ? null : _pie(),
    );
  }

  Widget _formulario() {
    final usaDepto = _usaFlujoDepartamento;
    final esObs = _esModoObs;
    final usuariosDest = _usuariosDestino;
    final tiposSec = _tiposDeSeccion;
    final tipoSecActual = tiposSec.where((t) => t.id == _categoria).firstOrNull;
    final tipo = _tipoActual;
    final categorias = _categoriasDisponibles;
    final prioridades = aMapa(_datos?['prioridades']);
    final descTipo = usaDepto ? (tipoSecActual?.descripcion ?? '') : aTexto(tipo['descripcion']).trim();
    final sec = _seccionActual;
    final secs = _secciones;
    final entraDirecto = _entraDirecto;
    final puedeAsignar = _puedeAsignar;
    final responsables = _responsablesActuales;
    final tieneCajaMeta = usaDepto || secs.isNotEmpty || _tipos.isNotEmpty || categorias.isNotEmpty || (puedeAsignar && responsables.isNotEmpty);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        if (esObs)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: pal.claro(const Color(0xFFF0FDFA)), borderRadius: BorderRadius.circular(12)),
            child: Text(
              _destinoTipo == 'usuario'
                  ? 'Observación directa: llega directo a la bandeja de Observaciones del colaborador elegido, sin aprobación previa.'
                  : 'Observación de área: llega directo al departamento${sec != null ? ' ${sec.nombre}' : ''} para que la revisen y atiendan.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF115E59))),
            ),
          )
        else if (entraDirecto)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: pal.claro(const Color(0xFFCCFBF1)), borderRadius: BorderRadius.circular(12)),
            child: Text(
              sec != null && !sec.requiereAprobacion
                  ? 'Directo a Hacer: el departamento ${sec.nombre} no requiere aprobación previa.'
                  : 'Directo al tablero: por tus permisos, esta observación pasa de inmediato a Hacer sin aprobación previa.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF115E59))),
            ),
          )
        else if (!widget.desdeChat)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: pal.claro(const Color(0xFFEFF6FF)), borderRadius: BorderRadius.circular(12)),
            child: Text(
              'Con aprobación: esta observación se enviará a aprobación antes de entrar al tablero${sec != null ? ' de ${sec.nombre}' : ''}.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF1E40AF))),
            ),
          ),
        if (tieneCajaMeta)
          _Caja(
            children: [
              if (usaDepto) ...[
                const _Etiqueta('¿Qué vas a registrar? *'),
                _SegmentoObs(
                  izqKey: const ValueKey('obs_clase_observacion'),
                  derKey: const ValueKey('obs_clase_solicitud'),
                  izqTitulo: '📌 Observación',
                  izqSub: 'Directo a colaborador o área',
                  derTitulo: '📋 Solicitud / Tarea',
                  derSub: 'Tablero (Depto y Tipo)',
                  izqActivo: _clase == 'observacion',
                  alElegir: (izq) => _cambiar(() {
                    _clase = izq ? 'observacion' : 'solicitud';
                    _error = null;
                  }),
                ),
                const SizedBox(height: 14),
              ],
              if (esObs) ...[
                const _Etiqueta('¿A quién va dirigida? *'),
                _SegmentoObs(
                  izqKey: const ValueKey('obs_dest_usuario'),
                  derKey: const ValueKey('obs_dest_depto'),
                  izqTitulo: '👤 Colaborador',
                  izqSub: 'Persona específica',
                  derTitulo: '🗂 Departamento',
                  derSub: 'Bandeja del área',
                  izqActivo: _destinoTipo == 'usuario',
                  alElegir: (izq) => _cambiar(() {
                    _destinoTipo = izq ? 'usuario' : 'departamento';
                    _error = null;
                  }),
                ),
                const SizedBox(height: 14),
                if (_destinoTipo == 'usuario') ...[
                  const _Etiqueta('Colaborador destinatario *'),
                  if (usuariosDest.isNotEmpty)
                    _Lista<int?>(
                      llave: const ValueKey('obs_dest_user_sel'),
                      valor: usuariosDest.any((p) => p.id == _destinatarioUserId) ? _destinatarioUserId : null,
                      opciones: [for (final u in usuariosDest) (u.id, u.nombre)],
                      hintTexto: 'Selecciona un colaborador…',
                      alElegir: (v) => _cambiar(() => _destinatarioUserId = v),
                    )
                  else
                    Text('No hay colaboradores activos disponibles.', style: TextStyle(fontSize: 13, color: pal.gris)),
                ],
              ],
              if (!esObs || _destinoTipo == 'departamento') ...[
                if (secs.isNotEmpty) ...[
                  const _Etiqueta('Departamento / Área *'),
                  _Lista<int>(
                    llave: const ValueKey('obs_sec_sel'),
                    valor: sec?.id,
                    opciones: [
                      for (final s in secs) (s.id, '${s.nombre}${(!esObs && !s.requiereAprobacion) ? ' (directo)' : ''}'),
                    ],
                    alElegir: (v) => _cambiar(() {
                      _seccionId = v;
                      if (usaDepto && _categoria != null && !_tiposDeSeccion.any((t) => t.id == _categoria)) {
                        _categoria = null;
                      }
                      if (_asignadoA != null && !_responsablesActuales.any((p) => p.id == _asignadoA)) {
                        _asignadoA = null;
                      }
                    }),
                  ),
                  if (usaDepto || _tipos.isNotEmpty || categorias.isNotEmpty || (puedeAsignar && responsables.isNotEmpty))
                    const SizedBox(height: 14),
                ],
              ],
              if (usaDepto && (!esObs || _destinoTipo == 'departamento')) ...[
                _Etiqueta(esObs ? 'Tipo (opcional)' : 'Tipo *'),
                if (tiposSec.isNotEmpty || esObs) ...[
                  _Lista<int?>(
                    llave: const ValueKey('obs_cat_sel'),
                    valor: _categoria,
                    opciones: [
                      if (esObs) (null, 'Sin tipo específico (opcional)'),
                      for (final t in tiposSec) (t.id, t.nombre),
                    ],
                    hintTexto: esObs ? 'Sin tipo específico (opcional)' : 'Selecciona el tipo…',
                    alElegir: (v) => _cambiar(() => _categoria = v),
                  ),
                  if (descTipo.isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 6, left: 2), child: Text(descTipo, style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35))),
                ] else
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF3C7)), borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      'Este departamento aún no tiene tipos configurados.',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFFB45309))),
                    ),
                  ),
              ] else if (!usaDepto) ...[
                if (_tipos.isNotEmpty) ...[
                  _Etiqueta(widget.directa ? 'Tipo (opcional)' : '¿De qué tipo? *'),
                  if (widget.directa)
                    _Lista<int?>(
                      valor: _tipo,
                      opciones: [
                        (null, 'General'),
                        for (final t in _tipos) (aInt(t['id']), aTexto(t['nombre'])),
                      ],
                      alElegir: (v) => _cambiar(() {
                        _tipo = v;
                        _categoria = null;
                      }),
                    )
                  else
                    _Lista<int>(
                      valor: _tipo,
                      opciones: [for (final t in _tipos) (aInt(t['id']), aTexto(t['nombre']))],
                      alElegir: (v) => _cambiar(() {
                        _tipo = v;
                        _categoria = null;
                      }),
                    ),
                  if (descTipo.isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 6, left: 2), child: Text(descTipo, style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35))),
                ],
                if (categorias.isNotEmpty) ...[
                  if (_tipos.isNotEmpty) const SizedBox(height: 14),
                  const _Etiqueta('Tipo / Categoría'),
                  _Lista<int?>(
                    llave: const ValueKey('obs_cat_sel'),
                    valor: _categoria,
                    opciones: [(null, 'Sin tipo'), for (final c in categorias) (aInt(c['id']), aTexto(c['nombre']))],
                    alElegir: (v) => _cambiar(() => _categoria = v),
                  ),
                ],
              ],
              if (puedeAsignar && responsables.isNotEmpty) ...[
                if (usaDepto || _tipos.isNotEmpty || categorias.isNotEmpty) const SizedBox(height: 14),
                const _Etiqueta('Asignar responsable (opcional)'),
                _Lista<int?>(
                  valor: responsables.any((p) => p.id == _asignadoA) ? _asignadoA : null,
                  opciones: [(null, 'Sin asignar (libre en Hacer)'), for (final dev in responsables) (dev.id, dev.nombre)],
                  alElegir: (v) => _cambiar(() => _asignadoA = v),
                ),
              ],
            ],
          ),
        _Caja(
          children: [
            const _Etiqueta('Observación *'),
            TextField(
              key: const ValueKey('obs_desc'),
              controller: _desc,
              minLines: 4,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => _guardarPronto(),
              style: const TextStyle(fontSize: 15.5),
              decoration: InputDecoration(
                hintText: 'Escribe qué se va a realizar, qué ocurre y cuál es el resultado esperado…',
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: azulGhm, width: 1.6)),
              ),
            ),
          ],
        ),
        _Caja(
          children: [
            const _Etiqueta('Prioridad'),
            Row(
              children: [
                for (final e in (prioridades.isEmpty ? const {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'} : prioridades).entries) ...[
                  if (e.key != 'alta') const SizedBox(width: 8),
                  Expanded(child: _Prioridad(clave: e.key, texto: aTexto(e.value), activa: _prioridad == e.key, alTocar: () => _cambiar(() => _prioridad = e.key))),
                ],
              ],
            ),
          ],
        ),
        _Caja(
          children: [
            _Etiqueta('Fotos (hasta $_maxFotos)'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _fotos.length; i++)
                  Stack(
                    children: [
                      ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(_fotos[i], width: 78, height: 78, fit: BoxFit.cover)),
                      Positioned(
                        right: 3,
                        top: 3,
                        child: GestureDetector(
                          onTap: () => _cambiar(() => _fotos.removeAt(i)),
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(color: Color(0xB30F172A), shape: BoxShape.circle),
                            child: const Icon(Icons.close_rounded, size: 15, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                if (_fotos.length < _maxFotos) ...[
                  _Anadir(icono: Icons.photo_camera_rounded, texto: 'Cámara', alTocar: () => _agregarFoto(ImageSource.camera)),
                  _Anadir(icono: Icons.photo_library_rounded, texto: 'Galería', alTocar: () => _agregarFoto(ImageSource.gallery)),
                ],
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _pie() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: pal.claro(Color(0xFFFDEEED)), borderRadius: BorderRadius.circular(12)),
                child: Text(_error!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(Color(0xFFB42318)))),
              ),
            FilledButton(
              onPressed: _enviando ? null : _enviar,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 50),
                backgroundColor: _entraDirecto ? const Color(0xFF0F766E) : azulGhm,
              ),
              child: Text(
                _enviando
                    ? 'Enviando…'
                    : (!_usaFlujoDepartamento || _esModoObs
                        ? (_entraDirecto ? 'Crear observación → Hacer' : 'Enviar observación')
                        : (_entraDirecto ? 'Crear observación → Hacer' : 'Enviar solicitud')),
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentoObs extends StatelessWidget {
  const _SegmentoObs({
    required this.izqKey,
    required this.derKey,
    required this.izqTitulo,
    required this.izqSub,
    required this.derTitulo,
    required this.derSub,
    required this.izqActivo,
    required this.alElegir,
  });

  final Key izqKey;
  final Key derKey;
  final String izqTitulo;
  final String izqSub;
  final String derTitulo;
  final String derSub;
  final bool izqActivo;
  final ValueChanged<bool> alElegir;

  @override
  Widget build(BuildContext context) {
    Widget item(Key key, String titulo, String sub, bool activo, bool esIzq) => Expanded(
          child: GestureDetector(
            key: key,
            onTap: () => alElegir(esIzq),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: activo ? pal.tarjeta : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
                boxShadow: activo ? const [BoxShadow(color: Color(0x140F172A), blurRadius: 4, offset: Offset(0, 1))] : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: activo ? pal.tinta : pal.gris)),
                  const SizedBox(height: 1),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: pal.gris)),
                ],
              ),
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.borde),
      ),
      child: Row(
        children: [
          item(izqKey, izqTitulo, izqSub, izqActivo, true),
          const SizedBox(width: 4),
          item(derKey, derTitulo, derSub, !izqActivo, false),
        ],
      ),
    );
  }
}

class _Caja extends StatelessWidget {
  const _Caja({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 2),
      child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris, letterSpacing: 0.2)),
    );
  }
}

class _Lista<T> extends StatelessWidget {
  const _Lista({this.llave, required this.valor, required this.opciones, this.hintTexto, required this.alElegir});

  final Key? llave;
  final T? valor;
  final List<(T, String)> opciones;
  final String? hintTexto;
  final ValueChanged<T> alElegir;

  @override
  Widget build(BuildContext context) {
    final hay = opciones.any((o) => o.$1 == valor);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          key: llave,
          value: hay ? valor : null,
          isExpanded: true,
          dropdownColor: pal.tarjeta,
          // Sin elegir sale la opción vacía («Sin categoría», «Sin origen») si la hay.
          hint: Text(hintTexto ?? opciones.where((o) => o.$1 == null).firstOrNull?.$2 ?? 'Elige…'),
          items: [for (final o in opciones) DropdownMenuItem<T>(value: o.$1, child: Text(o.$2, maxLines: 1, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => alElegir(v as T),
        ),
      ),
    );
  }
}

class _Prioridad extends StatelessWidget {
  const _Prioridad({required this.clave, required this.texto, required this.activa, required this.alTocar});

  final String clave;
  final String texto;
  final bool activa;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = switch (clave) {
      'alta' => (const Color(0xFFFDEEED), const Color(0xFFB42318)),
      'baja' => (const Color(0xFFE7F6ED), const Color(0xFF13753C)),
      _ => (const Color(0xFFFFF4E2), const Color(0xFF93540A)),
    };
    return Material(
      color: activa ? fondo : pal.tarjeta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: activa ? letra : pal.borde, width: activa ? 2 : 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          child: Text(texto, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.oscuro(activa ? letra : pal.tinta2))),
        ),
      ),
    );
  }
}

class _Anadir extends StatelessWidget {
  const _Anadir({required this.icono, required this.texto, required this.alTocar});

  final IconData icono;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.superficie,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: pal.borde, width: 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: SizedBox(
          width: 78,
          height: 78,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [Icon(icono, color: pal.oscuro(azulGhm)), const SizedBox(height: 4), Text(texto, style: TextStyle(fontSize: 12, color: pal.oscuro(azulGhm)))],
          ),
        ),
      ),
    );
  }
}
