import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../estado/chats_estado.dart';
import '../modelos/arranque.dart';
import '../modelos/conversacion.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/mi_panel.dart';
import '../modelos/util.dart';
import '../ui/herramientas_chat.dart' show HerramientasDelChat;
import 'almacen_local.dart';
import 'api.dart';
import 'catalogo_offline.dart';
import 'pos_offline.dart';
import 'red_telefono.dart';
import 'visitas_offline.dart';

/// Descarga en segundo plano (cuando la app se abre en Wi-Fi) todo el material necesario para trabajar sin internet:
/// menús `⊞`, chats y fichas recientes, `Mi panel` y tableros, ruta del día + cartera + plantillas de visita,
/// inicio/clientes POS y los almacenes completos del catálogo (JSON rápido primero y fotos nuevas al final).
class SincronizadorOffline extends ChangeNotifier {
  SincronizadorOffline._();

  static final SincronizadorOffline instancia = SincronizadorOffline._();

  /// Clave compartida del interruptor en Ajustes (encendido por defecto).
  static const claveActivo = 'ajustes_descarga_offline_wifi';

  static const Duration ttlRapido = Duration(hours: 2);
  static const Duration ttlCatalogo = Duration(hours: 12);

  /// Para pruebas deterministas sin reloj externo.
  @visibleForTesting
  DateTime Function() ahora = DateTime.now;

  bool _preferenciaCargada = false;
  int _usuarioResumen = 0;

  bool activo = true;
  bool descargando = false;
  String etapaActual = '';
  double? progreso;
  String? ultimaSincronizacionIso;
  String? ultimoResumen;
  String? ultimoError;

  bool _forzadaManual = false;
  bool _cancelado = false;
  CanceladorDescargaCatalogo? _canceladorCatalogo;
  VoidCallback? _quitarEscuchaWifi;

  /// Carga la preferencia global del interruptor y el último estado guardado para [usuarioId].
  Future<void> cargarPreferencia(AlmacenLocal? local, {int usuarioId = 0}) async {
    if (local == null) return;
    if (!_preferenciaCargada) {
      final raw = await local.leer(claveActivo);
      activo = raw != '0';
      _preferenciaCargada = true;
    }
    if (usuarioId > 0 && _usuarioResumen != usuarioId) {
      _usuarioResumen = usuarioId;
      final en = await local.leer('u${usuarioId}_off_sync_en');
      final res = await local.leer('u${usuarioId}_off_sync_resumen');
      ultimaSincronizacionIso = (en != null && en.isNotEmpty) ? en : null;
      ultimoResumen = (res != null && res.isNotEmpty) ? res : null;
      ultimoError = null;
    }
    notifyListeners();
  }

  /// Activa o apaga el interruptor de descarga automática en Wi-Fi.
  Future<void> ponerActivo(
    bool valor, {
    AlmacenLocal? local,
    Api? api,
    Arranque? arranque,
    ChatsEstado? chats,
  }) async {
    activo = valor;
    _preferenciaCargada = true;
    if (!valor) {
      detener();
    }
    notifyListeners();
    await local?.guardar(claveActivo, valor ? '1' : '0');
    if (valor && api != null && local != null && arranque != null) {
      unawaited(intentarAutomatico(api: api, local: local, arranque: arranque, chats: chats));
    }
  }

  /// Cancela cualquier descarga en curso (por ejemplo al salir de Wi-Fi, apagar el ajuste o cerrar sesión).
  void detener({bool limpiarResumen = false}) {
    _cancelado = true;
    _canceladorCatalogo?.cancelar();
    _quitarEscuchaWifi?.call();
    _quitarEscuchaWifi = null;
    if (limpiarResumen) {
      _usuarioResumen = 0;
      ultimaSincronizacionIso = null;
      ultimoResumen = null;
      ultimoError = null;
    }
    if (descargando || limpiarResumen) {
      descargando = false;
      etapaActual = '';
      progreso = null;
      notifyListeners();
    }
  }

