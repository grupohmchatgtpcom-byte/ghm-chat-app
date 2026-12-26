import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/fichas.dart' show bolivares, urlDelSitio, usd;
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/zona_fotos.dart';
import 'visor_imagenes.dart';

const colorSolicitudDeuda = Color(0xFF0F766E);
const colorSolicitudDeudaOscuro = Color(0xFF115E59);
const colorSolicitudDeudaSuave = Color(0xFFCCFBF1);

String sinTildesSolicitudDeuda(String texto) {
  const con = 'áàäâãéèëêíìïîóòöôõúùüûñçÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇ';
  const sin = 'aaaaaeeeeiiiiooooouuuuncAAAAAEEEEIIIIOOOOOUUUUNC';
  var res = texto.toLowerCase();
  for (var i = 0; i < con.length; i++) {
    res = res.replaceAll(con[i], sin[i].toLowerCase());
  }
  return res;
}

List<String> leerFotosSolicitudDeuda(Map<String, dynamic> snap) {
  final crudo = snap['fotos'];
  if (crudo is! List) return const [];
  final out = <String>[];
  for (final x in crudo) {
    final u = urlDelSitio(aTexto(x).trim());
    if (u.isNotEmpty) out.add(u);
  }
  return out;
}

Future<void> abrirFotosSolicitudDeuda(
  BuildContext context,
  Api api,
  List<String> urls, {
  int inicial = 0,
  String folio = '',
}) {
  if (urls.isEmpty) return Future<void>.value();
  final proveedores = <ImageProvider>[
    for (final u in urls) NetworkImage(u, headers: u.startsWith(apiBase) ? api.cabeceras : null),
  ];
  return verImagenes(
    context,
    proveedores,
    inicial: inicial.clamp(0, proveedores.length - 1),
    titulo: folio.isEmpty ? 'Soporte de solicitud' : 'Soporte · $folio',
  );
}

const _chipsMotivoCargo = <({String corto, String texto})>[
  (corto: 'Faltante inventario / caja', texto: 'Faltante detectado en inventario / cuadre de tienda'),
  (corto: 'Daño o rotura', texto: 'Daño o rotura de mercancía / material bajo su cargo'),
  (corto: 'Equipo / herramienta', texto: 'Daño o extravío de equipo o herramienta asignada'),
  (corto: 'Cargo administrativo', texto: 'Cargo autorizado a descontar por nómina / CxP'),
];

/// Abre la herramienta nativa «🧾 Solicitud de carga de deuda» (`solicitud_deuda`).
/// Devuelve un mensaje corto de confirmación cuando se envió la solicitud, o `null` si se cerró sin enviar.
Future<String?> abrirNuevaSolicitudDeuda(
  BuildContext context, {
  required Api api,
  int conversacionId = 0,
  List<Map<String, dynamic>>? colaboradoresIniciales,
  List<Map<String, dynamic>>? tiposIniciales,
  double? tasaInicial,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => NuevaSolicitudDeudaPantalla(
        api: api,
        conversacionId: conversacionId,
        colaboradoresIniciales: colaboradoresIniciales,
        tiposIniciales: tiposIniciales,
        tasaInicial: tasaInicial,
      ),
    ),
  );
}

class NuevaSolicitudDeudaPantalla extends StatefulWidget {
  const NuevaSolicitudDeudaPantalla({
    super.key,
    required this.api,
    this.conversacionId = 0,
    this.colaboradoresIniciales,
    this.tiposIniciales,
    this.tasaInicial,
  });

  final Api api;
  final int conversacionId;
  final List<Map<String, dynamic>>? colaboradoresIniciales;
  final List<Map<String, dynamic>>? tiposIniciales;
  final double? tasaInicial;

  @override
  State<NuevaSolicitudDeudaPantalla> createState() => _NuevaSolicitudDeudaPantallaState();
}

class _NuevaSolicitudDeudaPantallaState extends State<NuevaSolicitudDeudaPantalla> {
  final TextEditingController _montoCtrl = TextEditingController();
  final TextEditingController _cuotasCtrl = TextEditingController(text: '1');
  final TextEditingController _motivoCtrl = TextEditingController();
  final TextEditingController _obsCtrl = TextEditingController();
  final List<File> _fotos = [];

  bool _cargando = true;
  bool _enviando = false;
  double _progreso = 0;
  String? _errorCarga;
  String? _errorForm;

