import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/cache_offline.dart';
import '../api/conteos_offline.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin;
import '../ui/ficha_comun.dart';
import 'conteo_contar.dart';
import 'conteo_panel.dart' show TarjetaDeOtroConteo;

// «Conteo de inventario», la herramienta del ⊞ del chat (app 0.9.32, 10 nov 2026), como `chat/conteo_inventario.blade.php`:
// arriba el conteo abierto más reciente («Sigue donde quedaste»), y debajo los otros abiertos, los rechazados para
// reabrirlos, «Empezar un conteo» y lo que ya se envió. Los datos, de `mi-panel/conteo-inventario`
// (`HerramientaConteo::inicio`). Contar es la pantalla de siempre (`ContarConteoPantalla`); la herramienta no publica nada:
// la ficha sale en los grupos de las Reglas al terminar.

String _textoDe(ApiError e) => e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;

const _verde = Color(0xFF15803D);
const _ambar = Color(0xFFB45309);
const _rojo = Color(0xFFB91C1C);
const _violeta = Color(0xFF5B21B6);
const _violetaFondo = Color(0xFFEDE9FE);
const _violetaBorde = Color(0xFFC4B5FD);

/// Los colores de los estados de lo enviado (`AvisoConteo::ESTADOS`): fondo y letra.
(Color, Color) colorDeEstadoConteo(String color) => switch (color) {
      'info' => (const Color(0xFFE0F2FE), const Color(0xFF0369A1)),
      'teal' => (const Color(0xFFCCFBF1), const Color(0xFF0F766E)),
      'primary' => (const Color(0xFFDBEAFE), const Color(0xFF1D4ED8)),
      'warning' => (const Color(0xFFFEF3C7), const Color(0xFFB45309)),
      'success' => (const Color(0xFFDCFCE7), const Color(0xFF15803D)),
      'danger' => (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
      _ => (const Color(0xFFF1F5F9), const Color(0xFF475569)),
    };

Future<void> abrirConteoInventario(BuildContext context, {required Api api, AlmacenLocal? local, int miId = 0}) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => ConteoInventarioPantalla(api: api, local: local, miId: miId)));

class ConteoInventarioPantalla extends StatefulWidget {
  const ConteoInventarioPantalla({super.key, required this.api, this.local, this.miId = 0});

  final Api api;
  final AlmacenLocal? local;
  final int miId;

  @override
  State<ConteoInventarioPantalla> createState() => _ConteoInventarioPantallaState();
}

