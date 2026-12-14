import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../estado/app_estado.dart';
import '../estado/mi_aviso_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';

/// «Avisar a RRHH» (la herramienta del chat, marcada a todos, 22 oct 2026) y la tarjeta «Tu aviso de hoy» de Mi panel:
/// «Voy tarde» o «Hoy no voy» con el porqué, como en la web. La tarjeta y lo que se puede hacer los decide el
/// servidor (`MiAviso::hoy`); quien no tiene la cuenta enlazada a su ficha, o un domingo, lee por qué no hay nada que
/// avisar.
class MiAvisoPantalla extends StatefulWidget {
  const MiAvisoPantalla({super.key});

  @override
  State<MiAvisoPantalla> createState() => _MiAvisoPantallaState();
}

class _MiAvisoPantallaState extends State<MiAvisoPantalla> {
  late final MiAvisoEstado _e;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppEstado>();
    _e = MiAvisoEstado(app.api, local: app.local, miId: app.arranque?.usuarioId ?? 0)..cargar();
  }

  @override
  void dispose() {
    _e.dispose();
    super.dispose();
  }

  Future<void> _abrirFormulario({String? tipo, bool cambiar = false, bool explicar = false}) async {
    final t = _e.tarjeta;
    if (t == null) return;
    final escrito = await Navigator.of(context).push<AvisoEscrito>(MaterialPageRoute(
      builder: (_) => _FormularioAviso(tarjeta: t, tipo: tipo, cambiar: cambiar, explicar: explicar),
    ));
    if (escrito == null || !mounted) return;
    final r = await _e.enviar(escrito);
    if (!mounted) return;
    await _resultado(r);
  }

  Future<void> _anular() async {
    final r = await _e.anular();
    if (!mounted) return;
    final token = r.deshacer;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(r.mensaje),
      duration: const Duration(seconds: 8),
      action: r.ok && token != null
          ? SnackBarAction(
              label: 'Deshacer',
              onPressed: () async {
                final d = await _e.deshacer(token);
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(d.mensaje)));
              },
            )
          : null,
    ));
  }

  Future<void> _resultado(RespuestaAviso r) async {
    if (!r.ok && !r.sinSenal) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.mensaje), duration: const Duration(seconds: 6)));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        icon: Icon(r.sinSenal ? Icons.schedule_rounded : Icons.check_circle_rounded, size: 46, color: r.sinSenal ? pal.oscuro(Color(0xFFB45309)) : pal.oscuro(Color(0xFF16A34A))),
        title: Text(r.sinSenal ? 'Guardado sin señal' : (r.mensaje.isEmpty ? 'Listo' : r.mensaje), textAlign: TextAlign.center),
        content: Text(r.sinSenal ? r.mensaje : r.detalle, textAlign: TextAlign.center),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Entendido'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Avisar a RRHH'),
            Text('RRHH / Asistencia', style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w500)),
          ],
        ),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
      ),
      body: ListenableBuilder(
        listenable: _e,
        builder: (context, _) => RefreshIndicator(
          onRefresh: _e.cargar,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
            children: [
              if (_e.notaDeLaCola != null) _Banda(color: const Color(0xFFFEF3C7), texto: _e.notaDeLaCola!, icono: Icons.info_outline_rounded),
              if (_e.pendiente != null)
                _Banda(
                  color: const Color(0xFFFFF7ED),
                  icono: Icons.schedule_rounded,
                  texto: 'Tu aviso quedó guardado sin señal y sale solo cuando vuelva.',
                  accion: TextButton(onPressed: _e.vaciarCola, child: const Text('Enviar ahora')),
                ),
              if (_e.cargando && _e.tarjeta == null)
                const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
              else if (_e.tarjeta == null)
                _SinAviso(texto: _e.porQueNo ?? _e.error ?? 'Hoy no hay nada que avisar.')
              else
                _Tarjeta(
                  tarjeta: _e.tarjeta!,
                  alControl: (c) {
                    switch (c) {
                      case 'voy_tarde':
                        _abrirFormulario(tipo: 'retraso');
                      case 'no_voy':
                        _abrirFormulario(tipo: 'ausencia');
                      case 'cambiar':
                        _abrirFormulario(cambiar: true);
                      case 'explicar':
                        _abrirFormulario(explicar: true);
                      case 'ya_no_voy_tarde':
                      case 'al_final_si_voy':
                        _anular();
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Banda extends StatelessWidget {
  const _Banda({required this.color, required this.texto, required this.icono, this.accion});

  final Color color;
  final String texto;
  final IconData icono;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(icono, color: pal.oscuro(Color(0xFFB45309))),
          const SizedBox(width: 10),
          Expanded(child: Text(texto, style: TextStyle(color: pal.tinta2, fontSize: 13.5))),
          if (accion != null) accion!,
        ],
      ),
    );
  }
}

class _SinAviso extends StatelessWidget {
  const _SinAviso({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
      child: Column(
        children: [
          const Text('⏰', style: TextStyle(fontSize: 40)),
          const SizedBox(height: 10),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: pal.tinta2, height: 1.4)),
        ],
      ),
    );
  }
}

