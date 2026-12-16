import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_equipos_comun.dart' show CaraColaborador;
import '../ui/ficha_comun.dart' show CargandoFicha, txt;
import '../ui/zona_fotos.dart';
import 'entregas_ghm.dart' show EntregasGhmPantalla;

const _acentoTeal = Color(0xFF0F766E);
const _acentoTeal2 = Color(0xFF0D9488);
const _acentoSuave = Color(0xFFCCFBF1);

String _sinTildes(String texto) {
  const con = 'áàäâãéèëêíìïîóòöôõúùüûñçÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇ';
  const sin = 'aaaaaeeeeiiiiooooouuuuncAAAAAEEEEIIIIOOOOOUUUUNC';
  var res = texto.toLowerCase();
  for (var i = 0; i < con.length; i++) {
    res = res.replaceAll(con[i], sin[i].toLowerCase());
  }
  return res;
}

/// Abre la herramienta nativa «📦 Hacer entrega» (`hacer_entrega`).
/// Devuelve el mensaje de confirmación si se registró al menos una entrega, o `null` si se canceló.
Future<String?> abrirHacerEntrega(
  BuildContext context, {
  required Api api,
  int conv = 0,
  bool desdeDashboard = false,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => HacerEntregaPantalla(
        api: api,
        conv: conv,
        desdeDashboard: desdeDashboard,
      ),
    ),
  );
}

/// Herramienta nativa estilo Apple HIG para registrar una entrega interna con foto(s) y nota
/// y publicarla automáticamente en el grupo restringido «Entregas GHM».
class HacerEntregaPantalla extends StatefulWidget {
  const HacerEntregaPantalla({
    super.key,
    required this.api,
    this.conv = 0,
    this.desdeDashboard = false,
  });

  final Api api;
  final int conv;
  final bool desdeDashboard;

  @override
  State<HacerEntregaPantalla> createState() => _HacerEntregaPantallaState();
}

class _HacerEntregaPantallaState extends State<HacerEntregaPantalla> {
  final TextEditingController _buscarCtrl = TextEditingController();
  final TextEditingController _notaCtrl = TextEditingController();
  final List<File> _fotos = [];

  bool _cargando = true;
  String? _errorCarga;
  Map<String, dynamic> _remitente = const {};
  List<Map<String, dynamic>> _personas = const [];

  Map<String, dynamic>? _seleccionado;
  String _busqueda = '';

  bool _enviando = false;
  double _progreso = 0;
  String? _errorEnvio;

  Map<String, dynamic>? _entregaCreada;
  String? _ultimoMensajeConfirmacion;

  static const _sugerenciasNota = [
    'Documentos',
    'Equipos / Herramientas',
    'Llaves',
    'Repuestos / Mercancía',
  ];

  @override
  void initState() {
    super.initState();
    _cargarDirectorio();
  }

