import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/ficha_comun.dart';
import '../ui/ficha_tarjetas.dart';
import 'ficha_pedido.dart';
import 'visor_imagenes.dart';
import '../ui/apariencia.dart';

/// Abre el detalle de una visita del chat.
Future<void> abrirVisita(
  BuildContext context,
  Api api, {
  required int mensajeId,
  int conv = 0,
  VoidCallback? alCambiar,
  Map<String, dynamic>? snapshotInicial,
}) async {
  final cambio = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => FichaVisitaPantalla(
        api: api,
        mensajeId: mensajeId,
        conv: conv,
        snapshotInicial: snapshotInicial,
      ),
    ),
  );
  if (cambio == true) alCambiar?.call();
}

/// La visita entera (`abrirVisitaChat` de la web, `ajax/visita`): las fotos, si se hizo donde vive el cliente, la
/// evaluación, lo que se hizo (pedidos, cotizaciones, cobros) y lo que quien mira puede hacer.
class FichaVisitaPantalla extends StatefulWidget {
  const FichaVisitaPantalla({
    super.key,
    required this.api,
    required this.mensajeId,
    this.conv = 0,
    this.snapshotInicial,
  });

  final Api api;
  final int mensajeId;
  final int conv;
  final Map<String, dynamic>? snapshotInicial;

  @override
  State<FichaVisitaPantalla> createState() => _FichaVisitaPantallaState();
}

