import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/cierre_cajas.dart' show CierrePantalla;
import '../pantallas/cuadrar_caja.dart' show abrirCuadrarCaja;
import '../pantallas/mi_cierre_caja.dart' show abrirDetalleMiCierre;
import 'abrir_archivo.dart';
import 'apariencia.dart';
import 'cierre_caja_comun.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;
import 'galeria_soportes.dart';

/// La ficha de Cierre de Caja en el chat: combina el snapshot guardado en el mensaje con el estado en vivo de
/// `GET /caja-tienda/chat/estados?ids=...` (por lotes) para mostrar pasos, devolución activa, desglose por formas de
/// pago, galería de soportes, historial y botones directos de acción según los permisos de quien mira.
class TarjetaCierreCaja extends StatefulWidget {
  const TarjetaCierreCaja({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  static final _cache = <int, ({DateTime cuando, String? token, Map<String, dynamic> datos})>{};
  static final _pendientes = <int>{};
  static final _enCurso = <int>{};
  static final _avisar = StreamController<void>.broadcast();
  static bool _programado = false;
  static Api? _api;
  static const _ttl = Duration(seconds: 20);

  /// Invalida caché de un cierre y vuelve a pedir su estado vivo (p. ej. al volver desde `CierrePantalla`).
  static void refrescar(Api api, int id) {
    if (id <= 0) return;
    _cache.remove(id);
    _pedir(api, id, otraVez: true);
  }

  /// Limpia la caché estática entre pruebas de widgets.
  @visibleForTesting
  static void limpiarCache() {
    _cache.clear();
    _pendientes.clear();
    _enCurso.clear();
    _programado = false;
    _api = null;
  }

  static Map<String, dynamic>? _deCache(Api api, int id) {
    final h = _cache[id];
    return h != null && h.token == api.token ? h.datos : null;
  }

  static void _pedir(Api api, int id, {bool otraVez = false}) {
    if (id <= 0) return;
    final h = _cache[id];
    if (!otraVez && h != null && h.token == api.token && DateTime.now().difference(h.cuando) < _ttl) return;
    if (!otraVez && _enCurso.contains(id)) return;
    _api = api;
    _pendientes.add(id);
    if (_programado) return;
    _programado = true;
    scheduleMicrotask(_ejecutarLote);
  }

  static Future<void> _ejecutarLote() async {
    _programado = false;
    final api = _api;
    if (api == null || _pendientes.isEmpty) return;
    final token = api.token;
    final todos = _pendientes.toList();
    _pendientes.clear();
    for (var i = 0; i < todos.length; i += 60) {
      final ids = todos.skip(i).take(60).toList();
      _enCurso.addAll(ids);
      try {
        final r = exigirExito(await api.get('/caja-tienda/chat/estados', query: {'ids': ids.join(',')}));
        final estados = aMapa(r['estados']);
        final ahora = DateTime.now();
        for (final id in ids) {
          final f = estados['$id'];
          if (f is Map) {
            _cache[id] = (cuando: ahora, token: token, datos: Map<String, dynamic>.from(f));
          }
        }
        _avisar.add(null);
      } on ApiError {
        // Sin red o en entorno sin mock la tarjeta muestra su snapshot sin interrumpir el chat.
      } catch (_) {
        // Fallback silencioso ante errores de transporte en pruebas.
      } finally {
        _enCurso.removeAll(ids);
      }
    }
  }

  @override
  State<TarjetaCierreCaja> createState() => _TarjetaCierreCajaState();
}

class _TarjetaCierreCajaState extends State<TarjetaCierreCaja> {
  StreamSubscription<void>? _escucha;

  int get _id {
    final s = widget.ficha.snapshot;
    final sid = aInt(s['id']);
    return sid > 0 ? sid : widget.ficha.entidadId;
  }

  @override
  void initState() {
    super.initState();
    _escucha = TarjetaCierreCaja._avisar.stream.listen((_) {
      if (mounted) setState(() {});
    });
    TarjetaCierreCaja._pedir(widget.c.api, _id);
  }

  @override
  void didUpdateWidget(TarjetaCierreCaja oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldId = aInt(oldWidget.ficha.snapshot['id']) > 0 ? aInt(oldWidget.ficha.snapshot['id']) : oldWidget.ficha.entidadId;
    if (oldId != _id || oldWidget.c.api != widget.c.api) {
      TarjetaCierreCaja._pedir(widget.c.api, _id);
    }
  }

  @override
  void dispose() {
    _escucha?.cancel();
    super.dispose();
  }

  static Color _colorDif(String clase) => switch (clase) {
        'ok' => const Color(0xFF15803D),
        'aviso' => const Color(0xFFB45309),
        'mal' => const Color(0xFFDC2626),
        _ => pal.tinta,
      };

  static const _gruposOrden = [
    ('dolares', 'En dólares'),
    ('bolivares', 'En bolívares'),
    ('ajustes', 'Ajustes'),
  ];

  Future<void> _abrirCierre(int id) async {
    final api = widget.c.api;
    final alCambiar = widget.c.alCambiar;
    final msg = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => CierrePantalla(api: api, id: id, conv: widget.c.conv)),
    );
    if (!mounted) return;
    TarjetaCierreCaja.refrescar(api, id);
    if (msg != null) {
      avisoCorto(context, msg);
      alCambiar?.call();
    }
  }