class _ConteoInventarioPantallaState extends State<ConteoInventarioPantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  int? _reabriendo;
  List<Map<String, dynamic>> _pendientesOffline = const [];
  bool _subiendoOffline = false;

  @override
  void initState() {
    super.initState();
    ColaConteosOffline.instancia.cambios.addListener(_leerPendientes);
    _cargar();
  }

  @override
  void dispose() {
    ColaConteosOffline.instancia.cambios.removeListener(_leerPendientes);
    super.dispose();
  }

  Future<void> _leerPendientes() async {
    final lista = await ColaConteosOffline.instancia.listarPendientes(widget.local, widget.miId);
    if (mounted) setState(() => _pendientesOffline = lista);
  }

  Future<void> _subirPendientes() async {
    if (_subiendoOffline || widget.local == null || widget.miId <= 0) return;
    setState(() => _subiendoOffline = true);
    try {
      final n = await ColaConteosOffline.instancia.sincronizar(widget.api, widget.miId, local: widget.local);
      await _leerPendientes();
      if (!mounted) return;
      if (n > 0) {
        avisoCorto(context, n == 1 ? '✅ 1 conteo sincronizado.' : '✅ $n conteos sincronizados.');
        await _cargar();
      } else if (_pendientesOffline.isNotEmpty) {
        avisoCorto(context, 'Sin conexión: el conteo sigue guardado en el teléfono.');
      }
    } finally {
      if (mounted) setState(() => _subiendoOffline = false);
    }
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    await _leerPendientes();
    if (_d == null) {
      final cache = await widget.api.leerCache('/mi-panel/conteo-inventario');
      if (cache != null && mounted && _d == null) {
        setState(() => _d = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/conteo-inventario'));
      if (mounted) setState(() => _d = r);
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_d != null && e.sinRed) return;
      if (e.sinRed && widget.miId > 0) {
        final fallback = await ConteosOffline.ubicacionesDesdeCatalogo(widget.miId);
        if (!mounted) return;
        if (fallback.isNotEmpty || _pendientesOffline.isNotEmpty) {
          setState(() => _d = const {'ok': true, '_offline': true});
          return;
        }
      }
      setState(() => _error = _textoDe(e));
    }
  }

  /// Contar (seguir uno o empezar otro). Terminado con «Volver al chat», se cierra la herramienta; si no, se vuelve aquí.
  Future<void> _contar({int? id, bool ayudar = false, bool especifico = false}) async {
    HapticFeedback.selectionClick();
    final alChat = await abrirContarConteo(context, widget.api, id: id, local: widget.local, miId: widget.miId, desdeHerramienta: true, ayudar: ayudar, especifico: especifico);
    if (!mounted) return;
    if (alChat) {
      Navigator.of(context).pop();
      return;
    }
    await _cargar();
  }

  /// «Reabrir y corregir» un rechazado: vuelve a abierto (`accion=reabrir`) y se abre para contar.
  Future<void> _reabrir(Map<String, dynamic> c) async {
    final id = aInt(c['id']);
    setState(() => _reabriendo = id);
    try {
      exigirExito(await widget.api.post('/mi-panel/conteos/$id/accion', {'accion': 'reabrir', 'nota': ''}));
      if (!mounted) return;
      setState(() => _reabriendo = null);
      await _contar(id: id);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _reabriendo = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_textoDe(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: const Text('🧮 Conteo de inventario'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Center(child: BotonObservacionCheckin(api: widget.api)),
          ),
        ],
      ),
      body: d == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 30),
                children: _contenido(d),
              ),
            ),
    );
  }

  List<Widget> _contenido(Map<String, dynamic> d) {
    final abiertos = aListaDeMapas(d['abiertos']);
    final rechazados = aListaDeMapas(d['rechazados']);
    final enviados = aListaDeMapas(d['enviados']);
    final deOtros = aListaDeMapas(d['de_otros']);
    final grupos = [if (d['grupos'] is List) for (final g in d['grupos'] as List) if (aTexto(g).trim().isNotEmpty) aTexto(g).trim()];
    final bloqueo = aTexto(d['bloqueo']).trim();
    // Con dos en «Contando» no se empieza otro (12 nov 2026, `App\Conteos\TopeContando`): el porqué, en vez de dejar
    // empezar y que el servidor lo rechace. Un servidor de antes no lo manda.
    final tope = aTexto(d['tope']).trim();
    return [
      if (esRespuestaOffline(d))
        BannerDatosOffline(guardadoEn: fechaRespuestaOffline(d), alReintentar: _cargar),
      if (_pendientesOffline.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            key: const ValueKey('ci_cola_offline'),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFCD34D)),
            ),
            child: Row(
              children: [
                const Icon(Icons.cloud_upload_outlined, size: 19, color: Color(0xFFB45309)),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _pendientesOffline.length == 1
                        ? (_pendientesOffline.first['pendiente_finalizar'] == true
                            ? '1 conteo finalizado sin conexión pendiente por subir.'
                            : '1 avance de conteo guardado en el teléfono.')
                        : '${_pendientesOffline.length} conteos guardados en el teléfono pendientes por subir.',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
                  ),
                ),
                TextButton(
                  onPressed: _subiendoOffline ? null : _subirPendientes,
                  child: Text(_subiendoOffline ? 'Subiendo…' : 'Subir ahora'),
                ),
              ],
            ),
          ),
        ),
      if (bloqueo.isNotEmpty)
        _Nota(
          key: const ValueKey('ci_bloqueo'),
          titulo: 'Tienes un cierre de caja pendiente',
          texto: '$bloqueo\nMientras esté pendiente, el sistema no deja guardar el conteo.',
          color: _ambar,
        ),
      if (abiertos.isNotEmpty) ...[
        _Principal(c: abiertos.first, alSeguir: () => _contar(id: aInt(abiertos.first['id']))),
        if (abiertos.length > 1) ...[
          const _Titulo('También abiertos'),
          _Caja(children: [
            for (var i = 1; i < abiertos.length; i++) ...[
              if (i > 1) Divider(height: 1, color: pal.rayaSuave),
              _FilaAbierto(c: abiertos[i], alTocar: () => _contar(id: aInt(abiertos[i]['id']))),
            ],
          ]),
        ],
      ] else
        _Empezar(grande: true, tope: tope, alTocar: () => _contar(), alEspecifico: () => _contar(especifico: true)),
      if (rechazados.isNotEmpty) ...[
        const _Titulo('Rechazados'),
        for (final c in rechazados) _FilaRechazado(c: c, reabriendo: _reabriendo == aInt(c['id']), alReabrir: () => _reabrir(c)),
      ],
      if (abiertos.isNotEmpty) ...[
        const SizedBox(height: 14),
        _Empezar(grande: false, tope: tope, alTocar: () => _contar(), alEspecifico: () => _contar(especifico: true)),
      ],
      if (grupos.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Text(
            'Al terminar, la ficha sale en «${grupos.join('», «')}».',
            key: const ValueKey('ci_grupos'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35),
          ),
        ),
      // De otros (16 nov 2026, `App\Conteos\Ayuda`): los conteos abiertos de otras personas, bien aparte de los propios. Lo
      // que se cuente ahí se suma a su conteo, y terminarlo le sigue tocando a su dueño.
      if (deOtros.isNotEmpty) ...[
        Padding(
          key: const ValueKey('ci_de_otros'),
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 4),
          child: Semantics(
            header: true,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: 'De otros', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
              TextSpan(text: '  ${deOtros.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris)),
            ])),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(
            'Conteos que otras personas tienen abiertos. Con «Ayudar» cuentas con ellas: lo tuyo se suma a su conteo y nadie pisa lo del otro. Terminarlo le toca a quien lo empezó.',
            style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35),
          ),
        ),
        for (final c in deOtros) TarjetaDeOtroConteo(c: c, alAyudar: (sigo) => _contar(id: aInt(c['id']), ayudar: !sigo)),
      ],
      if (enviados.isNotEmpty) ...[
        const _Titulo('Lo que enviaste'),
        _Caja(children: [
          for (var i = 0; i < enviados.length; i++) ...[
            if (i > 0) Divider(height: 1, color: pal.rayaSuave),
            _FilaEnviado(c: enviados[i]),
          ],
        ]),
      ],
    ];
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Text(texto, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
      );
}

