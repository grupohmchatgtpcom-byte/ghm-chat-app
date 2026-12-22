import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/agenda_offline.dart';
import '../api/api.dart';
import '../api/archivos.dart';
import '../api/avisos_push.dart';
import '../api/cache_offline.dart';
import '../api/catalogo_offline.dart';
import '../api/checkin_diario_offline.dart';
import '../api/clientes_nuevos_offline.dart';
import '../api/cobros_offline.dart';
import '../api/compartir_entrante.dart';
import '../api/conteos_offline.dart';
import '../api/fotos.dart';
import '../api/hora_servidor.dart';
import '../api/pos_offline.dart';
import '../api/predespacho_offline.dart';
import '../api/rutas_entrega_offline.dart';
import '../api/sesion.dart';
import '../api/sincronizador_offline.dart';
import '../api/ubicacion_en_vivo.dart';
import '../api/visitas_offline.dart';
import '../asistencia/reloj_servidor.dart';
import '../config.dart';
import '../modelos/arranque.dart';
import '../modelos/cuentas.dart';
import '../modelos/util.dart';

/// En qué está la app: comprobando el token guardado, sin teléfono vinculado,
/// sin red al arrancar, o lista para chatear.
enum Fase { cargando, sinSesion, sinRed, lista }

/// Lo que respondió el servidor al intentar vincular.
class ResultadoVinculo {
  const ResultadoVinculo.bien()
      : ok = true,
        error = null,
        motivo = null;
  const ResultadoVinculo.mal(this.error, this.motivo) : ok = false;

  final bool ok;
  final String? error;

  /// `requiere_enlace` = la cuenta exige el enlace de «Teléfono».
  final String? motivo;
}

/// La sesión de la app: el token del teléfono y el arranque (quién es y qué
/// puede hacer). Cuando el servidor dice que el token ya no vale, vuelve a la
/// pantalla de vincular con el motivo.
class AppEstado extends ChangeNotifier {
  AppEstado({Api? api, AlmacenToken? almacen, this.local, Archivos? archivos})
      : api = api ?? Api(),
        _almacen = almacen ?? AlmacenSeguro(),
        _archivos = archivos {
    this.api.alPerderSesion = _alPerderSesion;
    this.api.alResponder = _alResponder;
    this.api.cacheOffline = local == null ? null : CacheOffline(local!, usuarioId: () => arranque?.usuarioId ?? 0);
    HoraServidor.local ??= local;
    // Las fotos de perfil y de grupo se bajan con la misma sesión.
    CacheFotos.api = this.api;
  }

  final Api api;
  final AlmacenToken _almacen;

  /// Los adjuntos bajados al teléfono (fotos, notas de voz, documentos). Las pruebas pasan uno sin disco.
  Archivos? _archivos;
  Archivos get archivos => _archivos ??= Archivos(api)..preparar();

  /// Lo guardado en el teléfono (chats, mensajes, cola). Se borra al salir.
  final AlmacenLocal? local;

  RelojServidor? _relojServidor;
  RelojServidor? get relojServidor => local == null ? null : (_relojServidor ??= RelojServidor(local!));
  ColaPedidosOffline? get colaPedidos => local == null ? null : ColaPedidosOffline.instancia;
  ColaVisitasOffline? get colaVisitas => local == null ? null : ColaVisitasOffline.instancia;

  Fase fase = Fase.cargando;
  Arranque? arranque;

  /// Por qué se volvió a la pantalla de vincular (desvinculado, caducado…).
  String? avisoSalida;

  // ── Cambiar de cuenta (26 oct 2026): el Admin entra en la de otro del negocio y la app es esa persona ──────────

  /// La cuenta en la que está el Admin ahora; null = en la suya (la «Principal»).
  CuentaSuplantada? suplantada;

  /// El token del teléfono (el de la cuenta del Admin) mientras está en otra.
  String? _tokenPrincipal;

  /// Sube con cada cambio de cuenta: la raíz rehace los chats con ella y cierra lo que hubiera abierto.
  int generacion = 0;

  /// Lo que hay que decir al volver SOLO a la cuenta propia (la otra se cerró, caducó o dejó de poder entrarse).
  String? avisoCuenta;

  /// Las últimas cuentas en que entró (sin token: solo para tenerlas a un toque en «Cuentas»).
  List<UsuarioDeCuenta> recientes = [];

  bool _volviendo = false;