  Future<void> _abrirCuadrar(int id) async {
    final api = widget.c.api;
    final alCambiar = widget.c.alCambiar;
    final msg = await abrirCuadrarCaja(context, api: api, cierreId: id);
    if (!mounted) return;
    TarjetaCierreCaja.refrescar(api, id);
    if (msg != null) {
      avisoCorto(context, msg);
      alCambiar?.call();
    }
  }

  Future<void> _abrirMiCierre(int id) async {
    final api = widget.c.api;
    final alCambiar = widget.c.alCambiar;
    final msg = await abrirDetalleMiCierre(context, api: api, cierreId: id);
    if (!mounted) return;
    TarjetaCierreCaja.refrescar(api, id);
    if (msg != null) {
      avisoCorto(context, msg);
      alCambiar?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.ficha.snapshot;
    final e = _id > 0 ? TarjetaCierreCaja._deCache(widget.c.api, _id) : null;

    final evento = txt(a, 'formato') == 'evento';
    final eliminado = e != null ? aBool(e['eliminado']) : (evento && aBool(a['eliminado']));
    final devuelto = e != null ? (aBool(e['devuelto']) || txt(e, 'estado_clave') == 'devuelto') : txt(a, 'evento') == 'devuelto';
    final verificado = e != null && aBool(e['verificado']);
    final recibido = e != null && aBool(e['recibido']);

    final Color fondo = eliminado
        ? const Color(0xFF64748B)
        : (verificado && !evento
            ? const Color(0xFF0F766E)
            : (evento ? (aColor(a['color_cab']) ?? const Color(0xFF334155)) : (devuelto ? const Color(0xFFC2410C) : const Color(0xFF15803D))));
    final emoji = eliminado ? '🗑️' : (evento ? (txt(a, 'emoji').isEmpty ? '🧾' : txt(a, 'emoji')) : (devuelto ? '↩️' : '✅'));
    final titulo = (eliminado ? 'Cierre eliminado' : (txt(a, 'titulo').isEmpty ? 'Cierre de caja' : txt(a, 'titulo'))).toUpperCase();
    final idStr = _id > 0 ? '$_id' : txt(a, 'id');

    final operaciones = (e != null && txt(e, 'operaciones').isNotEmpty) ? txt(e, 'operaciones') : txt(a, 'operaciones');
    final total = (e != null && txt(e, 'total').isNotEmpty) ? txt(e, 'total') : txt(a, 'total');
    final diferencia = (e != null && txt(e, 'diferencia').isNotEmpty) ? txt(e, 'diferencia') : txt(a, 'diferencia');
    final colorDif = (e != null && txt(e, 'color').isNotEmpty) ? txt(e, 'color') : txt(a, 'color');
    final conFaltante = e != null ? aBool(e['con_faltante']) : aBool(a['con_faltante']);
    final faltante = (e != null && txt(e, 'faltante').isNotEmpty) ? txt(e, 'faltante') : txt(a, 'faltante');

    final estadoClave = e != null ? txt(e, 'estado_clave') : txt(a, 'estado_clave');
    final estadoLabel = (e != null && txt(e, 'estado').isNotEmpty) ? txt(e, 'estado') : txt(a, 'estado');
    final sufijoEstado = e == null
        ? null
        : (verificado && txt(e, 'verificado_por').isNotEmpty
            ? '· ${txt(e, 'verificado_por')}'
            : (recibido && txt(e, 'recibido_por').isNotEmpty ? '· ${txt(e, 'recibido_por')}' : null));

    final pasos = aListaDeMapas(e?['pasos']).isNotEmpty ? aListaDeMapas(e?['pasos']) : aListaDeMapas(a['pasos']);
    final devActiva = e != null && e['devolucion_activa'] is Map ? aMapa(e['devolucion_activa']) : null;
    final historial = aListaDeMapas(e?['historial']);

    final sub = [
      txt(a, 'cajero'),
      '${txt(a, 'dia').isEmpty ? '' : '${txt(a, 'dia')} '}${txt(a, 'fecha')}'.trim(),
      if (idStr.isNotEmpty) 'Cierre #$idStr',
      if (evento) txt(a, 'tipo'),
    ].where((x) => x.isNotEmpty).join(' · ');

    // Desglose: revisar si es una tarjeta de revisión clásica (`ok` en los campos del snapshot) o desglose de formas de pago.
    final cajasSnap = aListaDeMapas(a['cajas']);
    final esRevisionClasica = !evento && cajasSnap.any((k) => aListaDeMapas(k['campos']).any((x) => x.containsKey('ok')));
    final cajasLive = aListaDeMapas(e?['cajas']);
    final cajasDesglose = cajasLive.isNotEmpty ? cajasLive : cajasSnap;

    final revisado = <Widget>[];
    final malos = <Widget>[];
    if (esRevisionClasica) {
      final varias = cajasSnap.length > 1;
      for (final k in cajasSnap) {
        final pre = varias ? '${txt(k, 'tienda')} — ' : '';
        if (varias) {
          revisado.add(Padding(
            padding: const EdgeInsets.only(top: 7, bottom: 2),
            child: Text(
              '${txt(k, 'tienda')}${aInt(k['numero']) > 1 ? ' · caja ${txt(k, 'numero')}' : ''}',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.tinta),
            ),
          ));
        }
        for (final x in aListaDeMapas(k['campos'])) {
          final ok = aBool(x['ok']);
          revisado.add(_filaRevision(ok: ok, etiqueta: txt(x, 'e'), valor: txt(x, 'v')));
          if (!ok) malos.add(_filaRevision(ok: false, etiqueta: '$pre${txt(x, 'e')}', valor: txt(x, 'v')));
        }
        for (final x in aListaDeMapas(k['soportes'])) {
          final ok = aBool(x['ok']);
          revisado.add(_filaRevision(ok: ok, etiqueta: 'Soporte ${txt(x, 'e')}${ok ? '' : ' · rechazado'}'));
          if (!ok) malos.add(_filaRevision(ok: false, etiqueta: '${pre}Soporte ${txt(x, 'e')} · rechazado'));
        }
      }
    }

    final nSop = aInt(a['n_soportes']);
    final resumen = '${aInt(a['n_ok'])} de ${aInt(a['n_campos'])} campos ✓${nSop > 0 ? ' · ${nSop - aInt(a['n_rech'])} de $nSop soportes ✓' : ''}';

    // Soportes en galería desde vivo o snapshot.
    final soportesRaw = _recogerSoportes(e, a, cajasDesglose);
    final vueltosApiBanesco = _extraerVueltosApiBanesco(esRevisionClasica ? const [] : cajasDesglose);

    // Botones de acción en vivo.
    final conBotones = !widget.c.enHilo && _id > 0 && e != null && !eliminado;
    final puedeRecibir = conBotones && aBool(e['puede_recibir']);
    final puedeVerificar = conBotones && !puedeRecibir && aBool(e['puede_verificar']);
    final puedeAbrir = conBotones && !puedeRecibir && !puedeVerificar && aBool(e['puede_abrir_herramienta']);
    final puedeCuadrar = conBotones && aBool(e['puede_cuadrar']);
    final puedeMiCierre = conBotones && !puedeCuadrar && aBool(e['puede_mi_cierre']) && !aBool(e['puede_abrir_herramienta']);

    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Opacity(
        opacity: eliminado ? 0.78 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: pal.claro(fondo),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(
                '$emoji $titulo',
                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(txt(a, 'tiendas').isEmpty ? 'Cierre #$idStr' : txt(a, 'tiendas'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                  if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                  if (evento && txt(a, 'detalle').isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 7), child: Text(txt(a, 'detalle'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta))),
                  if (pasos.isNotEmpty) PasosCierreCaja(pasos: pasos, compacto: true),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        _Cifra('Operac.', operaciones),
                        const SizedBox(width: 6),
                        _Cifra('Cobrado', total),
                        const SizedBox(width: 6),
                        _Cifra('Dif.', diferencia, color: _colorDif(colorDif)),
                      ],
                    ),
                  ),
                  if (conFaltante)
                    Container(
                      key: const ValueKey('cierre_con_faltante'),
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: pal.claro(const Color(0xFFFEF2F2)),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
                      ),
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(
                            text: '⚠️ Recibido con faltante${faltante.isEmpty ? '' : ' de \$ $faltante'}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const TextSpan(text: ' · Lo asume la tienda'),
                        ]),
                        style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFFB91C1C))),
                      ),
                    ),
                  if (estadoLabel.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ChipEstadoCierre(
                        clave: estadoClave.isEmpty ? (evento ? 'por_recibir' : 'recibido') : estadoClave,
                        etiqueta: estadoLabel,
                        sufijo: sufijoEstado,
                      ),
                    ),
                  if (e != null && aBool(e['dia_firmado']) && !verificado && recibido)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '🔒 Día firmado en Flujo de caja',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB45309))),
                      ),
                    ),
                  if (devActiva != null && !eliminado) _cajaDevolucionActiva(devActiva),
                  if (vueltosApiBanesco.isNotEmpty) _cajaVueltoApiBanesco(vueltosApiBanesco),
                  if (esRevisionClasica) ...[
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text(resumen, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF334155))))),
                    if (devuelto && malos.isNotEmpty) ...[_tituloSeccion('Por corregir', color: const Color(0xFFDC2626)), ...malos],
                    if (revisado.isNotEmpty)
                      devuelto ? _Plegable(titulo: 'Ver toda la revisión', hijos: revisado) : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_tituloSeccion('Lo revisado'), ...revisado]),
                  ],
                  if (evento && aListaDeMapas(a['cambios']).isNotEmpty) ...[
                    _tituloSeccion('Lo que cambió'),
                    for (final x in aListaDeMapas(a['cambios'])) _filaCambio(x),
                  ],
                  if (!esRevisionClasica && cajasDesglose.isNotEmpty) _desgloseCajas(cajasDesglose),
                  if (soportesRaw.isNotEmpty) ...[
                    _tituloSeccion('Soportes (${soportesRaw.length})'),
                    const SizedBox(height: 4),
                    GaleriaSoportes(
                      titulo: 'Soporte',
                      soportes: [
                        for (final s in soportesRaw)
                          _mapearSoporte(context, s),
                      ],
                    ),
                  ],
                  if (historial.isNotEmpty)
                    HistorialCierreCaja(
                      historial: historial,
                      colapsable: true,
                      inicialmenteAbierto: historial.length <= 3,
                    ),
                  if (txt(a, 'observacion').isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
                      child: Text('📝 ${txt(a, 'observacion')}', style: TextStyle(fontSize: 12, color: pal.tinta2)),
                    ),
                  if (!evento && txt(a, 'instruccion').isNotEmpty && !conFaltante)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(color: pal.claro(const Color(0xFFFFF7ED)), borderRadius: BorderRadius.circular(8)),
                      child: Text(txt(a, 'instruccion'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF9A3412)))),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 9),
                    child: Text.rich(TextSpan(
                      style: TextStyle(fontSize: 11.5, color: pal.gris),
                      children: [
                        if (!evento) const TextSpan(text: 'Revisó '),
                        if (txt(a, 'quien').isNotEmpty) TextSpan(text: txt(a, 'quien'), style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                        TextSpan(text: '${txt(a, 'quien').isNotEmpty || !evento ? ' · ' : ''}${txt(a, 'cuando')}'),
                      ],
                    )),
                  ),
                  if (puedeRecibir || puedeVerificar || puedeAbrir) ...[
                    const SizedBox(height: 8),
                    if (puedeRecibir)
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () => _abrirCierre(_id),
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF15803D), minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12)),
                          child: const Text('✓ Recibir caja', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                      )
                    else if (puedeVerificar)
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () => _abrirCierre(_id),
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E), minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12)),
                          child: const Text('✓ Verificar caja', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                      )
                    else
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: () => _abrirCierre(_id),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: pal.oscuro(devuelto ? const Color(0xFFC2410C) : (verificado ? const Color(0xFF0F766E) : pal.azulPrimario)),
                            side: BorderSide(color: pal.borde),
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: Text(
                            devuelto ? '↩ Ver devolución' : (verificado ? '✓ Caja verificada' : '🧾 Abrir caja'),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                  if (puedeCuadrar || puedeMiCierre) ...[
                    const SizedBox(height: 8),
                    if (puedeCuadrar)
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: ValueKey('btn_cuadrar_caja_$_id'),
                          onPressed: () => _abrirCuadrar(_id),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFEA580C),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: const Text('🔧 Cuadrar caja', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                      )
                    else
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          key: ValueKey('btn_ver_mi_cierre_$_id'),
                          onPressed: () => _abrirMiCierre(_id),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: pal.oscuro(const Color(0xFF0F766E)),
                            side: BorderSide(color: pal.borde),
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: const Text('🏪 Ver mi cierre', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                      ),
                  ],
                  if (txt(a, 'link').isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => abrirEnlace(context, urlDelSitio(txt(a, 'link'))),
                        style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                        child: const Text('Ver detalle ↗', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  widget.comentar,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _recogerSoportes(Map<String, dynamic>? e, Map<String, dynamic> a, List<Map<String, dynamic>> cajas) {
    final sLive = aListaDeMapas(e?['soportes']);
    if (sLive.isNotEmpty) return sLive;
    final sSnap = aListaDeMapas(a['soportes']);
    if (sSnap.isNotEmpty) return sSnap;
    final recogidos = <Map<String, dynamic>>[];
    for (final k in cajas) {
      for (final s in aListaDeMapas(k['soportes'])) {
        if (txt(s, 'url').isNotEmpty) recogidos.add(s);
      }
    }
    return recogidos;
  }

  Soporte _mapearSoporte(BuildContext context, Map<String, dynamic> s) {
    final raw = txt(s, 'url');
    final url = raw.isEmpty ? '' : urlDelSitio(raw);
    final pdf = aBool(s['pdf']) || (url.isNotEmpty && esPdf(url));
    return Soporte(
      imagen: (!pdf && url.isNotEmpty) ? NetworkImage(url) : null,
      pdf: pdf,
      alAbrirAparte: url.isEmpty ? null : () => abrirEnlace(context, url),
    );
  }

  Widget _cajaDevolucionActiva(Map<String, dynamic> dev) {
    final por = txt(dev, 'por');
    final en = txt(dev, 'en');
    final obs = txt(dev, 'observacion');
    final items = dev['items'] is List ? (dev['items'] as List).map(aTexto).where((x) => x.isNotEmpty).toList() : const <String>[];
    final meta = [if (por.isNotEmpty) 'por $por', if (en.isNotEmpty) en].join(' · ');

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFFFF7ED)),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: pal.claro(const Color(0xFFFDBA74))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '↩️ Devuelto para corrección${meta.isEmpty ? '' : ' $meta'}',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFFC2410C))),
          ),
          if (obs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('«$obs»', style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF9A3412)))),
            ),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('• $item', style: TextStyle(fontSize: 11.5, color: pal.oscuro(const Color(0xFF9A3412)))),
            ),
        ],
      ),
    );
  }

  List<({String tienda, String valor})> _extraerVueltosApiBanesco(List<Map<String, dynamic>> cajas) {
    final out = <({String tienda, String valor})>[];
    for (final k in cajas) {
      final tienda = txt(k, 'tienda');
      for (final f in aListaDeMapas(k['campos'])) {
        if (txt(f, 'c') == 'vuelto_bs:pago_movil_banesco_bs' && txt(f, 'v').isNotEmpty) {
          out.add((tienda: tienda, valor: txt(f, 'v')));
        }
      }
    }
    return out;
  }

  Widget _cajaVueltoApiBanesco(List<({String tienda, String valor})> items) {
    final varias = items.length > 1;
    return Container(
      key: const ValueKey('cierre_vuelto_api_banesco'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFF0F9FF)),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: pal.claro(const Color(0xFF7DD3FC))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '🏦 Vuelto por API Banesco (Pago Móvil)',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF0369A1))),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Enviado desde el POS · se descuenta del total',
                      style: TextStyle(fontSize: 11, color: pal.oscuro(const Color(0xFF0C4A6E))),
                    ),
                  ],
                ),
              ),
              if (!varias) ...[
                const SizedBox(width: 8),
                Text(
                  items.first.valor,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: pal.oscuro(const Color(0xFF0C4A6E)),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
          if (varias) ...[
            const SizedBox(height: 5),
            for (final it in items)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        it.tienda.isEmpty ? 'Caja' : it.tienda,
                        style: TextStyle(fontSize: 11.5, color: pal.oscuro(const Color(0xFF0C4A6E))),
                      ),
                    ),
                    Text(
                      it.valor,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: pal.oscuro(const Color(0xFF0C4A6E)),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _desgloseCajas(List<Map<String, dynamic>> cajas) {
    final conCampos = cajas.any((k) => aListaDeMapas(k['campos']).isNotEmpty);
    if (!conCampos) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tituloSeccion('Cajas'),
          for (final k in cajas)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
              decoration: BoxDecoration(
                color: aBool(k['esta']) ? pal.claro(const Color(0xFFEFF6FF)) : null,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 16,
                    child: Text(
                      aBool(k['guardada']) ? '✓' : '○',
                      style: TextStyle(fontWeight: FontWeight.w800, color: aBool(k['guardada']) ? pal.oscuro(const Color(0xFF16A34A)) : pal.gris2),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${txt(k, 'tienda')}${aInt(k['numero']) > 1 ? ' · caja ${txt(k, 'numero')}' : ''}${aBool(k['guardada']) ? '' : ' · sin guardar'}',
                      style: TextStyle(fontSize: 12, color: aBool(k['guardada']) ? pal.tinta2 : pal.gris2),
                    ),
                  ),
                  if (aBool(k['guardada']))
                    Text(
                      '\$ ${txt(k, 'cobrado').isEmpty ? '0,00' : txt(k, 'cobrado')}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
                    ),
                ],
              ),
            ),
        ],
      );
    }

    final hijos = <Widget>[];
    final varias = cajas.length > 1;
    var totalLineas = 0;
    for (final k in cajas) {
      final campos = aListaDeMapas(k['campos']);
      totalLineas += campos.length;
      if (varias || txt(k, 'observacion').isNotEmpty) {
        hijos.add(Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${txt(k, 'tienda')}${aInt(k['numero']) > 1 ? ' · Caja ${txt(k, 'numero')}' : ''}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.tinta),
                ),
              ),
              if (txt(k, 'cobrado').isNotEmpty)
                Text('\$ ${txt(k, 'cobrado')}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
            ],
          ),
        ));
      }
      if (txt(k, 'observacion').isNotEmpty) {
        hijos.add(Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Text('Nota: ${txt(k, 'observacion')}', style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: pal.gris)),
        ));
      }
      final porGrupo = <String, List<Map<String, dynamic>>>{};
      for (final f in campos) {
        if (txt(f, 'c') == 'vuelto_bs:pago_movil_banesco_bs') continue;
        porGrupo.putIfAbsent(txt(f, 'g'), () => []).add(f);
      }
      final ops = porGrupo['operaciones'] ?? const [];
      if (ops.isNotEmpty) {
        hijos.add(Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 4, bottom: 2),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(6)),
          child: Wrap(
            spacing: 10,
            runSpacing: 2,
            children: [
              for (final op in ops)
                Text('${txt(op, 'e')}: ${txt(op, 'v')}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.tinta2)),
            ],
          ),
        ));
      }
      for (final g in _gruposOrden) {
        final lista = porGrupo[g.$1];
        if (lista == null || lista.isEmpty) continue;
        hijos.add(Padding(
          padding: const EdgeInsets.only(top: 5, bottom: 2),
          child: Text(g.$2.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: pal.gris, letterSpacing: 0.3)),
        ));
        for (final f in lista) {
          hijos.add(Container(
            padding: const EdgeInsets.symmetric(vertical: 3),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(const Color(0xFFEEF2F7))))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(txt(f, 'e'), style: TextStyle(fontSize: 12, color: pal.tinta2))),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 135),
                  child: Text(txt(f, 'v'), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                ),
              ],
            ),
          ));
        }
      }
    }

    return _Plegable(
      titulo: 'Formas de pago y cobros',
      hijos: hijos,
      inicialmenteAbierto: totalLineas <= 6,
    );
  }

  Widget _tituloSeccion(String texto, {Color? color}) => Padding(
        padding: const EdgeInsets.only(top: 9, bottom: 3),
        child: Text(texto.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(color ?? pal.gris), letterSpacing: 0.3)),
      );

  Widget _filaRevision({required bool ok, required String etiqueta, String valor = ''}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(const Color(0xFFEEF2F7))))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 16,
              child: Text(ok ? '✓' : '✕', style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(ok ? const Color(0xFF16A34A) : const Color(0xFFDC2626)))),
            ),
            Expanded(
              child: Text(etiqueta, style: TextStyle(fontSize: 12, color: pal.oscuro(ok ? pal.tinta2 : const Color(0xFFDC2626)))),
            ),
            if (valor.isNotEmpty) ...[
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(valor, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
              ),
            ],
          ],
        ),
      );

  Widget _filaCambio(Map<String, dynamic> x) {
    final et = txt(x, 'que');
    final antes = txt(x, 'antes').isEmpty ? '—' : txt(x, 'antes');
    final despues = txt(x, 'despues').isEmpty ? '—' : txt(x, 'despues');
    final plano = '$antes → $despues';
    final bloque = esDatoLargoFicha(et, plano);
    return FilaDatoFicha(
      etiqueta: et,
      valorTexto: plano,
      estiloEtiqueta: TextStyle(fontSize: 12, color: pal.tinta2, height: 1.3),
      estiloValor: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.35, fontFeatures: [FontFeature.tabularFigures()]),
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      valorWidget: Text.rich(
        TextSpan(
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta),
          children: [
            TextSpan(
              text: antes,
              style: TextStyle(color: pal.gris2, fontWeight: FontWeight.w600, decoration: TextDecoration.lineThrough),
            ),
            TextSpan(text: ' → $despues'),
          ],
        ),
        textAlign: bloque ? TextAlign.left : TextAlign.right,
      ),
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra(this.etiqueta, this.valor, {Color? color}) : _color = color;

  final String etiqueta;
  final String valor;
  final Color? _color;

  Color get color => _color ?? pal.tinta;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(color: pal.rayaSuave, borderRadius: BorderRadius.circular(8)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(etiqueta.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: pal.gris)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                '\$ ${valor.isEmpty ? '0,00' : valor}',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(color), fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Plegable extends StatefulWidget {
  const _Plegable({required this.titulo, required this.hijos, this.inicialmenteAbierto = false});

  final String titulo;
  final List<Widget> hijos;
  final bool inicialmenteAbierto;

  @override
  State<_Plegable> createState() => _PlegableState();
}

class _PlegableState extends State<_Plegable> {
  late bool _abierto = widget.inicialmenteAbierto;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _abierto = !_abierto),
          child: Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text('${_abierto ? '▾' : '▸'} ${widget.titulo}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.azulPrimario)),
          ),
        ),
        if (_abierto) ...widget.hijos,
      ],
    );
  }
}
