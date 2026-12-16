import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/entregas_ghm.dart'
    show EntregasGhmPantalla, abrirGaleriaEntregaGhm, leerFotosEntregaGhm, pedirYConfirmarEntregaGhm;
import 'apariencia.dart';
import 'checkin_equipos_comun.dart' show CaraColaborador;
import 'ficha_comun.dart' show FotoDeRed, txt;
import 'ficha_tarjetas.dart' show ContextoFicha;

/// Sincronizador por lotes (`GET /entregas-ghm/estado-tarjetas?ids=1,2,3`, igual a `public/chat-entrega-ghm.js`)
/// para actualizar en vivo el estado (`entregada` / `recibida`) y saber si quien mira tiene `puede_confirmar`.
class ColaEstadoEntregasGhm {
  ColaEstadoEntregasGhm(this.api);

  final Api api;
  final Set<int> _cola = {};
  final Map<int, Map<String, dynamic>> _snapshots = {};
  final Set<VoidCallback> _oyentes = {};
  Timer? _timer;

  static final Expando<ColaEstadoEntregasGhm> _porApi =
      Expando<ColaEstadoEntregasGhm>('cola_estado_entregas_ghm');

  static ColaEstadoEntregasGhm de(Api api) {
    var inst = _porApi[api];
    if (inst == null) {
      inst = ColaEstadoEntregasGhm(api);
      _porApi[api] = inst;
    }
    return inst;
  }

  Map<String, dynamic>? snapshotDe(int id) => _snapshots[id];

  void guardarSnapshot(int id, Map<String, dynamic> snap) {
    if (id <= 0) return;
    _snapshots[id] = snap;
    for (final fn in List<VoidCallback>.of(_oyentes)) {
      fn();
    }
  }

  void suscribir(int id, VoidCallback oyente) {
    _oyentes.add(oyente);
    if (id > 0) {
      _cola.add(id);
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 140), _despachar);
    }
  }

  void desuscribir(VoidCallback oyente) {
    _oyentes.remove(oyente);
  }

  Future<void> _despachar() async {
    if (_cola.isEmpty) return;
    final ids = _cola.take(50).toList();
    _cola.removeAll(ids);
    try {
      final r = await api.get('/entregas-ghm/estado-tarjetas', query: {'ids': ids.join(',')});
      if (!aBool(r['ok'])) return;
      final items = aMapa(r['items']);
      for (final e in items.entries) {
        final k = int.tryParse(e.key) ?? 0;
        if (k > 0 && e.value is Map) {
          _snapshots[k] = aMapa(e.value);
        }
      }
      for (final fn in List<VoidCallback>.of(_oyentes)) {
        fn();
      }
    } catch (_) {}
  }
}

/// Ficha interactiva en el chat para `entidad_tipo == 'entrega_ghm'` / `clave == 'hacer_entrega'`
/// (Grupo restringido «Entregas GHM»).
class TarjetaEntregaGhm extends StatefulWidget {
  const TarjetaEntregaGhm({
    super.key,
    required this.ficha,
    required this.c,
  });

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  State<TarjetaEntregaGhm> createState() => _TarjetaEntregaGhmState();
}

class _TarjetaEntregaGhmState extends State<TarjetaEntregaGhm> {
  late ColaEstadoEntregasGhm _sinc;

  int get _id {
    final eId = aInt(widget.ficha.snapshot['entrega_id']);
    if (eId > 0) return eId;
    final sId = aInt(widget.ficha.snapshot['id']);
    if (sId > 0) return sId;
    return widget.ficha.entidadId;
  }

  @override
  void initState() {
    super.initState();
    _sinc = ColaEstadoEntregasGhm.de(widget.c.api);
    _sinc.suscribir(_id, _alSincronizar);
  }

  @override
  void didUpdateWidget(covariant TarjetaEntregaGhm old) {
    super.didUpdateWidget(old);
    if (old.c.api != widget.c.api || old.ficha.entidadId != widget.ficha.entidadId) {
      _sinc.desuscribir(_alSincronizar);
      _sinc = ColaEstadoEntregasGhm.de(widget.c.api);
      _sinc.suscribir(_id, _alSincronizar);
    }
  }

  @override
  void dispose() {
    _sinc.desuscribir(_alSincronizar);
    super.dispose();
  }

  void _alSincronizar() {
    if (mounted) setState(() {});
  }

  Map<String, dynamic> get _snap => _sinc.snapshotDe(_id) ?? widget.ficha.snapshot;

  bool _puedeConfirmar(Map<String, dynamic> s) {
    if (txt(s, 'estado') == 'recibida') return false;
    if (s.containsKey('puede_confirmar')) return aBool(s['puede_confirmar']);
    final paraUserId = aInt(s['para_user_id']);
    return widget.c.miId > 0 && paraUserId > 0 && widget.c.miId == paraUserId;
  }

