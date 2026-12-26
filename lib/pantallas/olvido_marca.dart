import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';

/// Abre la herramienta nativa «🕒 Reportar marca / olvido» (`olvido_marca`).
/// Devuelve un mensaje de confirmación cuando el reporte fue enviado al grupo, o `null` si se cerró sin enviar.
Future<String?> abrirOlvidoMarca(
  BuildContext context, {
  required Api api,
  required int conversacionId,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => OlvidoMarcaPantalla(
        api: api,
        conversacionId: conversacionId,
      ),
    ),
  );
}

const _marcasOrden = <({String clave, String nombre})>[
  (clave: 'entrada', nombre: 'Entrada'),
  (clave: 'salida', nombre: 'Salida'),
  (clave: 'reingreso', nombre: 'Reingreso'),
  (clave: 'salida_final', nombre: 'Salida final'),
];

const _tiposPorDefecto = <String, Map<String, dynamic>>{
  'sin_salida': {
    'etiqueta': 'Olvidé marcar la salida',
    'corto': 'Sin salida',
    'marca_tipo': 'salida',
    'pide_hora': true,
  },
  'sin_entrada': {
    'etiqueta': 'No marqué la entrada',
    'corto': 'Sin entrada',
    'marca_tipo': 'entrada',
    'pide_hora': true,
  },
  'sin_asistencia': {
    'etiqueta': 'No marqué asistencia ese día',
    'corto': 'Sin asistencia',
    'marca_tipo': null,
    'pide_hora': false,
  },
  'sin_reingreso': {
    'etiqueta': 'Olvidé marcar el reingreso',
    'corto': 'Sin reingreso',
    'marca_tipo': 'reingreso',
    'pide_hora': true,
  },
  'sin_salida_final': {
    'etiqueta': 'Olvidé marcar la salida final',
    'corto': 'Sin salida final',
    'marca_tipo': 'salida_final',
    'pide_hora': true,
  },
  'corregir_hora': {
    'etiqueta': 'Corregir una marca',
    'corto': 'Corrección',
    'marca_tipo': null,
    'pide_hora': true,
  },
};

const _chipsMotivoRapido = <({String corto, String texto})>[
  (corto: 'Se me olvidó al salir', texto: 'Se me olvidó marcar al salir'),
  (corto: 'Se me olvidó al llegar', texto: 'Se me olvidó marcar al llegar'),
  (corto: 'Sin luz / internet', texto: 'No había luz / internet al momento de marcar'),
  (corto: 'En diligencia / ruta', texto: 'Estaba en diligencia / ruta laboral'),
  (corto: 'Falla biométrico', texto: 'El terminal biométrico no registró mi rostro'),
];

const _horasRapidas = <String>['08:00', '12:00', '13:00', '13:30', '17:00', '17:30', '18:00'];

String _formatearHhmm12(String hhmm) {
  final p = hhmm.trim().split(':');
  if (p.length < 2) return hhmm;
  final h = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  if (h == null || m == null) return hhmm;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  final suf = h >= 12 ? 'p. m.' : 'a. m.';
  return '$h12:${m.toString().padLeft(2, '0')} $suf';
}

String _formatearHorasRestantes(dynamic v) {
  final n = aNum(v);
  if (n <= 0) return '0';
  if ((n - n.roundToDouble()).abs() < 0.05) return '${n.round()}';
  return n.toStringAsFixed(1);
}

class OlvidoMarcaPantalla extends StatefulWidget {
  const OlvidoMarcaPantalla({
    super.key,
    required this.api,
    required this.conversacionId,
  });

  final Api api;
  final int conversacionId;

  @override
  State<OlvidoMarcaPantalla> createState() => _OlvidoMarcaPantallaState();
}

class _OlvidoMarcaPantallaState extends State<OlvidoMarcaPantalla> {
  final TextEditingController _motivoCtrl = TextEditingController();

  bool _cargando = true;
  bool _enviando = false;
  String? _errorCarga;
  String? _errorForm;