  bool get enOtraCuenta => suplantada != null;
  bool get esVendedorTecno => arranque?.esVendedorTecno ?? false;
  bool get puedePanelTecno => arranque?.puedePanelTecno ?? false;
  bool get ocultarSistema => arranque?.ocultarSistema ?? false;

  /// Dentro de otra cuenta, un 401 es de ESA cuenta: se vuelve a la propia. Si la propia tampoco vale, el siguiente
  /// 401 ya llega con su token y saca del todo, como siempre.
  void _alPerderSesion(ApiError e) {
    if (suplantada != null) {
      unawaited(_volver(avisarServidor: false, aviso: e.mensaje));
      return;
    }
    unawaited(_salir(e.mensaje));
  }

  void _ponerCuenta(CuentaSuplantada? c) {
    suplantada = c;
    AvisosPush.instancia.enOtraCuenta = c != null;
  }

  /// La lista de personas en cuya cuenta puede entrar, con el token del teléfono del Admin.
  Future<ListaDeCuentas> buscarCuentas(String texto) async {
    final principal = _tokenPrincipal ?? api.token ?? '';
    final r = await api.getCon(principal, '/cuentas/usuarios', query: {if (texto.trim().isNotEmpty) 'q': texto.trim()});
    return ListaDeCuentas.fromJson(r);
  }

  /// Entra en la cuenta de [u]: desde ahí la app es esa persona (lee, escribe y marca como leído por ella; el
  /// servidor lo anota a nombre del Admin). Devuelve el error, o null.
  Future<String?> entrarEnCuenta(UsuarioDeCuenta u) async {
    if (suplantada?.usuario.id == u.id) return null;
    // Desde otra cuenta no se encadena: primero se vuelve a la propia.
    if (suplantada != null) await _volver(avisarServidor: true, recargar: false);
    final principal = api.token;
    if (principal == null) return 'No hay sesión en este teléfono.';
    final Map<String, dynamic> r;
    try {
      r = await api.post('/cuentas/entrar', {'usuario_id': '${u.id}'});
    } on ApiError catch (e) {
      return e.mensaje;
    }
    final token = aTexto(r['token']);
    if (token.isEmpty) return 'El servidor no devolvió la sesión de esa cuenta.';
    final quien = UsuarioDeCuenta.fromJson(aMapa(r['usuario']));
    final cuenta = CuentaSuplantada(
      token: token,
      usuario: quien.id > 0 ? quien : u,
      dispositivoId: aInt(r['dispositivo_id']),
      desde: DateTime.now(),
    );
    // Primero su arranque: hasta tenerlo, la app sigue entera en la cuenta del Admin.
    final Map<String, dynamic> j;
    try {
      j = await api.getCon(token, '/arranque');
      HoraServidor.anclar(aTexto(aMapa(j['servidor'])['ahora']));
      unawaited(relojServidor?.anclar(aMapa(j['servidor'])['reloj']));
    } on ApiError catch (e) {
      try {
        await api.post('/cuentas/salir', {'dispositivo_id': '${cuenta.dispositivoId}'});
      } catch (_) {}
      return e.mensaje;
    }
    _tokenPrincipal = principal;
    await _almacen.guardarCuenta(jsonEncode(cuenta.toJson()));
    _ponerCuenta(cuenta);
    api.token = token;
    arranque = Arranque.fromJson(j);
    unawaited(ColaClientesNuevosOffline.instancia.cargar(arranque!.usuarioId, local: local));
    unawaited(ColaPedidosOffline.instancia.cargar(arranque!.usuarioId, local: local));
    unawaited(ColaVisitasOffline.instancia.cargar(arranque!.usuarioId, local: local));
    unawaited(ColaCobrosOffline.instancia.cargar(arranque!.usuarioId, local: local));
    unawaited(ColaCheckinDiarioOffline.instancia.cargar(arranque!.usuarioId, local: local));
    unawaited(ColaPredespachoOffline.instancia.cargar(arranque!.usuarioId, local: local));
    unawaited(ColaEntregasRutaOffline.instancia.cargar(arranque!.usuarioId, local: local));
    await local?.guardar(_claveArranque, jsonEncode(j));
    await _recordar(cuenta.usuario);
    avisoCuenta = null;
    generacion++;
    notifyListeners();
    return null;
  }

  /// «Volver a mi cuenta»: cierra la sesión dentro de la otra (en el servidor también) y la app vuelve a ser el Admin.
  Future<void> volverAMiCuenta() => _volver(avisarServidor: true);