  Future<void> _confirmar() async {
    final id = _id;
    if (id <= 0) return;
    final s = _snap;
    final folio = txt(s, 'folio').isNotEmpty ? txt(s, 'folio') : 'ENT-$id';
    final nuevo = await pedirYConfirmarEntregaGhm(
      context,
      api: widget.c.api,
      id: id,
      folio: folio,
      deNombre: txt(s, 'de_nombre'),
    );
    if (nuevo != null && mounted) {
      _sinc.guardarSnapshot(id, nuevo);
      widget.c.alCambiar?.call();
    }
  }

  Future<void> _abrirDetalle() async {
    final id = _id;
    final huboCambio = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EntregasGhmPantalla(
          api: widget.c.api,
          verInicialId: id,
          convId: widget.c.conv,
        ),
      ),
    );
    if (!mounted) return;
    if (id > 0) _sinc.suscribir(id, _alSincronizar);
    if (huboCambio == true) {
      widget.c.alCambiar?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _snap;
    final id = _id;
    final esRecibida = txt(s, 'estado') == 'recibida';
    final folio = txt(s, 'folio').isNotEmpty
        ? txt(s, 'folio')
        : (id > 0 ? 'ENT-${id.toString().padLeft(4, '0')}' : 'ENT');
    final fotos = leerFotosEntregaGhm(s);
    final deNombre = txt(s, 'de_nombre').isNotEmpty ? txt(s, 'de_nombre') : 'Colaborador';
    final deCargo = txt(s, 'de_cargo');
    final deFoto = txt(s, 'de_foto');
    final paraNombre = txt(s, 'para_nombre').isNotEmpty ? txt(s, 'para_nombre') : 'Destinatario';
    final paraSub = txt(s, 'para_cargo').isNotEmpty ? txt(s, 'para_cargo') : txt(s, 'para_empresa');
    final paraFoto = txt(s, 'para_foto');
    final nota = txt(s, 'nota');
    final fechaCorta = txt(s, 'fecha_corta');
    final puedeConfirmar = _puedeConfirmar(s);

    final coloresHeader = esRecibida
        ? const [Color(0xFF15803D), Color(0xFF16A34A)]
        : const [Color(0xFF0F766E), Color(0xFF0D9488)];

    return Container(
      key: ValueKey('ficha_entrega_ghm_${id > 0 ? id : folio}'),
      constraints: const BoxConstraints(maxWidth: 424),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: pal.borde),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Cabecera con gradiente Teal / Esmeralda
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: coloresHeader,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        esRecibida ? 'ENTREGA RECIBIDA · GHM' : 'ENTREGA REGISTRADA · GHM',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        '📦 Soporte de entrega',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    folio,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: 0.3,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Galería fotográfica protagonista (de borde a borde)
          if (fotos.isNotEmpty)
            _GaleriaFotosEntregaFicha(
              api: widget.c.api,
              fotos: fotos,
              folio: folio,
            ),

          // 3. Cuerpo: Ruta De -> Para, nota, estado recibido y botones
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  decoration: BoxDecoration(
                    color: pal.superficie,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: pal.borde),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _PersonaRutaFicha(
                          api: widget.c.api,
                          etiqueta: 'DE',
                          nombre: deNombre,
                          subtitulo: deCargo,
                          foto: deFoto,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: pal.claro(const Color(0xFFCCFBF1)),
                          ),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            size: 14,
                            color: pal.oscuro(const Color(0xFF0F766E)),
                          ),
                        ),
                      ),
                      Expanded(
                        child: _PersonaRutaFicha(
                          api: widget.c.api,
                          etiqueta: 'PARA',
                          nombre: paraNombre,
                          subtitulo: paraSub,
                          foto: paraFoto,
                        ),
                      ),
                    ],
                  ),
                ),

                if (nota.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.fromLTRB(11, 8, 11, 8),
                    decoration: BoxDecoration(
                      color: pal.superficie,
                      borderRadius: const BorderRadius.only(
                        topRight: Radius.circular(10),
                        bottomRight: Radius.circular(10),
                      ),
                      border: const Border(
                        left: BorderSide(color: Color(0xFF0D9488), width: 3),
                      ),
                    ),
                    child: Text(
                      nota,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.42,
                        color: pal.tinta,
                      ),
                    ),
                  ),
                ],

                if (esRecibida) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFDCFCE7)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pal.claro(const Color(0xFF86EFAC))),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '✅ Recibido por ${txt(s, 'recibida_por_nombre').isNotEmpty ? txt(s, 'recibida_por_nombre') : paraNombre}'
                          '${txt(s, 'recibida_en').isNotEmpty ? ' · ${txt(s, 'recibida_en')}' : ''}',
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w700,
                            height: 1.35,
                            color: pal.oscuro(const Color(0xFF166534)),
                          ),
                        ),
                        if (txt(s, 'recibida_nota').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              txt(s, 'recibida_nota'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: pal.oscuro(const Color(0xFF166534)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 10),
                Row(
                  children: [
                    if (puedeConfirmar) ...[
                      Expanded(
                        child: SizedBox(
                          height: 39,
                          child: FilledButton.icon(
                            key: ValueKey('ficha_entrega_ghm_confirmar_$id'),
                            onPressed: _confirmar,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                            ),
                            icon: const Icon(Icons.check_rounded, size: 17),
                            label: const Text(
                              'Confirmar recibido',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                    ],
                    Expanded(
                      child: SizedBox(
                        height: 39,
                        child: OutlinedButton.icon(
                          key: ValueKey('ficha_entrega_ghm_detalle_$id'),
                          onPressed: _abrirDetalle,
                          style: OutlinedButton.styleFrom(
                            backgroundColor: pal.superficie,
                            foregroundColor: pal.tinta,
                            side: BorderSide(color: pal.borde),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                          ),
                          icon: const Text('📦', style: TextStyle(fontSize: 13)),
                          label: const Text(
                            'Ver detalle',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 9),
                Container(
                  padding: const EdgeInsets.only(top: 7),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: pal.borde.withValues(alpha: 0.7))),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Entregas GHM',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: pal.gris),
                      ),
                      if (fechaCorta.isNotEmpty)
                        Text(
                          fechaCorta,
                          style: TextStyle(
                            fontSize: 11,
                            color: pal.gris,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonaRutaFicha extends StatelessWidget {
  const _PersonaRutaFicha({
    required this.api,
    required this.etiqueta,
    required this.nombre,
    required this.subtitulo,
    required this.foto,
  });

  final Api api;
  final String etiqueta;
  final String nombre;
  final String subtitulo;
  final String foto;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        CaraColaborador(api: api, foto: foto, nombre: nombre, lado: 36),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                etiqueta,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  color: pal.gris,
                ),
              ),
              Text(
                nombre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: pal.tinta,
                ),
              ),
              if (subtitulo.isNotEmpty)
                Text(
                  subtitulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: pal.gris),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GaleriaFotosEntregaFicha extends StatelessWidget {
  const _GaleriaFotosEntregaFicha({
    required this.api,
    required this.fotos,
    required this.folio,
  });

  final Api api;
  final List<({String url, String nombre})> fotos;
  final String folio;

  @override
  Widget build(BuildContext context) {
    final resto = fotos.length > 1 ? fotos.skip(1).take(4).toList() : const <({String url, String nombre})>[];
    final extras = fotos.length - 5;

    return ColoredBox(
      color: const Color(0xFF0F172A),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: () => abrirGaleriaEntregaGhm(context, api, fotos, inicial: 0, folio: folio),
            child: SizedBox(
              height: fotos.length == 1 ? 236 : 210,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FotoDeRed(
                    fotos.first.url,
                    alto: fotos.length == 1 ? 236 : 210,
                    ancho: double.infinity,
                    cabeceras: api.cabeceras,
                    respaldo: const ColoredBox(
                      color: Color(0xFF0F172A),
                      child: Center(
                        child: Icon(Icons.photo_outlined, color: Colors.white54, size: 38),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 9,
                    bottom: 9,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xC70F172A),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        fotos.length == 1 ? '🔍 Ver foto completa' : '📷 ${fotos.length} fotos · Ver',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (resto.isNotEmpty) ...[
            const SizedBox(height: 2),
            LayoutBuilder(
              builder: (context, box) {
                final cols = resto.length == 1 ? 1 : 2;
                final filas = (resto.length / cols).ceil();
                final anchoCelda = (box.maxWidth - (cols - 1) * 2) / cols;
                final altoCelda = cols == 1 ? 128.0 : 118.0;
                return Column(
                  children: [
                    for (var fila = 0; fila < filas; fila++) ...[
                      if (fila > 0) const SizedBox(height: 2),
                      Row(
                        children: [
                          for (var col = 0; col < cols; col++) ...[
                            if (col > 0) const SizedBox(width: 2),
                            () {
                              final idxResto = fila * cols + col;
                              if (idxResto >= resto.length) {
                                return Expanded(child: SizedBox(height: altoCelda));
                              }
                              final idxFoto = idxResto + 1;
                              final esUltima = idxResto == resto.length - 1 && extras > 0;
                              return SizedBox(
                                width: anchoCelda,
                                height: altoCelda,
                                child: GestureDetector(
                                  onTap: () => abrirGaleriaEntregaGhm(
                                    context,
                                    api,
                                    fotos,
                                    inicial: idxFoto,
                                    folio: folio,
                                  ),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      FotoDeRed(
                                        resto[idxResto].url,
                                        alto: altoCelda,
                                        ancho: anchoCelda,
                                        cabeceras: api.cabeceras,
                                        respaldo: const ColoredBox(
                                          color: Color(0xFF1E293B),
                                          child: Center(
                                            child: Icon(Icons.photo_outlined, color: Colors.white38, size: 24),
                                          ),
                                        ),
                                      ),
                                      if (esUltima)
                                        Container(
                                          color: Colors.black.withValues(alpha: 0.52),
                                          alignment: Alignment.center,
                                          child: Text(
                                            '+$extras',
                                            style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            }(),
                          ],
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
