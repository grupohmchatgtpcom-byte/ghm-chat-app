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
import 'cobros_offline.dart';
import 'descarga_segundo_plano.dart';
import 'pos_offline.dart';
import 'red_telefono.dart';
import 'visitas_offline.dart';

/// Descarga en segundo plano (cuando la app se abre en Wi-Fi, con notificación y candado estilo copia de WhatsApp)
/// todo el material necesario para trabajar sin internet:
/// menús `⊞`, chats y fichas recientes, `Mi panel` completo (Pedidos, En el proceso con sus pasos y detalles,
/// Conteo de inventario, Control diario de vehículo, Metas, Ventas, Cashea), ruta del día + cartera + plantillas,
/// cobros (tasas de 7 días + facturas pendientes), inicio/clientes POS y todos los almacenes del catálogo.
class SincronizadorOffline extends ChangeNotifier {
  SincronizadorOffline._() {
    DescargaSegundoPlano.instancia.alDetener = () => detener();
  }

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

  /// Cancela cualquier descarga en curso (por ejemplo al salir de Wi-Fi, tocar «Detener» en la notificación, apagar el ajuste o cerrar sesión).
  void detener({bool limpiarResumen = false}) {
    _cancelado = true;
    _canceladorCatalogo?.cancelar();
    _quitarEscuchaWifi?.call();
    _quitarEscuchaWifi = null;
    unawaited(DescargaSegundoPlano.instancia.terminar());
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
    DescargaSegundoPlano.instancia.alDetener = () => detener();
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

    // Si tanto datos rápidos como almacenes del catálogo siguen vigentes dentro del TTL, no levantamos el servicio de nuevo.
    if (!rapidoVencido && !catalogoVencido) {
      final resumenesPrevios = await CatalogoOffline.instancia.listarResumenes(uid);
      final hayFotosPend = resumenesPrevios.values.any((r) => r.fotosCortadasPorRed);
      if (!hayFotosPend && resumenesPrevios.isNotEmpty) {
        return;
      }
    }

    descargando = true;
    _forzadaManual = forzar;
    _cancelado = false;
    _canceladorCatalogo = CanceladorDescargaCatalogo();
    DescargaSegundoPlano.instancia.alDetener = () => detener();
    etapaActual = 'Preparando material sin conexión…';
    progreso = null;
    ultimoError = null;
    notifyListeners();
    unawaited(DescargaSegundoPlano.instancia.iniciar(
      titulo: 'Descargando material sin conexión',
      detalle: etapaActual,
    ));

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
    var cobrosOk = 0;
    var almacenesOk = 0;
    var fotosOk = 0;

    try {
      await CatalogoOffline.instancia.preparar();
      await PosOffline.preparar();
      await CobrosOffline.instancia.preparar();
      if (abortar()) return;

      // 1. Menús ⊞, últimos chats y fichas recientes visibles en la lista.
      _fijarEtapa('Preparando menús, chats y fichas…', 0.06);
      if (chats != null) {
        await chats.precalentarHerramientas(maxChats: 20);
        if (abortar()) return;
        await _precargarChatsYFichas(api, local, uid, chats, abortar);
        if (abortar()) return;
      }

      final clavesHerr = await _herramientasConocidas(local, uid, arranque);

      // 2. Mi panel + todos los tableros, Pedidos, En el proceso, Conteos y Control diario de vehículo.
      if (rapidoVencido) {
        _fijarEtapa('Guardando Mi panel, pedidos y proceso…', 0.16);
        tablerosOk = await _precargarPanelYTableros(api, clavesHerr, arranque.admin, abortar);
        if (abortar()) return;

        // 3. Ruta del día, cartera completa de clientes y plantillas de evaluación de visita.
        final usaVisitas = arranque.admin ||
            clavesHerr.isEmpty ||
            _tieneAlguna(clavesHerr, const {'mi_ruta', 'visita', 'mis_clientes', 'mis_pedidos', 'planificar_rutas'});
        if (usaVisitas) {
          _fijarEtapa('Preparando ruta del día y clientes…', 0.34);
          try {
            final resRuta = await VisitasOffline.instancia.prepararRutaOffline(
              api,
              usuarioId: uid,
              alProgreso: (etapa, actual, total) {
                if (abortar()) return;
                final frac = total > 0 ? (actual / total).clamp(0.0, 1.0) : 0.0;
                _fijarEtapa(etapa, 0.34 + frac * 0.10);
              },
              cancelado: abortar,
            );
            rutaLista = resRuta.clientes > 0 || resRuta.tienePlantilla;
          } on ApiError catch (e) {
            if (e.sinRed) {
              _cancelado = true;
              return;
            }
          } catch (_) {}
          if (abortar()) return;
          for (final filtro in const ['en_curso', 'todos']) {
            if (abortar()) return;
            try {
              await api.get('/rutas/chat/mis-pedidos', query: {'filtro': filtro});
            } on ApiError catch (e) {
              if (e.sinRed) {
                _cancelado = true;
                return;
              }
            } catch (_) {}
          }
        }
        if (abortar()) return;

        // 4. Cartera de cobros (tasas de 7 días + facturas pendientes por cliente).
        final usaCobros = arranque.admin || clavesHerr.isEmpty || clavesHerr.contains('cobro');
        if (usaCobros) {
          _fijarEtapa('Preparando cartera de cobros y facturas…', 0.46);
          try {
            cobrosOk = await CobrosOffline.instancia.prepararCarteraOffline(
              api,
              usuarioId: uid,
              cancelado: abortar,
              alProgreso: (act, tot) {
                if (abortar()) return;
                final frac = tot > 0 ? (act / tot).clamp(0.0, 1.0) : 0.0;
                _fijarEtapa('Facturas por cobrar ($act/$tot)…', 0.46 + frac * 0.08);
              },
            );
          } on ApiError catch (e) {
            if (e.sinRed) {
              _cancelado = true;
              return;
            }
          } catch (_) {}
        }
        if (abortar()) return;

        // 5. Configuración POS y lista inicial de clientes por tienda para pedidos/cotizaciones offline.
        final usaPos = arranque.admin ||
            clavesHerr.isEmpty ||
            _tieneAlguna(clavesHerr, const {'pedido', 'cotizacion', 'pedido_pop', 'pop', 'pedido_comodato', 'comodato', 'pos'});
        if (usaPos) {
          _fijarEtapa('Preparando pedidos y cotizaciones sin conexión…', 0.56);
          await _precargarPos(api, uid, abortar);
          if (abortar()) return;
        }

        await local.guardar('u${uid}_off_sync_rapido_en', ahora().toIso8601String());
      }

      // 6. Catálogo completo de todos los almacenes que maneja el usuario + fotos incrementales al final.
      final usaCatalogo = arranque.admin ||
          clavesHerr.isEmpty ||
          _tieneAlguna(
            clavesHerr,
            const {'catalogo', 'pedido', 'cotizacion', 'pedido_pop', 'pedido_comodato', 'pos', 'conteo_inventario'},
          );
      if (usaCatalogo) {
        final locIds = await _descubrirAlmacenes(api);
        if (abortar()) return;

        if (locIds.isNotEmpty) {
          final resumenesPrevios = await CatalogoOffline.instancia.listarResumenes(uid);
          final faltaAlguno = locIds.any((id) => !resumenesPrevios.containsKey(id));
          final fotosIncompletas = locIds.any((id) => resumenesPrevios[id]?.fotosCortadasPorRed == true);

          if (catalogoVencido || faltaAlguno) {
            _fijarEtapa('Descargando almacenes del catálogo…', 0.64);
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
                _fijarEtapa('$nombre: ${p.detalle}', 0.64 + (base + paso) * 0.17);
              },
            );
            almacenesOk = resCat.length;
            await local.guardar('u${uid}_off_sync_catalogo_en', ahora().toIso8601String());
          } else {
            almacenesOk = locIds.length;
          }

          if (abortar()) return;

          if (catalogoVencido || faltaAlguno || fotosIncompletas) {
            _fijarEtapa('Descargando fotos nuevas del catálogo…', 0.81);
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
                _fijarEtapa('Fotos $nombre (${p.actual}/${p.total})', 0.81 + (base + paso) * 0.18);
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
        if (cobrosOk > 0) 'cobros',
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
      unawaited(DescargaSegundoPlano.instancia.terminar());
      notifyListeners();
    }
  }

  void _fijarEtapa(String texto, double p) {
    final acotado = p.clamp(0.0, 1.0);
    etapaActual = texto;
    progreso = acotado;
    notifyListeners();
    unawaited(DescargaSegundoPlano.instancia.actualizar(detalle: texto, progreso: acotado));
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
        Map<String, String>? query;
        switch (tipo) {
          case TipoFicha.pedido:
            if (aBool(f.snapshot['inhabilitada'])) continue;
            ruta = '/ajax/pedido';
            query = {'mensaje_id': '${m.id}'};
          case TipoFicha.cotizacion:
            ruta = '/ajax/cotizacion';
            query = {'mensaje_id': '${m.id}'};
          case TipoFicha.visita:
            ruta = '/ajax/visita';
            query = {'mensaje_id': '${m.id}'};
          case TipoFicha.tramite:
            ruta = '/ajax/ficha_info';
            query = {'mensaje_id': '${m.id}'};
          case TipoFicha.cobro:
            final cid = aInt(f.snapshot['id']) > 0 ? aInt(f.snapshot['id']) : f.entidadId;
            if (cid <= 0) continue;
            ruta = '/ajax/cobro';
            query = {'accion': 'detalle', 'id': '$cid'};
          default:
            continue;
        }
        final k = '$ruta:${query.values.join(',')}';
        if (vistos.add(k)) {
          fichas.add((ruta: ruta, query: query));
          if (fichas.length >= 16) break;
        }
      }
      if (fichas.length >= 16) break;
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
      await Future<void>.delayed(const Duration(milliseconds: 45));
    }
  }

  Future<int> _precargarPanelYTableros(
    Api api,
    Set<String> clavesHerr,
    bool esAdmin,
    bool Function() abortar,
  ) async {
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

    // Pedidos de Mi panel (alcances + fichas completas de los pedidos listados).
    if (panel.ve('pedidos')) {
      final idsPedidos = <int>{for (final p in panel.pedidos) if (p.id > 0) p.id};
      final alcances = <String>[
        'mios',
        if (aBool(panel.filtros['equipo'])) 'equipo',
        if (aBool(panel.filtros['bandeja'])) 'por_hacer',
      ];
      for (final alc in alcances) {
        if (abortar()) return count;
        try {
          final rp = exigirExito(await api.get('/mi-panel/datos', query: {
            'alcance': alc,
            'estado': panel.estado,
            'periodo': panel.periodo,
          }));
          final sub = MiPanel.fromJson(rp);
          for (final p in sub.pedidos) {
            if (p.id > 0) idsPedidos.add(p.id);
          }
        } on ApiError catch (e) {
          if (e.sinRed) {
            _cancelado = true;
            return count;
          }
        } catch (_) {}
      }
      for (final pid in idsPedidos.take(16)) {
        if (abortar()) return count;
        final q = {'pedido_id': '$pid', 'conv': '${panel.convPropia}'};
        if (await api.tieneCache('/ajax/pedido', query: q)) continue;
        try {
          await api.get('/ajax/pedido', query: q);
        } on ApiError catch (e) {
          if (e.sinRed) {
            _cancelado = true;
            return count;
          }
        } catch (_) {}
      }
    }
    if (abortar()) return count;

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

    // Proceso de facturación completo: portada + listas de cada paso + detalles de pedidos activos + devoluciones + rutas.
    if (panel.ve('proceso')) {
      try {
        final iniProc = exigirExito(await api.get('/mi-panel/proceso/inicio'));
        count++;
        final traslados = aBool(iniProc['traslados']);
        final convPropia = aInt(iniProc['conv_propia']) > 0 ? aInt(iniProc['conv_propia']) : panel.convPropia;
        final conteosProc = aMapa(iniProc['conteos']);
        if (iniProc['rutas_panel'] is Map && !abortar()) {
          try {
            await api.get('/mi-panel/rutas/panel');
          } on ApiError catch (e) {
            if (e.sinRed) rethrow;
          } catch (_) {}
        }
        final idsDetalleProc = <int>{};
        for (final paso in aListaDeMapas(iniProc['pasos'])) {
          if (abortar()) return count;
          final clavePaso = aTexto(paso['clave']);
          if (clavePaso.isEmpty) continue;
          final vistasPaso = aListaDeMapas(paso['vistas']);
          final cPaso = aMapa(conteosProc[clavePaso]);
          final vistasElegidas = <String>{};
          final inicial = _vistaInicialProceso(clavePaso, vistasPaso, cPaso, iniProc['rutas_panel']);
          if (inicial.isNotEmpty && inicial != 'rutas') vistasElegidas.add(inicial);
          for (final v in vistasPaso) {
            final cv = aTexto(v['clave']);
            if (cv.isNotEmpty && cv != 'rutas' && aInt(cPaso[cv]) > 0 && vistasElegidas.length < 2) {
              vistasElegidas.add(cv);
            }
          }
          for (final vClave in vistasElegidas) {
            if (abortar()) return count;
            try {
              final rd = exigirExito(await api.get('/mi-panel/proceso/datos', query: {
                'paso': clavePaso,
                'vista': vClave,
                'desde': '0',
                'periodo': 'todo',
                if (traslados) 'clase': 'todos',
              }));
              for (final p in aListaDeMapas(rd['pedidos'])) {
                if (aTexto(p['clase']) != 'traslado' && aInt(p['id']) > 0 && idsDetalleProc.length < 14) {
                  idsDetalleProc.add(aInt(p['id']));
                }
              }
            } on ApiError catch (e) {
              if (e.sinRed) rethrow;
            } catch (_) {}
          }
        }
        for (final pid in idsDetalleProc) {
          if (abortar()) return count;
          try {
            if (!await api.tieneCache('/mi-panel/proceso/$pid')) {
              await api.get('/mi-panel/proceso/$pid');
            }
            final qPed = {'pedido_id': '$pid', 'conv': '$convPropia'};
            if (!await api.tieneCache('/ajax/pedido', query: qPed)) {
              await api.get('/ajax/pedido', query: qPed);
            }
          } on ApiError catch (e) {
            if (e.sinRed) rethrow;
          } catch (_) {}
        }
        final dev = aMapa(iniProc['devoluciones']);
        if (dev.isNotEmpty && !abortar()) {
          final vDev = _vistaInicialDevoluciones(dev);
          if (vDev.isNotEmpty) {
            try {
              await api.get('/mi-panel/proceso/devoluciones/datos', query: {
                'vista': vDev,
                'desde': '0',
                'periodo': 'todo',
              });
            } on ApiError catch (e) {
              if (e.sinRed) rethrow;
            } catch (_) {}
          }
        }
      } on ApiError catch (e) {
        if (e.sinRed) {
          _cancelado = true;
          return count;
        }
      } catch (_) {}
    }
    if (abortar()) return count;

    // Conteo de inventario (herramienta ⊞ + panel + pestañas activas + tiendas para contar + detalles).
    final usaConteo = esAdmin || panel.ve('conteo') || clavesHerr.contains('conteo_inventario');
    if (usaConteo) {
      _fijarEtapa('Preparando conteos de inventario…', 0.24);
      final idsConteo = <int>{};
      try {
        final rHerr = exigirExito(await api.get('/mi-panel/conteo-inventario'));
        for (final c in aListaDeMapas(rHerr['abiertos'])) {
          if (aInt(c['id']) > 0) idsConteo.add(aInt(c['id']));
        }
        for (final c in aListaDeMapas(rHerr['de_otros'])) {
          if (aInt(c['id']) > 0) idsConteo.add(aInt(c['id']));
        }
      } on ApiError catch (e) {
        if (e.sinRed) {
          _cancelado = true;
          return count;
        }
      } catch (_) {}

      if (panel.ve('conteo') && !abortar()) {
        try {
          final rIni = exigirExito(await api.get('/mi-panel/conteos/inicio'));
          count++;
          for (final it in aListaDeMapas(rIni['items'])) {
            if (aInt(it['id']) > 0 && idsConteo.length < 10) idsConteo.add(aInt(it['id']));
          }
          final conteosTabs = aMapa(rIni['conteos']);
          final vistaActual = aTexto(rIni['vista']);
          for (final v in aListaDeMapas(rIni['vistas'])) {
            if (abortar()) return count;
            final cv = aTexto(v['clave']);
            if (cv.isEmpty) continue;
            if (aInt(conteosTabs[cv]) <= 0 && cv != 'contando' && cv != vistaActual) continue;
            try {
              final rd = exigirExito(await api.get('/mi-panel/conteos/datos', query: {'vista': cv}));
              for (final it in aListaDeMapas(rd['items'])) {
                if (aInt(it['id']) > 0 && idsConteo.length < 10) idsConteo.add(aInt(it['id']));
              }
            } on ApiError catch (e) {
              if (e.sinRed) rethrow;
            } catch (_) {}
          }
        } on ApiError catch (e) {
          if (e.sinRed) {
            _cancelado = true;
            return count;
          }
        } catch (_) {}
      }

      if (!abortar()) {
        for (final esp in const [false, true]) {
          if (abortar()) return count;
          try {
            await api.get('/mi-panel/conteos/contar', query: esp ? const {'especifico': '1'} : null);
          } on ApiError catch (e) {
            if (e.sinRed) {
              _cancelado = true;
              return count;
            }
          } catch (_) {}
        }
      }

      for (final cid in idsConteo.take(8)) {
        if (abortar()) return count;
        try {
          if (!await api.tieneCache('/mi-panel/conteos/$cid')) {
            await api.get('/mi-panel/conteos/$cid');
          }
          if (!await api.tieneCache('/mi-panel/conteos/contar/$cid')) {
            await api.get('/mi-panel/conteos/contar/$cid');
          }
        } on ApiError catch (e) {
          if (e.sinRed) {
            _cancelado = true;
            return count;
          }
        } catch (_) {}
      }
    }
    if (abortar()) return count;

    // Control diario de vehículo y flota (herramienta ⊞ + bitácora del día + avisos + vehículos).
    final usaVehiculos = esAdmin ||
        panel.ve('checkin_diario') ||
        panel.ve('vehiculos') ||
        _tieneAlguna(clavesHerr, const {'checkin_diario', 'checkin_vehiculos'});
    if (usaVehiculos) {
      _fijarEtapa('Preparando control diario de vehículos…', 0.29);
      try {
        await api.get('/checkin-diario/inicio', query: const {'conv': '0'});
      } on ApiError catch (e) {
        if (e.sinRed) {
          _cancelado = true;
          return count;
        }
      } catch (_) {}

      if (panel.ve('checkin_diario') && !abortar()) {
        try {
          final iniCd = exigirExito(await api.get('/mi-panel/checkin-diario/inicio'));
          count++;
          final hoyCd = aTexto(iniCd['hoy']).trim();
          if (!abortar()) {
            await api.get('/mi-panel/checkin-diario/bitacora', query: hoyCd.isNotEmpty ? {'fecha': hoyCd} : null);
          }
          if (hoyCd.isNotEmpty && !abortar()) {
            await api.get('/mi-panel/checkin-diario/bitacora');
          }
          if (!abortar()) {
            await api.get('/mi-panel/checkin-diario/dia', query: hoyCd.isNotEmpty ? {'fecha': hoyCd} : null);
          }
          if (hoyCd.isNotEmpty && !abortar()) {
            await api.get('/mi-panel/checkin-diario/datos', query: {'desde': hoyCd, 'hasta': hoyCd, 'vehiculo': '0'});
          }
          if (!abortar()) {
            await api.get('/mi-panel/checkin-diario/avisos');
          }
        } on ApiError catch (e) {
          if (e.sinRed) {
            _cancelado = true;
            return count;
          }
        } catch (_) {}
      }

      if (panel.ve('vehiculos') && !abortar()) {
        try {
          await api.get('/mi-panel/vehiculos/inicio');
          if (!abortar()) await api.get('/mi-panel/vehiculos/flota');
          count++;
        } on ApiError catch (e) {
          if (e.sinRed) {
            _cancelado = true;
            return count;
          }
        } catch (_) {}
      }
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

  static String _vistaInicialProceso(
    String clave,
    List<Map<String, dynamic>> todas,
    Map<String, dynamic> c,
    dynamic panelRutas,
  ) {
    var vistas = todas;
    if (clave == 'ruta' && panelRutas is Map) {
      final dejar = ((panelRutas['vistas'] as List?) ?? const []).map((v) => '$v').toSet();
      vistas = [
        {'clave': 'rutas', 'nombre': 'Rutas'},
        ...todas.where((v) => dejar.contains(aTexto(v['clave']))),
      ];
    }
    if (vistas.isEmpty) return '';
    bool tiene(String k) => vistas.any((v) => aTexto(v['clave']) == k);
    if (clave == 'facturacion' && aInt(c['por_facturar']) == 0 && aInt(c['devueltos']) > 0 && tiene('devueltos')) {
      return 'devueltos';
    }
    if (clave == 'predespacho' && aInt(c['por_preparar']) == 0 && aInt(c['devueltos']) > 0 && tiene('devueltos')) {
      return 'devueltos';
    }
    if (clave == 'verificacion' && aInt(c['por_verificar']) == 0 && aInt(c['por_asignar']) > 0 && tiene('por_asignar')) {
      return 'por_asignar';
    }
    return aTexto(vistas.first['clave']);
  }

  static String _vistaInicialDevoluciones(Map<String, dynamic> dev) {
    final vistas = aListaDeMapas(dev['vistas']);
    if (vistas.isEmpty) return '';
    final mias = aMapa(dev['mias']);
    final conteos = aMapa(dev['conteos']);
    for (final v in vistas) {
      if (aInt(mias[aTexto(v['clave'])]) > 0) return aTexto(v['clave']);
    }
    for (final v in vistas) {
      if (!aBool(v['hecho']) && aInt(conteos[aTexto(v['clave'])]) > 0) return aTexto(v['clave']);
    }
    return aTexto(vistas.first['clave']);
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
