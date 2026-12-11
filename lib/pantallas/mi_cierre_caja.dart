import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart' show abrirEnlace;
import '../ui/apariencia.dart';
import '../ui/cierre_caja_comun.dart';
import '../ui/ficha_comun.dart' show CargandoFicha, avisoCorto;
import '../ui/galeria_soportes.dart';
import 'cuadrar_caja.dart';

/// Hook para pruebas: sustituye el selector nativo de archivos en «Cerrar mi caja».
@visibleForTesting
Future<List<ArchivoSoporteLocal>> Function(String clave, int disponibles)? elegirSoportesCierreDePrueba;

/// Abre la portada «Cerrar mi caja» (`cierre_tienda`) para las tiendas.
Future<String?> abrirMiCierreCaja(BuildContext context, {required Api api, int conv = 0}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(builder: (_) => MiCierreCajaPantalla(api: api, conv: conv)),
  );
}

/// Abre directamente el detalle/llenado de un cierre específico (`🏪 Ver mi cierre`).
Future<String?> abrirDetalleMiCierre(BuildContext context, {required Api api, required int cierreId}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(builder: (_) => DetalleMiCierrePantalla(api: api, cierreId: cierreId)),
  );
}

const _teal = Color(0xFF0F766E);
const _naranja = Color(0xFFEA580C);
const _verde = Color(0xFF15803D);
const _ambar = Color(0xFFB45309);
const _rojo = Color(0xFFDC2626);

String _dmy(String iso) {
  final p = iso.split('-');
  if (p.length != 3) return iso;
  return '${p[2]}/${p[1]}/${p[0]}';
}

class MiCierreCajaPantalla extends StatefulWidget {
  const MiCierreCajaPantalla({super.key, required this.api, this.conv = 0});

  final Api api;
  final int conv;

  @override
  State<MiCierreCajaPantalla> createState() => _MiCierreCajaPantallaState();
}

class _MiCierreCajaPantallaState extends State<MiCierreCajaPantalla> {
  Map<String, dynamic>? _estado;
  String? _error;
  bool _cargando = true;
  bool _iniciando = false;
  String _fecha = '';
  int _usuarioId = 0;
  final Set<int> _seleccionadas = {};
  String? _ultimoMsg;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar({bool silencio = false}) async {
    if (!silencio) {
      setState(() {
        _cargando = true;
        _error = null;
      });
    } else {
      setState(() => _cargando = true);
    }
    try {
      final q = <String, String>{};
      if (_fecha.isNotEmpty) q['fecha'] = _fecha;
      if (_usuarioId > 0) q['usuario_id'] = '$_usuarioId';
      final d = exigirExito(await widget.api.get('/caja-tienda/mi-cierre/estado', query: q));
      if (!mounted) return;
      final elegibles = aListaDeMapas(d['elegibles']);
      final validIds = {for (final c in elegibles) aInt(c['id'])};
      _seleccionadas.removeWhere((id) => !validIds.contains(id));
      final libres = elegibles.where((c) => aInt(c['en_cierre']) <= 0).toList();
      if (_seleccionadas.isEmpty && libres.length == 1) {
        _seleccionadas.add(aInt(libres.first['id']));
      }
      setState(() {
        _estado = d;
        _fecha = aTexto(d['fecha']);
        _usuarioId = aInt(aMapa(d['dueno'])['id']);
        _cargando = false;
        _error = null;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_estado != null) {
        setState(() => _cargando = false);
        avisoCorto(context, e.sinRed ? 'Sin conexión.' : e.mensaje, mal: true);
      } else {
        setState(() {
          _cargando = false;
          _error = e.status == 403 ? 'No tienes permiso para usar Cerrar mi caja.' : (e.sinRed ? 'Sin conexión. Revisa tu internet.' : e.mensaje);
        });
      }
    }
  }

  Future<void> _elegirFecha() async {
    final d = _estado;
    if (d == null) return;
    final hoy = DateTime.tryParse(aTexto(d['hoy'])) ?? DateTime.now();
    final minF = DateTime.tryParse(aTexto(d['min_fecha'])) ?? DateTime(hoy.year - 1);
    final actual = DateTime.tryParse(_fecha) ?? hoy;
    final inicial = actual.isBefore(minF) ? minF : (actual.isAfter(hoy) ? hoy : actual);
    final elegida = await showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: minF,
      lastDate: hoy,
      helpText: 'Fecha del cierre',
    );
    if (elegida == null || !mounted) return;
    final iso = '${elegida.year}-${elegida.month.toString().padLeft(2, '0')}-${elegida.day.toString().padLeft(2, '0')}';
    setState(() {
      _fecha = iso;
      _seleccionadas.clear();
    });
    await _cargar();
  }

  Future<void> _iniciarCierre() async {
    if (_iniciando || _seleccionadas.isEmpty) return;
    setState(() => _iniciando = true);
    try {
      final r = exigirExito(await widget.api.postJson('/caja-tienda/mi-cierre/iniciar', {
        'fecha': _fecha,
        if (_usuarioId > 0) 'usuario_id': _usuarioId,
        'cajas': _seleccionadas.toList(),
      }));
      if (!mounted) return;
      setState(() => _iniciando = false);
      final cierreId = aInt(r['cierre_id']);
      if (cierreId > 0) {
        await _abrirDetalle(cierreId);
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _iniciando = false);
      avisoCorto(context, e.sinRed ? 'Sin conexión.' : e.mensaje, mal: true);
    }
  }

  Future<void> _abrirDetalle(int id) async {
    final msg = await abrirDetalleMiCierre(context, api: widget.api, cierreId: id);
    if (!mounted) return;
    if (msg != null) {
      _ultimoMsg = msg;
      avisoCorto(context, msg);
    }
    await _cargar(silencio: true);
  }

  Future<void> _abrirCuadrar(int id) async {
    final msg = await abrirCuadrarCaja(context, api: widget.api, cierreId: id);
    if (!mounted) return;
    if (msg != null) {
      _ultimoMsg = msg;
      avisoCorto(context, msg);
    }
    await _cargar(silencio: true);
  }

