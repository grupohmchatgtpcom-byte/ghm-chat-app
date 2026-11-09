import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../modelos/util.dart';

// Registrar y editar un equipo desde «Checkin equipos» de Mi panel (app 0.9.18, 4 nov 2026), el formulario del chat web
// (`chat/checkin_equipo_form.blade.php`). Lee `mi-panel/checkin-equipos/equipos/formulario` y guarda con
// `CheckinTelefonosController::guardarEquipo`, con los MISMOS campos: son 6 fotos como mucho, así que cabe en un envío.
//
// Primero se elige el tipo: cada uno pide lo suyo y después ya no cambia. Lo llenado se queda en el teléfono con sus fotos.
//
// Las cámaras, Wi-Pods y GPS (9 nov 2026, `Equipo::DE_VEHICULO`) van en un vehículo de la flota, no en un colaborador:
// llevan `vehiculo_id` y `ubicacion`, y ni responsable, ni aplicaciones, ni color. Qué pide cada tipo lo dice el servidor
// (`es_pc`, `lleva_linea`, `rotulo_almacenamiento`); uno anterior no lo dice, y entonces es lo de antes: teléfono o PC.

/// Una foto del equipo: la guardada ([url]), la que se va a subir ([nueva]) o [quitar] la guardada.
class FotoDelEquipo {
  FotoDelEquipo({required this.campo, required this.rotulo, required this.pista, this.url = ''});

  factory FotoDelEquipo.fromJson(Map<String, dynamic> j) =>
      FotoDelEquipo(campo: aTexto(j['campo']), rotulo: aTexto(j['rotulo']), pista: aTexto(j['pista']), url: aTexto(j['url']));

  final String campo;
  final String rotulo;
  final String pista;
  final String url;
  File? nueva;
  bool quitar = false;

  bool get hayFoto => nueva != null || (url.isNotEmpty && !quitar);
}

/// Un periférico o un accesorio: si lo tiene, su detalle y cómo está.
class PiezaDelEquipo {
  PiezaDelEquipo({required this.clave, required this.titulo, required this.rotuloDetalle, required this.ejemplo, required this.tiene, required this.detalle, required this.estado, this.foto});

  final String clave;
  final String titulo;
  final String rotuloDetalle;
  final String ejemplo;
  bool tiene;
  String detalle;
  String estado;
  final FotoDelEquipo? foto;
}

class EquipoFormularioEstado extends ChangeNotifier {
  EquipoFormularioEstado(this.api, {this.id = 0, this.local, this.miId = 0});

  final Api api;

  /// El equipo que se edita; 0 = uno nuevo.
  final int id;
  final AlmacenLocal? local;
  final int miId;

  /// Los borradores duran lo que los de la web.
  static const vigencia = Duration(days: 3);

  static const _ruta = '/mi-panel/checkin-equipos/equipos';

  bool cargando = false;
  String? error;

  /// Los tipos para elegir, antes de saber cuál. [deVehiculo]: se instala en un vehículo.
  List<({String clave, String nombre, bool deVehiculo})> tipos = const [];
  String tipo = '';
  String nombreTipo = '';
  String rotuloSerial = 'Serial';
  String palabraApps = 'Aplicaciones';
  List<String> ejemplos = const ['', '', ''];
  List<({String clave, String texto})> estados = const [];
  List<({String clave, String texto})> estadosAccesorio = const [];
  final valores = <String, String>{};
  List<String> apps = [];
  List<PiezaDelEquipo> perifericos = const [];
  List<PiezaDelEquipo> accesorios = const [];
  List<FotoDelEquipo> fotos = const [];
  int responsable = 0;
  List<Map<String, dynamic>> responsables = const [];

  /// El equipo va en un vehículo: se elige [vehiculo] de [vehiculos] ({id, nombre, placa, detalle, responsable}).
  bool deVehiculo = false;
  int vehiculo = 0;
  List<Map<String, dynamic>> vehiculos = const [];

  bool? _esPc;
  bool? _llevaLinea;

  /// El rótulo del almacenamiento («Memoria», «Disco»…), o null si este tipo no lo pide. [_sabeAlmacenamiento] es false
  /// con un servidor anterior al 9 nov 2026, que no lo dice.
  String? _rotuloAlmacenamiento;
  bool _sabeAlmacenamiento = false;

  /// Se recuperó lo que se llevaba sin guardar.
  bool recuperado = false;

  /// Marcados en rojo al intentar guardar sin ellos.
  bool faltaMarca = false;
  bool faltaModelo = false;

