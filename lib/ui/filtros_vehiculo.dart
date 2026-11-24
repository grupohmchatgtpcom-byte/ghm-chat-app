import 'package:flutter/material.dart';

import '../modelos/util.dart';
import 'apariencia.dart';
import 'filtro_de_lista.dart';
import 'tema.dart';

/// Filtros por vehículo e historial de equivalencias compartidos entre el catálogo del chat y el POS.
@immutable
class FiltroVehiculo {
  const FiltroVehiculo({
    this.tipos = const [],
    this.uso = '',
    this.marca = '',
    this.modelo = '',
    this.motor = '',
    this.anio = '',
    this.referencia = '',
  });

  static const vacio = FiltroVehiculo();

  static const List<String> tiposOrden = ['aceite', 'combustible', 'aire', 'cedazo', 'hidraulico'];
  static const List<String> usosOrden = ['liviano', 'industrial'];
  static const int minReferencia = 3;

  final List<String> tipos;
  final String uso;
  final String marca;
  final String modelo;
  final String motor;
  final String anio;
  final String referencia;

  /// Referencia compacta (solo letras y números), tal como la valida el servidor en `VehiculosDelCatalogo::limpiar`.
  String get referenciaCompacta => referencia.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');

  String get referenciaValida => referenciaCompacta.length >= minReferencia ? referencia.trim() : '';

  bool get tieneVehiculo => marca.isNotEmpty || modelo.isNotEmpty || motor.isNotEmpty || anio.isNotEmpty;

  bool get tieneVehiculoOReferencia => tieneVehiculo || referenciaValida.isNotEmpty;

  bool get tieneAlgo => tipos.isNotEmpty || uso.isNotEmpty || tieneVehiculo || referenciaValida.isNotEmpty;

  int get totalActivos =>
      tipos.length +
      (uso.isNotEmpty ? 1 : 0) +
      (marca.isNotEmpty ? 1 : 0) +
      (modelo.isNotEmpty ? 1 : 0) +
      (motor.isNotEmpty ? 1 : 0) +
      (anio.isNotEmpty ? 1 : 0) +
      (referenciaValida.isNotEmpty ? 1 : 0);

  FiltroVehiculo copyWith({
    List<String>? tipos,
    String? uso,
    String? marca,
    String? modelo,
    String? motor,
    String? anio,
    String? referencia,
  }) {
    final nuevaMarca = marca ?? this.marca;
    final cambioMarca = marca != null && marca != this.marca;
    final nuevoModelo = cambioMarca ? '' : (modelo ?? this.modelo);
    final cambioModelo = cambioMarca || (modelo != null && modelo != this.modelo);
    final nuevoMotor = (cambioModelo || nuevaMarca.isEmpty || nuevoModelo.isEmpty) ? '' : (motor ?? this.motor);
    return FiltroVehiculo(
      tipos: tipos ?? this.tipos,
      uso: uso ?? this.uso,
      marca: nuevaMarca,
      modelo: nuevoModelo,
      motor: nuevoMotor,
      anio: anio ?? this.anio,
      referencia: referencia ?? this.referencia,
    );
  }

  /// Activa o desactiva [t]; con [multi] permite acumular varios tipos en orden canónico.
  FiltroVehiculo conTipoAlternado(String t, {bool multi = false}) {
    if (!tiposOrden.contains(t)) return this;
    final actual = tipos.toList();
    if (actual.contains(t)) {
      actual.remove(t);
    } else if (multi) {
      actual.add(t);
    } else {
      return copyWith(tipos: [t]);
    }
    actual.sort((a, b) => tiposOrden.indexOf(a).compareTo(tiposOrden.indexOf(b)));
    return copyWith(tipos: actual);
  }

  /// Parámetros listos para `/catalogo/productos`, `/catalogo/pdf`, `/catalogo/excel` o `/pos/productos`.
  Map<String, String> parametrosQuery({bool incluirMotor = true}) => {
        if (tipos.isNotEmpty) 'tipo': tipos.join(','),
        if (uso.isNotEmpty) 'uso': uso,
        if (marca.isNotEmpty) 'veh_marca': marca,
        if (modelo.isNotEmpty) 'veh_modelo': modelo,
        if (incluirMotor && motor.isNotEmpty && modelo.isNotEmpty) 'veh_motor': motor,
        if (anio.isNotEmpty) 'veh_anio': anio,
        if (referenciaValida.isNotEmpty) 'referencia': referenciaValida,
      };