  Future<void> _volver({required bool avisarServidor, String? aviso, bool recargar = true}) async {
    if (suplantada == null || _volviendo) return;
    _volviendo = true;
    try {
      if (avisarServidor) {
        // Lo que compartía en tiempo real COMO esa persona se detiene antes de cerrar su sesión: después su token ya no vale,
        // y el servicio, que mueve cada una con el token con que se mandó, no podría ni detenerla. Lo del Admin sigue: es SU
        // ubicación, con SU token, aunque entre y salga de otras cuentas.
        await CompartirUbicacion.instancia.detenerDe(api, usuarioId: suplantada!.usuario.id);
        try {
          await api.post('/cuentas/salir');
        } catch (_) {
          // Sin red: la sesión de allá caduca sola, y el teléfono deja de usarla ya.
        }
      }
      await _almacen.guardarCuenta(null);
      _ponerCuenta(null);
      api.token = _tokenPrincipal ?? await _almacen.leer();
      _tokenPrincipal = null;
      avisoCuenta = aviso;
      arranque = await _arranqueGuardado() ?? arranque;
      generacion++;
      notifyListeners();
      if (recargar) await _cargarArranque(enSegundoPlano: true);
    } finally {
      _volviendo = false;
    }
  }

  /// Ya se dijo el aviso de la cuenta.
  void avisoCuentaVisto() => avisoCuenta = null;

  /// El arranque de cada cuenta se guarda aparte: el del Admin no se pisa con el de la cuenta en la que entró.
  String get _claveArranque => suplantada == null ? 'arranque' : 'arranque_cuenta';

  Future<void> _recordar(UsuarioDeCuenta u) async {
    recientes = [u, ...recientes.where((x) => x.id != u.id)].take(5).toList();
    await local?.guardar('cuentas_recientes', jsonEncode([for (final x in recientes) x.toJson()]));
  }

  Future<void> _leerRecientes() async {
    try {
      final d = jsonDecode(await local?.leer('cuentas_recientes') ?? '[]');
      if (d is List) recientes = [for (final x in d) if (x is Map<String, dynamic>) UsuarioDeCuenta.fromJson(x)];
    } catch (_) {
      recientes = [];
    }
  }

  Future<CuentaSuplantada?> _cuentaGuardada() async {
    try {
      final crudo = await _almacen.leerCuenta();
      if (crudo == null || crudo.isEmpty) return null;
      final d = jsonDecode(crudo);
      final c = d is Map<String, dynamic> ? CuentaSuplantada.fromJson(d) : null;
      return c != null && c.valida ? c : null;
    } catch (_) {
      return null;
    }
  }

  /// Al abrir: con token guardado, pide el arranque; sin él, a vincular.
  Future<void> iniciar() async {
    final token = await _almacen.leer();
    if (token == null || token.isEmpty) {
      fase = Fase.sinSesion;
      notifyListeners();
      return;
    }
    api.token = token;
    await _leerRecientes();
    // Si se cerró la app dentro de otra cuenta, se vuelve a ella.
    final cuenta = await _cuentaGuardada();
    if (cuenta != null) {
      _tokenPrincipal = token;
      _ponerCuenta(cuenta);
      api.token = cuenta.token;
    }
    // Con el último arranque guardado se entra YA (también sin red) y se pone
    // al día por detrás; si el token ya no vale, `alPerderSesion` saca.
    final guardado = await _arranqueGuardado();
    if (guardado != null) {
      arranque = guardado;
      await HoraServidor.restaurarAnclaDe(local);
      unawaited(CatalogoOffline.instancia.preparar());
      unawaited(PosOffline.preparar());
      unawaited(CobrosOffline.instancia.preparar());
      unawaited(AgendaOffline.instancia.preparar());
      unawaited(ColaClientesNuevosOffline.instancia.cargar(guardado.usuarioId, local: local));
      unawaited(ColaPedidosOffline.instancia.cargar(guardado.usuarioId, local: local));
      unawaited(ColaVisitasOffline.instancia.cargar(guardado.usuarioId, local: local));
      unawaited(ColaCobrosOffline.instancia.cargar(guardado.usuarioId, local: local));
      unawaited(ColaCheckinDiarioOffline.instancia.cargar(guardado.usuarioId, local: local));
      unawaited(ColaPredespachoOffline.instancia.cargar(guardado.usuarioId, local: local));
      unawaited(ColaEntregasRutaOffline.instancia.cargar(guardado.usuarioId, local: local));
      fase = Fase.lista;
      notifyListeners();
      AvisosPush.instancia.iniciar(api);
      await _cargarArranque(enSegundoPlano: true);
      return;
    }
    await _cargarArranque();
  }