  @override
  Widget build(BuildContext context) {
    final d = _estado;
    final dueno = aMapa(d?['dueno']);
    final devueltos = aListaDeMapas(d?['devueltos']);
    final abiertos = aListaDeMapas(d?['abiertos']);
    final elegibles = aListaDeMapas(d?['elegibles']);
    final recientes = aListaDeMapas(d?['recientes']);
    final usuarios = aListaDeMapas(d?['usuarios']);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_ultimoMsg);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.fondo,
          surfaceTintColor: Colors.transparent,
          foregroundColor: pal.tinta,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('🏪 Cerrar mi caja', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              if (aTexto(dueno['nombre']).isNotEmpty)
                Text(aTexto(dueno['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Actualizar',
              onPressed: _cargando ? null : () => _cargar(silencio: _estado != null),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: d == null
            ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
            : RefreshIndicator(
                onRefresh: () => _cargar(silencio: true),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(14, 10, 14, 28 + MediaQuery.paddingOf(context).bottom),
                  children: [
                    if (_cargando) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(minHeight: 2)),
                    if (devueltos.isNotEmpty) ...[
                      _secTitulo('⚠️ Cierres devueltos por corregir', badge: '${devueltos.length}', colorBadge: _rojo),
                      const SizedBox(height: 6),
                      for (final c in devueltos) _tarjetaDevuelto(c),
                    ],
                    if (abiertos.isNotEmpty) ...[
                      _secTitulo('⏳ Cierres sin terminar', badge: '${abiertos.length}', colorBadge: _ambar),
                      const SizedBox(height: 6),
                      for (final c in abiertos) _tarjetaAbierto(c),
                    ],
                    _secTitulo('🧾 Hacer cierre de caja'),
                    const SizedBox(height: 6),
                    _tarjetaNuevoCierre(d, dueno, usuarios, elegibles),
                    if (recientes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _secTitulo('📋 Últimos cierres', badge: '${recientes.length}'),
                      const SizedBox(height: 6),
                      for (final c in recientes) _tarjetaReciente(c),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _secTitulo(String titulo, {String? badge, Color? colorBadge}) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(titulo.toUpperCase(), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.gris, letterSpacing: 0.4)),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colorBadge != null ? pal.claro(colorBadge.withValues(alpha: 0.14)) : pal.rayaSuave,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(badge, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(colorBadge ?? pal.tinta2))),
              ),
          ],
        ),
      );