/// El sello de la tarjeta («Enviado a RRHH», «Aprobado»…), con el tono que manda el servidor.
(Color, Color) colorDeTono(String tono) => switch (tono) {
      'azul' => (const Color(0xFFDBEAFE), const Color(0xFF1D4ED8)),
      'verde' => (const Color(0xFFDCFCE7), const Color(0xFF15803D)),
      'rojo' => (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
      'ambar' || 'amarillo' || 'naranja' => (const Color(0xFFFEF3C7), const Color(0xFFB45309)),
      'morado' => (const Color(0xFFEDE9FE), const Color(0xFF6D28D9)),
      _ => (const Color(0xFFF1F5F9), const Color(0xFF475569)),
    };

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.tarjeta, required this.alControl});

  final Map<String, dynamic> tarjeta;
  final void Function(String control) alControl;

  static const _etiquetas = {
    'voy_tarde': 'Voy tarde',
    'no_voy': 'Hoy no voy',
    'cambiar': 'Cambiar',
    'ya_no_voy_tarde': 'Ya no voy tarde',
    'al_final_si_voy': 'Al final sí voy',
    'explicar': 'Explícaselo a RRHH',
  };

  @override
  Widget build(BuildContext context) {
    final t = tarjeta;
    final sello = t['sello'];
    final controles = t['controles'] is List ? (t['controles'] as List).map(aTexto).toList() : const <String>[];
    final av = t['aviso'] is Map ? t['aviso'] as Map : null;
    final relato = av == null ? '' : aTexto(av['relato']);
    final grandes = controles.where((c) => c == 'voy_tarde' || c == 'no_voy' || c == 'explicar').toList();
    final otros = controles.where((c) => !grandes.contains(c)).toList();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(aTexto(t['dia_largo']).isEmpty ? 'Hoy' : 'Hoy, ${aTexto(t['dia_largo'])}',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: pal.gris)),
          const SizedBox(height: 6),
          Text(aTexto(t['titulo']), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.3)),
          if (aTexto(t['texto']).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(aTexto(t['texto']), style: TextStyle(fontSize: 14.5, color: pal.tinta2, height: 1.4)),
            ),
          if (sello is Map && aTexto(sello['texto']).isNotEmpty)
            Builder(builder: (context) {
              final (fondo, letra) = colorDeTono(aTexto(sello['tono']));
              return Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(999)),
                child: Text(aTexto(sello['texto']), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(letra))),
              );
            }),
          if (relato.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(aTexto(av?['origen']) == 'rrhh' ? 'Lo que anotó RRHH' : 'Lo que le contaste a RRHH',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12), border: Border(left: BorderSide(color: pal.azulPrimario, width: 3))),
              child: Text(relato, style: TextStyle(fontSize: 14, color: pal.tinta2, fontStyle: FontStyle.italic)),
            ),
          ],
          if (grandes.isNotEmpty) ...[
            const SizedBox(height: 16),
            for (final c in grandes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: c == 'no_voy' ? const Color(0xFF7C3AED) : pal.azulPrimario),
                    onPressed: () => alControl(c),
                    child: Text(_etiquetas[c] ?? c, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
          ],
          if (otros.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: grandes.isEmpty ? 14 : 2),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final c in otros) OutlinedButton(onPressed: () => alControl(c), child: Text(_etiquetas[c] ?? c))],
              ),
            ),
        ],
      ),
    );
  }
}