  /// Restablece el estado interno entre pruebas automatizadas.
  @visibleForTesting
  void reiniciarParaPruebas() {
    detener(limpiarResumen: true);
    _preferenciaCargada = false;
    activo = true;
    ahora = DateTime.now;
  }

  /// Dispara la preparación automática si el interruptor está encendido y el teléfono está conectado por Wi-Fi.
  Future<void> intentarAutomatico({
    required Api api,
    required AlmacenLocal? local,
    required Arranque? arranque,
    ChatsEstado? chats,
  }) async {
    if (local == null || arranque == null || arranque.usuarioId <= 0) return;
    await cargarPreferencia(local, usuarioId: arranque.usuarioId);
    if (!activo || descargando) return;
    if (!await RedTelefono.instancia.enWifi()) return;
    await _ejecutar(api: api, local: local, arranque: arranque, chats: chats, forzar: false);
  }

  /// Fuerza una sincronización completa desde Ajustes, ignorando el TTL reciente.
  Future<void> descargarAhora({
    required Api api,
    required AlmacenLocal? local,
    required Arranque? arranque,
    ChatsEstado? chats,
  }) async {
    if (local == null || arranque == null || arranque.usuarioId <= 0 || descargando) return;
    await cargarPreferencia(local, usuarioId: arranque.usuarioId);
    await _ejecutar(api: api, local: local, arranque: arranque, chats: chats, forzar: true);
  }

  bool _fresco(String? iso, Duration ttl, {required bool mismoDia}) {
    if (iso == null || iso.trim().isEmpty) return false;
    final t = DateTime.tryParse(iso.trim());
    if (t == null) return false;
    final ref = ahora();
    if (mismoDia) {
      if (t.year != ref.year || t.month != ref.month || t.day != ref.day) return false;
    }
    return ref.difference(t).abs() < ttl;
  }