  Widget _tarjetaDevuelto(Map<String, dynamic> c) {
    final id = aInt(c['id']);
    final dev = aMapa(c['devolucion']);
    final por = aTexto(dev['por']);
    final obs = aTexto(dev['observacion']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFFFF7ED)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.claro(const Color(0xFFFDBA74))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  aTexto(c['tiendas']).isEmpty ? 'Cierre #$id' : aTexto(c['tiendas']),
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta),
                ),
              ),
              Text(
                '\$ ${aTexto(c['total'])}',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Expanded(child: Text('Cierre #$id · ${aTexto(c['dia'])} ${aTexto(c['fecha'])}', style: TextStyle(fontSize: 12, color: pal.gris))),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  por.isEmpty ? 'Por cuadrar' : 'Devuelto por $por',
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(_naranja)),
                ),
              ),
            ],
          ),
          if (obs.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: pal.tarjeta,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: pal.claro(const Color(0xFFFDBA74))),
              ),
              child: Text('«$obs»', style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF7C2D12)))),
            ),
          const SizedBox(height: 9),
          FilledButton(
            key: ValueKey('btn_cuadrar_inicio_$id'),
            onPressed: () => _abrirCuadrar(id),
            style: FilledButton.styleFrom(
              backgroundColor: _naranja,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('🔧 Cuadrar caja #$id', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _tarjetaAbierto(Map<String, dynamic> c) {
    final id = aInt(c['id']);
    final faltan = aInt(c['faltan_n']);
    final total = aInt(c['total_cajas']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFF0FDFA)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.claro(const Color(0xFF99F6E4))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(aTexto(c['tiendas']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: pal.claro(const Color(0xFFCCFBF1)), borderRadius: BorderRadius.circular(999)),
                child: Text('Falta${faltan == 1 ? '' : 'n'} $faltan', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(_teal))),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Cierre #$id · ${aTexto(c['fecha'])}', style: TextStyle(fontSize: 12, color: pal.gris)),
              Text('$total caja${total == 1 ? '' : 's'}', style: TextStyle(fontSize: 12, color: pal.gris)),
            ],
          ),
          const SizedBox(height: 9),
          FilledButton(
            key: ValueKey('btn_continuar_cierre_$id'),
            onPressed: () => _abrirDetalle(id),
            style: FilledButton.styleFrom(
              backgroundColor: _teal,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Continuar cierre →', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _tarjetaNuevoCierre(
    Map<String, dynamic> d,
    Map<String, dynamic> dueno,
    List<Map<String, dynamic>> usuarios,
    List<Map<String, dynamic>> elegibles,
  ) {
    final hoy = aTexto(d['hoy']);
    final puedeCrear = aBool(d['puede_crear']);
    final manejaCierre = aBool(dueno['maneja_cierre']);
    final diaFirmado = aBool(d['dia_firmado']);
    final porOtro = aBool(d['por_otro']);

    final selItems = [
      for (final c in elegibles)
        if (_seleccionadas.contains(aInt(c['id']))) c,
    ];
    final enCierrePrimero = selItems.isNotEmpty ? aInt(selItems.first['en_cierre']) : 0;
    final soloEnCierre = selItems.isNotEmpty && enCierrePrimero > 0 && selItems.every((c) => aInt(c['en_cierre']) == enCierrePrimero);
    final labelBtn = soloEnCierre ? 'Continuar cierre #$enCierrePrimero →' : 'Empezar cierre de caja (${_seleccionadas.length}) →';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('btn_fecha_mi_cierre'),
                  onPressed: _elegirFecha,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: pal.tinta,
                    side: BorderSide(color: pal.borde),
                    minimumSize: const Size(0, 42),
                    alignment: Alignment.centerLeft,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.calendar_today_rounded, size: 17),
                  label: Text(_dmy(_fecha), style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _fecha == hoy
                    ? null
                    : () {
                        setState(() {
                          _fecha = hoy;
                          _seleccionadas.clear();
                        });
                        _cargar();
                      },
                style: OutlinedButton.styleFrom(
                  foregroundColor: pal.tinta,
                  side: BorderSide(color: pal.borde),
                  minimumSize: const Size(0, 42),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Hoy', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          if (porOtro && usuarios.length > 1) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(
              key: const ValueKey('sel_usuario_mi_cierre'),
              initialValue: usuarios.any((u) => aInt(u['id']) == aInt(dueno['id'])) ? aInt(dueno['id']) : null,
              decoration: InputDecoration(
                labelText: 'Cajero',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: [
                for (final u in usuarios)
                  DropdownMenuItem(value: aInt(u['id']), child: Text(aTexto(u['nombre']))),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _usuarioId = v;
                  _seleccionadas.clear();
                });
                _cargar();
              },
            ),
          ],
          const SizedBox(height: 10),
          if (!puedeCrear)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text('No tienes permiso para crear cierres de caja.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
            )
          else if (!manejaCierre)
            _cajaAviso(
              'Cierre desactivado para este usuario',
              aTexto(dueno['mensaje_no_maneja']),
              fondo: const Color(0xFFFFF7ED),
              borde: const Color(0xFFFDBA74),
              tituloColor: _ambar,
            )
          else if (diaFirmado)
            _cajaAviso(
              'Día cerrado y firmado',
              aTexto(d['dia_firmado_msg']),
              fondo: const Color(0xFFFDECEC),
              borde: const Color(0xFFFECACA),
              tituloColor: _rojo,
            )
          else if (elegibles.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  Icon(Icons.check_circle_outline_rounded, size: 28, color: pal.oscuro(_verde)),
                  const SizedBox(height: 6),
                  Text(
                    'No hay cajas pendientes para ${_fecha == hoy ? 'hoy' : _dmy(_fecha)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Cuando registres ventas en el POS o tengas cajas abiertas aparecerán aquí.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: pal.gris),
                  ),
                ],
              ),
            )
          else ...[
            for (final c in elegibles) _filaElegible(c),
            const SizedBox(height: 6),
            FilledButton(
              key: const ValueKey('btn_iniciar_mi_cierre'),
              onPressed: _seleccionadas.isEmpty || _iniciando ? null : _iniciarCierre,
              style: FilledButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: Text(_iniciando ? 'Abriendo cierre…' : labelBtn, style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _cajaAviso(String titulo, String msg, {required Color fondo, required Color borde, required Color tituloColor}) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.claro(borde))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(tituloColor))),
            if (msg.isNotEmpty) Text(msg, style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
          ],
        ),
      );

  Widget _filaElegible(Map<String, dynamic> c) {
    final cid = aInt(c['id']);
    final on = _seleccionadas.contains(cid);
    final numero = aInt(c['numero']);
    final vacia = aBool(c['vacia']);
    final enCierre = aInt(c['en_cierre']);
    final contado = aNum(c['contado']);
    final credito = aNum(c['credito']);
    final desglose = (contado > 0 || credito > 0)
        ? 'Contado \$ ${formatoMonto(contado)}${credito > 0 ? ' · Créd. \$ ${formatoMonto(credito)}' : ''}'
        : (vacia ? 'Sin ventas registradas hoy' : 'Operaciones POS');

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: on ? pal.claro(const Color(0xFFF0FDFA)) : pal.superficie,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: on ? _teal : pal.borde, width: on ? 1.5 : 1),
      ),
      child: InkWell(
        key: ValueKey('pick_caja_$cid'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() {
          if (on) {
            _seleccionadas.remove(cid);
          } else {
            _seleccionadas.add(cid);
          }
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              Icon(on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: on ? _teal : pal.gris),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(aTexto(c['nombre']), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                        if (numero > 1) _miniChip('$numero.º cierre', const Color(0xFFEFF6FF), const Color(0xFF1D4ED8)),
                        if (vacia) _miniChip('En \$0', pal.rayaSuave, pal.gris),
                        if (enCierre > 0) _miniChip('En cierre #$enCierre', const Color(0xFFFFF4E5), _ambar),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(desglose, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '\$ ${formatoMonto(aNum(c['monto']))}',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniChip(String texto, Color fondo, Color letra) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(999)),
        child: Text(texto, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.oscuro(letra))),
      );

  Widget _tarjetaReciente(Map<String, dynamic> c) {
    final id = aInt(c['id']);
    final puedeCuadrar = aBool(c['puede_cuadrar']);
    final pasos = aListaDeMapas(c['pasos']);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: InkWell(
        key: ValueKey('reciente_cierre_$id'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => puedeCuadrar ? _abrirCuadrar(id) : _abrirDetalle(id),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      aTexto(c['tiendas']).isEmpty ? 'Cierre #$id' : aTexto(c['tiendas']),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta),
                    ),
                  ),
                  Text(
                    '\$ ${aTexto(c['total'])}',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('#$id · ${aTexto(c['dia'])} ${aTexto(c['fecha'])}', style: TextStyle(fontSize: 12, color: pal.gris)),
                  ChipEstadoCierre(clave: aTexto(c['estado_clave']), etiqueta: aTexto(c['estado'])),
                ],
              ),
              if (pasos.isNotEmpty) PasosCierreCaja(pasos: pasos, compacto: true),
            ],
          ),
        ),
      ),
    );
  }
}

class DetalleMiCierrePantalla extends StatefulWidget {
  const DetalleMiCierrePantalla({super.key, required this.api, required this.cierreId});

