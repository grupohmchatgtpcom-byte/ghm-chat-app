import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'zona_fotos.dart';

const maxFotosProblemaDefault = 5;

const motivosProblemaDefault = <String, String>{
  'danado': 'Dañado / roto',
  'sin_stock': 'Sin existencia física',
  'equivocado': 'Producto equivocado',
  'cantidad': 'Cantidad no cuadra',
  'otro': 'Otro',
};

int leerMaxProblema(dynamic v) => aInt(v) > 0 ? aInt(v) : maxFotosProblemaDefault;

Map<String, String> leerMotivosProblema(dynamic v) {
  if (v is Map && v.isNotEmpty) {
    final out = <String, String>{};
    v.forEach((k, val) {
      final ks = aTexto(k).trim();
      final vs = aTexto(val).trim();
      if (ks.isNotEmpty && vs.isNotEmpty) out[ks] = vs;
    });
    if (out.isNotEmpty) return out;
  }
  return motivosProblemaDefault;
}

/// Bloque colapsable rojo para reportar un problema en predespacho (pedido o transferencia).
class ReportarProblemaPredespacho extends StatefulWidget {
  const ReportarProblemaPredespacho({
    super.key,
    required this.api,
    required this.ruta,
    required this.esTraslado,
    required this.lineas,
    this.maxFotos = maxFotosProblemaDefault,
    this.motivos = motivosProblemaDefault,
    this.ocupado = false,
    this.alCambiarOcupado,
    required this.alReportar,
  });

  final Api api;
  final String ruta;
  final bool esTraslado;
  final List<Map<String, dynamic>> lineas;
  final int maxFotos;
  final Map<String, String> motivos;
  final bool ocupado;
  final ValueChanged<bool>? alCambiarOcupado;
  final VoidCallback alReportar;

  @override
  State<ReportarProblemaPredespacho> createState() => _ReportarProblemaPredespachoState();
}

class _ReportarProblemaPredespachoState extends State<ReportarProblemaPredespacho> {
  bool _abierto = false;
  bool _enviando = false;
  double _progreso = 0;
  final _notas = TextEditingController();
  final _marcadas = <int>{};
  final _motivosLinea = <int, String>{};
  final _notasLinea = <int, TextEditingController>{};
  final _fotos = <File>[];

  Map<String, String> get _motivosEfectivos => widget.motivos.isNotEmpty ? widget.motivos : motivosProblemaDefault;
  int get _maxFotosEfectivo => widget.maxFotos > 0 ? widget.maxFotos : maxFotosProblemaDefault;
  bool get _bloqueado => widget.ocupado || _enviando;