  int _ventanaHoras = 36;
  String? _motivoBloqueo;
  Map<String, dynamic>? _colaborador;
  List<Map<String, dynamic>> _dias = const [];
  Map<String, Map<String, dynamic>> _tipos = _tiposPorDefecto;

  String _fechaSel = '';
  String _tipoSel = 'sin_salida';
  String _marcaTipoSel = 'entrada';
  String _horaHhmm = '17:30';
  bool _horaTocadaManual = false;

  @override
  void initState() {
    super.initState();
    _cargarDatos();
  }

  @override
  void dispose() {
    _motivoCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarDatos() async {
    setState(() {
      _cargando = true;
      _errorCarga = null;
      _errorForm = null;
    });

    try {
      final r = await widget.api.get('/olvido-marca/datos');
      if (!mounted) return;
      if (!aBool(r['ok'])) {
        setState(() {
          _cargando = false;
          _errorCarga = aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudieron cargar tus marcas.';
        });
        return;
      }

      final ventana = aInt(r['ventana_horas']);
      final bloqueo = aTexto(r['motivo_bloqueo']).trim();
      final colab = r['colaborador'] is Map ? aMapa(r['colaborador']) : null;
      final dias = aListaDeMapas(r['dias']);

      final tiposRaw = r['tipos'] is Map ? aMapa(r['tipos']) : const <String, dynamic>{};
      final tiposMap = <String, Map<String, dynamic>>{};
      for (final e in tiposRaw.entries) {
        if (e.value is Map) {
          tiposMap[e.key] = aMapa(e.value);
        }
      }
      final tiposFinales = tiposMap.isNotEmpty ? tiposMap : _tiposPorDefecto;

      var fechaInicial = '';
      var tipoInicial = tiposFinales.keys.first;
      if (dias.isNotEmpty) {
        fechaInicial = aTexto(dias.first['fecha']);
        final sug = aTexto(dias.first['sugerido']).trim();
        if (sug.isNotEmpty && tiposFinales.containsKey(sug)) {
          tipoInicial = sug;
        }
      }

      setState(() {
        _ventanaHoras = ventana > 0 ? ventana : 36;
        _motivoBloqueo = bloqueo.isEmpty ? null : bloqueo;
        _colaborador = colab;
        _dias = dias;
        _tipos = tiposFinales;
        _fechaSel = fechaInicial;
        _tipoSel = tipoInicial;
        _horaTocadaManual = false;
        _cargando = false;
      });
      _ajustarMarcaYHoraSugerida();
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _errorCarga = e.sinRed ? '${e.avisoCorto}. Necesitas conexión para consultar tus marcas.' : e.mensaje;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _errorCarga = 'No se pudo cargar la información de asistencia.';
      });
    }
  }

  Map<String, dynamic>? get _diaActual {
    if (_dias.isEmpty) return null;
    return _dias.where((d) => aTexto(d['fecha']) == _fechaSel).firstOrNull ?? _dias.first;
  }

  Map<String, dynamic> get _metaTipoActual => _tipos[_tipoSel] ?? const <String, dynamic>{};

  bool get _pideHora => aBool(_metaTipoActual['pide_hora']);

  void _ajustarMarcaYHoraSugerida({bool forzarHora = false}) {
    final dia = _diaActual;
    final marcas = dia != null ? aMapa(dia['marcas']) : const <String, dynamic>{};

    var nuevaMarca = _marcaTipoSel;
    if (_tipoSel == 'corregir_hora') {
      // Preseleccionar la primera marca existente en ese día si la actual no tiene registro.
      final actualTiene = aTexto(aMapa(marcas[nuevaMarca])['hhmm']).isNotEmpty;
      if (!actualTiene) {
        for (final m in _marcasOrden) {
          if (aTexto(aMapa(marcas[m.clave])['hhmm']).isNotEmpty) {
            nuevaMarca = m.clave;
            break;
          }
        }
      }
    }

    var nuevaHora = _horaHhmm;
    if (!_horaTocadaManual || forzarHora || nuevaHora.isEmpty) {
      if (_tipoSel == 'corregir_hora') {
        final hhmmDia = aTexto(aMapa(marcas[nuevaMarca])['hhmm']).trim();
        nuevaHora = hhmmDia.isNotEmpty
            ? hhmmDia
            : switch (nuevaMarca) {
                'entrada' => '08:00',
                'reingreso' => '13:30',
                _ => '17:30',
              };
      } else if (_tipoSel == 'sin_entrada') {
        nuevaHora = '08:00';
      } else if (_tipoSel == 'sin_reingreso') {
        nuevaHora = '13:30';
      } else if (_tipoSel == 'sin_salida' || _tipoSel == 'sin_salida_final') {
        nuevaHora = '17:30';
      }
    }

    setState(() {
      _marcaTipoSel = nuevaMarca;
      _horaHhmm = nuevaHora;
    });
  }

  void _seleccionarDia(Map<String, dynamic> d) {
    final f = aTexto(d['fecha']);
    final sug = aTexto(d['sugerido']).trim();
    setState(() {
      _fechaSel = f;
      if (sug.isNotEmpty && _tipos.containsKey(sug)) {
        _tipoSel = sug;
      }
      _errorForm = null;
    });
    _ajustarMarcaYHoraSugerida(forzarHora: !_horaTocadaManual);
  }

  void _seleccionarTipo(String clave) {
    setState(() {
      _tipoSel = clave;
      _errorForm = null;
    });
    _ajustarMarcaYHoraSugerida(forzarHora: !_horaTocadaManual);
  }

  void _seleccionarMarcaCorregir(String clave) {
    setState(() {
      _marcaTipoSel = clave;
      _errorForm = null;
    });
    final dia = _diaActual;
    if (dia != null && !_horaTocadaManual) {
      final hhmmDia = aTexto(aMapa(aMapa(dia['marcas'])[clave])['hhmm']).trim();
      if (hhmmDia.isNotEmpty) {
        setState(() => _horaHhmm = hhmmDia);
      }
    }
  }

  Future<void> _elegirHora() async {
    final partes = _horaHhmm.split(':');
    final hIni = partes.length >= 2 ? (int.tryParse(partes[0]) ?? 17) : 17;
    final mIni = partes.length >= 2 ? (int.tryParse(partes[1]) ?? 30) : 30;
    final elegida = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hIni.clamp(0, 23), minute: mIni.clamp(0, 59)),
      helpText: 'Hora aproximada de la marca',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
    );
    if (elegida == null || !mounted) return;
    final hh = elegida.hour.toString().padLeft(2, '0');
    final mm = elegida.minute.toString().padLeft(2, '0');
    setState(() {
      _horaHhmm = '$hh:$mm';
      _horaTocadaManual = true;
      _errorForm = null;
    });
  }

  void _agregarChipMotivo(String frase) {
    final actual = _motivoCtrl.text.trim();
    final nuevo = actual.isEmpty ? frase : '$actual. $frase';
    _motivoCtrl.value = TextEditingValue(
      text: nuevo,
      selection: TextSelection.collapsed(offset: nuevo.length),
    );
    if (_errorForm != null) {
      setState(() => _errorForm = null);
    }
  }

  Future<void> _enviar() async {
    if (_enviando) return;
    FocusScope.of(context).unfocus();

    final dia = _diaActual;
    if (dia == null || _fechaSel.isEmpty) {
      setState(() => _errorForm = 'Selecciona el día que deseas reportar.');
      return;
    }

    final pideHora = _pideHora;
    final hora = pideHora ? _horaHhmm.trim() : '';
    if (pideHora && hora.isEmpty) {
      setState(() => _errorForm = 'Indica la hora aproximada de la marca.');
      return;
    }

    final motivo = _motivoCtrl.text.trim();
    if (motivo.length < 6) {
      setState(() => _errorForm = 'Escribe el motivo o explicación para RRHH (mínimo 6 caracteres).');
      return;
    }

    final marcaTipo = _tipoSel == 'corregir_hora'
        ? _marcaTipoSel
        : aTexto(_metaTipoActual['marca_tipo']).trim();

    setState(() {
      _enviando = true;
      _errorForm = null;
    });

    try {
      final r = await widget.api.postJson('/olvido-marca/guardar', {
        'conversacion_id': widget.conversacionId,
        'fecha': _fechaSel,
        'tipo_reporte': _tipoSel,
        'marca_tipo': marcaTipo,
        'hora_reportada': hora,
        'motivo': motivo,
      });
      if (!mounted) return;
      if (!aBool(r['ok'])) {
        setState(() {
          _enviando = false;
          _errorForm = aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudo enviar el reporte.';
        });
        return;
      }
      Navigator.of(context).pop('Reporte de marca enviado al grupo.');
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _errorForm = e.sinRed ? '${e.avisoCorto}. Inténtalo cuando vuelva la señal.' : e.mensaje;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _errorForm = 'Error inesperado al enviar el reporte.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        foregroundColor: pal.tinta,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Reportar marca / olvido', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            Text('RRHH / Asistencia', style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Actualizar marcas',
            onPressed: _cargando || _enviando ? null : _cargarDatos,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: pal.borde),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _cargarDatos,
        color: const Color(0xFFD97706),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
          children: [
            _HeroCabecera(
              ventanaHoras: _ventanaHoras,
              colaborador: _colaborador,
            ),
            const SizedBox(height: 14),
            if (_cargando)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator(color: Color(0xFFD97706))),
              )
            else if (_errorCarga != null)
              _TarjetaEstadoVacio(
                icono: '⚠️',
                titulo: 'No se pudo cargar tu asistencia',
                mensaje: _errorCarga!,
                accion: FilledButton.icon(
                  onPressed: _cargarDatos,
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD97706)),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Reintentar'),
                ),
              )
            else if (_motivoBloqueo != null)
              _TarjetaEstadoVacio(
                key: const ValueKey('olvido_marca_bloqueado'),
                icono: '🔒',
                titulo: 'No puedes reportar desde esta cuenta',
                mensaje: _motivoBloqueo!,
              )
            else if (_dias.isEmpty)
              _TarjetaEstadoVacio(
                key: const ValueKey('olvido_marca_sin_dias'),
                icono: '⏱️',
                titulo: 'Sin días disponibles en las últimas $_ventanaHoras horas',
                mensaje: 'Solo puedes reportar olvidos o incidencias de tus propias marcas dentro de un máximo estricto de $_ventanaHoras horas.',
              )
            else ...[
              if (_errorForm != null)
                Container(
                  key: const ValueKey('olvido_marca_error'),
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                  decoration: BoxDecoration(
                    color: pal.claro(const Color(0xFFFEE2E2)),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.error_outline_rounded, size: 19, color: pal.oscuro(const Color(0xFFB91C1C))),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          _errorForm!,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: pal.oscuro(const Color(0xFFB91C1C)),
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              _SeccionTarjeta(
                titulo: '1. Selecciona el día (tus marcas)',
                derecha: 'Solo últimas ${_ventanaHoras}h',
                child: Column(
                  children: [
                    for (var i = 0; i < _dias.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _TarjetaDiaElegible(
                        dia: _dias[i],
                        seleccionado: aTexto(_dias[i]['fecha']) == _fechaSel,
                        onTap: () => _seleccionarDia(_dias[i]),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _SeccionTarjeta(
                titulo: '2. ¿Qué ocurrió?',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _GrillaTiposReporte(
                      tipos: _tipos,
                      seleccionado: _tipoSel,
                      onSelect: _seleccionarTipo,
                    ),
                    if (_tipoSel == 'corregir_hora') ...[
                      const SizedBox(height: 14),
                      Text(
                        '¿Cuál marca deseas corregir?',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta),
                      ),
                      const SizedBox(height: 8),
                      _SelectorMarcaCorregir(
                        marcasDia: aMapa(_diaActual?['marcas']),
                        seleccionada: _marcaTipoSel,
                        onSelect: _seleccionarMarcaCorregir,
                      ),
                    ],
                    if (_pideHora) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Hora aproximada en que ocurrió *',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta),
                      ),
                      const SizedBox(height: 7),
                      InkWell(
                        key: const ValueKey('olvido_marca_selector_hora'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: _elegirHora,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                          decoration: BoxDecoration(
                            color: pal.superficie,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.55), width: 1.4),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.access_time_filled_rounded, size: 20, color: Color(0xFFD97706)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _horaHhmm.isEmpty
                                      ? 'Seleccionar hora (HH:MM)'
                                      : '${_formatearHhmm12(_horaHhmm)}  ($_horaHhmm)',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: pal.tinta,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                              Text(
                                'Cambiar',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: pal.oscuro(const Color(0xFFB45309)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final h in _horasRapidas)
                            _ChipHoraRapida(
                              hhmm: h,
                              activo: _horaHhmm == h,
                              onTap: () => setState(() {
                                _horaHhmm = h;
                                _horaTocadaManual = true;
                                _errorForm = null;
                              }),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    Text(
                      'Motivo / explicación para RRHH *',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final ch in _chipsMotivoRapido)
                          ActionChip(
                            label: Text(ch.corto, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                            backgroundColor: pal.superficie,
                            side: BorderSide(color: pal.borde),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _agregarChipMotivo(ch.texto),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('olvido_marca_motivo'),
                      controller: _motivoCtrl,
                      minLines: 3,
                      maxLines: 5,
                      maxLength: 500,
                      onChanged: (_) {
                        if (_errorForm != null) setState(() => _errorForm = null);
                      },
                      style: TextStyle(fontSize: 14, color: pal.tinta),
                      decoration: InputDecoration(
                        hintText: 'Explica brevemente qué pasó (mínimo 6 caracteres)...',
                        hintStyle: TextStyle(color: pal.gris2, fontSize: 13.5),
                        filled: true,
                        fillColor: pal.superficie,
                        contentPadding: const EdgeInsets.all(12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: pal.borde),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: pal.borde),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFD97706), width: 1.6),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  key: const ValueKey('olvido_marca_enviar'),
                  onPressed: _enviando ? null : _enviar,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  icon: _enviando
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                        )
                      : const Icon(Icons.send_rounded, size: 19),
                  label: Text(_enviando ? 'Enviando ficha...' : 'Enviar ficha al grupo'),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Se publicará una ficha en el chat para que RRHH apruebe, registre o rechace tu reporte.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: pal.gris, height: 1.35),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HeroCabecera extends StatelessWidget {
  const _HeroCabecera({
    required this.ventanaHoras,
    required this.colaborador,
  });

  final int ventanaHoras;
  final Map<String, dynamic>? colaborador;

  @override
  Widget build(BuildContext context) {
    final nom = colaborador != null ? aTexto(colaborador!['nombre']).trim() : '';
    final cargo = colaborador != null ? aTexto(colaborador!['cargo']).trim() : '';

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFD97706), Color(0xFFB45309)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFB45309).withValues(alpha: 0.22),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'RRHH · ASISTENCIA',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      '🕒 Reportar marca u olvido',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17.5,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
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
                  border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
                ),
                child: Text(
                  'Máx. $ventanaHoras horas',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          if (nom.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text.rich(
              TextSpan(
                style: TextStyle(color: Colors.white.withValues(alpha: 0.94), fontSize: 12.5, height: 1.35),
                children: [
                  TextSpan(text: nom, style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (cargo.isNotEmpty) TextSpan(text: ' · $cargo'),
                  TextSpan(text: ' — Solo se muestran tus propias marcas de las últimas ${ventanaHoras}h.'),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TarjetaEstadoVacio extends StatelessWidget {
  const _TarjetaEstadoVacio({
    super.key,
    required this.icono,
    required this.titulo,
    required this.mensaje,
    this.accion,
  });

  final String icono;
  final String titulo;
  final String mensaje;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        children: [
          Text(icono, style: const TextStyle(fontSize: 36)),
          const SizedBox(height: 8),
          Text(
            titulo,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta),
          ),
          const SizedBox(height: 6),
          Text(
            mensaje,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: pal.gris, height: 1.4),
          ),
          if (accion != null) ...[
            const SizedBox(height: 16),
            accion!,
          ],
        ],
      ),
    );
  }
}

class _SeccionTarjeta extends StatelessWidget {
  const _SeccionTarjeta({
    required this.titulo,
    this.derecha,
    required this.child,
  });

  final String titulo;
  final String? derecha;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  titulo.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: pal.gris,
                  ),
                ),
              ),
              if (derecha != null && derecha!.isNotEmpty)
                Text(
                  derecha!,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.gris2),
                ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _TarjetaDiaElegible extends StatelessWidget {
  const _TarjetaDiaElegible({
    required this.dia,
    required this.seleccionado,
    required this.onTap,
  });

  final Map<String, dynamic> dia;
  final bool seleccionado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fecha = aTexto(dia['fecha']);
    final etiqueta = aTexto(dia['etiqueta']).isNotEmpty ? aTexto(dia['etiqueta']) : fecha;
    final horasRest = _formatearHorasRestantes(dia['horas_restantes']);
    final marcas = aMapa(dia['marcas']);
    final reportes = aListaDeMapas(dia['reportes']);

    final bgSel = pal.claro(const Color(0xFFFFFBEB));

    return Material(
      color: seleccionado ? bgSel : pal.superficie,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: ValueKey('olvido_marca_dia_$fecha'),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: seleccionado ? const Color(0xFFD97706) : pal.borde,
              width: seleccionado ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    seleccionado ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                    size: 18,
                    color: seleccionado ? const Color(0xFFD97706) : pal.gris2,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      etiqueta,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFFEF3C7)),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '⏱ ${horasRest}h restantes',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: pal.oscuro(const Color(0xFFB45309)),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              _CuadriculaCuatroMarcas(marcas: marcas),
              if (reportes.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    for (final rep in reportes) _ChipReportePrevio(rep: rep),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CuadriculaCuatroMarcas extends StatelessWidget {
  const _CuadriculaCuatroMarcas({required this.marcas});

  final Map<String, dynamic> marcas;

  @override
  Widget build(BuildContext context) {
    Widget celda(({String clave, String nombre}) def) {
      final mk = aMapa(marcas[def.clave]);
      final nombre = aTexto(mk['nombre']).isNotEmpty ? aTexto(mk['nombre']) : def.nombre;
      final hora = aTexto(mk['hora']).trim();
      final tiene = hora.isNotEmpty;

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: tiene ? pal.tarjeta : pal.claro(const Color(0xFFFFFBEB)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: tiene ? pal.borde : pal.claro(const Color(0xFFFDE68A)),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                nombre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              tiene ? hora : 'Sin marcar',
              style: TextStyle(
                fontSize: tiene ? 12 : 11,
                fontWeight: FontWeight.w800,
                color: tiene
                    ? pal.oscuro(const Color(0xFF15803D))
                    : pal.oscuro(const Color(0xFFB45309)),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: celda(_marcasOrden[0])),
            const SizedBox(width: 6),
            Expanded(child: celda(_marcasOrden[1])),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(child: celda(_marcasOrden[2])),
            const SizedBox(width: 6),
            Expanded(child: celda(_marcasOrden[3])),
          ],
        ),
      ],
    );
  }
}

class _ChipReportePrevio extends StatelessWidget {
  const _ChipReportePrevio({required this.rep});

  final Map<String, dynamic> rep;

  @override
  Widget build(BuildContext context) {
    final id = aInt(rep['id']);
    final est = aTexto(rep['estado']);
    final tipoTxt = aTexto(rep['tipo_etiqueta']).isNotEmpty ? aTexto(rep['tipo_etiqueta']) : aTexto(rep['tipo_reporte']);
    final estTxt = aTexto(rep['estado_etiqueta']).isNotEmpty ? aTexto(rep['estado_etiqueta']) : est;

    final (fondo, letra) = switch (est) {
      'aprobado' => (const Color(0xFFDCFCE7), const Color(0xFF15803D)),
      'justificado' => (const Color(0xFFDBEAFE), const Color(0xFF1D4ED8)),
      'rechazado' => (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
      _ => (const Color(0xFFFEF3C7), const Color(0xFFB45309)),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: pal.claro(fondo),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '#$id $tipoTxt · $estTxt',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: pal.oscuro(letra),
        ),
      ),
    );
  }
}

class _GrillaTiposReporte extends StatelessWidget {
  const _GrillaTiposReporte({
    required this.tipos,
    required this.seleccionado,
    required this.onSelect,
  });

  final Map<String, Map<String, dynamic>> tipos;
  final String seleccionado;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final entradas = tipos.entries.toList();
    return Column(
      children: [
        for (var i = 0; i < entradas.length; i++) ...[
          if (i > 0) const SizedBox(height: 7),
          _BotonTipoReporte(
            clave: entradas[i].key,
            etiqueta: aTexto(entradas[i].value['etiqueta']).isNotEmpty
                ? aTexto(entradas[i].value['etiqueta'])
                : entradas[i].key,
            activo: entradas[i].key == seleccionado,
            onTap: () => onSelect(entradas[i].key),
          ),
        ],
      ],
    );
  }
}

class _BotonTipoReporte extends StatelessWidget {
  const _BotonTipoReporte({
    required this.clave,
    required this.etiqueta,
    required this.activo,
    required this.onTap,
  });

  final String clave;
  final String etiqueta;
  final bool activo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: activo ? pal.claro(const Color(0xFFFEF3C7)) : pal.superficie,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: ValueKey('olvido_marca_tipo_$clave'),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: activo ? const Color(0xFFD97706) : pal.borde,
              width: activo ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                activo ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 18,
                color: activo ? const Color(0xFFD97706) : pal.gris2,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  etiqueta,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: activo ? pal.oscuro(const Color(0xFF92400E)) : pal.tinta,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectorMarcaCorregir extends StatelessWidget {
  const _SelectorMarcaCorregir({
    required this.marcasDia,
    required this.seleccionada,
    required this.onSelect,
  });

  final Map<String, dynamic> marcasDia;
  final String seleccionada;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        for (final m in _marcasOrden)
          () {
            final activo = seleccionada == m.clave;
            final horaActual = aTexto(aMapa(marcasDia[m.clave])['hora']).trim();
            return ChoiceChip(
              key: ValueKey('olvido_marca_corregir_${m.clave}'),
              selected: activo,
              selectedColor: pal.claro(const Color(0xFFFEF3C7)),
              backgroundColor: pal.superficie,
              side: BorderSide(
                color: activo ? const Color(0xFFD97706) : pal.borde,
                width: activo ? 1.5 : 1,
              ),
              label: Text(
                horaActual.isNotEmpty ? '${m.nombre} ($horaActual)' : m.nombre,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: activo ? pal.oscuro(const Color(0xFF92400E)) : pal.tinta,
                ),
              ),
              onSelected: (_) => onSelect(m.clave),
            );
          }(),
      ],
    );
  }
}

class _ChipHoraRapida extends StatelessWidget {
  const _ChipHoraRapida({
    required this.hhmm,
    required this.activo,
    required this.onTap,
  });

  final String hhmm;
  final bool activo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: activo ? pal.claro(const Color(0xFFFEF3C7)) : pal.superficie,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: activo ? const Color(0xFFD97706) : pal.borde),
          ),
          child: Text(
            _formatearHhmm12(hhmm),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: activo ? pal.oscuro(const Color(0xFF92400E)) : pal.gris,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}