  Future<void> _ejecutar({
    required Api api,
    required AlmacenLocal local,
    required Arranque arranque,
    ChatsEstado? chats,
    required bool forzar,
  }) async {
    final uid = arranque.usuarioId;
    final tokenInicial = api.token;
    if (tokenInicial == null || tokenInicial.isEmpty || uid <= 0) return;

    final syncRapidoEn = await local.leer('u${uid}_off_sync_rapido_en');
    final syncCatEn = await local.leer('u${uid}_off_sync_catalogo_en');
    final rapidoVencido = forzar || !_fresco(syncRapidoEn, ttlRapido, mismoDia: true);
    final catalogoVencido = forzar || !_fresco(syncCatEn, ttlCatalogo, mismoDia: false);

    descargando = true;
    _forzadaManual = forzar;
    _cancelado = false;
    _canceladorCatalogo = CanceladorDescargaCatalogo();
    etapaActual = 'Preparando material sin conexión…';
    progreso = null;
    ultimoError = null;
    notifyListeners();

    void escucharWifi() {
      void alCambiar() {
        if (!_forzadaManual && !RedTelefono.instancia.enWifiActual.value) {
          _cancelado = true;
          _canceladorCatalogo?.cancelar();
        }
      }

      RedTelefono.instancia.enWifiActual.addListener(alCambiar);
      _quitarEscuchaWifi = () => RedTelefono.instancia.enWifiActual.removeListener(alCambiar);
    }

    if (!forzar) escucharWifi();

    bool abortar() => _cancelado || api.token != tokenInicial;

    var tablerosOk = 0;
    var rutaLista = false;
    var almacenesOk = 0;
    var fotosOk = 0;

    try {
      await CatalogoOffline.instancia.preparar();
      await PosOffline.preparar();
      if (abortar()) return;

      // 1. Menús ⊞, últimos chats y fichas recientes visibles en la lista.
      _fijarEtapa('Preparando menús, chats y fichas…', 0.08);
      if (chats != null) {
        await chats.precalentarHerramientas(maxChats: 20);
        if (abortar()) return;
        await _precargarChatsYFichas(api, local, uid, chats, abortar);
        if (abortar()) return;
      }

      final clavesHerr = await _herramientasConocidas(local, uid, arranque);

      // 2. Mi panel + tableros permitidos (capa rápida).
      if (rapidoVencido) {
        _fijarEtapa('Guardando Mi panel y tableros…', 0.22);
        tablerosOk = await _precargarPanelYTableros(api, abortar);
        if (abortar()) return;

        // 3. Ruta del día, cartera completa de clientes y plantillas de evaluación de visita.
        final usaVisitas = arranque.admin ||
            clavesHerr.isEmpty ||
            _tieneAlguna(clavesHerr, const {'mi_ruta', 'visita', 'mis_clientes', 'mis_pedidos', 'planificar_rutas'});
        if (usaVisitas) {
          _fijarEtapa('Preparando ruta del día y clientes…', 0.36);
          try {
            final resRuta = await VisitasOffline.instancia.prepararRutaOffline(
              api,
              usuarioId: uid,
              alProgreso: (etapa, actual, total) {
                if (abortar()) return;
                final frac = total > 0 ? (actual / total).clamp(0.0, 1.0) : 0.0;
                _fijarEtapa(etapa, 0.36 + frac * 0.16);
              },
              cancelado: abortar,
            );
            rutaLista = resRuta.clientes > 0 || resRuta.tienePlantilla;
          } on ApiError catch (e) {
            if (e.sinRed) {
              _cancelado = true;
              return;
            }
          } catch (_) {
            // Sin permiso de rutas o cancelado cooperativamente: continúa con el resto.
          }
          if (abortar()) return;
          try {
            await api.get('/rutas/chat/mis-pedidos', query: {'filtro': 'en_curso'});
          } on ApiError catch (e) {
            if (e.sinRed) {
              _cancelado = true;
              return;
            }
          } catch (_) {}
        }
        if (abortar()) return;

        // 4. Configuración POS y lista inicial de clientes por tienda para pedidos/cotizaciones offline.
        final usaPos = arranque.admin ||
            clavesHerr.isEmpty ||
            _tieneAlguna(clavesHerr, const {'pedido', 'cotizacion', 'pedido_pop', 'pop', 'pedido_comodato', 'comodato', 'pos'});
        if (usaPos) {
          _fijarEtapa('Preparando pedidos y cotizaciones sin conexión…', 0.54);
          await _precargarPos(api, uid, abortar);
          if (abortar()) return;
        }

        await local.guardar('u${uid}_off_sync_rapido_en', ahora().toIso8601String());
      }

      // 5. Catálogo completo de todos los almacenes que maneja el usuario + fotos incrementales al final.
      final usaCatalogo = arranque.admin ||
          clavesHerr.isEmpty ||
          _tieneAlguna(clavesHerr, const {'catalogo', 'pedido', 'cotizacion', 'pedido_pop', 'pedido_comodato', 'pos'});
      if (usaCatalogo) {
        final locIds = await _descubrirAlmacenes(api);
        if (abortar()) return;

        if (locIds.isNotEmpty) {
          final resumenesPrevios = await CatalogoOffline.instancia.listarResumenes(uid);
          final faltaAlguno = locIds.any((id) => !resumenesPrevios.containsKey(id));
          final fotosIncompletas = locIds.any((id) => resumenesPrevios[id]?.fotosCortadasPorRed == true);

          if (catalogoVencido || faltaAlguno) {
            _fijarEtapa('Descargando almacenes del catálogo…', 0.62);
            final resCat = await CatalogoOffline.instancia.descargarTodos(
              api,
              usuarioId: uid,
              locationIds: locIds,
              incluirFotos: false,
              cancelador: _canceladorCatalogo,
              alProgreso: (p) {
                if (abortar()) return;
                final base = p.totalAlmacenes > 0 ? (p.almacenActual - 1) / p.totalAlmacenes : 0.0;
                final sub = p.fraccion ?? 0.3;
                final paso = p.totalAlmacenes > 0 ? sub / p.totalAlmacenes : sub;
                final nombre = p.nombreAlmacen.isEmpty ? 'catálogo' : p.nombreAlmacen;
                _fijarEtapa('$nombre: ${p.detalle}', 0.62 + (base + paso) * 0.18);
              },
            );
            almacenesOk = resCat.length;
            await local.guardar('u${uid}_off_sync_catalogo_en', ahora().toIso8601String());
          } else {
            almacenesOk = locIds.length;
          }

          if (abortar()) return;

          if (catalogoVencido || faltaAlguno || fotosIncompletas) {
            _fijarEtapa('Descargando fotos nuevas del catálogo…', 0.80);
            await CatalogoOffline.instancia.descargarFotosDeAlmacenes(
              api,
              usuarioId: uid,
              locationIds: locIds,
              maxConcurrentes: 2,
              cancelador: _canceladorCatalogo,
              alProgreso: (p) {
                if (abortar()) return;
                final base = p.totalAlmacenes > 0 ? (p.almacenActual - 1) / p.totalAlmacenes : 0.0;
                final sub = p.fraccion ?? 0.0;
                final paso = p.totalAlmacenes > 0 ? sub / p.totalAlmacenes : sub;
                final nombre = p.nombreAlmacen.isEmpty ? 'catálogo' : p.nombreAlmacen;
                _fijarEtapa('Fotos $nombre (${p.actual}/${p.total})', 0.80 + (base + paso) * 0.19);
              },
            );
            final actualizados = await CatalogoOffline.instancia.listarResumenes(uid);
            for (final id in locIds) {
              fotosOk += actualizados[id]?.totalFotos ?? 0;
            }
          }
        }
      }

      if (abortar()) return;

      final partes = <String>[
        if (almacenesOk > 0) '$almacenesOk ${almacenesOk == 1 ? 'almacén' : 'almacenes'}',
        if (rutaLista) 'ruta y clientes',
        if (tablerosOk > 0) '$tablerosOk ${tablerosOk == 1 ? 'tablero' : 'tableros'}',
        if (fotosOk > 0) '$fotosOk fotos',
      ];
      final resumenTxt = partes.isEmpty ? 'Menús y datos al día' : 'Listo: ${partes.join(' · ')}';
      final ts = ahora().toIso8601String();
      _usuarioResumen = uid;
      ultimaSincronizacionIso = ts;
      ultimoResumen = resumenTxt;
      await local.guardar('u${uid}_off_sync_en', ts);
      await local.guardar('u${uid}_off_sync_resumen', resumenTxt);
    } on DescargaCatalogoCancelada {
      // Cancelado por cambio a datos móviles o por el usuario.
    } on ApiError catch (e) {
      if (forzar && !e.sinRed) {
        ultimoError = e.mensaje;
      }
    } catch (_) {
      if (forzar) {
        ultimoError = 'No se pudo completar toda la descarga.';
      }
    } finally {
      _quitarEscuchaWifi?.call();
      _quitarEscuchaWifi = null;
      _canceladorCatalogo = null;
      descargando = false;
      etapaActual = '';
      progreso = null;
      notifyListeners();
    }
  }