  @override
  void dispose() {
    _buscarCtrl.dispose();
    _notaCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarDirectorio() async {
    setState(() {
      _cargando = true;
      _errorCarga = null;
    });
    try {
      final r = await widget.api.get('/entregas-ghm/personas');
      if (!aBool(r['ok'])) {
        throw ApiError(422, aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'No se pudo cargar el directorio.');
      }
      if (!mounted) return;
      setState(() {
        _remitente = aMapa(r['remitente']);
        _personas = aListaDeMapas(r['personas']);
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _errorCarga = e.mensaje;
        _cargando = false;
      });
    }
  }

  List<Map<String, dynamic>> get _personasFiltradas {
    final q = _sinTildes(_busqueda.trim());
    if (q.isEmpty) return _personas;
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    return _personas.where((p) {
      final pajar = _sinTildes(
        '${aTexto(p['nombre'])} ${aTexto(p['cargo'])} ${aTexto(p['empresa'])} ${aTexto(p['cedula'])}',
      );
      for (final tok in tokens) {
        if (!pajar.contains(tok)) return false;
      }
      return true;
    }).toList();
  }

  void _aplicarSugerenciaNota(String etiqueta) {
    final actual = _notaCtrl.text.trim();
    if (actual.isEmpty) {
      _notaCtrl.text = '$etiqueta: ';
    } else if (!actual.toLowerCase().contains(etiqueta.toLowerCase())) {
      _notaCtrl.text = '$actual · $etiqueta: ';
    }
    _notaCtrl.selection = TextSelection.fromPosition(TextPosition(offset: _notaCtrl.text.length));
    setState(() {});
  }

  Future<void> _enviar() async {
    final dest = _seleccionado;
    if (dest == null) {
      setState(() => _errorEnvio = 'Selecciona primero para qué colaborador o usuario es la entrega.');
      return;
    }
    if (_fotos.isEmpty) {
      setState(() => _errorEnvio = 'Agrega al menos una foto de lo que estás entregando.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _progreso = 0.04;
      _errorEnvio = null;
    });

    try {
      final campos = <String, String>{
        'para_key': aTexto(dest['key']),
        'nota': _notaCtrl.text.trim(),
        if (widget.conv > 0) 'conv_id': '${widget.conv}',
      };
      final r = await widget.api.enviarConFotos(
        '/entregas-ghm/crear',
        campos: campos,
        fotos: _fotos,
        campo: 'fotos[]',
        alProgreso: (p) {
          if (mounted) setState(() => _progreso = p);
        },
      );
      if (!aBool(r['ok'])) {
        final msg = aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'No se pudo registrar la entrega.';
        throw ApiError(422, msg, null, r);
      }
      if (!mounted) return;
      final item = aMapa(r['item']);
      final msg = aTexto(r['msg']).isNotEmpty
          ? aTexto(r['msg'])
          : 'Entrega ${aTexto(item['folio'])} registrada.';
      setState(() {
        _enviando = false;
        _entregaCreada = item;
        _ultimoMensajeConfirmacion = msg;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _errorEnvio = e.mensaje;
      });
    }
  }

  void _prepararOtraEntrega() {
    setState(() {
      _entregaCreada = null;
      _seleccionado = null;
      _fotos.clear();
      _notaCtrl.clear();
      _buscarCtrl.clear();
      _busqueda = '';
      _errorEnvio = null;
      _progreso = 0;
    });
  }

  Future<void> _abrirDashboard({int verId = 0}) async {
    if (widget.desdeDashboard && verId <= 0) {
      Navigator.of(context).pop(_ultimoMensajeConfirmacion);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EntregasGhmPantalla(
          api: widget.api,
          verInicialId: verId,
          convId: widget.conv,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop(_ultimoMensajeConfirmacion);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.pantalla(pal.superficie),
          leading: IconButton(
            tooltip: 'Cerrar',
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => Navigator.of(context).pop(_ultimoMensajeConfirmacion),
          ),
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('📦', style: TextStyle(fontSize: 19)),
              SizedBox(width: 7),
              Text('Hacer entrega', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            ],
          ),
          actions: [
            if (!widget.desdeDashboard)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: TextButton(
                  key: const ValueKey('hacer_entrega_ver_panel'),
                  onPressed: () => _abrirDashboard(),
                  style: TextButton.styleFrom(
                    backgroundColor: pal.claro(_acentoSuave),
                    foregroundColor: pal.oscuro(_acentoTeal),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Ver entregas', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                ),
              ),
          ],
          bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
        ),
        body: _cargando
            ? const CargandoFicha()
            : (_errorCarga != null
                ? CargandoFicha(error: _errorCarga, alReintentar: _cargarDirectorio)
                : (_entregaCreada != null ? _construirConfirmacion() : _construirFormulario())),
        bottomNavigationBar: (!_cargando && _errorCarga == null && _entregaCreada == null)
            ? _construirBarraInferior()
            : null,
      ),
    );
  }

