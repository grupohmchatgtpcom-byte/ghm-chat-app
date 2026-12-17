import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../estado/checkin_equipos_estado.dart' show sinAcentos;
import '../estado/equipo_formulario_estado.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/checkin_equipos_comun.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin;
import '../ui/ficha_comun.dart';

// Registrar y editar un equipo (app 0.9.18, 4 nov 2026), como el formulario del chat web
// (`chat/checkin_equipo_form.blade.php`): primero el tipo, y luego lo que pide ese tipo. Las fotos, con la cámara de la app.
// Las cámaras, Wi-Pods y GPS (9 nov 2026) se instalan en un vehículo: en vez del responsable, el vehículo y dónde va.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFF1D4ED8));
Color get _acentoVelo => pal.claro(const Color(0xFFDBEAFE));

const _azulBoton = Color(0xFF1D4ED8);
const _verdeBoton = Color(0xFF15803D);

/// Abre el formulario. Devuelve el aviso de cómo quedó, o null si se salió sin guardar. Con [id], edita ese equipo.
Future<String?> abrirEquipoFormulario(BuildContext context, {required Api api, int id = 0}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(
    builder: (_) => EquipoFormularioPantalla(estado: EquipoFormularioEstado(api, id: id, local: app?.local, miId: app?.arranque?.usuarioId ?? 0)),
  ));
}

class EquipoFormularioPantalla extends StatefulWidget {
  const EquipoFormularioPantalla({super.key, required this.estado});

  final EquipoFormularioEstado estado;

  @override
  State<EquipoFormularioPantalla> createState() => _EquipoFormularioPantallaState();
}

class _EquipoFormularioPantallaState extends State<EquipoFormularioPantalla> {
  // El estado se guarda UNA vez: el `builder` de la ruta vuelve a correr cuando se reconstruye el Navigator (al
  // cambiar la apariencia, p. ej. el modo noche automático) y trae un estado nuevo, sin abrir (18 nov 2026).
  late final EquipoFormularioEstado _e = widget.estado;
  final _nuevaApp = TextEditingController();