class _Caja extends StatelessWidget {
  const _Caja({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}

class _Nota extends StatelessWidget {
  const _Nota({super.key, required this.titulo, required this.texto, required this.color});

  final String titulo;
  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: pal.claro(color.withValues(alpha: 0.10)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: pal.claro(color.withValues(alpha: 0.35))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(color))),
            if (texto.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(texto, style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35))),
          ],
        ),
      );
}

/// Lo que le falta a un conteo, en píldoras: sin cantidad, sin foto y lo de la tienda sin agregar.
List<Widget> _pildorasDe(Map<String, dynamic> c) {
  final sinCantidad = aInt(c['sin_cantidad']);
  final sinFoto = aInt(c['sin_foto']);
  final deLaTienda = c['de_la_tienda'] == null ? 0 : aInt(c['de_la_tienda']);
  return [
    if (sinCantidad > 0) Pastilla('$sinCantidad sin cantidad', fondo: const Color(0xFFFEE2E2), letra: _rojo, grande: true),
    if (sinFoto > 0) Pastilla('$sinFoto sin foto', fondo: const Color(0xFFFEF3C7), letra: _ambar, grande: true),
    if (deLaTienda > 0) Pastilla('$deLaTienda de la tienda sin agregar', fondo: const Color(0xFFE0E7FF), letra: const Color(0xFF3730A3), grande: true),
  ];
}