  bool enviando = false;
  double avance = 0;

  Borrador? _borrador;
  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  bool get elegido => tipo.isNotEmpty;
  bool get esTelefono => tipo == 'telefono';

  /// Lleva procesador, memoria RAM y sistema operativo.
  bool get esPc => _esPc ?? !esTelefono;

  /// Lleva su línea (el teléfono, el Wi-Pod y el GPS).
  bool get llevaLinea => _llevaLinea ?? esTelefono;
  bool get pideAlmacenamiento => !_sabeAlmacenamiento || _rotuloAlmacenamiento != null;
  String get rotuloAlmacenamiento => _sabeAlmacenamiento ? (_rotuloAlmacenamiento ?? '') : (esTelefono ? 'Almacenamiento' : 'Disco');

  Map<String, dynamic>? get elVehiculo {
    for (final v in vehiculos) {
      if (aInt(v['id']) == vehiculo) return v;
    }
    return null;
  }
  bool get palabraFemenina => palabraApps.startsWith('Aplic');
  Map<String, dynamic>? get elResponsable {
    for (final p in responsables) {
      if (aInt(p['id']) == responsable) return p;
    }
    return null;
  }

  /// Todas las fotos, también las de los accesorios.
  List<FotoDelEquipo> get todasLasFotos => [
        ...fotos,
        for (final a in accesorios)
          if (a.foto case final f?) f,
      ];

  Future<void> abrir() async => _pedir(id > 0 ? {'id': '$id'} : const {});

  Future<void> elegirTipo(String clave) => _pedir({'tipo': clave});