  Widget _construirConfirmacion() {
    final it = _entregaCreada ?? const <String, dynamic>{};
    final folio = txt(it, 'folio').isNotEmpty ? txt(it, 'folio') : 'Entrega';
    final paraNom = txt(it, 'para_nombre').isNotEmpty
        ? txt(it, 'para_nombre')
        : aTexto(_seleccionado?['nombre']);
    final idCreada = aInt(it['id']) > 0 ? aInt(it['id']) : aInt(it['entrega_id']);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 24),
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: pal.borde),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: pal.claro(const Color(0xFFDCFCE7)),
                ),
                child: Icon(Icons.check_rounded, size: 34, color: pal.oscuro(const Color(0xFF15803D))),
              ),
              const SizedBox(height: 14),
              Text(
                'Entrega $folio enviada',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: pal.tinta),
              ),
              const SizedBox(height: 6),
              Text(
                'Para $paraNom. La ficha con el soporte fotográfico ya se publicó en el grupo Entregas GHM.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.4, color: pal.gris),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  key: const ValueKey('hacer_entrega_listo'),
                  onPressed: () => Navigator.of(context).pop(_ultimoMensajeConfirmacion),
                  style: FilledButton.styleFrom(
                    backgroundColor: _acentoTeal,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 19),
                  label: const Text('Listo · Volver', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        key: const ValueKey('hacer_entrega_otra'),
                        onPressed: _prepararOtraEntrega,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: pal.tinta,
                          side: BorderSide(color: pal.borde),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('+ Otra entrega', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                  if (!widget.desdeDashboard) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton(
                          onPressed: () => _abrirDashboard(verId: idCreada),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: pal.oscuro(_acentoTeal),
                            side: BorderSide(color: pal.borde),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('Ver detalle', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _construirFormulario() {
    final remNombre = txt(_remitente, 'nombre').isNotEmpty ? txt(_remitente, 'nombre') : 'Usuario activo';
    final remSub = [txt(_remitente, 'cargo'), txt(_remitente, 'empresa')].where((s) => s.isNotEmpty).join(' · ');
    final filtradas = _personasFiltradas;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        if (_errorEnvio != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFFEE2E2)),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: pal.claro(const Color(0xFFFCA5A5))),
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline_rounded, size: 19, color: pal.oscuro(const Color(0xFFB91C1C))),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _errorEnvio!,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF991B1B))),
                  ),
                ),
              ],
            ),
          ),

        // 1. DE (QUIEN ENTREGA)
        _EtiquetaSeccion(izquierda: 'DE (QUIEN ENTREGA)', derecha: 'Predefinido'),
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: pal.borde),
          ),
          child: Row(
            children: [
              CaraColaborador(
                api: widget.api,
                foto: txt(_remitente, 'foto'),
                nombre: remNombre,
                lado: 46,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      remNombre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      remSub.isNotEmpty ? remSub : 'Usuario activo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: pal.gris),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: pal.claro(_acentoSuave),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Tú',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(_acentoTeal)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. PARA (DESTINATARIO)
        _EtiquetaSeccion(
          izquierda: 'PARA (DESTINATARIO)',
          derecha: _seleccionado != null
              ? 'Seleccionado'
              : '${filtradas.length} ${filtradas.length == 1 ? 'persona' : 'personas'}',
        ),
        Container(
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: pal.borde),
          ),
          clipBehavior: Clip.antiAlias,
          child: _seleccionado != null
              ? Padding(
                  padding: const EdgeInsets.all(13),
                  child: Row(
                    children: [
                      CaraColaborador(
                        api: widget.api,
                        foto: txt(_seleccionado!, 'foto'),
                        nombre: txt(_seleccionado!, 'nombre'),
                        lado: 46,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              txt(_seleccionado!, 'nombre'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [txt(_seleccionado!, 'cargo'), txt(_seleccionado!, 'empresa')]
                                      .where((s) => s.isNotEmpty)
                                      .join(' · ')
                                      .isNotEmpty
                                  ? [txt(_seleccionado!, 'cargo'), txt(_seleccionado!, 'empresa')]
                                      .where((s) => s.isNotEmpty)
                                      .join(' · ')
                                  : 'Destinatario',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: pal.gris),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('hacer_entrega_cambiar_para'),
                        onPressed: _enviando ? null : () => setState(() => _seleccionado = null),
                        style: TextButton.styleFrom(
                          backgroundColor: pal.superficie,
                          foregroundColor: pal.tinta,
                          minimumSize: const Size(78, 38),
                          shape: const StadiumBorder(),
                        ),
                        child: const Text('Cambiar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      decoration: BoxDecoration(
                        color: pal.superficie,
                        border: Border(bottom: BorderSide(color: pal.rayaSuave)),
                      ),
                      child: TextField(
                        key: const ValueKey('hacer_entrega_buscar_para'),
                        controller: _buscarCtrl,
                        enabled: !_enviando,
                        onChanged: (v) => setState(() => _busqueda = v),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'Buscar colaborador, cargo o usuario...',
                          hintStyle: TextStyle(fontSize: 14, color: pal.gris2),
                          prefixIcon: Icon(Icons.search_rounded, size: 20, color: pal.gris),
                          suffixIcon: _busqueda.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Limpiar búsqueda',
                                  icon: Icon(Icons.cancel_rounded, size: 19, color: pal.gris),
                                  onPressed: () {
                                    _buscarCtrl.clear();
                                    setState(() => _busqueda = '');
                                  },
                                )
                              : null,
                          isDense: true,
                          filled: true,
                          fillColor: pal.tarjeta,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                            borderSide: BorderSide(color: pal.borde),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                            borderSide: BorderSide(color: pal.borde),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                            borderSide: const BorderSide(color: _acentoTeal2, width: 1.5),
                          ),
                        ),
                      ),
                    ),
                    if (filtradas.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                        child: Text(
                          'No se encontró ningún colaborador o usuario con ese nombre.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13.5, color: pal.gris),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 268),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: filtradas.length > 120 ? 120 : filtradas.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: pal.rayaSuave),
                          itemBuilder: (context, i) {
                            final p = filtradas[i];
                            final sub = [txt(p, 'cargo'), txt(p, 'empresa')].where((s) => s.isNotEmpty).join(' · ');
                            return InkWell(
                              key: ValueKey('hacer_entrega_persona_${txt(p, 'key')}'),
                              onTap: _enviando
                                  ? null
                                  : () {
                                      FocusScope.of(context).unfocus();
                                      setState(() {
                                        _seleccionado = p;
                                        _errorEnvio = null;
                                      });
                                    },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                                child: Row(
                                  children: [
                                    CaraColaborador(
                                      api: widget.api,
                                      foto: txt(p, 'foto'),
                                      nombre: txt(p, 'nombre'),
                                      lado: 40,
                                    ),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            txt(p, 'nombre'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta),
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            sub.isNotEmpty
                                                ? sub
                                                : (txt(p, 'tipo') == 'colaborador' ? 'Colaborador' : 'Usuario'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 12, color: pal.gris),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(Icons.chevron_right_rounded, size: 20, color: pal.gris2),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 16),

        // 3. FOTOS DE LO QUE ENTREGAS
        _EtiquetaSeccion(izquierda: 'FOTO(S) DE LO QUE ENTREGAS', derecha: '${_fotos.length} / 6'),
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: pal.borde),
          ),
          child: ZonaFotos(
            clave: 'hacer-entrega',
            titulo: 'Soporte de entrega',
            lista: _fotos,
            max: 6,
            ocupado: _enviando,
            alCambiar: () => setState(() => _errorEnvio = null),
          ),
        ),
        const SizedBox(height: 16),

        // 4. NOTA / OBSERVACIÓN
        _EtiquetaSeccion(izquierda: 'NOTA / OBSERVACIÓN', derecha: 'Opcional'),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in _sugerenciasNota)
                ActionChip(
                  label: Text(s, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.tinta)),
                  backgroundColor: pal.tarjeta,
                  side: BorderSide(color: pal.borde),
                  visualDensity: VisualDensity.compact,
                  onPressed: _enviando ? null : () => _aplicarSugerenciaNota(s),
                ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: pal.borde),
          ),
          child: TextField(
            key: const ValueKey('hacer_entrega_nota'),
            controller: _notaCtrl,
            enabled: !_enviando,
            minLines: 3,
            maxLines: 6,
            maxLength: 2000,
            decoration: InputDecoration(
              hintText: 'Describe qué estás entregando (equipo, llaves, documentos, repuestos, cantidad...)',
              hintStyle: TextStyle(fontSize: 14.5, color: pal.gris2),
              counterText: '',
              border: InputBorder.none,
              contentPadding: const EdgeInsets.all(14),
            ),
          ),
        ),
      ],
    );
  }

  Widget _construirBarraInferior() {
    return Container(
      decoration: BoxDecoration(
        color: pal.tarjeta,
        border: Border(top: BorderSide(color: pal.borde)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_enviando) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: _progreso > 0 && _progreso < 1 ? _progreso : null,
                    minHeight: 4,
                    color: _acentoTeal2,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  key: const ValueKey('hacer_entrega_enviar'),
                  onPressed: _enviando ? null : _enviar,
                  style: FilledButton.styleFrom(
                    backgroundColor: _acentoTeal,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: _acentoTeal.withValues(alpha: 0.55),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_enviando)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                        )
                      else
                        const Text('📦', style: TextStyle(fontSize: 17)),
                      const SizedBox(width: 8),
                      Text(
                        _enviando ? 'Subiendo soporte y enviando…' : 'Registrar y enviar entrega',
                        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                    ],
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

class _EtiquetaSeccion extends StatelessWidget {
  const _EtiquetaSeccion({required this.izquierda, required this.derecha});

  final String izquierda;
  final String derecha;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            izquierda,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: pal.gris,
            ),
          ),
          Text(
            derecha,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris2),
          ),
        ],
      ),
    );
  }
}