  /// Etiqueta compacta para el botón de filtros del POS.
  String resumenCorto() {
    final partes = <String>[
      if (tipos.isNotEmpty) tipos.map(nombreTipoFiltro).join(' · '),
      if (uso.isNotEmpty) nombreUsoFiltro(uso),
      if (marca.isNotEmpty)
        [marca, modelo, anio].where((e) => e.isNotEmpty).join(' ')
      else if (anio.isNotEmpty)
        anio,
      if (referenciaValida.isNotEmpty) 'Ref. $referenciaValida',
    ];
    return partes.join(' · ');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FiltroVehiculo &&
          _listasIguales(tipos, other.tipos) &&
          uso == other.uso &&
          marca == other.marca &&
          modelo == other.modelo &&
          motor == other.motor &&
          anio == other.anio &&
          referencia == other.referencia;

  @override
  int get hashCode => Object.hash(Object.hashAll(tipos), uso, marca, modelo, motor, anio, referencia);
}

bool _listasIguales(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Convierte el mapa `{"Toyota": ["Corolla", "Hilux"]}` del arranque del servidor.
Map<String, List<String>> parsearVehiculos(dynamic v) {
  if (v is! Map) return const {};
  final out = <String, List<String>>{};
  for (final e in v.entries) {
    final marca = aTexto(e.key).trim();
    if (marca.isEmpty) continue;
    final modelos = e.value is List ? [for (final m in e.value as List) if (aTexto(m).trim().isNotEmpty) aTexto(m).trim()] : <String>[];
    out[marca] = modelos;
  }
  return out;
}

String nombreTipoFiltro(String clave) {
  switch (clave.trim().toLowerCase()) {
    case 'aceite':
      return 'Aceite';
    case 'combustible':
      return 'Combustible';
    case 'aire':
      return 'Aire';
    case 'cedazo':
      return 'Cedazo';
    case 'hidraulico':
      return 'Hidráulico';
    default:
      final t = clave.trim();
      return t.isEmpty ? '' : t[0].toUpperCase() + t.substring(1);
  }
}

String nombreUsoFiltro(String clave) {
  switch (clave.trim().toLowerCase()) {
    case 'liviano':
      return 'Livianos';
    case 'industrial':
      return 'Industrial';
    default:
      return clave.trim();
  }
}

IconData iconoTipoFiltro(String clave) {
  switch (clave.trim().toLowerCase()) {
    case 'aceite':
      return Icons.water_drop_outlined;
    case 'combustible':
      return Icons.local_gas_station_outlined;
    case 'aire':
      return Icons.air_rounded;
    case 'cedazo':
      return Icons.grid_on_rounded;
    case 'hidraulico':
      return Icons.precision_manufacturing_outlined;
    default:
      return Icons.filter_alt_outlined;
  }
}

/// Colores calibrados (día y noche) para distinguir rápidamente cada tipo de filtro en tarjetas y chips.
({Color fondo, Color texto, Color borde}) coloresTipoFiltro(String clave) {
  late final Color base;
  late final Color claroFondo;
  switch (clave.trim().toLowerCase()) {
    case 'aceite':
      base = const Color(0xFFB45309);
      claroFondo = const Color(0xFFFEF3C7);
      break;
    case 'combustible':
      base = const Color(0xFF0F766E);
      claroFondo = const Color(0xFFCCFBF1);
      break;
    case 'aire':
      base = const Color(0xFF0369A1);
      claroFondo = const Color(0xFFE0F2FE);
      break;
    case 'cedazo':
      base = const Color(0xFF4338CA);
      claroFondo = const Color(0xFFE0E7FF);
      break;
    case 'hidraulico':
      base = const Color(0xFFB91C1C);
      claroFondo = const Color(0xFFFEE2E2);
      break;
    default:
      base = azulPrimario;
      claroFondo = const Color(0xFFDBEAFE);
      break;
  }
  final texto = pal.oscuro(base);
  final fondo = pal.nocturno ? Color.alphaBlend(base.withValues(alpha: 0.22), pal.tarjeta) : claroFondo;
  final borde = pal.nocturno ? Color.lerp(base, pal.tarjeta, 0.35)! : base.withValues(alpha: 0.28);
  return (fondo: fondo, texto: texto, borde: borde);
}

/// Abre la hoja modal para armar o editar los filtros de vehículo, tipo, uso y referencia.
Future<FiltroVehiculo?> abrirHojaFiltrosVehiculo(
  BuildContext context, {
  required FiltroVehiculo inicial,
  required Map<String, List<String>> vehiculos,
  int anioDesde = 1950,
  int anioHasta = 2027,
  List<String> motoresIniciales = const [],
  Future<List<String>> Function(String marca, String modelo)? alPedirMotores,
  bool multiTipo = false,
  bool mostrarMotor = true,
  bool mostrarReferencia = true,
  Map<String, int> conteoTipos = const {},
  String titulo = 'Filtros por vehículo',
}) {
  return showModalBottomSheet<FiltroVehiculo>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (_) => _HojaFiltrosVehiculo(
      inicial: inicial,
      vehiculos: vehiculos,
      anioDesde: anioDesde,
      anioHasta: anioHasta,
      motoresIniciales: motoresIniciales,
      alPedirMotores: alPedirMotores,
      multiTipo: multiTipo,
      mostrarMotor: mostrarMotor,
      mostrarReferencia: mostrarReferencia,
      conteoTipos: conteoTipos,
      titulo: titulo,
    ),
  );
}

class _HojaFiltrosVehiculo extends StatefulWidget {
  const _HojaFiltrosVehiculo({
    required this.inicial,
    required this.vehiculos,
    required this.anioDesde,
    required this.anioHasta,
    required this.motoresIniciales,
    required this.alPedirMotores,
    required this.multiTipo,
    required this.mostrarMotor,
    required this.mostrarReferencia,
    required this.conteoTipos,
    required this.titulo,
  });