/// «Sigue donde quedaste»: el abierto más reciente, grande.
class _Principal extends StatelessWidget {
  const _Principal({required this.c, required this.alSeguir});

  final Map<String, dynamic> c;
  final VoidCallback alSeguir;

  @override
  Widget build(BuildContext context) {
    final lineas = aInt(c['lineas']);
    final listos = aInt(c['listos']);
    final esEsp = aBool(c['es_especifico']);
    // Listo para terminar: todo con cantidad y foto, y nada de la tienda sin agregar (salvo conteo específico).
    final completo = lineas > 0 && listos >= lineas && (esEsp || aInt(c['de_la_tienda']) == 0);
    final pildoras = _pildorasDe(c);
    final cuando = txt(c, 'guardado_hace');
    return Container(
      key: const ValueKey('ci_principal'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(20), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Sigue donde quedaste', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris, letterSpacing: 0.2)),
              ),
              if (esEsp) const Pastilla('Específico', fondo: _violetaFondo, letra: _violeta),
            ],
          ),
          const SizedBox(height: 4),
          Text(txt(c, 'tienda'), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2)),
          const SizedBox(height: 2),
          Text(
            '${txt(c, 'numero')}${cuando.isEmpty ? '' : ' · guardado $cuando'}${aBool(c['por_empaque']) ? ' · por caja' : ''}',
            style: TextStyle(fontSize: 13, color: pal.gris),
          ),
          const SizedBox(height: 14),
          Text.rich(TextSpan(children: [
            TextSpan(text: '$listos', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: pal.tinta)),
            TextSpan(text: ' de $lineas listos', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.gris)),
          ])),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: lineas > 0 ? listos / lineas : 0,
              minHeight: 10,
              backgroundColor: pal.claro(const Color(0xFFE2E8F0)),
              color: _verde,
            ),
          ),
          if (pildoras.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: pildoras),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('ci_seguir'),
            onPressed: alSeguir,
            style: FilledButton.styleFrom(
              backgroundColor: pal.tinta,
              foregroundColor: pal.tarjeta,
              minimumSize: const Size.fromHeight(54),
              textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
            child: Text(completo ? 'Seguir y terminar' : 'Seguir contando'),
          ),
        ],
      ),
    );
  }
}

class _FilaAbierto extends StatelessWidget {
  const _FilaAbierto({required this.c, required this.alTocar});

  final Map<String, dynamic> c;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final lineas = aInt(c['lineas']);
    final listos = aInt(c['listos']);
    final completo = lineas > 0 && listos >= lineas;
    return InkWell(
      key: ValueKey('ci_abierto_${aInt(c['id'])}'),
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(txt(c, 'tienda'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta))),
                      if (aBool(c['es_especifico'])) ...[
                        const SizedBox(width: 6),
                        const Pastilla('Específico', fondo: _violetaFondo, letra: _violeta),
                      ],
                    ],
                  ),
                  Text(
                    '${txt(c, 'numero')}${txt(c, 'guardado_hace').isEmpty ? '' : ' · ${txt(c, 'guardado_hace')}'}',
                    style: TextStyle(fontSize: 12.5, color: pal.gris),
                  ),
                ],
              ),
            ),
            Text(
              '$listos/$lineas listos',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: completo ? pal.oscuro(_verde) : pal.tinta2),
            ),
            Icon(Icons.chevron_right_rounded, color: pal.gris2),
          ],
        ),
      ),
    );
  }
}

class _FilaRechazado extends StatelessWidget {
  const _FilaRechazado({required this.c, required this.reabriendo, required this.alReabrir});

  final Map<String, dynamic> c;
  final bool reabriendo;
  final VoidCallback alReabrir;