  Future<Arranque?> _arranqueGuardado() async {
    final crudo = await local?.leer(_claveArranque);
    if (crudo == null) return null;
    try {
      final d = jsonDecode(crudo);
      return d is Map<String, dynamic> ? Arranque.fromJson(d) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> reintentar() async {
    fase = Fase.cargando;
    notifyListeners();
    await _cargarArranque();
  }

  /// Los arranques que se están pidiendo: mientras tanto no se pide otro solo porque llegó una respuesta.
  int _cargandoArranque = 0;

  /// El último arranque por detrás no llegó (se entró sin red, con el guardado): se vuelve a pedir en cuanto el servidor
  /// conteste algo ([_alResponder]).
  bool _faltaArranque = false;
  DateTime? _arranquePedidoEn;

  /// Respondió algo del servidor: hay red. Si se entró sin ella, el arranque guardado es viejo y la hora del servidor no se
  /// conoce (`HoraServidor`): con eso una ubicación en tiempo real se medía con el reloj del teléfono toda la sesión (revisión
  /// del 14 nov 2026). Se pide otra vez por detrás, como mucho una vez por minuto.
  void _alResponder() {
    if (!_faltaArranque || fase != Fase.lista || _cargandoArranque > 0) return;
    final ahora = DateTime.now();
    final antes = _arranquePedidoEn;
    if (antes != null && ahora.difference(antes).abs() < const Duration(minutes: 1)) return;
    _arranquePedidoEn = ahora;
    unawaited(_cargarArranque(enSegundoPlano: true));
  }

  Future<void> _cargarArranque({bool enSegundoPlano = false}) async {
    _cargandoArranque++;
    try {
      await _pedirArranque(enSegundoPlano: enSegundoPlano);
    } finally {
      _cargandoArranque--;
    }
  }

  Future<void> _pedirArranque({required bool enSegundoPlano}) async {
    final conToken = api.token;
    try {
      final j = await api.get('/arranque');
      // La hora del servidor, apuntada al llegar (la del arranque guardado ya es vieja): con ella se mide lo que le queda a una
      // ubicación en tiempo real aunque el reloj del teléfono vaya adelantado o atrasado (14 nov 2026).
      HoraServidor.anclar(aTexto(aMapa(j['servidor'])['ahora']));
      unawaited(relojServidor?.anclar(aMapa(j['servidor'])['reloj']));
      _faltaArranque = false;
      // Mientras iba se cambió de cuenta, o se salió (uno pedido por detrás, [_alResponder]): ya no es el de esta sesión.
      if (api.token != conToken) return;
      arranque = Arranque.fromJson(j);
      unawaited(CatalogoOffline.instancia.preparar());
      unawaited(PosOffline.preparar());
      unawaited(CobrosOffline.instancia.preparar());
      unawaited(AgendaOffline.instancia.preparar());
      unawaited(ColaClientesNuevosOffline.instancia.cargar(arranque!.usuarioId, local: local));
      unawaited(ColaPedidosOffline.instancia.cargar(arranque!.usuarioId, local: local));
      unawaited(ColaVisitasOffline.instancia.cargar(arranque!.usuarioId, local: local));
      unawaited(ColaCobrosOffline.instancia.cargar(arranque!.usuarioId, local: local));
      unawaited(ColaCheckinDiarioOffline.instancia.cargar(arranque!.usuarioId, local: local));
      unawaited(ColaPredespachoOffline.instancia.cargar(arranque!.usuarioId, local: local));
      unawaited(ColaEntregasRutaOffline.instancia.cargar(arranque!.usuarioId, local: local));
      if (fase != Fase.lista) AvisosPush.instancia.iniciar(api);
      fase = Fase.lista;
      await local?.guardar(_claveArranque, jsonEncode(j));
    } on ApiError catch (e) {
      if (e.sesionPerdida) {
        return; // Ya lo atendió `alPerderSesion`.
      }
      if (enSegundoPlano) {
        // Se sigue con lo guardado; en cuanto el servidor conteste algo, se vuelve a pedir.
        if (e.sinRed || e.status >= 500) _faltaArranque = true;
        return;
      }
      // Sin red (o el servidor caído): el token se queda; se reintenta.
      fase = e.sinRed || e.status >= 500 ? Fase.sinRed : Fase.sinSesion;
      avisoSalida = e.sinRed || e.status >= 500 ? null : e.mensaje;
    }
    notifyListeners();
  }

  /// Usuario y contraseña (y el enlace de «Teléfono» si la cuenta lo exige).
  Future<ResultadoVinculo> vincular(String usuario, String contrasena, {String? enlace, String? modelo}) async {
    try {
      final r = await api.post('/vincular', {
        'usuario': usuario.trim(),
        'contrasena': contrasena,
        'modelo': modelo ?? await modeloDelTelefono(),
        'version_app': versionApp,
        if (enlace != null && enlace.trim().isNotEmpty) 'enlace': enlace.trim(),
      });
      final token = r['token'];
      if (token is! String || token.isEmpty) {
        return const ResultadoVinculo.mal('El servidor no devolvió el token. Inténtalo de nuevo.', null);
      }
      await _almacen.guardar(token);
      api.token = token;
      avisoSalida = null;
      await _cargarArranque();
      return const ResultadoVinculo.bien();
    } on ApiError catch (e) {
      // Vincular no se reintenta solo: el texto de la verificación lo promete, y aquí sería mentira.
      return ResultadoVinculo.mal(e.motivo == 'verificacion' ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje, e.motivo);
    }
  }

  /// Cerrar sesión en este teléfono: el servidor revoca el token (y, con él, las cuentas en que entró el Admin).
  ///
  /// Antes, con el token todavía bueno, se detiene en el servidor cada ubicación en tiempo real que comparte este teléfono, y
  /// luego se apaga el servicio (14 nov 2026): si no, seguía mandando con un token ya revocado, el mensaje se quedaba «en
  /// vivo» y quieto hasta su hora, y la pantalla de vincular decía «Falta el token del teléfono.». Las de la cuenta de otro
  /// (el Admin dentro de ella) se detienen al salir de esa cuenta (`_volver`), con el token de esa cuenta.
  Future<void> cerrarSesion() async {
    if (suplantada != null) await _volver(avisarServidor: true, recargar: false);
    await CompartirUbicacion.instancia.detenerDe(api, usuarioId: arranque?.usuarioId ?? 0);
    try {
      await api.post('/desvincular');
    } catch (_) {
      // Sin red, igual sale: el token caduca solo a los 90 días sin uso.
    }
    await _salir(null);
  }

  Future<void> _salir(String? aviso) async {
    // Lo que quedara compartiéndose en tiempo real se apaga sin avisar (ya se detuvo, o el token ya no vale): un teléfono que
    // cambia de manos no sigue enseñando por dónde va el anterior.
    await CompartirUbicacion.instancia.parar();
    await AvisosPush.instancia.salir();
    // Ni los chats del anterior en el «Compartir» de Android (18 nov 2026).
    await CompartirEntrante.instancia.quitarRecientes();
    await _almacen.borrar();
    await _almacen.guardarCuenta(null);
    _ponerCuenta(null);
    _tokenPrincipal = null;
    recientes = [];
    // Un teléfono que cambia de manos no enseña los chats del anterior.
    api.cacheOffline?.limpiarMemoria();
    HoraServidor.local = null;
    SincronizadorOffline.instancia.detener(limpiarResumen: true);
    await local?.borrarTodo();
    await archivos.borrarTodo();
    await CatalogoOffline.instancia.borrarTodo();
    await VisitasOffline.instancia.borrarTodo();
    await PosOffline.borrarTodo();
    await CobrosOffline.instancia.borrarTodo();
    await AgendaOffline.instancia.borrarTodo();
    await ConteosOffline.borrarTodo();
    await ColaClientesNuevosOffline.instancia.borrarTodo();
    await ColaPedidosOffline.instancia.borrarTodo();
    await ColaVisitasOffline.instancia.borrarTodo();
    await ColaCobrosOffline.instancia.borrarTodo();
    await ColaCheckinDiarioOffline.instancia.borrarTodo();
    await ColaPredespachoOffline.instancia.borrarTodo();
    await ColaEntregasRutaOffline.instancia.borrarTodo();
    api.token = null;
    arranque = null;
    _faltaArranque = false;
    avisoSalida = aviso;
    fase = Fase.sinSesion;
    notifyListeners();
  }
}