  final Api api;
  final int cierreId;

  @override
  State<DetalleMiCierrePantalla> createState() => _DetalleMiCierrePantallaState();
}

class _DetalleMiCierrePantallaState extends State<DetalleMiCierrePantalla> {
  Map<String, dynamic>? _cierre;
  String? _error;
  bool _cargando = true;
  bool _enviando = false;
  int _cajaIdx = 0;
  bool _comision = false;
  final _obs = TextEditingController();
  final Map<String, List<ArchivoSoporteLocal>> _archivos = {};
  String? _ultimoMsg;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _obs.dispose();
    super.dispose();
  }

  Future<void> _cargar({bool silencio = false}) async {
    if (!silencio) {
      setState(() {
        _cargando = true;
        _error = null;
      });
    } else {
      setState(() => _cargando = true);
    }
    try {
      final d = exigirExito(await widget.api.get('/caja-tienda/mi-cierre/cierre/${widget.cierreId}'));
      if (!mounted) return;
      final cierre = aMapa(d['cierre']);
      final cajas = aListaDeMapas(cierre['cajas']);
      final idxPend = cajas.indexWhere((k) => !aBool(k['guardada']));
      setState(() {
        _cierre = cierre;
        _cajaIdx = idxPend >= 0 ? idxPend : 0;
        _comision = false;
        _obs.clear();
        _archivos.clear();
        _cargando = false;
        _error = null;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_cierre != null) {
        setState(() => _cargando = false);
        avisoCorto(context, e.sinRed ? 'Sin conexión.' : e.mensaje, mal: true);
      } else {
        setState(() {
          _cargando = false;
          _error = e.sinRed ? 'Sin conexión. Revisa tu internet.' : e.mensaje;
        });
      }
    }
  }

  ({
    double operaciones,
    double total,
    double difMostrar,
    String color,
    String etiquetaDif,
    double comBs,
    double bsTransferirHm,
    double baseCom,
  }) _calcularPreview(Map<String, dynamic> f, Map<String, dynamic> form) {
    final tasa = aNum(f['tasa']) > 0 ? aNum(f['tasa']) : 1.0;
    final baseCom = aNum(f['transferencia_bs']) + aNum(f['pago_movil_bs']);
    var comBs = _comision ? (baseCom * 0.003 * 100).round() / 100 : 0.0;
    var total = 0.0;
    final prev = aMapa(form['preview']);
    if (prev.isNotEmpty) {
      final p = aMapa(_comision ? prev['con_comision'] : prev['sin_comision']);
      total = aNum(p['total']);
      comBs = aNum(p['comision_bs']);
    } else {
      final vueltosBsTotal = aMapa(f['vueltos_bs']).values.fold<double>(0.0, (acc, v) => acc + aNum(v));
      total = aNum(f['dolares']) -
          aNum(f['vuelto_entregado']) -
          vueltosBsTotal / tasa -
          aNum(f['reembolsos_usd']) -
          aNum(f['reembolsos_bs']) / tasa -
          aNum(f['faltante_devolucion']) +
          aNum(f['anticipo']) +
          aNum(f['binance_usd']) +
          aNum(f['cashea_usd']) +
          aNum(f['zelle_usd']) +
          aNum(f['banesco_usd']) +
          (aNum(f['bs_efectivo']) +
                  aNum(f['biopago_bs']) +
                  aNum(f['pago_movil_bs']) +
                  aNum(f['transferencia_bs']) +
                  aNum(f['punto_bs']) +
                  aNum(f['banesco_rey_bs']) +
                  aNum(f['banca_amiga_bs'])) /
              tasa -
          aNum(f['sobrante_tasa']) -
          comBs / tasa;
      total = (total * 10000).round() / 10000;
    }
    final op = aNum(f['monto_operaciones']);
    final dif = total - op;
    String color = 'ok';
    String etiqueta = 'Cuadra exacto';
    if (dif.abs() >= 0.01) {
      if (dif > 0) {
        color = 'ok';
        etiqueta = '+ \$ ${formatoMonto(dif)}';
      } else {
        color = dif > -1.5 ? 'aviso' : 'mal';
        etiqueta = '- \$ ${formatoMonto(dif.abs())}';
      }
    }
    final bsHm = ((baseCom - comBs) * 100).round() / 100;
    return (
      operaciones: op,
      total: total,
      difMostrar: dif,
      color: color,
      etiquetaDif: etiqueta,
      comBs: comBs,
      bsTransferirHm: bsHm,
      baseCom: baseCom,
    );
  }

  Future<void> _elegirSoporte(Map<String, dynamic> s) async {
    final clave = aTexto(s['clave']);
    final max = aInt(s['maximo']) > 0 ? aInt(s['maximo']) : 3;
    final actuales = _archivos[clave] ?? const <ArchivoSoporteLocal>[];
    final disponibles = (max - actuales.length).clamp(0, max);
    if (disponibles <= 0) {
      avisoCorto(context, 'Máximo $max archivos para este soporte.', mal: true);
      return;
    }
    final List<ArchivoSoporteLocal> elegidos;
    if (elegirSoportesCierreDePrueba != null) {
      elegidos = await elegirSoportesCierreDePrueba!(clave, disponibles);
    } else {
      elegidos = await elegirArchivosSoporteModal(context, disponibles: disponibles, permitirMultiple: true);
    }
    if (!mounted || elegidos.isEmpty) return;
    setState(() {
      final comb = [...actuales, ...elegidos];
      _archivos[clave] = comb.length > max ? comb.sublist(0, max) : comb;
    });
  }

  Future<void> _enviarCaja(Map<String, dynamic> form) async {
    if (_enviando) return;
    final defs = aListaDeMapas(form['soportes_definicion']);
    for (final s in defs) {
      final clave = aTexto(s['clave']);
      final files = _archivos[clave] ?? const <ArchivoSoporteLocal>[];
      final max = aInt(s['maximo']) > 0 ? aInt(s['maximo']) : 3;
      if (aBool(s['obligatorio']) && files.isEmpty) {
        avisoCorto(context, 'Falta subir el soporte de ${aTexto(s['etiqueta'])}.', mal: true);
        return;
      }
      if (files.length > max) {
        avisoCorto(context, 'Máximo $max archivos en ${aTexto(s['etiqueta'])}.', mal: true);
        return;
      }
    }

    final camposEnvio = aMapa(form['campos_envio']);
    final campos = <String, String>{};
    for (final e in camposEnvio.entries) {
      final k = e.key;
      final v = e.value;
      if (k == 'tasas_metodo' && v is Map) {
        for (final tm in v.entries) {
          campos['tasas_metodo[${tm.key}]'] = aTexto(tm.value);
        }
      } else if (k == 'vueltos_bs' && v is Map) {
        for (final vb in v.entries) {
          campos['vueltos_bs[${vb.key}]'] = aTexto(vb.value);
        }
      } else if (k == 'puntos' && v is List) {
        for (var i = 0; i < v.length; i++) {
          final p = aMapa(v[i]);
          campos['puntos[$i][punto_venta_id]'] = aTexto(p['punto_venta_id']);
          campos['puntos[$i][nombre]'] = aTexto(p['nombre']);
          campos['puntos[$i][monto_bs]'] = aTexto(p['monto_bs']);
        }
      } else {
        campos[k] = aTexto(v);
      }
    }
    campos['aplica_comision'] = _comision ? '1' : '0';
    campos['observacion'] = _obs.text.trim();

    final archivos = <({String campo, File archivo, String nombre, String? tipo})>[];
    for (final s in defs) {
      final clave = aTexto(s['clave']);
      final inputName = aTexto(s['input_name']);
      for (final f in _archivos[clave] ?? const <ArchivoSoporteLocal>[]) {
        archivos.add((campo: inputName, archivo: f.archivo, nombre: f.nombre, tipo: f.tipo));
      }
    }

    setState(() => _enviando = true);
    try {
      final r = exigirExito(await widget.api.enviarConArchivos('/caja-tienda', campos: campos, archivos: archivos));
      if (!mounted) return;
      final msg = aTexto(r['msg']).trim().isNotEmpty ? aTexto(r['msg']).trim() : 'Caja guardada correctamente.';
      avisoCorto(context, msg);
      _ultimoMsg = msg;

      final det = exigirExito(await widget.api.get('/caja-tienda/mi-cierre/cierre/${widget.cierreId}'));
      if (!mounted) return;
      final cierreNuevo = aMapa(det['cierre']);
      final cajas = aListaDeMapas(cierreNuevo['cajas']);
      final faltaIdx = cajas.indexWhere((k) => !aBool(k['guardada']));
      setState(() {
        _enviando = false;
        _cierre = cierreNuevo;
        _cajaIdx = faltaIdx >= 0 ? faltaIdx : 0;
        _comision = false;
        _obs.clear();
        _archivos.clear();
      });
      if (faltaIdx < 0) {
        final okMsg = 'Tu cierre #${widget.cierreId} (${aTexto(cierreNuevo['tiendas'])}) quedó completo y pasó a «por recibir».';
        _ultimoMsg = okMsg;
        Navigator.of(context).pop(okMsg);
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      avisoCorto(context, e.sinRed ? 'Sin conexión. Inténtalo de nuevo.' : e.mensaje, mal: true);
    }
  }

  Future<void> _irACuadrar() async {
    final msg = await abrirCuadrarCaja(context, api: widget.api, cierreId: widget.cierreId);
    if (!mounted) return;
    if (msg != null) {
      _ultimoMsg = msg;
      Navigator.of(context).pop(msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _cierre;
    final cajas = aListaDeMapas(c?['cajas']);
    final idx = cajas.isEmpty ? 0 : _cajaIdx.clamp(0, cajas.length - 1);
    final caja = cajas.isEmpty ? null : cajas[idx];

    final sub = c == null ? '' : '${aTexto(c['dia'])} ${aTexto(c['fecha'])} · ${aTexto(c['cajero'])} · ${aTexto(c['estado'])}';

    final form = aMapa(caja?['formulario']);
    final camposEnvio = aMapa(form['campos_envio']);
    final puedeGuardar = caja != null && !aBool(caja['guardada']) && aBool(caja['puede_guardar']) && form.isNotEmpty && aTexto(caja['bloqueo']).isEmpty;
    final prev = puedeGuardar ? _calcularPreview(camposEnvio, form) : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_ultimoMsg);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.fondo,
          surfaceTintColor: Colors.transparent,
          foregroundColor: pal.tinta,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c == null
                    ? 'Cierre #${widget.cierreId}'
                    : 'Cierre #${widget.cierreId} · ${aTexto(c['tiendas']).isEmpty ? aTexto(caja?['tienda']) : aTexto(c['tiendas'])}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
              ),
              if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: pal.gris)),
            ],
          ),
        ),
        body: c == null
            ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
            : RefreshIndicator(
                onRefresh: () => _cargar(silencio: true),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(14, 10, 14, 28 + MediaQuery.paddingOf(context).bottom),
                  children: [
                    if (_cargando) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(minHeight: 2)),
                    if (aListaDeMapas(c['pasos']).isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
                        child: PasosCierreCaja(pasos: aListaDeMapas(c['pasos'])),
                      ),
                    if (c['devolucion_activa'] is Map) _tarjetaDevActiva(aMapa(c['devolucion_activa']), puedeCuadrar: aBool(c['puede_cuadrar'])),
                    if (cajas.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (var i = 0; i < cajas.length; i++) ...[
                                if (i > 0) const SizedBox(width: 8),
                                ChoiceChip(
                                  selected: i == idx,
                                  label: Text('${aBool(cajas[i]['guardada']) ? '✓' : '●'} ${aTexto(cajas[i]['tienda'])}'),
                                  onSelected: (_) => setState(() {
                                    _cajaIdx = i;
                                    _comision = false;
                                    _obs.clear();
                                    _archivos.clear();
                                  }),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    if (caja == null)
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
                        child: Text('Este cierre no tiene cajas asignadas.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
                      )
                    else if (aBool(caja['guardada'])) ...[
                      ..._cuerpoGuardada(c, caja),
                    ] else if (!aBool(caja['puede_guardar']) || form.isEmpty)
                      _cajaError('No puedes cerrar esta caja', 'Verifica que tengas permiso y la tienda asignada, o que tengas activado «Maneja cierre».')
                    else if (aTexto(caja['bloqueo']).isNotEmpty)
                      _cajaError('⚠️ Cierre bloqueado temporalmente', aTexto(caja['bloqueo']))
                    else
                      ..._cuerpoFormulario(caja, form, camposEnvio, prev!),
                  ],
                ),
              ),
        bottomNavigationBar: prev == null
            ? null
            : SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(color: pal.fondo, border: Border(top: BorderSide(color: pal.borde))),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Total a cerrar', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                            Text(
                              '\$ ${formatoMonto(prev.total)}',
                              key: const ValueKey('mi_cierre_bar_total'),
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        key: const ValueKey('btn_guardar_cerrar_caja'),
                        onPressed: _enviando ? null : () => _enviarCaja(form),
                        style: FilledButton.styleFrom(
                          backgroundColor: _teal,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(_enviando ? 'Guardando caja…' : '✓ Guardar y cerrar caja', style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _tarjetaDevActiva(Map<String, dynamic> dev, {required bool puedeCuadrar}) {
    final por = aTexto(dev['por']);
    final obs = aTexto(dev['observacion']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFFFF7ED)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.claro(const Color(0xFFFDBA74))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '↩️ Devuelto para corrección${por.isEmpty ? '' : ' por $por'}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(_naranja)),
          ),
          if (obs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text('«$obs»', style: TextStyle(fontSize: 13, color: pal.oscuro(const Color(0xFF7C2D12)))),
            ),
          if (puedeCuadrar) ...[
            const SizedBox(height: 8),
            FilledButton(
              key: const ValueKey('btn_ir_cuadrar_detalle'),
              onPressed: _irACuadrar,
              style: FilledButton.styleFrom(backgroundColor: _naranja, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(42)),
              child: const Text('🔧 Cuadrar caja ahora', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _cajaError(String titulo, String desc) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFFDECEC)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(_rojo))),
            const SizedBox(height: 4),
            Text(desc, style: TextStyle(fontSize: 13, color: pal.tinta2)),
          ],
        ),
      );

  List<Widget> _cuerpoGuardada(Map<String, dynamic> c, Map<String, dynamic> caja) {
    final colorDif = switch (aTexto(caja['color'])) { 'mal' => _rojo, 'aviso' => _ambar, _ => _verde };
    final campos = aListaDeMapas(caja['campos']);
    final porGrupo = <String, List<Map<String, dynamic>>>{'dolares': [], 'bolivares': [], 'ajustes': []};
    for (final f in campos) {
      final g = aTexto(f['g']);
      if (porGrupo.containsKey(g)) {
        porGrupo[g]!.add(f);
      } else if (g != 'operaciones') {
        porGrupo['dolares']!.add(f);
      }
    }
    const titulos = {'dolares': 'En dólares', 'bolivares': 'En bolívares', 'ajustes': 'Saldos y ajustes'};
    final sops = aListaDeMapas(caja['soportes']);
    final historial = aListaDeMapas(c['historial']);

    return [
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
        child: Row(
          children: [
            _kpi('Operac. POS', '\$ ${aTexto(caja['operaciones'])}'),
            const SizedBox(width: 8),
            _kpi('Cobrado', '\$ ${aTexto(caja['total'])}'),
            const SizedBox(width: 8),
            _kpi('Diferencia', '\$ ${aTexto(caja['diferencia'])}', color: colorDif),
          ],
        ),
      ),
      for (final g in ['dolares', 'bolivares', 'ajustes'])
        if (porGrupo[g]!.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(titulos[g]!.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.gris)),
                const SizedBox(height: 6),
                for (final f in porGrupo[g]!)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.rayaSuave))),
                    child: Row(
                      children: [
                        Expanded(child: Text(aTexto(f['e']), style: TextStyle(fontSize: 13, color: pal.tinta2))),
                        Text(aTexto(f['v']), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      if (aTexto(caja['observacion']).isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('OBSERVACIÓN', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.gris)),
              const SizedBox(height: 4),
              Text(aTexto(caja['observacion']), style: TextStyle(fontSize: 13.5, color: pal.tinta)),
            ],
          ),
        ),
      if (sops.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('SOPORTES (${sops.length})', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.gris)),
              const SizedBox(height: 8),
              GaleriaSoportes(
                titulo: 'Soporte',
                soportes: [
                  for (final s in sops)
                    () {
                      final raw = aTexto(s['url']);
                      final url = raw.startsWith('http://') || raw.startsWith('https://') ? raw : urlDelSitio(raw);
                      final pdf = aBool(s['pdf']) || (url.isNotEmpty && esPdf(url));
                      return Soporte(
                        imagen: (!pdf && url.isNotEmpty) ? NetworkImage(url) : null,
                        pdf: pdf,
                        alAbrirAparte: url.isEmpty ? null : () => abrirEnlace(context, url),
                      );
                    }(),
                ],
              ),
            ],
          ),
        ),
      if (historial.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
          child: HistorialCierreCaja(historial: historial, colapsable: true, inicialmenteAbierto: historial.length <= 4),
        ),
    ];
  }

  List<Widget> _cuerpoFormulario(
    Map<String, dynamic> caja,
    Map<String, dynamic> form,
    Map<String, dynamic> f,
    ({
      double operaciones,
      double total,
      double difMostrar,
      String color,
      String etiquetaDif,
      double comBs,
      double bsTransferirHm,
      double baseCom,
    }) prev,
  ) {
    final fact = aMapa(form['facturado']);
    final bancos = aMapa(form['bancos_propios']);
    final vueltosBs = aMapa(f['vueltos_bs']);
    final vueltoApiBs = aNum(vueltosBs['pago_movil_banesco_bs']);
    final tasaVal = aNum(f['tasa']);
    final colorDif = switch (prev.color) { 'mal' => _rojo, 'aviso' => _ambar, _ => _verde };

    final metodos = <({String et, double val, String mon, double? raw})>[
      (et: r'$ Efectivo', val: aNum(f['dolares']), mon: r'$', raw: null),
      (et: r'Binance $', val: aNum(f['binance_usd']), mon: r'$', raw: null),
      (et: r'Zelle $', val: aNum(f['zelle_usd']), mon: r'$', raw: null),
      (et: r'Banesco Panamá $', val: aNum(f['banesco_usd']), mon: r'$', raw: null),
      (et: r'Cashea $', val: aNum(f['cashea_usd']), mon: r'$', raw: null),
      (et: 'Bs Efectivo', val: aNum(f['bs_efectivo']), mon: 'Bs', raw: null),
      (et: 'Transferencia Bs', val: aNum(f['transferencia_bs']), mon: 'Bs', raw: null),
      (et: 'Pago móvil Bs', val: aNum(f['pago_movil_bs']), mon: 'Bs', raw: null),
      (et: 'Punto de venta Bs', val: aNum(f['punto_bs']), mon: 'Bs', raw: null),
      (et: 'Biopago Bs', val: aNum(f['biopago_bs']), mon: 'Bs', raw: null),
      for (final e in bancos.entries)
        if (!const {'banesco_rey_bs', 'banca_amiga_bs'}.contains(e.key) && f.containsKey(e.key))
          (et: '${aTexto(e.value)} Bs', val: aNum(f[e.key]), mon: 'Bs', raw: null),
      (et: 'Banesco El Rey Bs', val: aNum(f['banesco_rey_bs']), mon: 'Bs', raw: null),
      (et: 'Banca Amiga Bs', val: aNum(f['banca_amiga_bs']), mon: 'Bs', raw: null),
      (et: r'Vuelto entregado $', val: -aNum(f['vuelto_entregado']).abs(), mon: r'$', raw: aNum(f['vuelto_entregado'])),
      for (final vb in vueltosBs.entries)
        if (vb.key != 'pago_movil_banesco_bs' && aNum(vb.value) > 0.005)
          (et: 'Vuelto en ${aTexto(bancos[vb.key]).isNotEmpty ? aTexto(bancos[vb.key]) : vb.key} Bs', val: -aNum(vb.value).abs(), mon: 'Bs', raw: aNum(vb.value)),
      (et: r'Anticipo / Saldo aplicado $', val: aNum(f['anticipo']), mon: r'$', raw: null),
      (et: r'Reembolso caja $', val: -aNum(f['reembolsos_usd']).abs(), mon: r'$', raw: aNum(f['reembolsos_usd'])),
      (et: 'Reembolso caja Bs', val: -aNum(f['reembolsos_bs']).abs(), mon: 'Bs', raw: aNum(f['reembolsos_bs'])),
    ];

    final activos = metodos.where((m) => (m.raw ?? m.val).abs() > 0.005).toList();
    final ceros = metodos.where((m) => (m.raw ?? m.val).abs() <= 0.005).toList();

    final defs = aListaDeMapas(form['soportes_definicion']);
    final obligatorios = defs.where((s) => aBool(s['obligatorio'])).toList();
    final opcionales = defs.where((s) => !aBool(s['obligatorio'])).toList();

    return [
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(aTexto(caja['tienda']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: pal.claro(const Color(0xFFCCFBF1)), borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    'Tasa BCV: Bs ${formatoMonto(aNum(f['tasa']))}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(_teal)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _kpi('Operac. POS', '\$ ${formatoMonto(prev.operaciones)}'),
                const SizedBox(width: 8),
                _kpi('Cobrado', '\$ ${formatoMonto(prev.total)}', valueKey: const ValueKey('mi_cierre_kpi_cobrado')),
                const SizedBox(width: 8),
                _kpi('Diferencia', prev.etiquetaDif, color: colorDif),
              ],
            ),
            if (vueltoApiBs > 0.005) ...[
              const SizedBox(height: 10),
              Container(
                key: const ValueKey('mi_cierre_vuelto_api_banesco'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFF0F9FF)),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.claro(const Color(0xFF7DD3FC))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '🏦 Vuelto por API Banesco (Pago Móvil)',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF0369A1))),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Enviado desde el POS · se descuenta del total',
                            style: TextStyle(fontSize: 11, color: pal.oscuro(const Color(0xFF0C4A6E))),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '-Bs ${formatoMonto(vueltoApiBs)}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: pal.oscuro(const Color(0xFF0C4A6E)),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (tasaVal > 0)
                          Text(
                            '≈ -\$ ${formatoMonto(vueltoApiBs / tasaVal)} (BCV)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: pal.oscuro(const Color(0xFF0369A1)),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (aInt(fact['facturado_n']) > 0) ...[
              const SizedBox(height: 9),
              Container(
                padding: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.rayaSuave))),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text('Facturado (${aInt(fact['facturado_n'])}): \$ ${formatoMonto(aNum(fact['facturado_usd']))}', style: TextStyle(fontSize: 12, color: pal.gris)),
                    Text('Contado: \$ ${formatoMonto(aNum(fact['contado_usd']))}', style: TextStyle(fontSize: 12, color: pal.gris)),
                    if (aNum(fact['credito_usd']) > 0)
                      Text('Crédito: \$ ${formatoMonto(aNum(fact['credito_usd']))}', style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('DESGLOSE DE VENTAS (POS)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.gris))),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: pal.rayaSuave, borderRadius: BorderRadius.circular(999)),
                  child: Text('Solo lectura', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.gris)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (activos.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text('Caja en \$0,00 (sin cobros en efectivo/banco).', style: TextStyle(fontSize: 13, color: pal.gris)),
              )
            else
              for (final m in activos)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.rayaSuave))),
                  child: Row(
                    children: [
                      Expanded(child: Text(m.et, style: TextStyle(fontSize: 13, color: pal.tinta2))),
                      Text(
                        '${m.val < 0 ? '-' : ''}${m.mon} ${formatoMonto(m.val.abs())}',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                ),
            if (ceros.isNotEmpty)
              Material(
                type: MaterialType.transparency,
                child: Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text('Ver métodos en 0,00 (${ceros.length})', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_teal))),
                    children: [
                      for (final m in ceros)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(child: Text(m.et, style: TextStyle(fontSize: 12.5, color: pal.gris))),
                              Text('${m.mon} 0,00', style: TextStyle(fontSize: 12.5, color: pal.gris2, fontFeatures: const [FontFeature.tabularFigures()])),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (prev.baseCom > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('¿Aplicar 0,3 % de comisión bancaria?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta)),
                              const SizedBox(height: 2),
                              Text(
                                _comision
                                    ? 'Comisión: Bs ${formatoMonto(prev.comBs)} · Transferir HM: Bs ${formatoMonto(prev.bsTransferirHm)}'
                                    : 'Transferir HM: Bs ${formatoMonto(prev.bsTransferirHm)} (sin 0,3 %)',
                                style: TextStyle(fontSize: 11.5, color: pal.gris),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        SegmentedButton<bool>(
                          key: const ValueKey('seg_comision_mi_cierre'),
                          showSelectedIcon: false,
                          style: SegmentedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          segments: const [
                            ButtonSegment<bool>(value: false, label: Text('No')),
                            ButtonSegment<bool>(value: true, label: Text('Sí')),
                          ],
                          selected: {_comision},
                          onSelectionChanged: (s) => setState(() => _comision = s.first),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('COMPROBANTES / SOPORTES', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.gris)),
            const SizedBox(height: 8),
            if (obligatorios.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('No hay soportes obligatorios para los montos de esta caja.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
              )
            else
              for (final s in obligatorios) _tarjetaSoporteNuevo(s),
            if (opcionales.isNotEmpty)
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Otros soportes opcionales (${opcionales.length})', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(_teal))),
                  children: [for (final s in opcionales) _tarjetaSoporteNuevo(s)],
                ),
              ),
          ],
        ),
      ),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
        child: TextField(
          key: const ValueKey('inp_obs_mi_cierre'),
          controller: _obs,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: 'Observación de la caja (opcional)',
            hintText: 'Ej: Todo cuadrado, billetes en buen estado…',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
    ];
  }

  Widget _kpi(String label, String valor, {Color? color, Key? valueKey}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(color: pal.rayaSuave, borderRadius: BorderRadius.circular(9)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.gris)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  valor,
                  key: valueKey,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: color != null ? pal.oscuro(color) : pal.tinta,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _tarjetaSoporteNuevo(Map<String, dynamic> s) {
    final clave = aTexto(s['clave']);
    final etiqueta = aTexto(s['etiqueta']);
    final moneda = aTexto(s['moneda']);
    final monto = aNum(s['monto']);
    final max = aInt(s['maximo']) > 0 ? aInt(s['maximo']) : 3;
    final obligatorio = aBool(s['obligatorio']);
    final files = _archivos[clave] ?? const <ArchivoSoporteLocal>[];

    final listo = files.isNotEmpty;
    final bordeColor = obligatorio ? (listo ? _verde : _ambar) : pal.borde;
    final badgeFondo = obligatorio ? (listo ? const Color(0xFFE7F6EC) : const Color(0xFFFFF4E5)) : pal.rayaSuave;
    final badgeLetra = obligatorio ? (listo ? _verde : _ambar) : pal.gris;
    final badgeTxt = obligatorio ? (listo ? '✓ Listo (${files.length})' : 'Obligatorio') : 'Opcional';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.claro(bordeColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(etiqueta, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta)),
                    Text('$moneda ${formatoMonto(monto)} · Máximo $max archivo${max == 1 ? '' : 's'}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: pal.claro(badgeFondo), borderRadius: BorderRadius.circular(999)),
                child: Text(badgeTxt, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(badgeLetra))),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: ValueKey('btn_subir_soporte_$clave'),
            onPressed: () => _elegirSoporte(s),
            style: OutlinedButton.styleFrom(
              foregroundColor: pal.tinta,
              backgroundColor: pal.tarjeta,
              side: BorderSide(color: pal.borde),
              minimumSize: const Size(0, 38),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            ),
            icon: const Icon(Icons.attach_file_rounded, size: 17),
            label: Text(files.isNotEmpty ? 'Agregar más' : 'Subir comprobante', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
          if (files.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < files.length; i++) _miniaturaArchivoNuevo(clave, i, files[i]),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _miniaturaArchivoNuevo(String clave, int i, ArchivoSoporteLocal f) {
    final pdf = f.nombre.toLowerCase().endsWith('.pdf') || f.tipo == 'application/pdf';
    return Stack(
      children: [
        Container(
          width: 82,
          height: 68,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
          child: pdf
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.picture_as_pdf_rounded, color: _rojo), Text('PDF', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.tinta2))]))
              : Image.file(
                  f.archivo,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Center(child: Icon(Icons.image_outlined, color: pal.gris)),
                ),
        ),
        Positioned(
          top: 2,
          right: 2,
          child: GestureDetector(
            key: ValueKey('rm_soporte_${clave}_$i'),
            onTap: () => setState(() => _archivos[clave]?.removeAt(i)),
            child: Container(
              width: 22,
              height: 22,
              decoration: const BoxDecoration(color: Color(0xCC0F172A), shape: BoxShape.circle),
              alignment: Alignment.center,
              child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}