  /// Cambia al empezar de cero: los campos vuelven a leer lo del servidor.
  int _vuelta = 0;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.abrir();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.cerrar();
    _nuevaApp.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  void _aviso(String t, {bool mal = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(14, 0, 14, _e.elegido ? 84 : 14),
        backgroundColor: mal ? const Color(0xFF991B1B) : null,
      ));
  }

  Future<void> _guardar() async {
    FocusScope.of(context).unfocus();
    final fallo = await _e.guardar();
    if (!mounted) return;
    if (fallo != null) {
      HapticFeedback.mediumImpact();
      _aviso(fallo, mal: true);
      return;
    }
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(_e.enviado);
  }

  Future<void> _deCero() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Empezar de cero?'),
        content: const Text('Se pierde lo que llevabas sin guardar.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Seguir con ello')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Empezar de cero')),
        ],
      ),
    );
    if (si != true) return;
    await _e.empezarDeCero();
    if (mounted) setState(() => _vuelta++);
  }

  Future<void> _tomar(FotoDelEquipo f, ImageSource fuente) async {
    final x = await pedirFoto(context, fuente, lado: 1280, calidad: 40);
    if (x == null || !mounted) return;
    await _e.ponerFoto(f, File(x.path));
  }

  Future<void> _elegirResponsable() async {
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: _suelo,
      builder: (_) => _HojaResponsable(api: _e.api, responsables: _e.responsables, actual: _e.responsable),
    );
    if (id != null) _e.cambiar(() => _e.responsable = id);
  }

  Future<void> _elegirVehiculo() async {
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: _suelo,
      builder: (_) => _HojaResponsable(api: _e.api, responsables: _e.vehiculos, actual: _e.vehiculo, deVehiculo: true),
    );
    if (id != null) _e.cambiar(() => _e.vehiculo = id);
  }

  @override
  Widget build(BuildContext context) {
    final titulo = _e.id > 0 ? 'Editar equipo' : 'Nuevo equipo';
    final codigo = _e.valores['codigo_activo'] ?? '';
    final subtitulo = !_e.elegido ? '' : (_e.id > 0 && codigo.isNotEmpty ? '${_e.nombreTipo} · $codigo' : _e.nombreTipo);
    return Scaffold(
      backgroundColor: _suelo,
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                Container(
                  color: _papel,
                  padding: const EdgeInsets.fromLTRB(4, 4, 14, 8),
                  child: Row(
                    children: [
                      IconButton(tooltip: 'Volver', onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_rounded, color: _tinta)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                            if (subtitulo.isNotEmpty) Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      BotonObservacionCheckin(api: _e.api),
                    ],
                  ),
                ),
                Expanded(
                  child: _e.cargando
                      ? const CargandoFicha()
                      : _e.error != null
                          ? CargandoFicha(error: _e.error, alReintentar: _e.abrir)
                          : (_e.elegido ? _formulario() : _tipos()),
                ),
                if (_e.elegido && !_e.cargando && _e.error == null)
                  Material(
                    color: _papel,
                    elevation: 8,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                      child: SizedBox(
                        height: 52,
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: const ValueKey('ef_guardar'),
                          onPressed: _e.enviando ? null : _guardar,
                          icon: const Icon(Icons.check_rounded, size: 20),
                          label: const Text('Guardar equipo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (_e.enviando) _ventanaEnvio(),
          ],
        ),
      ),
    );
  }

  /// Los tipos; si hay de vehículo, en dos grupos: «Asignados a un colaborador» e «Instalados en un vehículo».
  Widget _tipos() {
    final conVehiculo = _e.tipos.any((t) => t.deVehiculo);
    Widget grupo(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
          child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _suave)),
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
      children: [
        Text('¿Qué equipo vas a registrar?', style: TextStyle(fontSize: 22, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta)),
        Padding(padding: const EdgeInsets.only(top: 4, bottom: 14), child: Text('Cada uno pide lo suyo, y después ya no se cambia.', style: TextStyle(fontSize: 14, color: _gris))),
        if (conVehiculo) grupo('Asignados a un colaborador'),
        for (final t in _e.tipos.where((t) => !t.deVehiculo)) _tipo(t),
        if (conVehiculo) ...[
          grupo('Instalados en un vehículo'),
          for (final t in _e.tipos.where((t) => t.deVehiculo)) _tipo(t),
        ],
      ],
    );
  }

  Widget _tipo(({String clave, String nombre, bool deVehiculo}) t) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: _papel,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  key: ValueKey('ef_tipo_${t.clave}'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _e.elegirTipo(t.clave),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
                    child: Row(
                      children: [
                        FotoEquipo(foto: '', tipo: t.clave),
                        const SizedBox(width: 12),
                        Expanded(child: Text(t.nombre, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta))),
                        Icon(Icons.chevron_right_rounded, color: _gris),
                      ],
                    ),
                  ),
                ),
              ),
            );

  Widget _bloque(String titulo, List<Widget> hijos) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (titulo.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta))),
            ...hijos,
          ],
        ),
      );

  Widget _campo(String clave, String rotulo, {String pista = '', int max = 150, bool falta = false, String textoFalta = '', TextInputType? teclado, int lineas = 1}) => _Campo(
        key: ValueKey('ef_${clave}_$_vuelta'),
        rotulo: rotulo,
        pista: pista,
        valor: _e.valores[clave] ?? '',
        max: max,
        error: falta ? textoFalta : null,
        teclado: teclado,
        lineas: lineas,
        alCambiar: (t) => _e.escribir(clave, t),
      );

  Widget _par(Widget a, Widget b) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)],
      );

  Widget _selector(String rotulo, String valor, List<({String clave, String texto})> opciones, ValueChanged<String> alElegir, {bool conVacio = false, Key? key}) {
    final lista = [if (conVacio) (clave: '', texto: 'Sin estado'), ...opciones];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(rotulo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _suave))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _linea)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: key,
                isExpanded: true,
                value: lista.any((o) => o.clave == valor) ? valor : lista.first.clave,
                dropdownColor: _papel,
                items: [for (final o in lista) DropdownMenuItem(value: o.clave, child: Text(o.texto, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: _tinta)))],
                onChanged: (v) => alElegir(v ?? ''),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fotoTile(FotoDelEquipo f, double ancho) => SizedBox(
        width: ancho,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Material(
                color: _acentoVelo,
                child: InkWell(
                  key: ValueKey('ef_foto_${f.campo}'),
                  onTap: () => _tomar(f, ImageSource.camera),
                  child: SizedBox(
                    width: ancho,
                    height: ancho * 0.72,
                    child: f.nueva != null
                        ? Image.file(f.nueva!, fit: BoxFit.cover, cacheWidth: 400)
                        : (f.hayFoto ? FotoDeRed(urlDelSitio(f.url)) : Icon(Icons.photo_camera_outlined, size: 30, color: _acento)),
                  ),
                ),
              ),
            ),
            Padding(padding: const EdgeInsets.only(top: 5), child: Text(f.rotulo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _tinta))),
            if (f.pista.isNotEmpty) Text(f.pista, style: TextStyle(fontSize: 12, color: _gris)),
            Wrap(
              children: [
                TextButton(style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), minimumSize: const Size(44, 36)), onPressed: () => _tomar(f, ImageSource.gallery), child: const Text('Galería')),
                if (f.hayFoto)
                  TextButton(
                    key: ValueKey('ef_quitar_${f.campo}'),
                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), minimumSize: const Size(44, 36)),
                    onPressed: () => _e.quitarFoto(f),
                    child: const Text('Quitar'),
                  ),
              ],
            ),
          ],
        ),
      );

  Widget _fotos(List<FotoDelEquipo> fotos) => LayoutBuilder(
        builder: (_, caja) {
          final ancho = (caja.maxWidth - 10) / 2;
          return Wrap(spacing: 10, runSpacing: 6, children: [for (final f in fotos) _fotoTile(f, ancho)]);
        },
      );

  Widget _pieza(PiezaDelEquipo p) => Container(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              key: ValueKey('ef_tiene_${p.clave}'),
              contentPadding: EdgeInsets.zero,
              title: Text(p.titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _tinta)),
              value: p.tiene,
              onChanged: (v) => _e.cambiar(() => p.tiene = v),
            ),
            if (p.tiene) ...[
              _Campo(key: ValueKey('ef_det_${p.clave}_$_vuelta'), rotulo: p.rotuloDetalle, pista: p.ejemplo, valor: p.detalle, max: 255, alCambiar: (t) => _e.cambiar(() => p.detalle = t)),
              _selector('Estado', p.estado, _e.estadosAccesorio, (v) => _e.cambiar(() => p.estado = v), conVacio: true),
              if (p.foto case final f?) _fotos([f]),
            ],
          ],
        ),
      );

  void _agregarApp() {
    _e.agregarApp(_nuevaApp.text);
    _nuevaApp.clear();
  }

  Widget _formulario() {
    final ej = _e.ejemplos;
    final r = _e.elResponsable;
    final veh = _e.elVehiculo;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        if (_e.recuperado)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            decoration: BoxDecoration(color: _acentoVelo, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Expanded(child: Text('Recuperamos lo que llevabas sin guardar.', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _acento))),
                TextButton(key: const ValueKey('ef_de_cero'), onPressed: _deCero, child: const Text('Empezar de cero')),
              ],
            ),
          ),
        if (_e.deVehiculo)
          _bloque('Vehículo', [
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('ef_vehiculo'),
                borderRadius: BorderRadius.circular(12),
                onTap: _elegirVehiculo,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _linea)),
                  child: Row(
                    children: [
                      CaraColaborador(api: _e.api, foto: '', nombre: '', lado: 40, vehiculo: true),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(veh == null ? 'Sin vehículo' : aTexto(veh['nombre']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta)),
                            Text(
                              veh == null
                                  ? 'Sin vehículo no se puede auditar. Toca para elegirlo.'
                                  : (aTexto(veh['responsable']).isEmpty ? 'Sin responsable' : 'Responsable: ${aTexto(veh['responsable'])}'),
                              style: TextStyle(fontSize: 13, color: _gris),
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
            const SizedBox(height: 10),
            _campo('ubicacion', 'Ubicación en el vehículo', pista: 'ej. Parabrisas, lado del copiloto', max: 120),
            _selector('Estado', _e.valores['estado'] ?? 'activo', _e.estados, (v) => _e.escribir('estado', v), key: const ValueKey('ef_estado')),
          ])
        else
        _bloque('Responsable', [
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey('ef_responsable'),
              borderRadius: BorderRadius.circular(12),
              onTap: _elegirResponsable,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _linea)),
                child: Row(
                  children: [
                    CaraColaborador(api: _e.api, foto: aTexto(r?['foto']), nombre: r == null ? '?' : aTexto(r['nombre']), lado: 40),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r == null ? 'Sin responsable' : aTexto(r['nombre']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta)),
                          Text(r == null ? 'Sin responsable no se puede auditar. Toca para elegirlo.' : aTexto(r['cargo']), style: TextStyle(fontSize: 13, color: _gris)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: _gris),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _selector('Estado', _e.valores['estado'] ?? 'activo', _e.estados, (v) => _e.escribir('estado', v), key: const ValueKey('ef_estado')),
        ]),
        _bloque('Datos del equipo', [
          _par(
            _campo('marca', 'Marca', pista: 'ej. ${ej[0]}', max: 100, falta: _e.faltaMarca, textoFalta: 'Escribe la marca.'),
            _campo('modelo', 'Modelo', pista: 'ej. ${ej[1]}', falta: _e.faltaModelo, textoFalta: 'Escribe el modelo.'),
          ),
          _campo('codigo_activo', 'Código de activo', max: 100),
          _campo('numero_serie', _e.rotuloSerial, pista: 'ej. ${ej[2]}'),
          if (_e.llevaLinea) _campo('numero_linea', 'Línea', pista: 'ej. 0414-1234567', max: 50, teclado: TextInputType.phone),
          if (_e.esPc) ...[
            _campo('procesador', 'Procesador', pista: 'ej. Intel Core i5-10400', max: 120),
            _par(_campo('ram', 'Memoria RAM', pista: 'ej. 16 GB', max: 50), _campo('sistema_operativo', 'Sistema operativo', pista: 'ej. Windows 11', max: 100)),
          ],
          if (_e.pideAlmacenamiento && !_e.deVehiculo)
            _par(
              _campo('almacenamiento', _e.rotuloAlmacenamiento, pista: _e.esPc ? 'ej. 512 GB SSD' : 'ej. 128 GB', max: 50),
              _campo('color', 'Color', pista: 'ej. Negro', max: 50),
            )
          else if (_e.pideAlmacenamiento)
            _campo('almacenamiento', _e.rotuloAlmacenamiento, pista: 'ej. 64 GB', max: 50)
          else if (!_e.deVehiculo)
            _campo('color', 'Color', pista: 'ej. Negro', max: 50),
        ]),
        _bloque('Fotos', [_fotos(_e.fotos)]),
        if (_e.perifericos.isNotEmpty) _bloque('Periféricos', [for (final p in _e.perifericos) _pieza(p)]),
        if (_e.accesorios.isNotEmpty) _bloque('Lo que se entrega', [for (final a in _e.accesorios) _pieza(a)]),
        if (!_e.deVehiculo)
        _bloque('${_e.palabraApps} autorizad${_e.palabraFemenina ? 'a' : 'o'}s', [
          if (_e.apps.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final a in _e.apps) InputChip(label: Text(a), onDeleted: () => _e.quitarApp(a), deleteButtonTooltipMessage: 'Quitar $a'),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('ef_app_nueva'),
                  controller: _nuevaApp,
                  maxLength: 120,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _agregarApp(),
                  decoration: _decoracion('Agregar otra'),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(height: 48, child: OutlinedButton(key: const ValueKey('ef_app_agregar'), onPressed: _agregarApp, child: const Text('Agregar'))),
            ],
          ),
        ]),
        _bloque('', [
          _campo('observaciones', 'Observaciones',
              pista: _e.deVehiculo ? 'Detalles de la instalación, fallas previas o historial' : 'Rayones previos, condiciones de entrega o historial', max: 5000, lineas: 3),
        ]),
      ],
    );
  }

  Widget _ventanaEnvio() {
    final pct = (_e.avance * 100).round();
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0x800F172A),
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(20),
            constraints: const BoxConstraints(maxWidth: 380),
            decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x4D0F172A), blurRadius: 40, offset: Offset(0, 18))]),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Guardando el equipo', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _tinta)),
                Padding(padding: const EdgeInsets.only(top: 2, bottom: 14), child: Text('No cierres esta pantalla.', style: TextStyle(fontSize: 14, color: _suave))),
                ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: _e.avance, minHeight: 8, color: _verdeBoton, backgroundColor: _linea)),
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerRight, child: Text('$pct %', style: TextStyle(fontSize: 13, color: _gris, fontFeatures: const [FontFeature.tabularFigures()]))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