  void _fijarEtapa(String texto, double p) {
    etapaActual = texto;
    progreso = p.clamp(0.0, 1.0);
    notifyListeners();
  }

  static bool _tieneAlguna(Set<String> tiene, Set<String> buscadas) => buscadas.any(tiene.contains);

  Future<Set<String>> _herramientasConocidas(AlmacenLocal local, int uid, Arranque arranque) async {
    final res = <String>{
      for (final c in arranque.herramientasPropias)
        if (c.trim().isNotEmpty) c.trim(),
    };
    try {
      final raw = await local.leer('u${uid}_herramientas_base');
      if (raw != null && raw.isNotEmpty) {
        final h = HerramientasDelChat.fromJson(jsonDecode(raw));
        for (final item in h.lista) {
          final clave = aTexto(item['clave']).trim();
          if (clave.isNotEmpty) res.add(clave);
        }
      }
    } catch (_) {}
    return res;
  }

  Future<void> _precargarChatsYFichas(
    Api api,
    AlmacenLocal local,
    int uid,
    ChatsEstado chats,
    bool Function() abortar,
  ) async {
    final elegidos = <Conversacion>[
      ...chats.conversaciones.where((c) => !c.archivado && c.esPropia),
      ...chats.conversaciones.where((c) => !c.archivado && !c.esPropia && c.favorito),
      ...chats.conversaciones.where((c) => !c.archivado && !c.esPropia && !c.favorito),
    ].take(6).toList();

    final fichas = <({String ruta, Map<String, String> query})>[];
    final vistos = <String>{};

    for (final c in elegidos) {
      if (abortar()) return;
      final claveConv = 'u${uid}_conv_${c.id}';
      var listaMensajes = <Mensaje>[];
      final raw = await local.leer(claveConv);
      if (raw != null && raw.isNotEmpty) {
        try {
          final dec = jsonDecode(raw);
          if (dec is List) {
            listaMensajes = dec.whereType<Map<String, dynamic>>().map(Mensaje.fromJson).toList();
          }
        } catch (_) {}
      }
      if (listaMensajes.isEmpty && chats.abierta?.id != c.id) {
        try {
          final r = await api.get('/ajax/mensajes', query: {'conv': '${c.id}', 'limite': '40'});
          if (abortar()) return;
          final llegados = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).toList();
          if (llegados.isNotEmpty) {
            listaMensajes = llegados;
            final vr = aBool(r['mi_vista_restringida']);
            final ed = aInt(r['ediciones']);
            await local.guardar(claveConv, jsonEncode(llegados.map((m) => m.toJson()).toList()));
            await local.guardar('u${uid}_conv_${c.id}_vr', vr ? '1' : '0');
            if (r.containsKey('ediciones')) await local.guardar('u${uid}_conv_${c.id}_ed', '$ed');
          }
        } on ApiError catch (e) {
          if (e.sinRed) {
            _cancelado = true;
            return;
          }
        } catch (_) {}
      }

      for (final m in listaMensajes.reversed) {
        final f = m.accion;
        if (m.esEliminado || m.esProvisional || m.id <= 0 || f == null) continue;
        final tipo = tipoDeFicha(f);
        String? ruta;
        switch (tipo) {
          case TipoFicha.pedido:
            if (aBool(f.snapshot['inhabilitada'])) continue;
            ruta = '/ajax/pedido';
          case TipoFicha.cotizacion:
            ruta = '/ajax/cotizacion';
          case TipoFicha.visita:
            ruta = '/ajax/visita';
          case TipoFicha.tramite:
            ruta = '/ajax/ficha_info';
          default:
            continue;
        }
        if (vistos.add('$ruta:${m.id}')) {
          fichas.add((ruta: ruta, query: {'mensaje_id': '${m.id}'}));
          if (fichas.length >= 12) break;
        }
      }
      if (fichas.length >= 12) break;
    }