/// El formulario del aviso, como el de la web: ¿qué pasa?, ¿por qué? (con sus frases rápidas), qué pasó y, si llega
/// tarde, a qué hora cree que llega. Abajo, la frase tal como la verá RRHH.
class _FormularioAviso extends StatefulWidget {
  const _FormularioAviso({required this.tarjeta, this.tipo, this.cambiar = false, this.explicar = false});

  final Map<String, dynamic> tarjeta;
  final String? tipo;
  final bool cambiar;
  final bool explicar;

  @override
  State<_FormularioAviso> createState() => _FormularioAvisoState();
}

class _FormularioAvisoState extends State<_FormularioAviso> {
  String? _tipo;
  String? _motivo;
  String? _hora;
  bool _confirmado = false;
  final _relato = TextEditingController();
  late final bool _explicar;

  Map<String, dynamic> get t => widget.tarjeta;
  bool get _casa => aBool(t['casa']);
  int get _min => aInt(t['relato_min']) > 0 ? aInt(t['relato_min']) : 6;
  int get _max => aInt(t['relato_max']) > 0 ? aInt(t['relato_max']) : 300;
  List<Map<String, dynamic>> get _motivos => aListaDeMapas(t['motivos']);
  bool get _puedeAusencia => aBool(t['puede_ausencia']) && !_explicar;
  bool get _conHora => _tipo == 'retraso' && !_explicar && aTexto(t['entrada']).isEmpty;

  @override
  void initState() {
    super.initState();
    _explicar = widget.explicar || const ['tarde_sin_aviso', 'entrada_pendiente', 'entro_con_aviso'].contains(aTexto(t['situacion']));
    var tipo = widget.tipo;
    final av = t['aviso'];
    if (widget.cambiar && av is Map) {
      tipo = aTexto(av['tipo']);
      _motivo = aTexto(av['motivo']).isEmpty ? null : aTexto(av['motivo']);
      _relato.text = aTexto(av['relato']);
      _hora = aTexto(av['llega_aprox']).isEmpty ? null : aTexto(av['llega_aprox']);
    }
    if ((!_puedeAusencia && tipo == 'ausencia') || _explicar) tipo = 'retraso';
    _tipo = tipo;
    _relato.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _relato.dispose();
    super.dispose();
  }