class _FichaVisitaPantallaState extends State<FichaVisitaPantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _cambio = false;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    final query = {'mensaje_id': '${widget.mensajeId}'};
    if (_d == null) {
      final cache = await widget.api.leerCache('/ajax/visita', query: query);
      if (cache != null && mounted && _d == null) {
        setState(() => _d = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/ajax/visita', query: query));
      if (mounted) setState(() => _d = r);
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_d == null) {
        final respaldo = e.sinRed ? _respaldoDeSnapshot() : null;
        if (respaldo != null) {
          setState(() => _d = respaldo);
        } else {
          setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
        }
      } else if (!e.sinRed) {
        avisoCorto(context, e.mensaje, mal: true);
      }
    }
  }

  Map<String, dynamic>? _respaldoDeSnapshot() {
    final s = widget.snapshotInicial;
    if (s == null || s.isEmpty) return null;
    final fotosUrl = s['fotos_url'] is List
        ? s['fotos_url']
        : [for (final f in (s['fotos'] is List ? s['fotos'] as List : const [])) if (aTexto(f).isNotEmpty) urlDelSitio(aTexto(f))];
    return {
      'ok': true,
      '_offline': true,
      '_solo_resumen': true,
      'conversacion_id': widget.conv,
      'acciones': const <Map<String, dynamic>>[],
      'evaluacion': const <Map<String, dynamic>>[],
      'documentos': aListaDeMapas(s['comprobantes']),
      'visita': {
        ...s,
        'fotos_url': fotosUrl,
      },
    };
  }

  int get _conv => aInt(_d?['conversacion_id']) > 0 ? aInt(_d?['conversacion_id']) : widget.conv;

  Future<void> _accion(Map<String, dynamic> a) async {
    final clave = txt(a, 'clave');
    if (clave == 'estatus' && aInt(a['transaction_id']) > 0) {
      await abrirFichaPedido(context, widget.api, pedidoId: aInt(a['transaction_id']), conv: _conv);
      return;
    }
    if (clave == 'historial') {
      await abrirEnlace(context, urlDelSitio(txt(a, 'url')));
      return;
    }
    if (clave != 'convertir') return;
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(txt(a, 'label')),
        content: Text(txt(a, 'confirm')),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Pasar a pedido')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.api.post('/rutas/cotizacion/${aInt(a['transaction_id'])}/a-pedido'));
      if (!mounted) return;
      avisoCorto(context, txt(r, 'msg').isEmpty ? 'Listo: ya es un pedido.' : txt(r, 'msg'));
      _cambio = true;
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se hizo.' : e.mensaje, mal: true);
    }
    if (mounted) setState(() => _ocupado = false);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_cambio);
      },
      child: Scaffold(
        backgroundColor: pal.fondo,
        appBar: AppBar(title: const Text('Visita')),
        body: _d == null ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar) : RefreshIndicator(onRefresh: _cargar, child: _cuerpo(_d!)),
      ),
    );
  }

  Widget _cuerpo(Map<String, dynamic> d) {
    final v = aMapa(d['visita']);
    final r = resultadoDeVisita(v);
    final fotos = (v['fotos_url'] is List ? v['fotos_url'] as List : const []).map(aTexto).where((f) => f.isNotEmpty).toList();
    final sellos = sellosDeVisita(v);
    final offline = esRespuestaOffline(d);
    final acciones = offline ? const <Map<String, dynamic>>[] : aListaDeMapas(d['acciones']);
    final evaluacion = aListaDeMapas(d['evaluacion']);
    final documentos = aListaDeMapas(d['documentos']);
    final lat = aNumONulo(v['latitud']);
    final lng = aNumONulo(v['longitud']);
    void ver(int i) => verImagenes(context, [for (final f in fotos) NetworkImage(f)], inicial: i, titulo: txt(v, 'cliente'));
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        if (offline)
          BannerDatosOffline(
            guardadoEn: fechaRespuestaOffline(d),
            soloResumen: esSoloResumenOffline(d),
            alReintentar: _cargar,
            margen: const EdgeInsets.fromLTRB(18, 10, 18, 6),
          ),
        if (fotos.isNotEmpty)
          GestureDetector(
            onTap: () => ver(0),
            child: AspectRatio(aspectRatio: 4 / 3, child: FotoDeRed(fotos.first)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(txt(v, 'cliente'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: pal.tinta))),
                  Sello('${r.icono} ${r.texto}', r.tono, grande: true),
                ],
              ),
              const SizedBox(height: 4),
              DatosFicha([
                '👤 ${txt(v, 'vendedor').isEmpty ? '—' : txt(v, 'vendedor')}',
                if (txt(v, 'fecha').isNotEmpty) '📅 ${txt(v, 'fecha')}',
                if (txt(v, 'periodo').isNotEmpty) '🗓️ ${txt(v, 'periodo')}',
              ]),
              if (sellos.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(spacing: 6, runSpacing: 6, children: [for (final s in sellos) Pastilla(s.texto, fondo: s.fondo, letra: s.letra, grande: true)]),
                ),
              if (r.porcentaje != null)
                CajaTotal(
                  centrar: true,
                  izquierda: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const MiniEtiqueta('Evaluación'),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(value: (r.porcentaje! / 100).clamp(0.0, 1.0), minHeight: 8, color: r.colorPorcentaje, backgroundColor: pal.borde),
                      ),
                    ],
                  ),
                  derecha: DatoFicha(
                    etiqueta: '',
                    valor: '${r.porcentaje!.round()}%',
                    color: r.colorPorcentaje,
                    tamanio: 20,
                    derecha: true,
                    debajo: '${txt(v, 'puntos')}/${txt(v, 'total_puntos')} pts',
                  ),
                ),
              if (lat != null && lng != null && (lat != 0 || lng != 0))
                OutlinedButton.icon(
                  onPressed: () => abrirEnlace(context, 'https://www.google.com/maps?q=$lat,$lng'),
                  icon: const Icon(Icons.map_outlined),
                  label: Text(txt(v, 'distancia_m').isEmpty ? 'Ver en el mapa' : 'Ver en el mapa · a ${formatoEntero(aNum(v['distancia_m']))} m del cliente'),
                ),
              if (txt(v, 'nota').isNotEmpty) ...[const SeccionFicha('📝 Nota'), NotaBloque(texto: txt(v, 'nota'))],
              if (txt(v, 'observacion').isNotEmpty) ...[const SeccionFicha('🔎 Observación'), NotaBloque(texto: txt(v, 'observacion'))],
              if (acciones.isNotEmpty) ...[
                const SeccionFicha('⚡ Acciones'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final a in acciones)
                      FilledButton(
                        onPressed: _ocupado ? null : () => _accion(a),
                        style: FilledButton.styleFrom(
                          backgroundColor: aColor(a['color']) ?? azulPedido,
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text('${txt(a, 'icono')} ${txt(a, 'label')}', style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                  ],
                ),
              ],
              if (documentos.isNotEmpty) ...[
                const SeccionFicha('🧾 Lo que se hizo'),
                for (final doc in documentos) _Documento(doc: doc, api: widget.api, conv: _conv),
              ],
              if (evaluacion.isNotEmpty) ...[
                const SeccionFicha('📋 Evaluación'),
                for (final cat in evaluacion) _Categoria(cat: cat),
              ],
              if (fotos.length > 1) ...[
                SeccionFicha('📸 Fotos (${fotos.length})'),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                  children: [
                    for (var i = 0; i < fotos.length; i++)
                      GestureDetector(onTap: () => ver(i), child: ClipRRect(borderRadius: BorderRadius.circular(8), child: FotoDeRed(fotos[i]))),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Un pedido, cotización o cobro hecho en la visita. El pedido abre su ficha; la cotización, su detalle.
class _Documento extends StatelessWidget {
  const _Documento({required this.doc, required this.api, required this.conv});

  final Map<String, dynamic> doc;
  final Api api;
  final int conv;

  @override
  Widget build(BuildContext context) {
    final tipo = txt(doc, 'tipo');
    final id = aInt(doc['id']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            if (tipo == 'pedido' && id > 0) {
              abrirFichaPedido(context, api, pedidoId: id, conv: conv, snapshotInicial: doc);
            } else if (tipo == 'cotizacion') {
              Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _DetalleDocumento(doc: doc, api: api)));
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(child: ChipDocumento(cp: doc)),
                if (tipo == 'pedido' || tipo == 'cotizacion') Icon(Icons.chevron_right_rounded, color: pal.gris),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La cotización de una visita, para leerla: la tarjeta, sus productos y la cuenta.
class _DetalleDocumento extends StatelessWidget {
  const _DetalleDocumento({required this.doc, required this.api});

  final Map<String, dynamic> doc;
  final Api api;

  @override
  Widget build(BuildContext context) {
    final lineas = aListaDeMapas(doc['lineas']);
    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(title: Text(txt(doc, 'folio').isEmpty ? 'Cotización' : txt(doc, 'folio'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
        children: [
          TarjetaFicha(
            ficha: FichaAccion(clave: 'cotizacion', entidadTipo: 'cotizacion', entidadId: aInt(doc['id']), snapshot: doc),
            contexto: ContextoFicha(api: api, enHilo: true),
          ),
          SeccionFicha('🛍️ Productos (${lineas.length})'),
          LineasPedido(lineas: lineas, material: materialDePedido(doc), conMedidas: true),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TotalesPedido(r: doc, lineas: lineas, material: materialDePedido(doc), etiquetaTotal: 'Total de la cotización', conMedidas: true),
          ),
        ],
      ),
    );
  }
}

/// Una categoría de la evaluación, con lo que se marcó en cada pregunta (`visitaEvaluacionHtml`).
class _Categoria extends StatelessWidget {
  const _Categoria({required this.cat});

  final Map<String, dynamic> cat;

  @override
  Widget build(BuildContext context) {
    final items = aListaDeMapas(cat['items']);
    final nombre = txt(cat, 'categoria').isNotEmpty ? txt(cat, 'categoria') : txt(cat, 'nombre');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('📁 $nombre', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta))),
              Text('${items.length} ${items.length == 1 ? 'pregunta' : 'preguntas'}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
            ],
          ),
          for (final it in items) _Pregunta(it: it),
        ],
      ),
    );
  }
}