  final FiltroVehiculo inicial;
  final Map<String, List<String>> vehiculos;
  final int anioDesde;
  final int anioHasta;
  final List<String> motoresIniciales;
  final Future<List<String>> Function(String marca, String modelo)? alPedirMotores;
  final bool multiTipo;
  final bool mostrarMotor;
  final bool mostrarReferencia;
  final Map<String, int> conteoTipos;
  final String titulo;

  @override
  State<_HojaFiltrosVehiculo> createState() => _HojaFiltrosVehiculoState();
}

class _HojaFiltrosVehiculoState extends State<_HojaFiltrosVehiculo> {
  late FiltroVehiculo _actual;
  late TextEditingController _refCtrl;
  late List<String> _motores;
  bool _cargandoMotores = false;
  int _peticionMotores = 0;

  @override
  void initState() {
    super.initState();
    _actual = widget.inicial;
    _refCtrl = TextEditingController(text: _actual.referencia);
    _motores = widget.motoresIniciales;
    if (widget.mostrarMotor && _actual.marca.isNotEmpty && _actual.modelo.isNotEmpty && _motores.isEmpty) {
      _pedirMotores(_actual.marca, _actual.modelo);
    }
  }

  @override
  void dispose() {
    _refCtrl.dispose();
    super.dispose();
  }

  Future<void> _pedirMotores(String marca, String modelo) async {
    final fn = widget.alPedirMotores;
    if (fn == null || marca.isEmpty || modelo.isEmpty) {
      if (mounted) setState(() { _motores = const []; _cargandoMotores = false; });
      return;
    }
    final seq = ++_peticionMotores;
    setState(() => _cargandoMotores = true);
    try {
      final lista = await fn(marca, modelo);
      if (!mounted || seq != _peticionMotores) return;
      setState(() {
        _motores = lista;
        _cargandoMotores = false;
        if (_actual.motor.isNotEmpty && !lista.contains(_actual.motor)) {
          _actual = _actual.copyWith(motor: '');
        }
      });
    } catch (_) {
      if (!mounted || seq != _peticionMotores) return;
      setState(() { _motores = const []; _cargandoMotores = false; });
    }
  }

  Future<void> _elegirMarca() async {
    final opciones = [
      for (final m in widget.vehiculos.keys)
        OpcionDeFiltro(
          id: m,
          nombre: m,
          detalle: widget.vehiculos[m]!.isEmpty ? '' : '${widget.vehiculos[m]!.length} mod.',
        ),
    ];
    final e = await elegirDeLista(
      context,
      titulo: 'Marca del vehículo',
      todas: 'Todas las marcas',
      opciones: opciones,
      elegida: _actual.marca,
    );
    if (e == null || !mounted) return;
    setState(() {
      _actual = _actual.copyWith(marca: e);
      _motores = const [];
    });
  }