InputDecoration _decoracion(String pista, {String? error}) => InputDecoration(
      hintText: pista,
      errorText: error,
      counterText: '',
      isDense: true,
      filled: true,
      fillColor: _papel,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _linea)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _linea)),
    );

/// Un campo con su rótulo encima. Lo que se teclea sube y vuelve igual, sin mover el cursor.
class _Campo extends StatefulWidget {
  const _Campo({super.key, required this.rotulo, required this.pista, required this.valor, required this.max, required this.alCambiar, this.error, this.teclado, this.lineas = 1});

  final String rotulo;
  final String pista;
  final String valor;
  final int max;
  final ValueChanged<String> alCambiar;
  final String? error;
  final TextInputType? teclado;
  final int lineas;

  @override
  State<_Campo> createState() => _CampoState();
}

class _CampoState extends State<_Campo> {
  late final _c = TextEditingController(text: widget.valor);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(widget.rotulo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _suave))),
            TextField(
              controller: _c,
              maxLength: widget.max,
              minLines: widget.lineas,
              maxLines: widget.lineas == 1 ? 1 : 6,
              keyboardType: widget.teclado,
              textCapitalization: TextCapitalization.sentences,
              onChanged: widget.alCambiar,
              decoration: _decoracion(widget.pista, error: widget.error),
            ),
          ],
        ),
      );
}