    for (final f in fichas) {
      if (abortar()) return;
      if (await api.tieneCache(f.ruta, query: f.query)) continue;
      try {
        await api.get(f.ruta, query: f.query);
      } on ApiError catch (e) {
        if (e.sinRed) {
          _cancelado = true;
          return;
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  Future<int> _precargarPanelYTableros(Api api, bool Function() abortar) async {
    var count = 0;
    MiPanel? panel;
    try {
      final r = exigirExito(await api.get('/mi-panel/datos'));
      panel = MiPanel.fromJson(r);
      count++;
    } on ApiError catch (e) {
      if (e.sinRed) {
        _cancelado = true;
        return count;
      }
    } catch (_) {}
    if (panel == null || abortar()) return count;

    if (panel.puedeMetas) {
      try {
        final ini = exigirExito(await api.get('/mi-panel/metas/inicio'));
        final periodos = aListaDeMapas(ini['periodos']);
        final vend = aInt(ini['inicial']) > 0 ? aInt(ini['inicial']) : aInt(ini['yo']);
        final per = periodos.isNotEmpty ? aTexto(periodos.first['clave']) : '';
        if (!abortar()) {
          await api.get('/mi-panel/metas/datos', query: {
            'vendedor': '$vend',
            if (per.isNotEmpty) 'periodo': per,
          });
        }
        count++;
      } on ApiError catch (e) {
        if (e.sinRed) {
          _cancelado = true;
          return count;
        }
      } catch (_) {}
    }
    if (abortar()) return count;

    if (panel.ve('ventas')) {
      try {
        await api.get('/mi-panel/ventas/resumen');
        if (!abortar()) await api.get('/mi-panel/ventas/inicio');
        if (!abortar()) await api.get('/mi-panel/ventas/datos', query: {'periodo': 'dia'});
        count++;
      } on ApiError catch (e) {
        if (e.sinRed) {
          _cancelado = true;
          return count;
        }
      } catch (_) {}
    }
    if (abortar()) return count;

    if (panel.ve('proceso')) {
      try {
        await api.get('/mi-panel/proceso/inicio');
        count++;
      } on ApiError catch (e) {
        if (e.sinRed) {
          _cancelado = true;
          return count;
        }
      } catch (_) {}
    }
    if (abortar()) return count;

    if (panel.ve('cashea')) {
      try {
        await api.get('/mi-panel/cashea/resumen');
        if (abortar()) return count;
        final ini = exigirExito(await api.get('/mi-panel/cashea/inicio'));
        final hoy = aTexto(ini['hoy']).trim();
        if (!abortar()) {
          await api.get('/mi-panel/cashea/datos', query: {
            'periodo': 'semana',
            if (hoy.isNotEmpty) 'ref': hoy.length >= 10 ? hoy.substring(0, 10) : hoy,
          });
        }
        count++;
      } on ApiError catch (e) {
        if (e.sinRed) {
          _cancelado = true;
          return count;
        }
      } catch (_) {}
    }
    return count;
  }

  Future<void> _precargarPos(Api api, int uid, bool Function() abortar) async {
    final ubicacionesClientes = <int>{};
    for (final tipo in const ['pedido', 'cotizacion']) {
      if (abortar()) return;
      try {
        final r = exigirExito(await api.get('/pos/inicio', query: {'tipo': tipo}));
        await PosOffline.guardarInicioCache(uid, tipo, r);
        final principal = aInt(r['ubicacion']);
        if (principal > 0) ubicacionesClientes.add(principal);
        for (final u in aListaDeMapas(r['ubicaciones'])) {
          final id = aInt(u['id']);
          if (id > 0) ubicacionesClientes.add(id);
        }
      } on ApiError catch (e) {
        if (e.sinRed) {
          _cancelado = true;
          return;
        }
      } catch (_) {}
    }
    for (final locId in ubicacionesClientes) {
      if (abortar()) return;
      try {
        final r = exigirExito(await api.get('/pos/clientes', query: {'q': '', 'ubicacion': '$locId'}));
        final lista = aListaDeMapas(r['clientes']);
        if (lista.isNotEmpty) await PosOffline.guardarClientesCache(uid, locId, lista);
      } on ApiError catch (e) {
        if (e.sinRed) {
          _cancelado = true;
          return;
        }
      } catch (_) {}
    }
  }

  Future<List<int>> _descubrirAlmacenes(Api api) async {
    try {
      final ini = exigirExito(await api.get('/catalogo/inicio'));
      final ids = <int>[];
      for (final u in aListaDeMapas(ini['ubicaciones'])) {
        final id = aInt(u['id']);
        if (id > 0 && !ids.contains(id)) ids.add(id);
      }
      final def = aInt(ini['location_id']);
      if (ids.isEmpty && def > 0) ids.add(def);
      return ids;
    } on ApiError catch (e) {
      if (e.sinRed) _cancelado = true;
      return const [];
    } catch (_) {
      return const [];
    }
  }
}