  Future<void> _elegirModelo() async {
    if (_actual.marca.isEmpty) return;
    final modelos = widget.vehiculos[_actual.marca] ?? const <String>[];
    final opciones = [for (final m in modelos) OpcionDeFiltro(id: m, nombre: m)];
    final e = await elegirDeLista(
      context,
      titulo: 'Modelo (${_actual.marca})',
      todas: 'Todos los modelos',
      opciones: opciones,
      elegida: _actual.modelo,
    );
    if (e == null || !mounted) return;
    setState(() {
      _actual = _actual.copyWith(modelo: e);
      _motores = const [];
    });
    if (widget.mostrarMotor && e.isNotEmpty) {
      _pedirMotores(_actual.marca, e);
    }
  }

  Future<void> _elegirMotor() async {
    if (_motores.isEmpty) return;
    final opciones = [for (final m in _motores) OpcionDeFiltro(id: m, nombre: m)];
    final e = await elegirDeLista(
      context,
      titulo: 'Motor',
      todas: 'Todos los motores',
      opciones: opciones,
      elegida: _actual.motor,
    );
    if (e == null || !mounted) return;
    setState(() => _actual = _actual.copyWith(motor: e));
  }

  Future<void> _elegirAnio() async {
    final desde = widget.anioDesde <= widget.anioHasta ? widget.anioDesde : widget.anioHasta;
    final hasta = widget.anioHasta >= widget.anioDesde ? widget.anioHasta : widget.anioDesde;
    final opciones = [
      for (var y = hasta; y >= desde; y--) OpcionDeFiltro(id: '$y', nombre: '$y'),
    ];
    final e = await elegirDeLista(
      context,
      titulo: 'Año del vehículo',
      todas: 'Todos los años',
      opciones: opciones,
      elegida: _actual.anio,
    );
    if (e == null || !mounted) return;
    setState(() => _actual = _actual.copyWith(anio: e));
  }

  void _limpiar() {
    _refCtrl.clear();
    setState(() {
      _actual = FiltroVehiculo.vacio;
      _motores = const [];
    });
  }