/// Elegir el responsable, con buscador. Devuelve el id; 0 = sin responsable. Con [deVehiculo], el vehículo de la flota
/// ({id, nombre, placa, detalle, responsable}), con su dibujo en vez de la cara; 0 = sin vehículo.
class _HojaResponsable extends StatefulWidget {
  const _HojaResponsable({required this.api, required this.responsables, required this.actual, this.deVehiculo = false});

  final Api api;
  final List<Map<String, dynamic>> responsables;
  final int actual;
  final bool deVehiculo;

  @override
  State<_HojaResponsable> createState() => _HojaResponsableState();
}

class _HojaResponsableState extends State<_HojaResponsable> {
  String _q = '';

  Widget _fila(int id, String nombre, String cargo, String foto) {
    final elegido = id == widget.actual;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: _papel,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey(widget.deVehiculo ? 'ef_vehiculo_$id' : 'ef_persona_$id'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.of(context).pop(id),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: elegido ? _azulBoton : _linea, width: elegido ? 2 : 1)),
            child: Row(
              children: [
                CaraColaborador(api: widget.api, foto: foto, nombre: id == 0 ? '?' : nombre, lado: 40, vehiculo: widget.deVehiculo),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nombre, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta)),
                      if (cargo.isNotEmpty) Text(cargo, style: TextStyle(fontSize: 13, color: _gris)),
                    ],
                  ),
                ),
                if (elegido) Icon(Icons.check_circle_rounded, color: _azulBoton),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = sinAcentos(_q).trim();
    final veh = widget.deVehiculo;
    String detalle(Map<String, dynamic> p) => veh
        ? [aTexto(p['detalle']), if (aTexto(p['responsable']).isNotEmpty) 'Responsable: ${aTexto(p['responsable'])}'].where((x) => x.isNotEmpty).join(' · ')
        : aTexto(p['cargo']);
    final lista = [
      for (final p in widget.responsables)
        if (q.isEmpty || sinAcentos('${aTexto(p['nombre'])} ${aTexto(p['placa'])} ${detalle(p)}').contains(q)) p,
    ];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (_, scroll) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: TextField(
              key: ValueKey(veh ? 'ef_buscar_vehiculo' : 'ef_buscar_persona'),
              autocorrect: false,
              onChanged: (t) => setState(() => _q = t),
              decoration: InputDecoration(
                hintText: veh ? 'Placa, marca o responsable' : 'Nombre o cargo',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: _papel,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _linea)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _linea)),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
              children: [
                if (q.isEmpty) _fila(0, veh ? 'Sin vehículo' : 'Sin responsable', '', ''),
                for (final p in lista) _fila(aInt(p['id']), aTexto(p['nombre']), detalle(p), veh ? '' : aTexto(p['foto'])),
                if (lista.isEmpty && q.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(veh ? 'Ningún vehículo coincide. Prueba con otra placa.' : 'Nadie coincide. Prueba con otro nombre.',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: _gris)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