class _Pregunta extends StatelessWidget {
  const _Pregunta({required this.it});

  final Map<String, dynamic> it;

  @override
  Widget build(BuildContext context) {
    final tipo = txt(it, 'tipo').isEmpty ? 'puntuacion' : txt(it, 'tipo');
    final Widget respuesta;
    final notas = <String>[];
    if (tipo == 'si_no') {
      final si = (txt(it, 'respuesta').isEmpty ? 'no' : txt(it, 'respuesta')) == 'si';
      respuesta = Text(si ? '✓ Sí' : '✕ No', style: TextStyle(fontWeight: FontWeight.w800, color: si ? pal.oscuro(Color(0xFF15803D)) : pal.oscuro(Color(0xFFB91C1C))));
      final cuando = txt(it, 'desplegar_cuando').isEmpty ? 'si' : txt(it, 'desplegar_cuando');
      final mostrar = it['desplegar'] != false && (cuando == 'ambos' || (cuando == 'no' ? !si : si));
      var campos = aListaDeMapas(it['valores']).map((c) => (txt(c, 'label'), txt(c, 'valor'))).toList();
      if (campos.isEmpty) {
        campos = [
          for (final k in const [('observacion', '📝 Observación'), ('monto', '💰 Monto'), ('dias_vencidos', '📆 Días vencidos')])
            if (txt(it, k.$1).isNotEmpty) (k.$2, txt(it, k.$1)),
        ];
      }
      if (mostrar) {
        for (final c in campos) {
          notas.add('${c.$1}: ${c.$2.isEmpty ? '—' : c.$2}');
        }
      }
    } else if (tipo == 'checklist') {
      final ops = it['opciones'] is List ? it['opciones'] as List : const [];
      respuesta = Wrap(
        spacing: 5,
        runSpacing: 5,
        children: [
          for (final o in ops)
            Pastilla(
              '${o is Map && aBool(o['seleccionada']) ? '✓ ' : ''}${o is Map ? aTexto(o['nombre']) : aTexto(o)}',
              fondo: o is Map && aBool(o['seleccionada']) ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
              letra: o is Map && aBool(o['seleccionada']) ? const Color(0xFF15803D) : pal.gris,
            ),
        ],
      );
    } else {
      final p = aNum(it['puntos']);
      final max = aNum(it['puntos_max']) > 0 ? aNum(it['puntos_max']) : 10.0;
      final parte = p / max;
      final tono = p >= max ? const Color(0xFF16A34A) : (parte >= 0.5 ? const Color(0xFFD97706) : const Color(0xFFDC2626));
      respuesta = Row(
        children: [
          Text('${cantidad(p)}/${cantidad(max)}', style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(tono))),
          const SizedBox(width: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(value: parte.clamp(0.0, 1.0), minHeight: 6, color: tono, backgroundColor: pal.borde),
            ),
          ),
        ],
      );
      if (txt(it, 'observacion').isNotEmpty) notas.add('📝 ${txt(it, 'observacion')}');
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(txt(it, 'texto'), style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35)),
          const SizedBox(height: 4),
          respuesta,
          for (final n in notas)
            Padding(padding: const EdgeInsets.only(top: 3), child: Text(n, style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF475569))))),
        ],
      ),
    );
  }
}