  @override
  Widget build(BuildContext context) {
    final motivo = txt(c, 'motivo');
    return Container(
      key: ValueKey('ci_rechazado_${aInt(c['id'])}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.claro(_rojo.withValues(alpha: 0.35))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(txt(c, 'tienda'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta))),
              if (aBool(c['es_especifico'])) ...[
                const Pastilla('Específico', fondo: _violetaFondo, letra: _violeta),
                const SizedBox(width: 6),
              ],
              const Pastilla('Rechazado', fondo: Color(0xFFFEE2E2), letra: _rojo),
            ],
          ),
          Text(
            '${txt(c, 'numero')}${txt(c, 'hace').isEmpty ? '' : ' · ${txt(c, 'hace')}'} · ${aInt(c['listos'])}/${aInt(c['lineas'])} listos',
            style: TextStyle(fontSize: 12.5, color: pal.gris),
          ),
          if (motivo.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('«$motivo»', style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35, fontStyle: FontStyle.italic)),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: ValueKey('ci_reabrir_${aInt(c['id'])}'),
            onPressed: reabriendo ? null : alReabrir,
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            icon: reabriendo ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.edit_note_rounded),
            label: Text(reabriendo ? 'Reabriendo…' : 'Reabrir y corregir'),
          ),
        ],
      ),
    );
  }
}

class _Empezar extends StatelessWidget {
  const _Empezar({required this.grande, required this.alTocar, this.alEspecifico, this.tope = ''});

  final bool grande;
  final VoidCallback alTocar;
  final VoidCallback? alEspecifico;

  /// Por qué no se puede empezar otro (`tope`): el botón se apaga y se dice.
  final String tope;

  @override
  Widget build(BuildContext context) {
    final aviso = tope.isEmpty ? null : _Nota(key: const ValueKey('ci_tope'), titulo: 'No puedes empezar otro conteo', texto: tope, color: _ambar);
    if (!grande) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (aviso != null) aviso,
          OutlinedButton.icon(
            key: const ValueKey('ci_empezar'),
            onPressed: tope.isEmpty ? alTocar : null,
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Empezar un conteo'),
          ),
          if (alEspecifico != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('ci_empezar_especifico'),
              onPressed: tope.isEmpty ? alEspecifico : null,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                foregroundColor: pal.oscuro(_violeta),
                backgroundColor: pal.claro(const Color(0xFFF5F3FF)),
                side: BorderSide(color: pal.claro(_violetaBorde)),
              ),
              icon: const Icon(Icons.gps_fixed_rounded),
              label: const Text('Iniciar conteo específico'),
            ),
          ],
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(20), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('🧮', textAlign: TextAlign.center, style: TextStyle(fontSize: 40)),
          const SizedBox(height: 8),
          Text('Empieza un conteo', textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.tinta)),
          const SizedBox(height: 4),
          Text(
            'Elige la tienda, busca cada producto, pon cuántos hay y tómale su foto. Se guarda solo.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.4),
          ),
          const SizedBox(height: 16),
          if (aviso != null) aviso,
          FilledButton.icon(
            key: const ValueKey('ci_empezar'),
            onPressed: tope.isEmpty ? alTocar : null,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Empezar un conteo'),
          ),
          if (alEspecifico != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('ci_empezar_especifico'),
              onPressed: tope.isEmpty ? alEspecifico : null,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                foregroundColor: pal.oscuro(_violeta),
                backgroundColor: pal.claro(const Color(0xFFF5F3FF)),
                side: BorderSide(color: pal.claro(_violetaBorde)),
                textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
              icon: const Icon(Icons.gps_fixed_rounded),
              label: const Text('Iniciar conteo específico'),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilaEnviado extends StatelessWidget {
  const _FilaEnviado({required this.c});

  final Map<String, dynamic> c;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = colorDeEstadoConteo(txt(c, 'color'));
    final fase = txt(c, 'fase');
    return Padding(
      key: ValueKey('ci_enviado_${aInt(c['id'])}'),
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(c, 'tienda'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                Text(
                  [txt(c, 'numero'), if (fase.isNotEmpty) fase, if (txt(c, 'hace').isNotEmpty) txt(c, 'hace')].join(' · '),
                  style: TextStyle(fontSize: 12.5, color: pal.gris),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (aBool(c['es_especifico'])) ...[
            const Pastilla('Específico', fondo: _violetaFondo, letra: _violeta),
            const SizedBox(width: 6),
          ],
          Pastilla(txt(c, 'estado'), fondo: fondo, letra: letra),
        ],
      ),
    );
  }
}