  double _tasaBcv = 0;
  List<Map<String, dynamic>> _colaboradores = const [];
  List<Map<String, dynamic>> _tipos = const [];

  Map<String, dynamic>? _colabSel;
  int? _tipoDeudaId;

  @override
  void initState() {
    super.initState();
    if (widget.colaboradoresIniciales != null && widget.colaboradoresIniciales!.isNotEmpty) {
      _aplicarCatalogos(
        colaboradores: widget.colaboradoresIniciales!,
        tipos: widget.tiposIniciales ?? const [],
        tasa: widget.tasaInicial ?? 0,
      );
    } else {
      _cargarDatos();
    }
  }

  @override
  void dispose() {
    _montoCtrl.dispose();
    _cuotasCtrl.dispose();
    _motivoCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _ordenarColaboradores(List<Map<String, dynamic>> crudos) {
    final copia = crudos.map((e) => Map<String, dynamic>.from(e)).toList();
    copia.sort((a, b) {
      final aTienda = aBool(a['de_mi_tienda']) ? 0 : 1;
      final bTienda = aBool(b['de_mi_tienda']) ? 0 : 1;
      if (aTienda != bTienda) return aTienda.compareTo(bTienda);
      return sinTildesSolicitudDeuda(aTexto(a['nombre'])).compareTo(sinTildesSolicitudDeuda(aTexto(b['nombre'])));
    });
    return copia;
  }

  int? _elegirTipoDefault(List<Map<String, dynamic>> tipos) {
    if (tipos.isEmpty) return null;
    for (final t in tipos) {
      final n = sinTildesSolicitudDeuda(aTexto(t['nombre']));
      if (!n.contains('prestamo')) {
        final id = aInt(t['id']);
        if (id > 0) return id;
      }
    }
    final primero = aInt(tipos.first['id']);
    return primero > 0 ? primero : null;
  }

  void _aplicarCatalogos({
    required List<Map<String, dynamic>> colaboradores,
    required List<Map<String, dynamic>> tipos,
    required double tasa,
  }) {
    final ordenados = _ordenarColaboradores(colaboradores);
    setState(() {
      _colaboradores = ordenados;
      _tipos = tipos;
      _tasaBcv = tasa;
      _tipoDeudaId ??= _elegirTipoDefault(tipos);
      _cargando = false;
      _errorCarga = null;
    });
  }

  Future<void> _cargarDatos() async {
    setState(() {
      _cargando = true;
      _errorCarga = null;
      _errorForm = null;
    });
    try {
      final r = await widget.api.get('/solicitudes-deuda/datos', query: {'estado': 'pendiente'});
      if (!mounted) return;
      if (!aBool(r['ok'])) {
        setState(() {
          _cargando = false;
          _errorCarga = aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudieron cargar los colaboradores.';
        });
        return;
      }
      _aplicarCatalogos(
        colaboradores: aListaDeMapas(r['colaboradores_elegibles']),
        tipos: aListaDeMapas(r['tipos_deuda']),
        tasa: aNum(r['tasa_bcv']),
      );
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _errorCarga = e.sinRed ? '${e.avisoCorto}. Conéctate para cargar los colaboradores.' : e.mensaje;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _errorCarga = 'No se pudo cargar el formulario de solicitudes de deuda.';
      });
    }
  }

  double get _montoIngresado {
    final t = _montoCtrl.text.trim().replaceAll(',', '.');
    final v = double.tryParse(t);
    return v == null || v <= 0 ? 0 : (v * 100).round() / 100;
  }

  int get _cuotasIngresadas {
    final v = int.tryParse(_cuotasCtrl.text.trim()) ?? 1;
    return v.clamp(1, 48);
  }

  Future<void> _elegirColaborador() async {
    if (_colaboradores.isEmpty || _enviando) return;
    FocusScope.of(context).unfocus();
    final elegido = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _HojaSelectorColaboradorDeuda(
        api: widget.api,
        colaboradores: _colaboradores,
        seleccionadoId: aInt(_colabSel?['id']),
      ),
    );
    if (elegido != null && mounted) {
      setState(() {
        _colabSel = elegido;
        _errorForm = null;
      });
    }
  }

  void _agregarChipMotivo(String frase) {
    final actual = _motivoCtrl.text.trim();
    final nuevo = actual.isEmpty ? frase : '$actual. $frase';
    _motivoCtrl.value = TextEditingValue(
      text: nuevo,
      selection: TextSelection.collapsed(offset: nuevo.length),
    );
    if (_errorForm != null) setState(() => _errorForm = null);
  }

  Future<void> _enviar() async {
    if (_enviando) return;
    FocusScope.of(context).unfocus();

    final colab = _colabSel;
    final colabId = aInt(colab?['id']);
    if (colab == null || colabId <= 0) {
      setState(() => _errorForm = 'Selecciona el colaborador al que se le cargará la deuda.');
      return;
    }

    final monto = _montoIngresado;
    if (monto <= 0 || monto > 50000) {
      setState(() => _errorForm = 'Indica un monto válido en USD mayor a \$0,00.');
      return;
    }

    final motivo = _motivoCtrl.text.trim();
    if (motivo.length < 5) {
      setState(() => _errorForm = 'Escribe el motivo del cargo de deuda (mínimo 5 caracteres).');
      return;
    }

    if (_fotos.length > 5) {
      setState(() => _errorForm = 'Puedes adjuntar un máximo de 5 fotos de soporte.');
      return;
    }

    final campos = <String, String>{
      'colaborador_id': '$colabId',
      if (_tipoDeudaId != null && _tipoDeudaId! > 0) 'tipo_deuda_id': '$_tipoDeudaId',
      'monto_usd': monto.toStringAsFixed(2),
      'cuotas_sugeridas': '$_cuotasIngresadas',
      'motivo': motivo,
      if (_obsCtrl.text.trim().isNotEmpty) 'observacion': _obsCtrl.text.trim(),
      if (widget.conversacionId > 0) 'conversacion_id': '${widget.conversacionId}',
    };

    final archivos = <({String campo, File archivo, String nombre, String? tipo})>[
      for (var i = 0; i < _fotos.length; i++)
        (
          campo: 'fotos[]',
          archivo: _fotos[i],
          nombre: 'soporte_deuda_${i + 1}.jpg',
          tipo: null,
        ),
    ];

    setState(() {
      _enviando = true;
      _progreso = 0;
      _errorForm = null;
    });

    try {
      final r = await widget.api.enviarConArchivos(
        '/solicitudes-deuda/guardar',
        campos: campos,
        archivos: archivos,
        alProgreso: (p) {
          if (mounted) setState(() => _progreso = p);
        },
      );
      if (!mounted) return;
      if (!aBool(r['ok'])) {
        setState(() {
          _enviando = false;
          _errorForm = aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudo enviar la solicitud.';
        });
        return;
      }
      final folio = aTexto(r['folio']).trim();
      Navigator.of(context).pop(
        folio.isNotEmpty
            ? 'Solicitud $folio enviada a Deudas de colaboradores.'
            : 'Solicitud de carga de deuda enviada.',
      );
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _errorForm = e.sinRed ? '${e.avisoCorto}. Tus datos siguen aquí; reintenta al tener señal.' : e.mensaje;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _errorForm = 'Error inesperado al guardar la solicitud.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final monto = _montoIngresado;
    final cuotas = _cuotasIngresadas;
    final montoBs = _tasaBcv > 0 ? monto * _tasaBcv : 0.0;
    final cuotaEst = monto > 0 ? monto / cuotas : 0.0;
    final saldoActual = aNum(_colabSel?['saldo_actual_usd']);
    final saldoProyectado = saldoActual + monto;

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
            const Text('Solicitud de carga de deuda', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            Text('Deudas de colaboradores · CxP', style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: pal.borde),
        ),
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator(color: colorSolicitudDeuda))
          : _errorCarga != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('⚠️', style: TextStyle(fontSize: 36)),
                        const SizedBox(height: 8),
                        Text(
                          _errorCarga!,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14, color: pal.tinta, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _cargarDatos,
                          style: FilledButton.styleFrom(backgroundColor: colorSolicitudDeuda),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 34),
                  children: [
                    // Cabecera informativa
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [colorSolicitudDeuda, colorSolicitudDeudaOscuro],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '🧾 Solicitar cargo de deuda a colaborador',
                                  style: TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w800),
                                ),
                              ),
                              if (_tasaBcv > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    'BCV ${formatoMonto(_tasaBcv)}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'Para reportar cargos por faltante, daño, rotura u otro motivo con hasta 5 fotos de soporte. Al aprobarse se carga automáticamente en Deudas.',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 12.5, height: 1.35),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (_errorForm != null)
                      Container(
                        key: const ValueKey('sd_form_error'),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                        decoration: BoxDecoration(
                          color: pal.claro(const Color(0xFFFEE2E2)),
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error_outline_rounded, size: 19, color: pal.oscuro(const Color(0xFFB91C1C))),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _errorForm!,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB91C1C))),
                              ),
                            ),
                          ],
                        ),
                      ),

                    // 1. Colaborador responsable
                    _TarjetaBloqueForm(
                      titulo: '1. Colaborador al que se cargará la deuda *',
                      child: InkWell(
                        key: const ValueKey('sd_elegir_colaborador'),
                        borderRadius: BorderRadius.circular(13),
                        onTap: _elegirColaborador,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: pal.superficie,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: _colabSel != null ? colorSolicitudDeuda : pal.borde,
                              width: _colabSel != null ? 1.5 : 1,
                            ),
                          ),
                          child: _colabSel == null
                              ? Row(
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: pal.claro(colorSolicitudDeudaSuave),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(Icons.person_search_rounded, color: pal.oscuro(colorSolicitudDeuda)),
                                    ),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Seleccionar colaborador activo…',
                                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta),
                                          ),
                                          Text(
                                            '${_colaboradores.length} colaboradores disponibles',
                                            style: TextStyle(fontSize: 12, color: pal.gris),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(Icons.keyboard_arrow_down_rounded, color: pal.gris),
                                  ],
                                )
                              : _FilaColaboradorElegible(
                                  api: widget.api,
                                  colab: _colabSel!,
                                  trailing: Text(
                                    'Cambiar',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: pal.oscuro(colorSolicitudDeuda),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 2. Tipo de deuda, Monto USD y Cuotas
                    _TarjetaBloqueForm(
                      titulo: '2. Tipo, monto y cuotas',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_tipos.isNotEmpty) ...[
                            Text('Tipo de deuda', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final t in _tipos)
                                  () {
                                    final tid = aInt(t['id']);
                                    final activo = _tipoDeudaId == tid;
                                    return ChoiceChip(
                                      key: ValueKey('sd_tipo_$tid'),
                                      selected: activo,
                                      selectedColor: pal.claro(colorSolicitudDeudaSuave),
                                      backgroundColor: pal.superficie,
                                      side: BorderSide(
                                        color: activo ? colorSolicitudDeuda : pal.borde,
                                        width: activo ? 1.5 : 1,
                                      ),
                                      label: Text(
                                        aTexto(t['nombre']),
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: activo ? pal.oscuro(colorSolicitudDeudaOscuro) : pal.tinta,
                                        ),
                                      ),
                                      onSelected: _enviando ? null : (_) => setState(() => _tipoDeudaId = tid),
                                    );
                                  }(),
                              ],
                            ),
                            const SizedBox(height: 14),
                          ],
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 3,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Monto USD *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                                    const SizedBox(height: 5),
                                    TextField(
                                      key: const ValueKey('sd_monto_usd'),
                                      controller: _montoCtrl,
                                      enabled: !_enviando,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      onChanged: (_) => setState(() => _errorForm = null),
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: pal.tinta,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                      decoration: InputDecoration(
                                        prefixText: '\$ ',
                                        hintText: '0.00',
                                        hintStyle: TextStyle(color: pal.gris2),
                                        filled: true,
                                        fillColor: pal.superficie,
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(12),
                                          borderSide: const BorderSide(color: colorSolicitudDeuda, width: 1.6),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Cuotas (1–48)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                                    const SizedBox(height: 5),
                                    TextField(
                                      key: const ValueKey('sd_cuotas'),
                                      controller: _cuotasCtrl,
                                      enabled: !_enviando,
                                      keyboardType: TextInputType.number,
                                      onChanged: (_) => setState(() {}),
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: pal.tinta,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                      decoration: InputDecoration(
                                        filled: true,
                                        fillColor: pal.superficie,
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(12),
                                          borderSide: const BorderSide(color: colorSolicitudDeuda, width: 1.6),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (monto > 0 || _colabSel != null) ...[
                            const SizedBox(height: 11),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                              decoration: BoxDecoration(
                                color: pal.superficie,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(color: pal.borde),
                              ),
                              child: Column(
                                children: [
                                  if (monto > 0 && _tasaBcv > 0)
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('Equivalente Bs:', style: TextStyle(fontSize: 12, color: pal.gris)),
                                        Text(
                                          bolivares(montoBs),
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            color: pal.tinta,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ],
                                    ),
                                  if (monto > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text('Cuota estimada ($cuotas):', style: TextStyle(fontSize: 12, color: pal.gris)),
                                          Text(
                                            '~${usd(cuotaEst)} / cuota',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: pal.tinta,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (_colabSel != null)
                                    Padding(
                                      padding: EdgeInsets.only(top: monto > 0 ? 5 : 0),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text('Saldo del colaborador:', style: TextStyle(fontSize: 12, color: pal.gris)),
                                          Text(
                                            '${usd(saldoActual)} → ${usd(saldoProyectado)}',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: pal.oscuro(colorSolicitudDeuda),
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
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3. Motivo y observación
                    _TarjetaBloqueForm(
                      titulo: '3. Motivo y explicación *',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final ch in _chipsMotivoCargo)
                                ActionChip(
                                  label: Text(ch.corto, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                                  backgroundColor: pal.superficie,
                                  side: BorderSide(color: pal.borde),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _enviando ? null : () => _agregarChipMotivo(ch.texto),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            key: const ValueKey('sd_motivo'),
                            controller: _motivoCtrl,
                            enabled: !_enviando,
                            minLines: 2,
                            maxLines: 4,
                            maxLength: 500,
                            onChanged: (_) {
                              if (_errorForm != null) setState(() => _errorForm = null);
                            },
                            style: TextStyle(fontSize: 14, color: pal.tinta),
                            decoration: InputDecoration(
                              labelText: 'Motivo del cargo *',
                              hintText: 'Ej. Faltante o rotura de mercancía (mín. 5 caracteres)…',
                              filled: true,
                              fillColor: pal.superficie,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: colorSolicitudDeuda, width: 1.6),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            key: const ValueKey('sd_observacion'),
                            controller: _obsCtrl,
                            enabled: !_enviando,
                            minLines: 2,
                            maxLines: 3,
                            maxLength: 1000,
                            style: TextStyle(fontSize: 13.5, color: pal.tinta),
                            decoration: InputDecoration(
                              labelText: 'Observación adicional (opcional)',
                              hintText: 'Detalles adicionales para Administración / Presidencia…',
                              filled: true,
                              fillColor: pal.superficie,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: colorSolicitudDeuda, width: 1.6),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 4. Hasta 5 fotos opcionales
                    _TarjetaBloqueForm(
                      titulo: '4. Evidencia fotográfica (opcional · máx. 5)',
                      derecha: '${_fotos.length}/5',
                      child: ZonaFotos(
                        clave: 'solicitud-deuda',
                        titulo: 'Soporte · Solicitud de carga de deuda',
                        lista: _fotos,
                        max: 5,
                        ocupado: _enviando,
                        alCambiar: () => setState(() {}),
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (_enviando && _fotos.isNotEmpty) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: _progreso > 0 ? _progreso : null,
                          minHeight: 6,
                          color: colorSolicitudDeuda,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    SizedBox(
                      height: 48,
                      child: FilledButton.icon(
                        key: const ValueKey('sd_enviar'),
                        onPressed: _enviando ? null : _enviar,
                        style: FilledButton.styleFrom(
                          backgroundColor: colorSolicitudDeuda,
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
                        label: Text(_enviando ? 'Enviando solicitud…' : 'Enviar solicitud de carga de deuda'),
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _TarjetaBloqueForm extends StatelessWidget {
  const _TarjetaBloqueForm({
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
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.4, color: pal.gris),
                ),
              ),
              if (derecha != null && derecha!.isNotEmpty)
                Text(derecha!, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.gris)),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _FilaColaboradorElegible extends StatelessWidget {
  const _FilaColaboradorElegible({
    required this.api,
    required this.colab,
    this.trailing,
  });

  final Api api;
  final Map<String, dynamic> colab;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final id = aInt(colab['id']);
    final nombre = aTexto(colab['nombre']).trim();
    final cedula = aTexto(colab['cedula']).trim();
    final cargo = aTexto(colab['cargo']).trim();
    final sede = aTexto(colab['sede_nombre']).trim();
    final deMiTienda = aBool(colab['de_mi_tienda']);
    final saldo = aNum(colab['saldo_actual_usd']);
    final sub = [
      if (cargo.isNotEmpty) cargo,
      if (cedula.isNotEmpty) 'CI $cedula',
      if (sede.isNotEmpty) sede,
    ].join(' · ');

    return Row(
      children: [
        AvatarColaboradorDeuda(api: api, colaboradorId: id, nombre: nombre, lado: 40),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(nombre, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                  if (deMiTienda)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: pal.claro(colorSolicitudDeudaSuave),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '🏪 Mi tienda',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: pal.oscuro(colorSolicitudDeudaOscuro),
                        ),
                      ),
                    ),
                ],
              ),
              if (sub.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                ),
              const SizedBox(height: 3),
              Text(
                saldo > 0.01 ? 'Saldo actual: ${usd(saldo)}' : 'Saldo actual: Al día (\$0,00)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: saldo > 0.01 ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D)),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing!,
        ],
      ],
    );
  }
}

class AvatarColaboradorDeuda extends StatelessWidget {
  const AvatarColaboradorDeuda({
    super.key,
    required this.api,
    required this.colaboradorId,
    required this.nombre,
    this.fotoUrl = '',
    this.lado = 38,
  });

  final Api api;
  final int colaboradorId;
  final String nombre;
  final String fotoUrl;
  final double lado;

  String get _iniciales {
    final partes = nombre.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (partes.isEmpty) return '?';
    final a = partes.first.characters.first;
    final b = partes.length > 1 ? partes[1].characters.first : '';
    return '$a$b'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: pal.claro(colorSolicitudDeudaSuave),
        shape: BoxShape.circle,
      ),
      child: Text(
        _iniciales,
        style: TextStyle(
          fontSize: lado * 0.34,
          fontWeight: FontWeight.w800,
          color: pal.oscuro(colorSolicitudDeudaOscuro),
        ),
      ),
    );

    final url = colaboradorId > 0
        ? '$apiBase/colaboradores/$colaboradorId/avatar'
        : urlDelSitio(fotoUrl);
    if (url.isEmpty) return fallback;

    return ClipOval(
      child: SizedBox(
        width: lado,
        height: lado,
        child: Image.network(
          url,
          headers: url.startsWith(apiBase) ? api.cabeceras : null,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => fallback,
        ),
      ),
    );
  }
}

class _HojaSelectorColaboradorDeuda extends StatefulWidget {
  const _HojaSelectorColaboradorDeuda({
    required this.api,
    required this.colaboradores,
    required this.seleccionadoId,
  });

  final Api api;
  final List<Map<String, dynamic>> colaboradores;
  final int seleccionadoId;

  @override
  State<_HojaSelectorColaboradorDeuda> createState() => _HojaSelectorColaboradorDeudaState();
}

class _HojaSelectorColaboradorDeudaState extends State<_HojaSelectorColaboradorDeuda> {
  final TextEditingController _qCtrl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _qCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = sinTildesSolicitudDeuda(_q.trim()).split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final filtrados = widget.colaboradores.where((c) {
      if (tokens.isEmpty) return true;
      final pajar = sinTildesSolicitudDeuda(
        '${aTexto(c['nombre'])} ${aTexto(c['cedula'])} ${aTexto(c['cargo'])} ${aTexto(c['sede_nombre'])} ${aTexto(c['empresa'])}',
      );
      return tokens.every(pajar.contains);
    }).toList();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Text(
                'Seleccionar colaborador (${filtrados.length})',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                key: const ValueKey('sd_buscar_colaborador'),
                controller: _qCtrl,
                autofocus: true,
                onChanged: (v) => setState(() => _q = v),
                decoration: InputDecoration(
                  hintText: 'Buscar por nombre, cédula, cargo o sede…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _q.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _qCtrl.clear();
                            setState(() => _q = '');
                          },
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: pal.superficie,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                ),
              ),
            ),
            Expanded(
              child: filtrados.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('Ningún colaborador coincide con «$_q».', style: TextStyle(color: pal.gris)),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                      itemCount: filtrados.length,
                      separatorBuilder: (context, index) => const SizedBox(height: 7),
                      itemBuilder: (ctx, i) {
                        final c = filtrados[i];
                        final id = aInt(c['id']);
                        final sel = id == widget.seleccionadoId;
                        return Material(
                          color: sel ? pal.claro(colorSolicitudDeudaSuave) : pal.superficie,
                          borderRadius: BorderRadius.circular(13),
                          child: InkWell(
                            key: ValueKey('sd_colab_item_$id'),
                            borderRadius: BorderRadius.circular(13),
                            onTap: () => Navigator.of(ctx).pop(c),
                            child: Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(
                                  color: sel ? colorSolicitudDeuda : pal.borde,
                                  width: sel ? 1.6 : 1,
                                ),
                              ),
                              child: _FilaColaboradorElegible(
                                api: widget.api,
                                colab: c,
                                trailing: sel ? const Icon(Icons.check_circle_rounded, color: colorSolicitudDeuda) : null,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Abre la hoja para confirmar o ajustar monto, cuotas, tipo de deuda y nota antes de aprobar y cargar a CxP.
/// Devuelve el `snapshot` actualizado si se aprobó, o `null` si se canceló.
Future<Map<String, dynamic>?> pedirYAprobarSolicitudDeuda(
  BuildContext context, {
  required Api api,
  required Map<String, dynamic> solicitud,
  List<Map<String, dynamic>> tiposDeuda = const [],
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (_) => _HojaAprobarSolicitudDeuda(
      api: api,
      solicitud: solicitud,
      tiposIniciales: tiposDeuda,
    ),
  );
}

class _HojaAprobarSolicitudDeuda extends StatefulWidget {
  const _HojaAprobarSolicitudDeuda({
    required this.api,
    required this.solicitud,
    required this.tiposIniciales,
  });

  final Api api;
  final Map<String, dynamic> solicitud;
  final List<Map<String, dynamic>> tiposIniciales;

  @override
  State<_HojaAprobarSolicitudDeuda> createState() => _HojaAprobarSolicitudDeudaState();
}

class _HojaAprobarSolicitudDeudaState extends State<_HojaAprobarSolicitudDeuda> {
  late final TextEditingController _montoCtrl;
  late final TextEditingController _cuotasCtrl;
  final TextEditingController _notaCtrl = TextEditingController();

  List<Map<String, dynamic>> _tipos = const [];
  int? _tipoDeudaId;
  bool _procesando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = widget.solicitud;
    final montoIni = aNum(s['monto_solicitado_usd']);
    final cuotasIni = aInt(s['cuotas_sugeridas']) > 0 ? aInt(s['cuotas_sugeridas']) : 1;
    _montoCtrl = TextEditingController(text: montoIni > 0 ? montoIni.toStringAsFixed(2) : '');
    _cuotasCtrl = TextEditingController(text: '$cuotasIni');
    _tipoDeudaId = aInt(s['tipo_deuda_id']) > 0 ? aInt(s['tipo_deuda_id']) : null;
    _tipos = widget.tiposIniciales;
    if (_tipos.isEmpty) {
      _cargarTipos();
    }
  }

  @override
  void dispose() {
    _montoCtrl.dispose();
    _cuotasCtrl.dispose();
    _notaCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarTipos() async {
    try {
      final r = await widget.api.get('/solicitudes-deuda/datos', query: {'estado': 'pendiente'});
      if (!mounted || !aBool(r['ok'])) return;
      final tipos = aListaDeMapas(r['tipos_deuda']);
      if (tipos.isNotEmpty) {
        setState(() {
          _tipos = tipos;
          _tipoDeudaId ??= aInt(tipos.first['id']) > 0 ? aInt(tipos.first['id']) : null;
        });
      }
    } catch (_) {}
  }

  Future<void> _confirmar() async {
    if (_procesando) return;
    final id = aInt(widget.solicitud['id']);
    if (id <= 0) return;

    final monto = double.tryParse(_montoCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    if (monto <= 0) {
      setState(() => _error = 'El monto aprobado debe ser mayor a \$0,00.');
      return;
    }
    final cuotas = (int.tryParse(_cuotasCtrl.text.trim()) ?? 1).clamp(1, 120);

    setState(() {
      _procesando = true;
      _error = null;
    });

    try {
      final r = await widget.api.postJson('/solicitudes-deuda/$id/accion', {
        'accion': 'aprobar',
        'monto_aprobado_usd': (monto * 100).round() / 100,
        'cuotas_sugeridas': cuotas,
        if (_tipoDeudaId != null && _tipoDeudaId! > 0) 'tipo_deuda_id': _tipoDeudaId,
        'nota': _notaCtrl.text.trim(),
      });
      if (!mounted) return;
      if (!aBool(r['ok'])) {
        setState(() {
          _procesando = false;
          _error = aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudo aprobar la solicitud.';
        });
        return;
      }
      Navigator.of(context).pop(aMapa(r['snapshot']));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _procesando = false;
        _error = e.sinRed ? '${e.avisoCorto}.' : e.mensaje;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _procesando = false;
        _error = 'Error al aprobar la solicitud.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.solicitud;
    final folio = aTexto(s['folio']).isNotEmpty ? aTexto(s['folio']) : 'SD-${aInt(s['id'])}';
    final colab = aTexto(s['colaborador_nombre']).isNotEmpty ? aTexto(s['colaborador_nombre']) : 'Colaborador';
    final tasa = aNum(s['tasa_bcv']);
    final monto = double.tryParse(_montoCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    final cuotas = (int.tryParse(_cuotasCtrl.text.trim()) ?? 1).clamp(1, 120);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '✅ Aprobar y cargar deuda · $folio',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta),
              ),
              const SizedBox(height: 4),
              Text(
                'Se cargará automáticamente en el libro de Deudas (CxP) de $colab.',
                style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      key: const ValueKey('sd_aprobar_monto'),
                      controller: _montoCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() => _error = null),
                      decoration: const InputDecoration(
                        labelText: 'Monto a cargar (USD)',
                        prefixText: '\$ ',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      key: const ValueKey('sd_aprobar_cuotas'),
                      controller: _cuotasCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Cuotas',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              if (monto > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${tasa > 0 ? '${bolivares(monto * tasa)} · ' : ''}~$cuotas cuota(s) de ${usd(monto / cuotas)}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris),
                  ),
                ),
              if (_tipos.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: _tipos.any((t) => aInt(t['id']) == _tipoDeudaId) ? _tipoDeudaId : null,
                  decoration: const InputDecoration(
                    labelText: 'Tipo de deuda',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final t in _tipos)
                      DropdownMenuItem<int>(
                        value: aInt(t['id']),
                        child: Text(aTexto(t['nombre'])),
                      ),
                  ],
                  onChanged: _procesando ? null : (v) => setState(() => _tipoDeudaId = v),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('sd_aprobar_nota'),
                controller: _notaCtrl,
                minLines: 2,
                maxLines: 3,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Nota de aprobación (opcional)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB91C1C))),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _procesando ? null : () => Navigator.of(context).pop(null),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('sd_aprobar_confirmar'),
                      onPressed: _procesando ? null : _confirmar,
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
                      child: Text(_procesando ? 'Cargando…' : 'Aprobar y cargar'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Abre el diálogo para rechazar una solicitud pidiendo motivo/nota opcional.
/// Devuelve el `snapshot` actualizado si se rechazó, o `null` si se canceló.
Future<Map<String, dynamic>?> pedirYRechazarSolicitudDeuda(
  BuildContext context, {
  required Api api,
  required Map<String, dynamic> solicitud,
}) async {
  final id = aInt(solicitud['id']);
  if (id <= 0) return null;
  final folio = aTexto(solicitud['folio']).isNotEmpty ? aTexto(solicitud['folio']) : 'SD-$id';
  final ctrl = TextEditingController();
  final nota = await showDialog<String>(
    context: context,
    builder: (dCtx) => AlertDialog(
      backgroundColor: pal.tarjeta,
      title: Text('❌ Rechazar $folio', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: pal.tinta)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'No se cargará ninguna deuda al colaborador. Puedes indicar el motivo del rechazo:',
            style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('sd_rechazar_nota'),
            controller: ctrl,
            minLines: 2,
            maxLines: 4,
            maxLength: 300,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Motivo del rechazo (opcional)…',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dCtx).pop(null),
          child: Text('Cancelar', style: TextStyle(color: pal.gris)),
        ),
        FilledButton(
          key: const ValueKey('sd_rechazar_confirmar'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
          onPressed: () => Navigator.of(dCtx).pop(ctrl.text.trim()),
          child: const Text('Rechazar'),
        ),
      ],
    ),
  );
  ctrl.dispose();
  if (nota == null || !context.mounted) return null;

  final mensajero = ScaffoldMessenger.of(context);
  try {
    final r = await api.postJson('/solicitudes-deuda/$id/accion', {
      'accion': 'rechazar',
      'nota': nota,
    });
    if (!aBool(r['ok'])) {
      mensajero.showSnackBar(
        SnackBar(content: Text(aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudo rechazar la solicitud.')),
      );
      return null;
    }
    return aMapa(r['snapshot']);
  } on ApiError catch (e) {
    mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}.' : e.mensaje)));
    return null;
  }
}