  void _aplicar() {
    Navigator.of(context).pop(_actual.copyWith(referencia: _refCtrl.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.86;
    final modelos = _actual.marca.isEmpty ? const <String>[] : (widget.vehiculos[_actual.marca] ?? const <String>[]);
    final sinVehiculos = widget.vehiculos.isEmpty;
    final insetsBottom = MediaQuery.viewInsetsOf(context).bottom;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Padding(
        padding: EdgeInsets.only(bottom: insetsBottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                        Text(
                          widget.multiTipo ? 'Puedes combinar varios tipos de filtro' : 'Combina tipo, uso, vehículo o referencia',
                          style: TextStyle(fontSize: 12.5, color: pal.gris),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('fv_limpiar'),
                    onPressed: (_actual.tieneAlgo || _refCtrl.text.trim().isNotEmpty) ? _limpiar : null,
                    child: const Text('Limpiar'),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: pal.rayaSuave),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _etiquetaSeccion('Tipo de filtro'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final clave in FiltroVehiculo.tiposOrden) _chipTipo(clave),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _etiquetaSeccion('Uso'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final u in FiltroVehiculo.usosOrden) _chipUso(u),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _etiquetaSeccion('Vehículo'),
                    const SizedBox(height: 8),
                    if (sinVehiculos)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Aún no hay marcas o modelos cargados; igual puedes filtrar por año o referencia.',
                          style: TextStyle(fontSize: 12.5, color: pal.gris),
                        ),
                      ),
                    BotonDeFiltro(
                      key: const ValueKey('fv_marca'),
                      titulo: 'Marca',
                      valor: _actual.marca,
                      alTocar: sinVehiculos ? () {} : _elegirMarca,
                      alQuitar: () => setState(() {
                        _actual = _actual.copyWith(marca: '');
                        _motores = const [];
                      }),
                    ),
                    const SizedBox(height: 8),
                    Opacity(
                      opacity: _actual.marca.isEmpty || modelos.isEmpty ? 0.55 : 1,
                      child: IgnorePointer(
                        ignoring: _actual.marca.isEmpty || modelos.isEmpty,
                        child: BotonDeFiltro(
                          key: const ValueKey('fv_modelo'),
                          titulo: _actual.marca.isEmpty ? 'Modelo (elige una marca primero)' : 'Modelo',
                          valor: _actual.modelo,
                          alTocar: _elegirModelo,
                          alQuitar: () => setState(() {
                            _actual = _actual.copyWith(modelo: '');
                            _motores = const [];
                          }),
                        ),
                      ),
                    ),
                    if (widget.mostrarMotor && _cargandoMotores) ...[
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(minHeight: 2),
                    ] else if (widget.mostrarMotor && _motores.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      BotonDeFiltro(
                        key: const ValueKey('fv_motor'),
                        titulo: 'Motor',
                        valor: _actual.motor,
                        alTocar: _elegirMotor,
                        alQuitar: () => setState(() => _actual = _actual.copyWith(motor: '')),
                      ),
                    ],
                    const SizedBox(height: 8),
                    BotonDeFiltro(
                      key: const ValueKey('fv_anio'),
                      titulo: 'Año',
                      valor: _actual.anio,
                      alTocar: _elegirAnio,
                      alQuitar: () => setState(() => _actual = _actual.copyWith(anio: '')),
                    ),
                    if (widget.mostrarReferencia) ...[
                      const SizedBox(height: 18),
                      _etiquetaSeccion('Referencia equivalente'),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('fv_referencia'),
                        controller: _refCtrl,
                        textCapitalization: TextCapitalization.characters,
                        onChanged: (v) => setState(() => _actual = _actual.copyWith(referencia: v)),
                        decoration: InputDecoration(
                          labelText: 'Código de otra marca',
                          hintText: 'Ej. PH2870A, WIX 51515',
                          helperText: _refCtrl.text.trim().isNotEmpty && _actual.referenciaValida.isEmpty
                              ? 'Escribe al menos 3 letras o números para filtrar'
                              : 'Mínimo 3 caracteres alfanuméricos',
                          prefixIcon: const Icon(Icons.tag_rounded, size: 20),
                          suffixIcon: _refCtrl.text.isEmpty
                              ? null
                              : IconButton(
                                  key: const ValueKey('fv_referencia_limpiar'),
                                  tooltip: 'Borrar referencia',
                                  onPressed: () {
                                    _refCtrl.clear();
                                    setState(() => _actual = _actual.copyWith(referencia: ''));
                                  },
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                ),
                          filled: true,
                          fillColor: pal.superficie,
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: pal.borde)),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: pal.borde)),
                          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: azulPrimario, width: 1.5)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: pal.rayaSuave),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                child: FilledButton(
                  key: const ValueKey('fv_aplicar'),
                  onPressed: _aplicar,
                  style: FilledButton.styleFrom(
                    backgroundColor: azulFuerte,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Aplicar filtros', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _etiquetaSeccion(String texto) => Text(
        texto,
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris, letterSpacing: 0.2),
      );

  Widget _chipTipo(String clave) {
    final activo = _actual.tipos.contains(clave);
    final c = coloresTipoFiltro(clave);
    final conteo = widget.conteoTipos[clave];
    final nombre = nombreTipoFiltro(clave);
    final texto = conteo != null && conteo > 0 ? '$nombre ($conteo)' : nombre;
    return FilterChip(
      key: ValueKey('fv_tipo_$clave'),
      selected: activo,
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      avatar: Icon(iconoTipoFiltro(clave), size: 16, color: activo ? Colors.white : c.texto),
      label: Text(
        texto,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: activo ? FontWeight.w700 : FontWeight.w600,
          color: activo ? Colors.white : c.texto,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      backgroundColor: c.fondo,
      selectedColor: c.texto,
      side: BorderSide(color: activo ? c.texto : c.borde),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
      onSelected: (_) => setState(() => _actual = _actual.conTipoAlternado(clave, multi: widget.multiTipo)),
    );
  }

  Widget _chipUso(String u) {
    final activo = _actual.uso == u;
    return FilterChip(
      key: ValueKey('fv_uso_$u'),
      selected: activo,
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      label: Text(
        nombreUsoFiltro(u),
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: activo ? FontWeight.w700 : FontWeight.w600,
          color: activo ? Colors.white : pal.tinta,
        ),
      ),
      backgroundColor: pal.superficie,
      selectedColor: azulFuerte,
      side: BorderSide(color: activo ? azulFuerte : pal.borde),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
      onSelected: (_) => setState(() => _actual = _actual.copyWith(uso: activo ? '' : u)),
    );
  }
}