  @override
  void dispose() {
    _notas.dispose();
    for (final c in _notasLinea.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _enviar() async {
    if (_bloqueado) return;
    final notas = _notas.text.trim();
    if (notas.length < 5) {
      avisoCorto(context, 'Describe el problema encontrado (mínimo 5 caracteres).', mal: true);
      return;
    }

    final motivos = _motivosEfectivos;
    final motivoDefault = motivos.keys.first;
    final lineasMap = <String, dynamic>{};
    for (final id in _marcadas) {
      lineasMap['$id'] = {
        'problema': 1,
        'motivo': _motivosLinea[id] ?? motivoDefault,
        'nota': _notasLinea[id]?.text.trim() ?? '',
      };
    }
    final campos = <String, String>{
      'notas': notas,
      if (lineasMap.isNotEmpty) 'lineas': jsonEncode(lineasMap),
    };

    setState(() {
      _enviando = true;
      _progreso = 0;
    });
    widget.alCambiarOcupado?.call(true);

    try {
      final Map<String, dynamic> resp;
      if (_fotos.isNotEmpty) {
        resp = await widget.api.enviarConArchivos(
          widget.ruta,
          campos: campos,
          archivos: [
            for (var i = 0; i < _fotos.length; i++) (campo: 'fotos[]', archivo: _fotos[i], nombre: 'foto${i + 1}.jpg', tipo: null),
          ],
          alProgreso: (p) {
            if (mounted) setState(() => _progreso = p);
          },
        );
      } else {
        resp = await widget.api.post(widget.ruta, campos);
      }
      final r = exigirExito(resp);
      if (!mounted) return;
      avisoCorto(context, aTexto(r['msg']).isEmpty ? 'Problema reportado.' : aTexto(r['msg']));
      widget.alReportar();
      return;
    } on ApiError catch (e) {
      if (mounted) {
        avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se guardó. Inténtalo de nuevo.' : e.mensaje, mal: true);
      }
    }
    if (mounted) {
      setState(() => _enviando = false);
      widget.alCambiarOcupado?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final motivos = _motivosEfectivos;
    final motivoDefault = motivos.keys.first;
    final maxFotos = _maxFotosEfectivo;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton(
            key: const ValueKey('prob_toggle'),
            onPressed: _bloqueado ? null : () => setState(() => _abierto = !_abierto),
            style: OutlinedButton.styleFrom(
              backgroundColor: pal.claro(const Color(0xFFFEF2F2)),
              foregroundColor: pal.oscuro(const Color(0xFFB91C1C)),
              side: BorderSide(color: pal.claro(const Color(0xFFFECACA)), width: 1.5),
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(
              widget.esTraslado ? '⚠ Reportar un problema (revertir stock y devolver a Solicitud)' : '⚠ Reportar un problema (devolver a Facturación)',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
            ),
          ),
          if (_abierto) ...[
            const SizedBox(height: 12),
            if (widget.esTraslado)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFFEF2F2)),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Al reportar el problema:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF991B1B)))),
                    const SizedBox(height: 2),
                    Text(
                      'Se devuelve el stock descontado al origen y el traslado pasa a Solicitados → Rechazadas.',
                      style: TextStyle(fontSize: 13, height: 1.35, color: pal.tinta2),
                    ),
                  ],
                ),
              ),
            if (widget.lineas.isNotEmpty) ...[
              Text('Productos con problema (opcional):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
              const SizedBox(height: 4),
              for (var i = 0; i < widget.lineas.length; i++) ...[
                Builder(builder: (context) {
                  final l = widget.lineas[i];
                  final id = aInt(l['id']);
                  final marcada = _marcadas.contains(id);
                  final motivoActual = motivos.containsKey(_motivosLinea[id]) ? _motivosLinea[id]! : motivoDefault;
                  final ctrlNota = _notasLinea.putIfAbsent(id, TextEditingController.new);
                  return Container(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      border: i == widget.lineas.length - 1 ? null : Border(bottom: BorderSide(color: pal.borde)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: _bloqueado
                              ? null
                              : () => setState(() {
                                    if (marcada) {
                                      _marcadas.remove(id);
                                    } else {
                                      _marcadas.add(id);
                                      _motivosLinea.putIfAbsent(id, () => motivoDefault);
                                    }
                                  }),
                          borderRadius: BorderRadius.circular(8),
                          child: Row(
                            children: [
                              Checkbox(
                                key: ValueKey('prob_linea_$id'),
                                value: marcada,
                                activeColor: const Color(0xFFB91C1C),
                                onChanged: _bloqueado
                                    ? null
                                    : (v) => setState(() {
                                          if (v == true) {
                                            _marcadas.add(id);
                                            _motivosLinea.putIfAbsent(id, () => motivoDefault);
                                          } else {
                                            _marcadas.remove(id);
                                          }
                                        }),
                              ),
                              Expanded(
                                child: Text(
                                  txt(l, 'producto'),
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (marcada)
                          Padding(
                            padding: const EdgeInsets.only(left: 28, top: 4, bottom: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                InputDecorator(
                                  decoration: InputDecoration(
                                    isDense: true,
                                    border: const OutlineInputBorder(),
                                    filled: true,
                                    fillColor: pal.tarjeta,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      key: ValueKey('prob_motivo_$id'),
                                      value: motivoActual,
                                      isExpanded: true,
                                      isDense: true,
                                      items: [
                                        for (final e in motivos.entries)
                                          DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
                                      ],
                                      onChanged: _bloqueado ? null : (v) => setState(() => _motivosLinea[id] = v ?? motivoDefault),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextField(
                                  key: ValueKey('prob_nota_$id'),
                                  controller: ctrlNota,
                                  enabled: !_bloqueado,
                                  maxLength: 200,
                                  decoration: InputDecoration(
                                    hintText: 'Detalle del producto (opcional)',
                                    isDense: true,
                                    border: const OutlineInputBorder(),
                                    filled: true,
                                    fillColor: pal.tarjeta,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  );
                }),
              ],
              const SizedBox(height: 8),
            ],
            TextField(
              key: const ValueKey('prob_notas'),
              controller: _notas,
              enabled: !_bloqueado,
              minLines: 2,
              maxLines: 5,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: '¿Qué problema se encontró? (mín. 5 caracteres)',
                hintText: 'Ej: producto dañado, no hay existencia física, diferencia en factura...',
                border: const OutlineInputBorder(),
                filled: true,
                fillColor: pal.tarjeta,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(child: Text('📷 Fotos del problema', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta))),
                Text('opcional · hasta $maxFotos', style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 6),
            ZonaFotos(
              clave: 'problema',
              titulo: 'Fotos del problema',
              lista: _fotos,
              max: maxFotos,
              ocupado: _bloqueado,
              alCambiar: () => setState(() {}),
            ),
            if (_enviando && _fotos.isNotEmpty && _progreso > 0 && _progreso < 1)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: LinearProgressIndicator(value: _progreso, color: const Color(0xFFDC2626), backgroundColor: pal.borde),
              ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('prob_enviar'),
              onPressed: _bloqueado ? null : _enviar,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(
                _enviando
                    ? 'Enviando…'
                    : (widget.esTraslado ? '⚠️ Confirmar y revertir transferencia' : '⚠️ Confirmar y devolver a Facturación'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
