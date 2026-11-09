import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import '../api/api.dart';
import '../estado/checkin_diario_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import 'control_diario.dart';
import 'visor_imagenes.dart';

// «Check-in diario» del vehículo, del ⊞ (app 0.9.14, 31 oct 2026), como la pantalla del chat web
// (`chat/checkin_diario.blade.php`): elegir el carro (con buscador y la marca «Hecho hoy»), UNA pregunta por pantalla
// con sus opciones grandes (si no lleva foto, elegir avanza sola), la foto con la cámara DE LA APP (con la del teléfono,
// Android puede cerrar la app y la foto se pierde), revisar tocando una fila para volver a esa pregunta, y enviar.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _tinta2 => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFF1D4ED8));
Color get _acentoVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _rojoVelo => pal.claro(const Color(0xFFFEE2E2));
Color get _verde => pal.oscuro(const Color(0xFF15803D));
Color get _verdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get _ambar => pal.oscuro(const Color(0xFFB45309));
Color get _ambarVelo => pal.claro(const Color(0xFFFEF3C7));

/// Abre la herramienta. Devuelve el aviso para el chat, o null si se cerró sin enviar.
Future<String?> abrirCheckinDiario(BuildContext context, {required Api api, int conv = 0}) =>
    Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => CheckinDiarioPantalla(estado: CheckinDiarioEstado(api, conv: conv))));

class CheckinDiarioPantalla extends StatefulWidget {
  const CheckinDiarioPantalla({super.key, required this.estado});

  final CheckinDiarioEstado estado;

  @override
  State<CheckinDiarioPantalla> createState() => _CheckinDiarioPantallaState();
}