  Future<void> _pedir(Map<String, String> query) async {
    cargando = true;
    error = null;
    _avisar();
    try {
      final d = await api.get('$_ruta/formulario', query: query);
      if (d['tipos'] is List) {
        tipos = [for (final t in aListaDeMapas(d['tipos'])) (clave: aTexto(t['clave']), nombre: aTexto(t['nombre']), deVehiculo: aBool(t['de_vehiculo']))];
      } else {
        leer(d);
        await _abrirBorrador();
      }
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  @visibleForTesting
  void leer(Map<String, dynamic> d) {
    tipo = aTexto(d['tipo']);
    nombreTipo = aTexto(d['nombre_tipo']);
    rotuloSerial = aTexto(d['rotulo_serial']).isEmpty ? 'Serial' : aTexto(d['rotulo_serial']);
    palabraApps = aTexto(d['palabra_apps']).isEmpty ? 'Aplicaciones' : aTexto(d['palabra_apps']);
    final e = d['ejemplos'] is List ? [for (final x in d['ejemplos'] as List) aTexto(x)] : const <String>[];
    ejemplos = [...e, '', '', ''].take(3).toList();
    estados = [for (final x in aListaDeMapas(d['estados'])) (clave: aTexto(x['clave']), texto: aTexto(x['texto']))];
    estadosAccesorio = [for (final x in aListaDeMapas(d['estados_accesorio'])) (clave: aTexto(x['clave']), texto: aTexto(x['texto']))];
    valores
      ..clear()
      ..addAll({for (final x in aMapa(d['valores']).entries) x.key: aTexto(x.value)});
    apps = d['apps'] is List ? [for (final x in d['apps'] as List) aTexto(x)] : <String>[];
    fotos = aListaDeMapas(d['fotos']).map(FotoDelEquipo.fromJson).toList();
    perifericos = [
      for (final p in aListaDeMapas(d['perifericos']))
        PiezaDelEquipo(clave: aTexto(p['clave']), titulo: aTexto(p['nombre']), rotuloDetalle: 'Detalle', ejemplo: aTexto(p['ejemplo']), tiene: aBool(p['tiene']), detalle: aTexto(p['detalle']), estado: aTexto(p['estado'])),
    ];
    accesorios = [
      for (final a in aListaDeMapas(d['accesorios']))
        PiezaDelEquipo(
          clave: aTexto(a['clave']),
          titulo: aTexto(a['titulo']),
          rotuloDetalle: aTexto(a['rotulo_detalle']),
          ejemplo: aTexto(a['ejemplo']),
          tiene: aBool(a['tiene']),
          detalle: aTexto(a['detalle']),
          estado: aTexto(a['estado']),
          foto: a['foto'] is Map ? FotoDelEquipo.fromJson(aMapa(a['foto'])) : null,
        ),
    ];
    responsable = aInt(d['responsable']);
    responsables = aListaDeMapas(d['responsables']);
    deVehiculo = aBool(d['de_vehiculo']);
    vehiculo = aInt(d['vehiculo']);
    vehiculos = aListaDeMapas(d['vehiculos']);
    _esPc = d.containsKey('es_pc') ? aBool(d['es_pc']) : null;
    _llevaLinea = d.containsKey('lleva_linea') ? aBool(d['lleva_linea']) : null;
    _sabeAlmacenamiento = d.containsKey('rotulo_almacenamiento');
    final rotulo = aTexto(d['rotulo_almacenamiento']);
    _rotuloAlmacenamiento = rotulo.isEmpty ? null : rotulo;
  }

  // ── Lo que se llena ────────────────────────────────────────

  void escribir(String campo, String t) {
    valores[campo] = t;
    if (campo == 'marca' && t.trim().isNotEmpty) faltaMarca = false;
    if (campo == 'modelo' && t.trim().isNotEmpty) faltaModelo = false;
    _cambio();
  }

  void cambiar(VoidCallback cambio) {
    cambio();
    _cambio();
  }

  /// Sin repetir: la auditoría preguntaría dos veces por lo mismo.
  void agregarApp(String nombre) {
    final n = nombre.trim();
    if (n.isEmpty || apps.any((a) => a.toLowerCase() == n.toLowerCase())) return;
    apps = [...apps, n];
    _cambio();
  }

  void quitarApp(String nombre) {
    apps = [...apps]..remove(nombre);
    _cambio();
  }

  Future<void> ponerFoto(FotoDelEquipo f, File archivo) async {
    final b = _borrador;
    var copia = archivo;
    if (b != null) {
      try {
        copia = File(await b.copiar(archivo.path));
      } catch (_) {}
    }
    f
      ..nueva = copia
      ..quitar = false;
    _cambio();
  }

  void quitarFoto(FotoDelEquipo f) {
    f
      ..nueva = null
      ..quitar = f.url.isNotEmpty;
    _cambio();
  }

  void _cambio() {
    _borrador?.guardarPronto(_datos);
    _avisar();
  }

  // ── El borrador ────────────────────────────────────────────

  Map<String, dynamic> _pieza(PiezaDelEquipo p) => {'clave': p.clave, 'tiene': p.tiene, 'detalle': p.detalle, 'estado': p.estado};

  Map<String, dynamic> _datos() => {
        'valores': valores,
        'apps': apps,
        'responsable': responsable,
        'vehiculo': vehiculo,
        'perifericos': [for (final p in perifericos) _pieza(p)],
        'accesorios': [for (final a in accesorios) _pieza(a)],
        'fotos': {
          for (final f in todasLasFotos) f.campo: {'nueva': f.nueva?.path ?? '', 'quitar': f.quitar},
        },
      };

  Future<void> _abrirBorrador() async {
    final l = local;
    if (l == null || miId <= 0) return;
    final b = Borrador(l, clave: 'u${miId}_borrador_equipo_${id > 0 ? '$id' : tipo}', vigencia: vigencia);
    _borrador = b;
    final d = await b.leer();
    if (d == null) return;
    restaurar(d);
    recuperado = true;
  }

  @visibleForTesting
  void restaurar(Map<String, dynamic> d) {
    valores.addAll({for (final x in aMapa(d['valores']).entries) x.key: aTexto(x.value)});
    if (d['apps'] is List) apps = [for (final x in d['apps'] as List) aTexto(x)];
    responsable = aInt(d['responsable']);
    if (d.containsKey('vehiculo')) vehiculo = aInt(d['vehiculo']);
    void piezas(dynamic guardadas, List<PiezaDelEquipo> lista) {
      for (final g in aListaDeMapas(guardadas)) {
        for (final p in lista) {
          if (p.clave == aTexto(g['clave'])) {
            p
              ..tiene = aBool(g['tiene'])
              ..detalle = aTexto(g['detalle'])
              ..estado = aTexto(g['estado']);
          }
        }
      }
    }

    piezas(d['perifericos'], perifericos);
    piezas(d['accesorios'], accesorios);
    final guardadas = aMapa(d['fotos']);
    for (final f in todasLasFotos) {
      final g = aMapa(guardadas[f.campo]);
      final ruta = aTexto(g['nueva']);
      f
        ..nueva = Borrador.queExisten([ruta]).isNotEmpty ? File(ruta) : null
        ..quitar = aBool(g['quitar']);
    }
  }

  /// «Empezar de cero»: fuera lo guardado, y otra vez lo del servidor.
  Future<void> empezarDeCero() async {
    await _borrador?.descartar();
    recuperado = false;
    await _pedir(id > 0 ? {'id': '$id'} : {'tipo': tipo});
    recuperado = false;
    _avisar();
  }

  // ── Guardar ────────────────────────────────────────────────

  /// Los campos del formulario web, sin las fotos.
  @visibleForTesting
  Map<String, String> camposDelEnvio() {
    String v(String k) => (valores[k] ?? '').trim();
    final c = <String, String>{
      'tipo': tipo,
      'estado': v('estado').isEmpty ? 'activo' : v('estado'),
      'marca': v('marca'),
      'modelo': v('modelo'),
      'codigo_activo': v('codigo_activo'),
      'numero_serie': v('numero_serie'),
      if (pideAlmacenamiento) 'almacenamiento': v('almacenamiento'),
      if (!deVehiculo) 'color': v('color'),
      'observaciones': v('observaciones'),
    };
    if (deVehiculo) {
      // Vacío = sin vehículo. Ni responsable ni aplicaciones: el servidor los vacía.
      c['vehiculo_id'] = vehiculo > 0 ? '$vehiculo' : '';
      c['ubicacion'] = v('ubicacion');
    } else if (responsable > 0) {
      c['responsable_id'] = '$responsable';
    }
    if (llevaLinea) c['numero_linea'] = v('numero_linea');
    if (esPc) {
      c['procesador'] = v('procesador');
      c['ram'] = v('ram');
      c['sistema_operativo'] = v('sistema_operativo');
    }
    // Un mapa no repite claves: con índice, PHP lo lee igual que `apps_permitidas[]`.
    for (final (k, a) in (deVehiculo ? const <String>[] : apps).indexed) {
      c['apps_permitidas[$k]'] = a;
    }
    for (final p in perifericos) {
      if (p.tiene) c['periferico[${p.clave}][tiene]'] = '1';
      c['periferico[${p.clave}][detalle]'] = p.detalle.trim();
      c['periferico[${p.clave}][estado]'] = p.estado;
    }
    for (final a in accesorios) {
      if (a.tiene) c['tiene_${a.clave}'] = '1';
      c['${a.clave}_detalles'] = a.detalle.trim();
      c['${a.clave}_estado'] = a.estado;
    }
    for (final f in todasLasFotos) {
      c['quitar_${f.campo}'] = f.quitar ? '1' : '0';
    }
    return c;
  }

  /// Guardar. El aviso de cómo quedó en [enviado]; si no, lo que hay que decir.
  String? enviado;

  Future<String?> guardar() async {
    if (enviando) return null;
    faltaMarca = (valores['marca'] ?? '').trim().isEmpty;
    faltaModelo = (valores['modelo'] ?? '').trim().isEmpty;
    if (faltaMarca || faltaModelo) {
      _avisar();
      return 'Falta llenar lo que está en rojo.';
    }
    enviando = true;
    avance = 0;
    _avisar();
    try {
      final r = await api.enviarConArchivos(
        id > 0 ? '$_ruta/$id' : _ruta,
        campos: camposDelEnvio(),
        archivos: [
          for (final f in todasLasFotos)
            if (f.nueva case final n?) (campo: f.campo, archivo: n, nombre: 'foto.jpg', tipo: 'image/jpeg'),
        ],
        alProgreso: (a) {
          avance = a;
          _avisar();
        },
      );
      enviando = false;
      if (!aBool(r['success'])) {
        _avisar();
        return 'No se pudo guardar. Lo que llenaste sigue aquí.';
      }
      final fallidas = aInt(r['fotos_fallidas']);
      enviado = fallidas > 0 ? 'Equipo guardado, pero $fallidas ${fallidas == 1 ? 'foto no se pudo guardar' : 'fotos no se pudieron guardar'}.' : 'Equipo guardado.';
      final b = _borrador;
      _borrador = null;
      b?.cerrar();
      _avisar();
      await b?.descartar();
      return null;
    } on ApiError catch (e) {
      enviando = false;
      _avisar();
      if (e.sinRed) return 'Se cortó la conexión. No se guardó nada; lo que llenaste sigue aquí.';
      final errores = aMapa(e.cuerpo?['errors']);
      if (errores.isNotEmpty) {
        return [
          for (final v in errores.values)
            if (v is List) ...v.map(aTexto) else aTexto(v),
        ].join(' ');
      }
      return '${e.mensaje} Lo que llenaste sigue aquí.';
    }
  }

  void cerrar() {
    final b = _borrador;
    if (b != null) {
      unawaited(b.guardar(_datos()));
      b.cerrar();
    }
    _cerrado = true;
  }
}