  static int _minutos(String hhmm) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(hhmm);
    return m == null ? 0 : int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
  }

  static String _horaCorta(int min) {
    final h = (min ~/ 60) % 12 == 0 ? 12 : (min ~/ 60) % 12;
    return '$h:${(min % 60).toString().padLeft(2, '0')}${min >= 720 ? ' pm' : ''}';
  }

  /// Las medias horas que quedan (las da el servidor) menos las que ya pasaron con la pantalla abierta.
  List<Map<String, dynamic>> get _horas {
    final ahora = DateTime.now().hour * 60 + DateTime.now().minute;
    return aListaDeMapas(t['horas']).where((h) => aTexto(h['valor']) == 'despues_9' || _minutos(aTexto(h['valor'])) > ahora).toList();
  }

  int get _letras => _relato.text.trim().replaceAll(RegExp(r'\s'), '').length;

  String? get _falta {
    if (!_casa && !_confirmado) return 'Confirma quién eres';
    if (_tipo == null) return 'Elige qué pasa';
    if (_motivo == null) return 'Elige por qué';
    if (_letras < _min) return 'Escribe qué pasó';
    return null;
  }

  String get _frase {
    final p = t['persona'] is Map ? t['persona'] as Map : const {};
    var s = '${aTexto(p['nombre'])} · ${_tipo == 'ausencia' ? 'no viene' : 'llega tarde'}';
    if (_tipo == 'retraso' && _hora != null && _conHora) {
      s += _hora == 'despues_9' ? ' (después de las 9:00)' : ' (≈ ${_horaCorta(_minutos(_hora!))})';
    }
    final m = _motivos.where((x) => aTexto(x['clave']) == _motivo).firstOrNull;
    if (m != null) s += ' · caso ${aTexto(m['etiqueta']).toLowerCase()}';
    return s;
  }

  void _escribirFrase(String f) {
    final todas = [for (final m in _motivos) ...(m['frases'] is List ? (m['frases'] as List).map(aTexto) : const <String>[])];
    final actual = _relato.text.trim();
    var nuevo = actual.isEmpty || todas.contains(actual) ? f : '${actual.replaceAll(RegExp(r'[\s.]+$'), '')}. $f';
    if (nuevo.length > _max) nuevo = nuevo.substring(0, _max);
    _relato.text = nuevo;
    _relato.selection = TextSelection.collapsed(offset: nuevo.length);
  }

  void _enviar() {
    if (_falta != null) return;
    Navigator.of(context).pop(AvisoEscrito(
      tipo: _tipo!,
      motivo: _motivo!,
      relato: _relato.text.trim(),
      llegaAprox: _conHora ? (_hora ?? '') : '',
      confirmoIdentidad: !_casa,
    ));
  }

  Widget _titulo(String texto, {String? opcional}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: texto, style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta, fontSize: 15)),
          if (opcional != null) TextSpan(text: '  $opcional', style: TextStyle(color: pal.gris, fontSize: 12.5)),
        ])),
      );

  Widget _chip(String texto, bool elegido, VoidCallback? alTocar) => ChoiceChip(
        label: Text(texto),
        selected: elegido,
        showCheckmark: false,
        selectedColor: const Color(0xFFDBEAFE),
        backgroundColor: pal.tarjeta,
        side: BorderSide(color: elegido ? pal.azulPrimario : pal.borde),
        onSelected: alTocar == null ? null : (_) => alTocar(),
      );

  @override
  Widget build(BuildContext context) {
    final p = t['persona'] is Map ? t['persona'] as Map : const {};
    final nombre = aTexto(p['nombre']);
    final sub = [aTexto(p['cargo']), aTexto(p['empresa'])].where((s) => s.trim().isNotEmpty).join(' · ');
    final motivo = _motivos.where((x) => aTexto(x['clave']) == _motivo).firstOrNull;
    final frases = motivo == null || motivo['frases'] is! List ? const <String>[] : (motivo['frases'] as List).map(aTexto).toList();
    final falta = _falta;
    final horaTarde = _hora != null && (_hora == 'despues_9' || _minutos(_hora!) > 540);
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: Text(widget.cambiar ? 'Cambiar mi aviso' : (_explicar ? 'Explicar mi retraso' : 'Avisar a RRHH')),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: falta == null ? _enviar : null,
              child: Text(falta ?? 'Enviar aviso a RRHH', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          _Caja(
            child: _casa
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Avatar(id: aInt(p['colaborador_id']), titulo: nombre, foto: aTexto(p['foto']), radio: 21),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text.rich(TextSpan(children: [
                              const TextSpan(text: 'Avisas como '),
                              TextSpan(text: nombre, style: const TextStyle(fontWeight: FontWeight.w800)),
                            ]), style: TextStyle(fontSize: 15, color: pal.tinta)),
                            if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 13, color: pal.gris)),
                            Theme(
                              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                              child: ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                title: Text('¿No eres tú?', style: TextStyle(fontSize: 13, color: pal.azulPrimario)),
                                children: [
                                  Text('Tu usuario está enlazado a la ficha de $nombre. Si no eres tú, no envíes nada y pídele a RRHH que corrija el enlace.',
                                      style: TextStyle(fontSize: 13, color: pal.tinta2)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Avatar(id: aInt(p['colaborador_id']), titulo: nombre, foto: aTexto(p['foto']), radio: 19),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text('Esta cuenta (${aTexto(t['cuenta'])}) está enlazada a la ficha de $nombre.', style: TextStyle(fontSize: 14, color: pal.tinta)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FilterChip(
                        avatar: Icon(_confirmado ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 18, color: pal.azulPrimario),
                        label: Text('Sí, soy $nombre'),
                        selected: _confirmado,
                        showCheckmark: false,
                        onSelected: (v) => setState(() => _confirmado = v),
                      ),
                      const SizedBox(height: 6),
                      Text('Si no eres tú, no envíes: pídele a RRHH que corrija el enlace.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                    ],
                  ),
          ),
          _Caja(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _titulo('¿Qué pasa?'),
                SegmentedButton<String>(
                  segments: [
                    const ButtonSegment(value: 'retraso', label: Text('Llego tarde')),
                    ButtonSegment(value: 'ausencia', label: const Text('Hoy no voy'), enabled: _puedeAusencia),
                  ],
                  emptySelectionAllowed: true,
                  selected: _tipo == null ? <String>{} : {_tipo!},
                  onSelectionChanged: (s) => setState(() => _tipo = s.isEmpty ? null : s.first),
                ),
                const SizedBox(height: 6),
                Text('Para hoy, ${aTexto(t['dia_largo'])}.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                if (!_puedeAusencia)
                  Text(
                    aTexto(t['entrada_txt']).isNotEmpty && aTexto(t['entrada_txt']) != '—'
                        ? 'Ya marcaste tu entrada a las ${aTexto(t['entrada_txt'])}.'
                        : 'Ya marcaste tu entrada.',
                    style: TextStyle(fontSize: 12.5, color: pal.gris),
                  ),
              ],
            ),
          ),
          _Caja(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _titulo('¿Por qué?'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in _motivos)
                      _chip(aTexto(m['etiqueta']), _motivo == aTexto(m['clave']), () => setState(() => _motivo = aTexto(m['clave']))),
                  ],
                ),
              ],
            ),
          ),
          _Caja(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _titulo('Cuéntale a RRHH qué pasó'),
                if (frases.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (final f in frases) ActionChip(label: Text(f), onPressed: () => _escribirFrase(f))],
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: _relato,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: _max,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    helperText: 'Obligatorio · al menos $_min letras.',
                    filled: true,
                    fillColor: pal.tarjeta,
                  ),
                ),
              ],
            ),
          ),
          if (_conHora)
            _Caja(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _titulo('¿A qué hora crees que llegas?', opcional: '(opcional)'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final h in _horas)
                        _chip(aTexto(h['texto']), _hora == aTexto(h['valor']), () => setState(() => _hora = _hora == aTexto(h['valor']) ? null : aTexto(h['valor']))),
                    ],
                  ),
                  if (horaTarde)
                    Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('Después de las 9:00, tu entrada queda para que RRHH la apruebe con este aviso.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                    ),
                ],
              ),
            ),
          if (_tipo != null)
            _Caja(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ASÍ LO VERÁ RRHH', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: pal.gris)),
                  const SizedBox(height: 6),
                  Text(_frase, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Caja extends StatelessWidget {
  const _Caja({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      child: child,
    );
  }
}