class _CheckinDiarioPantallaState extends State<CheckinDiarioPantalla> {
  CheckinDiarioEstado get _e => widget.estado;
  final _buscar = TextEditingController();
  final _respuesta = TextEditingController();
  final _observacion = TextEditingController();
  Timer? _avanza;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.abrir();
  }

  @override
  void dispose() {
    _avanza?.cancel();
    _e.removeListener(_alCambiar);
    _e.cerrar();
    _buscar.dispose();
    _respuesta.dispose();
    _observacion.dispose();
    super.dispose();
  }

  int _pasoMostrado = -1;

  void _alCambiar() {
    if (!mounted) return;
    // Al llegar a una pregunta escrita, la casilla con lo que ya se respondió.
    if (_e.paso != _pasoMostrado) {
      _pasoMostrado = _e.paso;
      final p = _e.pregunta;
      if (p != null) _respuesta.text = _e.respuestas[p.id] ?? '';
    }
    setState(() {});
  }

  void _aviso(String t, {bool mal = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t), behavior: SnackBarBehavior.floating, backgroundColor: mal ? const Color(0xFF991B1B) : null));
  }

  void _siguiente() {
    FocusScope.of(context).unfocus();
    _avanza?.cancel();
    if (_e.paso == _e.pasoRevisar) {
      _enviar();
      return;
    }
    final f = _e.siguiente();
    if (f != null) {
      HapticFeedback.mediumImpact();
      _aviso(f, mal: true);
    }
  }

  Future<void> _enviar() async {
    final error = await _e.enviar();
    if (!mounted) return;
    if (error != null) {
      HapticFeedback.mediumImpact();
      _aviso(error, mal: true);
    } else {
      HapticFeedback.lightImpact();
    }
  }

  Future<void> _foto(PreguntaCheckin p) async {
    final x = await pedirFoto(context, ImageSource.camera, lado: 1600, calidad: 82);
    if (x == null || !mounted) return;
    final f = File(x.path);
    if (await f.length() > _e.bytes) {
      _aviso('La foto pasa de ${(_e.bytes / 1000000).round()} MB: tómala otra vez.', mal: true);
      return;
    }
    _e.ponerFoto(p, f);
  }

  /// Elegir una opción: si la pregunta no lleva foto, avanza sola (como la web), con un respiro para ver lo elegido.
  void _elegir(PreguntaCheckin p, String t) {
    HapticFeedback.selectionClick();
    _e.responder(p, t);
    _avanza?.cancel();
    if (!p.conFoto) {
      _avanza = Timer(const Duration(milliseconds: 260), () {
        if (mounted && _e.pregunta?.id == p.id) _siguiente();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cargado = !_e.cargando && _e.error == null && (_e.vehiculos.isNotEmpty || _e.preguntas.isNotEmpty);
    return PopScope(
      canPop: _e.paso <= 0 || _e.enviado != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_e.enviando) _e.atras();
      },
      child: Scaffold(
        backgroundColor: _suelo,
        body: SafeArea(
          child: _e.cargando || (!cargado && _e.error == null)
              ? (_e.cargando ? const CargandoFicha() : _vacio())
              : _e.error != null
                  ? Column(children: [
                      Align(alignment: Alignment.centerLeft, child: IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded))),
                      Expanded(child: CargandoFicha(error: _e.error, alReintentar: _e.abrir)),
                    ])
                  : _e.enviado != null
                      ? _listo()
                      : Column(
                          children: [
                            _cabecera(),
                            Expanded(child: _cuerpo()),
                            if (_e.paso > 0) _pie(),
                          ],
                        ),
        ),
      ),
    );
  }

  Widget _vacio() => Column(children: [
        Align(alignment: Alignment.centerLeft, child: IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded))),
        Expanded(child: Center(child: Padding(padding: const EdgeInsets.all(28), child: Text('No hay vehículos activos o la plantilla no tiene preguntas.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: _gris))))),
      ]);

  Widget _cabecera() {
    final n = _e.preguntas.length;
    final p = _e.pregunta;
    final titulo = _e.paso == 0 ? '¿Qué vehículo revisas?' : (p != null ? 'Pregunta ${_e.paso} de $n' : 'Revisa y envía');
    final v = _e.vehiculo;
    return Container(
      color: _papel,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 12),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: _e.paso == 0 ? 'Cerrar' : 'Atrás',
                onPressed: () {
                  if (!_e.atras()) Navigator.of(context).maybePop();
                },
                icon: Icon(_e.paso == 0 ? Icons.close_rounded : Icons.arrow_back_rounded, color: _tinta),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                    Text(v == null ? 'Check-in diario del vehículo' : '${aTexto(v['nombre'])}${aTexto(v['placa']).isEmpty ? '' : ' · ${aTexto(v['placa'])}'}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
                  ],
                ),
              ),
            ],
          ),
          if (_e.paso > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 0, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: _e.paso / _e.pasoRevisar, minHeight: 4, color: _acento, backgroundColor: _linea),
              ),
            ),
        ],
      ),
    );
  }

  Widget _cuerpo() {
    if (_e.paso == 0) return _vehiculos();
    final p = _e.pregunta;
    if (p != null) return _pregunta(p);
    return _revisar();
  }

  Widget _pie() {
    final revisar = _e.paso == _e.pasoRevisar;
    return Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SizedBox(
          height: 52,
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('cd_seguir'),
            onPressed: _e.enviando ? null : _siguiente,
            style: FilledButton.styleFrom(backgroundColor: revisar ? _verde : _acento, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            child: _e.enviando
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : Text(revisar ? 'Enviar el check-in' : 'Seguir', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }

  // ── El carro ───────────────────────────────────────────────

  Widget _vehiculos() {
    final q = _buscar.text.trim().toLowerCase();
    final lista = _e.vehiculos.where((v) => q.isEmpty || '${aTexto(v['nombre'])} ${aTexto(v['placa'])} ${aTexto(v['detalle'])}'.toLowerCase().contains(q)).toList();
    return Column(
      children: [
        if (_e.vehiculos.length > 5)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: TextField(
              key: const ValueKey('cd_buscar'),
              controller: _buscar,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Buscar por marca, modelo o placa',
                isDense: true,
                filled: true,
                fillColor: _papel,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
              ),
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            itemCount: lista.length + (_e.ofreceAviso ? 1 : 0),
            itemBuilder: (_, i) {
              if (i == lista.length) return _botonAviso();
              final v = lista[i];
              final aviso = _e.avisoVivo(v);
              final hoy = v['hoy'] is Map ? aMapa(v['hoy']) : null;
              final alertas = aInt(hoy?['alertas']);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: _papel,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    key: ValueKey('cd_vehiculo_${aInt(v['id'])}'),
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => _e.elegirVehiculo(v),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: _acentoVelo, borderRadius: BorderRadius.circular(13)),
                            child: const Text('🚐', style: TextStyle(fontSize: 22)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(aTexto(v['nombre']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta)),
                                    if (aTexto(v['placa']).isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(color: _acentoVelo, borderRadius: BorderRadius.circular(6)),
                                        child: Text(aTexto(v['placa']), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7, color: _acento)),
                                      ),
                                  ],
                                ),
                                if (aTexto(v['detalle']).isNotEmpty) Text(aTexto(v['detalle']), style: TextStyle(fontSize: 13, color: _gris)),
                                if (hoy != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      '${alertas > 0 ? '⚠️ $alertas por revisar' : '✅ Hecho hoy'} · ${aTexto(hoy['hora'])}${aTexto(hoy['por']).isEmpty ? '' : ' · ${aTexto(hoy['por'])}'}',
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: alertas > 0 ? _rojo : _verde),
                                    ),
                                  )
                                else if (_e.conControl)
                                  // El control diario (0.9.31): lo que pasa hoy con un carro sin chequeo.
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: switch (aviso) {
                                      'pendiente' => _chip('⚠ Aviso por aprobar', _ambarVelo, _ambar, ValueKey('cd_chip_${aInt(v['id'])}')),
                                      'aprobado' => _chip('Justificado hoy', _acentoVelo, _acento, ValueKey('cd_chip_${aInt(v['id'])}')),
                                      _ => _chip('Pendiente hoy', _suelo, _gris, ValueKey('cd_chip_${aInt(v['id'])}')),
                                    },
                                  ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, color: _gris),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _chip(String t, Color fondo, Color letra, Key key) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          key: key,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(20), border: Border.all(color: _linea)),
          child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: letra)),
        ),
      );

  /// «⚠ No se le pudo hacer a un carro»: el aviso de hoy, que queda por aprobar (0.9.31).
  Widget _botonAviso() => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: OutlinedButton(
          key: const ValueKey('cd_no_se_pudo'),
          onPressed: _avisar,
          style: OutlinedButton.styleFrom(
            foregroundColor: _ambar,
            side: BorderSide(color: _ambar.withValues(alpha: 0.45), width: 1.5),
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          child: const Text('⚠ No se le pudo hacer a un carro', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        ),
      );

  Future<void> _avisar() async {
    final msg = await abrirAvisoNoSePudo(
      context,
      api: _e.api,
      fecha: _e.hoy,
      motivos: _e.motivos.isEmpty ? motivosDeAvisoDeLaApp : _e.motivos,
      vehiculos: _e.sinHacerHoy,
      conv: _e.conv,
    );
    if (msg == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
    await _e.abrir();
  }

  // ── Una pregunta ───────────────────────────────────────────

  Widget _pregunta(PreguntaCheckin p) {
    final r = _e.respuestas[p.id];
    final foto = _e.fotos[p.id];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        Text(p.texto, style: TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: _tinta)),
        if (!p.obligatoria && !p.soloFoto) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Opcional', style: TextStyle(fontSize: 13, color: _gris))),
        const SizedBox(height: 16),
        if (p.tipo == 'opciones')
          for (final o in p.opciones)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _Opcion(texto: o.t, mal: o.mal, elegida: r == o.t, alTocar: () => _elegir(p, o.t)),
            )
        else if (p.tipo == 'texto' || p.tipo == 'numero')
          TextField(
            key: ValueKey('cd_respuesta_${p.id}'),
            controller: _respuesta,
            autofocus: !p.conFoto,
            keyboardType: p.tipo == 'numero' ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
            textCapitalization: TextCapitalization.sentences,
            maxLength: p.tipo == 'texto' ? 500 : 20,
            minLines: p.tipo == 'texto' ? 2 : 1,
            maxLines: p.tipo == 'texto' ? 5 : 1,
            onChanged: (v) => _e.responder(p, v),
            style: TextStyle(fontSize: p.tipo == 'numero' ? 24 : 17, fontWeight: p.tipo == 'numero' ? FontWeight.w800 : FontWeight.w500, color: _tinta),
            decoration: InputDecoration(
              hintText: p.tipo == 'numero' ? '0' : 'Escribe aquí',
              counterText: '',
              filled: true,
              fillColor: _papel,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: _linea)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: _linea)),
            ),
          ),
        if (p.conFoto || p.soloFoto) ...[
          const SizedBox(height: 14),
          if (foto == null)
            Material(
              color: _acentoVelo,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                key: ValueKey('cd_foto_${p.id}'),
                borderRadius: BorderRadius.circular(18),
                onTap: () => _foto(p),
                child: SizedBox(
                  height: 140,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.photo_camera_outlined, size: 36, color: _acento),
                      const SizedBox(height: 8),
                      Text(p.conFoto ? 'Tomar la foto (obligatoria)' : 'Tomar la foto', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _acento)),
                    ],
                  ),
                ),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GestureDetector(
                  onTap: () => verImagenes(context, [FileImage(foto)], titulo: p.texto),
                  child: ClipRRect(borderRadius: BorderRadius.circular(18), child: AspectRatio(aspectRatio: 4 / 3, child: Image.file(foto, fit: BoxFit.cover))),
                ),
                TextButton.icon(onPressed: () => _foto(p), icon: const Icon(Icons.refresh_rounded), label: const Text('Repetir la foto')),
              ],
            ),
        ],
      ],
    );
  }

  // ── Revisar ────────────────────────────────────────────────

  Widget _revisar() {
    final alertas = _e.alertas;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(color: alertas > 0 ? _rojoVelo : _verdeVelo, borderRadius: BorderRadius.circular(14)),
          child: Text(alertas > 0 ? '⚠️ ${alertas == 1 ? 'Hay 1 cosa por revisar' : 'Hay $alertas cosas por revisar'}' : '✅ Todo en orden',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: alertas > 0 ? _rojo : _verde)),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
          child: Column(
            children: [
              for (var i = 0; i < _e.preguntas.length; i++) _filaRevisar(i),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text('Observación', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tinta2)),
        const SizedBox(height: 6),
        TextField(
          key: const ValueKey('cd_observacion'),
          controller: _observacion,
          minLines: 2,
          maxLines: 5,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (v) => _e.observacion = v,
          decoration: InputDecoration(
            hintText: 'Opcional · algo que deban saber',
            counterText: '',
            filled: true,
            fillColor: _papel,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
          ),
        ),
      ],
    );
  }

  Widget _filaRevisar(int i) {
    final p = _e.preguntas[i];
    final r = (_e.respuestas[p.id] ?? '').trim();
    final mal = _e.esMala(p);
    final foto = _e.fotos[p.id];
    final texto = p.soloFoto ? (foto != null ? 'Foto' : '—') : (r.isEmpty ? '—' : r);
    return InkWell(
      key: ValueKey('cd_fila_$i'),
      onTap: () => _e.irA(i + 1),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: _linea))),
        child: Row(
          children: [
            if (foto != null) ...[
              ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(foto, width: 40, height: 40, fit: BoxFit.cover, cacheWidth: 120)),
              const SizedBox(width: 10),
            ],
            Expanded(child: Text(p.texto, style: TextStyle(fontSize: 14, color: _tinta2))),
            const SizedBox(width: 8),
            Flexible(
              child: Text('${mal ? '⚠️ ' : ''}$texto',
                  textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: mal ? _rojo : _tinta)),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: _gris),
          ],
        ),
      ),
    );
  }

  // ── Listo ──────────────────────────────────────────────────

  Widget _listo() {
    final alertas = aInt(_e.enviado?['alertas']);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(color: alertas > 0 ? _rojoVelo : _verdeVelo, shape: BoxShape.circle),
              child: Icon(alertas > 0 ? Icons.report_gmailerrorred_rounded : Icons.check_rounded, size: 50, color: alertas > 0 ? _rojo : _verde),
            ),
          ),
          const SizedBox(height: 18),
          Text(_e.mensaje, textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: _tinta)),
          const SizedBox(height: 8),
          Text(alertas > 0 ? (alertas == 1 ? 'Quedó 1 cosa por revisar.' : 'Quedaron $alertas cosas por revisar.') : 'Todo en orden.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: alertas > 0 ? _rojo : _gris)),
          const SizedBox(height: 26),
          SizedBox(
            height: 52,
            child: FilledButton(
              key: const ValueKey('cd_listo'),
              onPressed: () => Navigator.of(context).pop(_e.mensaje),
              style: FilledButton.styleFrom(backgroundColor: _verde, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              child: const Text('Listo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Una opción grande. La que es un problema, en rojo al elegirla.
class _Opcion extends StatelessWidget {
  const _Opcion({required this.texto, required this.mal, required this.elegida, required this.alTocar});

  final String texto;
  final bool mal;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final color = mal ? _rojo : _acento;
    return Material(
      color: elegida ? (mal ? _rojoVelo : _acentoVelo) : _papel,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: ValueKey('cd_opcion_$texto'),
        borderRadius: BorderRadius.circular(16),
        onTap: alTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: elegida ? color : _linea, width: elegida ? 2 : 1)),
          child: Row(
            children: [
              Expanded(child: Text(texto, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: elegida ? color : _tinta))),
              if (elegida) Icon(mal ? Icons.warning_amber_rounded : Icons.check_circle_rounded, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
