import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/ficha_comun.dart';
import '../ui/flujo_caja_ui.dart';

// ── Utilidades compartidas de formato y diseño Apple HIG ──

Color ubicPurpuraInk(FcPaleta p) => p.oscuro ? const Color(0xFFC084FC) : const Color(0xFF7E22CE);
Color ubicPurpuraSoft(FcPaleta p) => p.oscuro ? const Color(0x33A855F7) : const Color(0xFFF3E8FF);

/// Normalización sin tildes para búsqueda instantánea en cliente.
String ubicNormalizar(String s) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñçÁÀÄÂÉÈËÊÍÌÏÎÓÒÖÔÚÙÜÛÑÇ';
  const a = 'aaaaeeeeiiiioooouuuuncaaaaeeeeiiiioooouuuunc';
  final buf = StringBuffer();
  final lower = s.trim().toLowerCase();
  for (var i = 0; i < lower.length; i++) {
    final ch = lower[i];
    final idx = de.indexOf(ch);
    buf.write(idx >= 0 ? a[idx] : ch);
  }
  return buf.toString();
}

/// Logo de ubicación con marco limpio estilo Apple (BoxFit.contain) o monograma semántico.
class UbicLogoCaja extends StatelessWidget {
  const UbicLogoCaja({
    super.key,
    required this.api,
    required this.logoUrl,
    required this.iniciales,
    required this.size,
    this.radio = 14,
    this.conPersonal = false,
  });

  final Api api;
  final String logoUrl;
  final String iniciales;
  final double size;
  final double radio;
  final bool conPersonal;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final tieneLogo = logoUrl.isNotEmpty;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tieneLogo ? (p.oscuro ? const Color(0xFF2C2C2E) : Colors.white) : (conPersonal ? p.tintSoft : p.fill),
        borderRadius: BorderRadius.circular(radio),
        border: Border.all(color: p.sep.withValues(alpha: p.oscuro ? 0.5 : 0.3), width: 0.75),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: tieneLogo
          ? Padding(
              padding: EdgeInsets.all(size >= 48 ? 4 : 2),
              child: Image(
                image: fcProveedorImagen(api, logoUrl),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => _monograma(p),
              ),
            )
          : _monograma(p),
    );
  }

  Widget _monograma(FcPaleta p) => Text(
        iniciales.isEmpty ? '?' : iniciales,
        maxLines: 1,
        style: TextStyle(
          fontSize: (size * 0.34).clamp(9.0, 20.0),
          fontWeight: FontWeight.w800,
          color: conPersonal ? p.tint : p.label2,
          letterSpacing: -0.3,
        ),
      );
}

/// Avatar circular de colaborador con foto biométrica autenticada o monograma.
class UbicAvatarUsuario extends StatelessWidget {
  const UbicAvatarUsuario({
    super.key,
    required this.api,
    required this.fotoUrl,
    required this.iniciales,
    required this.size,
    this.esAdmin = false,
    this.borde,
  });

  final Api api;
  final String fotoUrl;
  final String iniciales;
  final double size;
  final bool esAdmin;
  final Color? borde;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final tieneFoto = fotoUrl.isNotEmpty;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: esAdmin ? ubicPurpuraSoft(p) : p.tintSoft,
        border: borde != null ? Border.all(color: borde!, width: 2) : null,
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: tieneFoto
          ? Image(
              image: fcProveedorImagen(api, fotoUrl),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _mono(p),
            )
          : _mono(p),
    );
  }

  Widget _mono(FcPaleta p) => Text(
        iniciales.isEmpty ? '?' : iniciales,
        maxLines: 1,
        style: TextStyle(
          fontSize: (size * 0.35).clamp(9.0, 16.0),
          fontWeight: FontWeight.w800,
          color: esAdmin ? ubicPurpuraInk(p) : p.tint,
        ),
      );
}

class UbicSello extends StatelessWidget {
  const UbicSello(this.texto, {super.key, required this.fondo, required this.color});

  final String texto;
  final Color fondo;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Text(
        texto,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color, fontFeatures: fcTabular),
      ),
    );
  }
}

Future<T?> _mostrarHojaUbic<T>(BuildContext context, {required WidgetBuilder builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final p = FcPaleta.of(ctx);
      return FractionallySizedBox(
        heightFactor: 0.92,
        child: Container(
          decoration: BoxDecoration(
            color: p.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          clipBehavior: Clip.antiAlias,
          child: builder(ctx),
        ),
      );
    },
  );
}

class _CabeceraHojaUbic extends StatelessWidget {
  const _CabeceraHojaUbic({required this.titulo, required this.alCerrar});

  final String titulo;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return Container(
      color: p.card,
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(color: p.fill2, borderRadius: BorderRadius.circular(999)),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.label),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: 'Cerrar',
                child: FcToque(
                  alTocar: alCerrar,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
                        child: Icon(Icons.close_rounded, size: 18, color: p.label2),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

void _avisar(BuildContext context, String msg, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? const Color(0xFFC02119) : null,
    ));
}

// ═══════════════════════════════════════════════════════════════════════════
// HOJA 1: DETALLE DE UBICACIÓN (LOGO, PERSONAL ASIGNADO, GLOBALES, SACAR)
// ═══════════════════════════════════════════════════════════════════════════

Future<void> mostrarHojaDetalleUbicacion(
  BuildContext context, {
  required Api api,
  required ValueNotifier<Map<String, dynamic>> datosNotifier,
  required int locationId,
  required bool puedeGestionar,
  Future<File?> Function()? selectorLogo,
}) {
  return _mostrarHojaUbic<void>(
    context,
    builder: (ctx) => _HojaDetalleUbicacion(
      api: api,
      datosNotifier: datosNotifier,
      locationId: locationId,
      puedeGestionar: puedeGestionar,
      selectorLogo: selectorLogo,
    ),
  );
}

class _HojaDetalleUbicacion extends StatefulWidget {
  const _HojaDetalleUbicacion({
    required this.api,
    required this.datosNotifier,
    required this.locationId,
    required this.puedeGestionar,
    this.selectorLogo,
  });

  final Api api;
  final ValueNotifier<Map<String, dynamic>> datosNotifier;
  final int locationId;
  final bool puedeGestionar;
  final Future<File?> Function()? selectorLogo;

  @override
  State<_HojaDetalleUbicacion> createState() => _HojaDetalleUbicacionState();
}

class _HojaDetalleUbicacionState extends State<_HojaDetalleUbicacion> {
  bool _mostrarGlobales = false;
  int _confirmarSacarUid = 0;
  bool _guardando = false;
  bool _subiendoLogo = false;

  Map<String, dynamic>? _buscarUbicacion(Map<String, dynamic> d) {
    final lista = d['ubicaciones'] is List ? d['ubicaciones'] as List : const [];
    for (final raw in lista) {
      final m = aMapa(raw);
      if (aInt(m['id']) == widget.locationId) return m;
    }
    return null;
  }

  Future<void> _cambiarLogo() async {
    if (_subiendoLogo || !widget.puedeGestionar) return;
    File? archivo;
    if (widget.selectorLogo != null) {
      archivo = await widget.selectorLogo!();
    } else {
      final img = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 88,
      );
      if (img != null) archivo = File(img.path);
    }
    if (archivo == null || !mounted) return;
    final bytes = await archivo.length();
    if (bytes > 2 * 1024 * 1024) {
      if (mounted) _avisar(context, 'El logo no debe superar 2 MB.', error: true);
      return;
    }
    setState(() => _subiendoLogo = true);
    try {
      final res = exigirExito(await widget.api.formulario(
        '/mi-panel/ubicaciones-usuarios/ubicacion/${widget.locationId}/logo',
        campos: const {},
        archivo: archivo,
        campoArchivo: 'logo',
      ));
      widget.datosNotifier.value = res;
      if (mounted) _avisar(context, txt(res, 'msg').isEmpty ? 'Logo actualizado.' : txt(res, 'msg'));
    } on ApiError catch (e) {
      if (mounted) _avisar(context, e.sinRed ? e.avisoCorto : e.mensaje, error: true);
    } finally {
      if (mounted) setState(() => _subiendoLogo = false);
    }
  }

  Future<void> _sacarUsuario(int uid) async {
    if (_guardando || uid <= 0) return;
    setState(() => _guardando = true);
    try {
      final res = exigirExito(await widget.api.postJson('/mi-panel/ubicaciones-usuarios/sacar', {
        'location_id': widget.locationId,
        'user_id': uid,
      }));
      widget.datosNotifier.value = res;
      if (mounted) {
        setState(() => _confirmarSacarUid = 0);
        _avisar(context, txt(res, 'msg').isEmpty ? 'Ubicación retirada.' : txt(res, 'msg'));
      }
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => _confirmarSacarUid = 0);
        _avisar(context, e.sinRed ? e.avisoCorto : e.mensaje, error: true);
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return ValueListenableBuilder<Map<String, dynamic>>(
      valueListenable: widget.datosNotifier,
      builder: (ctx, datos, _) {
        final u = _buscarUbicacion(datos);
        if (u == null) {
          return Column(
            children: [
              _CabeceraHojaUbic(titulo: 'Ubicación', alCerrar: () => Navigator.of(ctx).pop()),
              const Expanded(child: Center(child: Text('Ubicación no encontrada.'))),
            ],
          );
        }
        final nombre = txt(u, 'nombre');
        final ciudad = txt(u, 'ciudad');
        final codigo = txt(u, 'codigo');
        final lider = txt(u, 'lider_nombre');
        final asig = (u['asignados'] is List ? u['asignados'] as List : const []).map((e) => aMapa(e)).toList();
        final globales = (datos['globales'] is List ? datos['globales'] as List : const []).map((e) => aMapa(e)).toList();
        final metaPartes = [
          if (ciudad.isNotEmpty) ciudad,
          if (codigo.isNotEmpty && ubicNormalizar(codigo) != ubicNormalizar(nombre)) codigo,
        ];

        return Column(
          children: [
            _CabeceraHojaUbic(titulo: nombre, alCerrar: () => Navigator.of(ctx).pop()),
            Divider(height: 1, thickness: 0.75, color: p.sep.withValues(alpha: 0.4)),
            if (_guardando || _subiendoLogo) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                children: [
                  // Hero de la ubicación + botón cambiar logo
                  FcGrupo(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            FcToque(
                              alTocar: widget.puedeGestionar ? _cambiarLogo : null,
                              habilitado: widget.puedeGestionar && !_subiendoLogo,
                              child: UbicLogoCaja(
                                api: widget.api,
                                logoUrl: txt(u, 'logo_url'),
                                iniciales: txt(u, 'iniciales'),
                                size: 64,
                                radio: 16,
                                conPersonal: asig.isNotEmpty,
                              ),
                            ),
                            if (widget.puedeGestionar)
                              Positioned(
                                right: -4,
                                bottom: -4,
                                child: Semantics(
                                  button: true,
                                  label: 'Cambiar logo de $nombre',
                                  child: FcToque(
                                    alTocar: _cambiarLogo,
                                    child: Container(
                                      width: 26,
                                      height: 26,
                                      decoration: BoxDecoration(
                                        color: p.tint,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: p.card, width: 2),
                                      ),
                                      child: const Icon(Icons.photo_camera_outlined, size: 13, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(nombre, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.label, height: 1.2)),
                              const SizedBox(height: 3),
                              Text(
                                metaPartes.isEmpty ? 'Ubicación activa' : metaPartes.join(' · '),
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.label2),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  UbicSello(
                                    '${asig.length} ${asig.length == 1 ? 'usuario asignado' : 'usuarios asignados'}',
                                    fondo: asig.isNotEmpty ? p.tintSoft : p.fill,
                                    color: asig.isNotEmpty ? p.tint : p.label2,
                                  ),
                                  if (lider.isNotEmpty)
                                    UbicSello('Líder: $lider', fondo: p.fill, color: p.label2),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Usuarios con esta ubicación en su cuenta
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Con esta ubicación en su usuario',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label),
                          ),
                        ),
                        UbicSello('${asig.length}', fondo: p.fill, color: p.label2),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  FcGrupo(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    child: asig.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 22),
                            child: Column(
                              children: [
                                Icon(Icons.group_outlined, size: 30, color: p.label3),
                                const SizedBox(height: 8),
                                Text('Sin usuarios asignados', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
                                const SizedBox(height: 4),
                                Text(
                                  'Agrega a los colaboradores que deben tener $nombre en su usuario.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 13, color: p.label2),
                                ),
                              ],
                            ),
                          )
                        : Column(
                            children: [
                              for (var i = 0; i < asig.length; i++) ...[
                                if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
                                _FilaUsuarioEnUbicacion(
                                  api: widget.api,
                                  persona: asig[i],
                                  esGlobal: false,
                                  puedeGestionar: widget.puedeGestionar,
                                  confirmando: _confirmarSacarUid == aInt(asig[i]['user_id']),
                                  guardando: _guardando,
                                  p: p,
                                  alPedirSacar: (uid) => setState(() => _confirmarSacarUid = uid),
                                  alCancelarSacar: () => setState(() => _confirmarSacarUid = 0),
                                  alConfirmarSacar: _sacarUsuario,
                                ),
                              ],
                            ],
                          ),
                  ),

                  // Sección colapsable: Con acceso a todas las ubicaciones
                  if (globales.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    FcToque(
                      alTocar: () {
                        HapticFeedback.selectionClick();
                        setState(() => _mostrarGlobales = !_mostrarGlobales);
                      },
                      child: FcGrupo(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        radio: 16,
                        child: Row(
                          children: [
                            Icon(Icons.public_rounded, size: 18, color: ubicPurpuraInk(p)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Con acceso a todas las ubicaciones (${globales.length})',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.label, fontFeatures: fcTabular),
                              ),
                            ),
                            Icon(
                              _mostrarGlobales ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                              color: p.label2,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_mostrarGlobales) ...[
                      const SizedBox(height: 8),
                      FcGrupo(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        child: Column(
                          children: [
                            for (var i = 0; i < globales.length; i++) ...[
                              if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
                              _FilaUsuarioEnUbicacion(
                                api: widget.api,
                                persona: globales[i],
                                esGlobal: true,
                                puedeGestionar: widget.puedeGestionar,
                                confirmando: _confirmarSacarUid == aInt(globales[i]['user_id']),
                                guardando: _guardando,
                                p: p,
                                alPedirSacar: (uid) => setState(() => _confirmarSacarUid = uid),
                                alCancelarSacar: () => setState(() => _confirmarSacarUid = 0),
                                alConfirmarSacar: _sacarUsuario,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),

            // Pie fijo
            Container(
              padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(ctx).bottom + 12),
              decoration: BoxDecoration(
                color: p.card,
                border: Border(top: BorderSide(color: p.sep.withValues(alpha: 0.4))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: widget.puedeGestionar
                        ? _BotonPieUbic(
                            icono: Icons.add_rounded,
                            etiqueta: 'Agregar colaborador',
                            primario: true,
                            onTap: () => mostrarHojaAgregarAUbicacion(
                              ctx,
                              api: widget.api,
                              datosNotifier: widget.datosNotifier,
                              locationIdInicial: widget.locationId,
                            ),
                            p: p,
                          )
                        : _BotonPieUbic(
                            icono: Icons.close_rounded,
                            etiqueta: 'Cerrar',
                            primario: false,
                            onTap: () => Navigator.of(ctx).pop(),
                            p: p,
                          ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FilaUsuarioEnUbicacion extends StatelessWidget {
  const _FilaUsuarioEnUbicacion({
    required this.api,
    required this.persona,
    required this.esGlobal,
    required this.puedeGestionar,
    required this.confirmando,
    required this.guardando,
    required this.p,
    required this.alPedirSacar,
    required this.alCancelarSacar,
    required this.alConfirmarSacar,
  });

  final Api api;
  final Map<String, dynamic> persona;
  final bool esGlobal;
  final bool puedeGestionar;
  final bool confirmando;
  final bool guardando;
  final FcPaleta p;
  final ValueChanged<int> alPedirSacar;
  final VoidCallback alCancelarSacar;
  final ValueChanged<int> alConfirmarSacar;

  @override
  Widget build(BuildContext context) {
    final uid = aInt(persona['user_id']);
    final esAdmin = aBool(persona['es_admin']);
    final viaRol = aBool(persona['via_rol']) || (esGlobal && aBool(persona['todas_via_rol']));
    final wa = txt(persona, 'whatsapp_url');
    final tel = txt(persona, 'telefono');
    final meta = [
      if (txt(persona, 'username').isNotEmpty) '@${txt(persona, 'username')}',
      txt(persona, 'cargo').isNotEmpty ? txt(persona, 'cargo') : txt(persona, 'rol'),
    ].where((s) => s.isNotEmpty).join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          UbicAvatarUsuario(
            api: api,
            fotoUrl: txt(persona, 'foto_url'),
            iniciales: txt(persona, 'iniciales'),
            size: 40,
            esAdmin: esAdmin,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  txt(persona, 'nombre_completo'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label),
                ),
                if (meta.isNotEmpty)
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.label2),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (!confirmando && wa.isNotEmpty)
            Semantics(
              button: true,
              label: 'WhatsApp',
              child: FcToque(
                alTocar: () => abrirEnlace(context, wa),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Center(
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
                      child: Icon(Icons.chat_bubble_outline_rounded, size: 16, color: p.label),
                    ),
                  ),
                ),
              ),
            )
          else if (!confirmando && tel.isNotEmpty)
            Semantics(
              button: true,
              label: 'Llamar',
              child: FcToque(
                alTocar: () => abrirEnlace(context, 'tel:$tel'),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Center(
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
                      child: Icon(Icons.phone_outlined, size: 16, color: p.label),
                    ),
                  ),
                ),
              ),
            ),
          if (puedeGestionar) ...[
            const SizedBox(width: 4),
            if (esAdmin)
              UbicSello('Admin', fondo: ubicPurpuraSoft(p), color: ubicPurpuraInk(p))
            else if (viaRol)
              UbicSello('Por rol', fondo: p.fill, color: p.label2)
            else if (confirmando)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FcToque(
                    alTocar: guardando ? null : alCancelarSacar,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(999)),
                      child: Text('No', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  FcToque(
                    alTocar: guardando ? null : () => alConfirmarSacar(uid),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.red, borderRadius: BorderRadius.circular(999)),
                      child: Text(
                        guardando ? '...' : 'Confirmar',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              )
            else
              FcToque(
                alTocar: () {
                  HapticFeedback.selectionClick();
                  alPedirSacar(uid);
                },
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: p.redSoft, borderRadius: BorderRadius.circular(999)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.delete_outline_rounded, size: 15, color: p.redInk),
                      const SizedBox(width: 4),
                      Text('Sacar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.redInk)),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// HOJA 2: AGREGAR COLABORADORES A UNA UBICACIÓN
// ═══════════════════════════════════════════════════════════════════════════

Future<void> mostrarHojaAgregarAUbicacion(
  BuildContext context, {
  required Api api,
  required ValueNotifier<Map<String, dynamic>> datosNotifier,
  int? locationIdInicial,
}) {
  return _mostrarHojaUbic<void>(
    context,
    builder: (ctx) => _HojaAgregarAUbicacion(
      api: api,
      datosNotifier: datosNotifier,
      locationIdInicial: locationIdInicial,
    ),
  );
}

class _HojaAgregarAUbicacion extends StatefulWidget {
  const _HojaAgregarAUbicacion({
    required this.api,
    required this.datosNotifier,
    this.locationIdInicial,
  });

  final Api api;
  final ValueNotifier<Map<String, dynamic>> datosNotifier;
  final int? locationIdInicial;

  @override
  State<_HojaAgregarAUbicacion> createState() => _HojaAgregarAUbicacionState();
}

class _HojaAgregarAUbicacionState extends State<_HojaAgregarAUbicacion> {
  final _buscCtrl = TextEditingController();
  late int _locId;
  String _filtro = 'todos'; // 'todos' | 'sin' | 'otras'
  final Set<int> _seleccionados = {};
  bool _guardando = false;
  String _confirmarSacarKey = '';
  String _sacandoKey = '';

  bool get _sedeFija => widget.locationIdInicial != null && widget.locationIdInicial! > 0;

  @override
  void initState() {
    super.initState();
    final ubics = _ubicaciones();
    _locId = _sedeFija ? widget.locationIdInicial! : (ubics.isNotEmpty ? aInt(ubics.first['id']) : 0);
  }

  @override
  void dispose() {
    _buscCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _ubicaciones() =>
      (widget.datosNotifier.value['ubicaciones'] is List ? widget.datosNotifier.value['ubicaciones'] as List : const [])
          .map((e) => aMapa(e))
          .toList();

  List<Map<String, dynamic>> _usuarios() =>
      (widget.datosNotifier.value['usuarios'] is List ? widget.datosNotifier.value['usuarios'] as List : const [])
          .map((e) => aMapa(e))
          .toList();

  Future<void> _confirmar() async {
    if (_guardando || _seleccionados.isEmpty || _locId <= 0) return;
    setState(() => _guardando = true);
    try {
      final res = exigirExito(await widget.api.postJson('/mi-panel/ubicaciones-usuarios/agregar', {
        'location_id': _locId,
        'user_ids': _seleccionados.toList(),
      }));
      widget.datosNotifier.value = res;
      if (mounted) {
        _avisar(context, txt(res, 'msg').isEmpty ? 'Asignado.' : txt(res, 'msg'));
        Navigator.of(context).pop();
      }
    } on ApiError catch (e) {
      if (mounted) _avisar(context, e.sinRed ? e.avisoCorto : e.mensaje, error: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _sacarDeOtraSede(int uid, int sid) async {
    if (_guardando || uid <= 0 || sid <= 0) return;
    final key = '$uid:$sid';
    setState(() {
      _guardando = true;
      _sacandoKey = key;
    });
    try {
      final res = exigirExito(await widget.api.postJson('/mi-panel/ubicaciones-usuarios/sacar', {
        'location_id': sid,
        'user_id': uid,
      }));
      widget.datosNotifier.value = res;
      if (mounted) {
        _avisar(context, txt(res, 'msg').isEmpty ? 'Ubicación retirada.' : txt(res, 'msg'));
      }
    } on ApiError catch (e) {
      if (mounted) _avisar(context, e.sinRed ? e.avisoCorto : e.mensaje, error: true);
    } finally {
      if (mounted) {
        setState(() {
          _guardando = false;
          _sacandoKey = '';
          _confirmarSacarKey = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return ValueListenableBuilder<Map<String, dynamic>>(
      valueListenable: widget.datosNotifier,
      builder: (context, datos, _) {
        final ubics = _ubicaciones();
        final puedeGestionar = !datos.containsKey('puede_gestionar') || aBool(datos['puede_gestionar']);
        final uAct = ubics.cast<Map<String, dynamic>?>().firstWhere((x) => aInt(x?['id']) == _locId, orElse: () => null);
        final titulo = uAct != null ? 'Agregar a ${txt(uAct, 'nombre')}' : 'Agregar colaborador';

        final qn = ubicNormalizar(_buscCtrl.text);
        final filtrados = _usuarios().where((u) {
          final locs = (u['location_ids'] is List ? u['location_ids'] as List : const []).map(aInt).toList();
          final todas = aBool(u['acceso_todas']);
          final tieneEsta = todas || locs.contains(_locId);
          if (_filtro == 'sin' && (todas || locs.isNotEmpty)) return false;
          if (_filtro == 'otras' && (tieneEsta || locs.isEmpty)) return false;
          if (qn.isNotEmpty) {
            final hay = ubicNormalizar(
              '${txt(u, 'nombre_completo')} ${txt(u, 'username')} ${txt(u, 'cedula')} ${txt(u, 'cargo')} ${txt(u, 'rol')}',
            );
            if (!hay.contains(qn)) return false;
          }
          return true;
        }).toList();

        return Column(
          children: [
            _CabeceraHojaUbic(titulo: titulo, alCerrar: () => Navigator.of(context).pop()),
            Divider(height: 1, thickness: 0.75, color: p.sep.withValues(alpha: 0.4)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_sedeFija && ubics.isNotEmpty) ...[
                    Text('Ubicación', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2)),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: p.card,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.sep.withValues(alpha: 0.4)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: ubics.any((x) => aInt(x['id']) == _locId) ? _locId : aInt(ubics.first['id']),
                          isExpanded: true,
                          dropdownColor: p.card,
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label),
                          items: [
                            for (final loc in ubics)
                              DropdownMenuItem<int>(
                                value: aInt(loc['id']),
                                child: Text(
                                  '${txt(loc, 'nombre')}${txt(loc, 'ciudad').isNotEmpty ? ' (${txt(loc, 'ciudad')})' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              _locId = v;
                              _seleccionados.clear();
                              _confirmarSacarKey = '';
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: _buscCtrl,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 14.5, color: p.label),
                    decoration: InputDecoration(
                      hintText: 'Buscar por nombre, usuario, cédula o rol...',
                      hintStyle: TextStyle(fontSize: 13.5, color: p.label3),
                      prefixIcon: Icon(Icons.search_rounded, size: 19, color: p.label2),
                      suffixIcon: _buscCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: Icon(Icons.close_rounded, size: 18, color: p.label2),
                              onPressed: () {
                                _buscCtrl.clear();
                                setState(() {});
                              },
                            )
                          : null,
                      isDense: true,
                      filled: true,
                      fillColor: p.card,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.sep.withValues(alpha: 0.4))),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.sep.withValues(alpha: 0.4))),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final op in const [
                          (k: 'todos', l: 'Todos'),
                          (k: 'sin', l: 'Sin ubicación'),
                          (k: 'otras', l: 'Con otras sedes'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FcToque(
                              alTocar: () {
                                HapticFeedback.selectionClick();
                                setState(() => _filtro = op.k);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _filtro == op.k ? p.label : p.card,
                                  borderRadius: BorderRadius.circular(999),
                                  border: _filtro == op.k ? null : Border.all(color: p.sep.withValues(alpha: 0.35)),
                                ),
                                child: Text(
                                  op.l,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: _filtro == op.k ? p.bg : p.label2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: filtrados.isEmpty
                  ? Center(child: Text('Sin usuarios que coincidan.', style: TextStyle(color: p.label2, fontSize: 14)))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: filtrados.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final u = filtrados[i];
                        final uid = aInt(u['user_id']);
                        final locs = (u['location_ids'] is List ? u['location_ids'] as List : const []).map(aInt).toList();
                        final todas = aBool(u['acceso_todas']);
                        final enEsta = todas || locs.contains(_locId);
                        final on = _seleccionados.contains(uid);
                        final sedes = (u['ubicaciones'] is List ? u['ubicaciones'] as List : const []).map((e) => aMapa(e)).toList();
                        final otrasSedes = todas ? const <Map<String, dynamic>>[] : sedes.where((s) => aInt(s['id']) != _locId).toList();
                        final meta = [
                          if (txt(u, 'username').isNotEmpty) '@${txt(u, 'username')}',
                          txt(u, 'cargo').isNotEmpty ? txt(u, 'cargo') : txt(u, 'rol'),
                        ].where((s) => s.isNotEmpty).join(' · ');

                        Widget? badge;
                        if (todas) {
                          badge = UbicSello('Todas', fondo: ubicPurpuraSoft(p), color: ubicPurpuraInk(p));
                        } else if (enEsta) {
                          badge = UbicSello('Ya aquí', fondo: p.greenSoft, color: p.greenInk);
                        } else if (otrasSedes.isEmpty) {
                          badge = UbicSello('Sin sede', fondo: p.fill, color: p.label2);
                        }

                        return Container(
                          decoration: BoxDecoration(
                            color: (on && !enEsta) ? p.tintSoft : p.card,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: (on && !enEsta) ? p.tint : p.sep.withValues(alpha: 0.35),
                              width: (on && !enEsta) ? 1.25 : 0.75,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Opacity(
                                opacity: enEsta ? 0.68 : 1.0,
                                child: FcToque(
                                  habilitado: !enEsta,
                                  alTocar: enEsta
                                      ? null
                                      : () {
                                          HapticFeedback.selectionClick();
                                          setState(() {
                                            if (on) {
                                              _seleccionados.remove(uid);
                                            } else {
                                              _seleccionados.add(uid);
                                            }
                                          });
                                        },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 24,
                                          height: 24,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: (on || enEsta) ? (enEsta ? p.green : p.tint) : Colors.transparent,
                                            border: (on || enEsta) ? null : Border.all(color: p.label3, width: 1.5),
                                          ),
                                          child: (on || enEsta) ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
                                        ),
                                        const SizedBox(width: 10),
                                        UbicAvatarUsuario(
                                          api: widget.api,
                                          fotoUrl: txt(u, 'foto_url'),
                                          iniciales: txt(u, 'iniciales'),
                                          size: 38,
                                          esAdmin: aBool(u['es_admin']),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                txt(u, 'nombre_completo'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label),
                                              ),
                                              if (meta.isNotEmpty)
                                                Text(
                                                  meta,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(fontSize: 12, color: p.label2),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (badge != null) ...[
                                          const SizedBox(width: 8),
                                          badge,
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (otrasSedes.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(44, 0, 12, 10),
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final s in otrasSedes)
                                        _chipOtraSede(
                                          p: p,
                                          uid: uid,
                                          sede: s,
                                          seleccionado: on && !enEsta,
                                          puedeGestionar: puedeGestionar,
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(context).bottom + 12),
              decoration: BoxDecoration(
                color: p.card,
                border: Border(top: BorderSide(color: p.sep.withValues(alpha: 0.4))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _BotonPieUbic(
                      icono: Icons.close_rounded,
                      etiqueta: 'Cancelar',
                      primario: false,
                      onTap: () => Navigator.of(context).pop(),
                      p: p,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _BotonPieUbic(
                      icono: Icons.check_rounded,
                      etiqueta: (_guardando && _sacandoKey.isEmpty)
                          ? 'Guardando...'
                          : (_seleccionados.isEmpty ? 'Selecciona usuarios' : 'Agregar (${_seleccionados.length})'),
                      primario: true,
                      onTap: (_guardando || _seleccionados.isEmpty) ? null : _confirmar,
                      p: p,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _chipOtraSede({
    required FcPaleta p,
    required int uid,
    required Map<String, dynamic> sede,
    required bool seleccionado,
    required bool puedeGestionar,
  }) {
    final sid = aInt(sede['id']);
    final nombre = txt(sede, 'nombre');
    final viaRol = aBool(sede['via_rol']);
    final key = '$uid:$sid';

    if (_sacandoKey == key) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: p.redSoft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: p.red.withValues(alpha: 0.25)),
        ),
        child: Text(
          'Quitando de $nombre…',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.redInk),
        ),
      );
    }

    if (_confirmarSacarKey == key) {
      return Container(
        padding: const EdgeInsets.fromLTRB(10, 3, 5, 3),
        decoration: BoxDecoration(
          color: p.redSoft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: p.red.withValues(alpha: 0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                '¿Quitar $nombre?',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.redInk),
              ),
            ),
            const SizedBox(width: 6),
            FcToque(
              alTocar: _guardando ? null : () => _sacarDeOtraSede(uid, sid),
              child: Container(
                key: Key('ubic_agr_sacar_ok_${uid}_$sid'),
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: p.red, borderRadius: BorderRadius.circular(999)),
                child: const Text('Quitar', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
            ),
            const SizedBox(width: 4),
            FcToque(
              alTocar: () => setState(() => _confirmarSacarKey = ''),
              child: Container(
                key: Key('ubic_agr_sacar_no_${uid}_$sid'),
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: p.card, shape: BoxShape.circle),
                child: Icon(Icons.close_rounded, size: 14, color: p.label2),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: EdgeInsets.fromLTRB(5, 3, (!viaRol && puedeGestionar) ? 4 : 10, 3),
      decoration: BoxDecoration(
        color: seleccionado ? p.card : p.orangeSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.orange.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          UbicLogoCaja(
            api: widget.api,
            logoUrl: txt(sede, 'logo_url'),
            iniciales: txt(sede, 'iniciales'),
            size: 20,
            radio: 999,
            conPersonal: true,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              '$nombre${viaRol ? ' (rol)' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.orangeInk),
            ),
          ),
          if (!viaRol && puedeGestionar) ...[
            const SizedBox(width: 5),
            Semantics(
              button: true,
              label: 'Quitar de $nombre',
              child: FcToque(
                alTocar: () {
                  HapticFeedback.selectionClick();
                  setState(() => _confirmarSacarKey = key);
                },
                child: Container(
                  key: Key('ubic_agr_sacar_${uid}_$sid'),
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.orange.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.close_rounded, size: 14, color: p.orangeInk),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// HOJA 3: EDITAR TODAS LAS UBICACIONES DE UN USUARIO
// ═══════════════════════════════════════════════════════════════════════════

Future<void> mostrarHojaEditarSedesUsuario(
  BuildContext context, {
  required Api api,
  required ValueNotifier<Map<String, dynamic>> datosNotifier,
  required Map<String, dynamic> usuario,
}) {
  return _mostrarHojaUbic<void>(
    context,
    builder: (ctx) => _HojaEditarSedesUsuario(
      api: api,
      datosNotifier: datosNotifier,
      usuario: usuario,
    ),
  );
}

class _HojaEditarSedesUsuario extends StatefulWidget {
  const _HojaEditarSedesUsuario({
    required this.api,
    required this.datosNotifier,
    required this.usuario,
  });

  final Api api;
  final ValueNotifier<Map<String, dynamic>> datosNotifier;
  final Map<String, dynamic> usuario;

  @override
  State<_HojaEditarSedesUsuario> createState() => _HojaEditarSedesUsuarioState();
}

class _HojaEditarSedesUsuarioState extends State<_HojaEditarSedesUsuario> {
  late bool _todas;
  late final Set<int> _locIds;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    _todas = aBool(widget.usuario['acceso_todas']);
    _locIds = (widget.usuario['location_ids'] is List ? widget.usuario['location_ids'] as List : const [])
        .map(aInt)
        .where((id) => id > 0)
        .toSet();
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    setState(() => _guardando = true);
    try {
      final uid = aInt(widget.usuario['user_id']);
      final res = exigirExito(await widget.api.postJson('/mi-panel/ubicaciones-usuarios/usuario/$uid/ubicaciones', {
        'modo': _todas ? 'todas' : 'especificas',
        'location_ids': _locIds.toList(),
      }));
      widget.datosNotifier.value = res;
      if (mounted) {
        _avisar(context, txt(res, 'msg').isEmpty ? 'Ubicaciones actualizadas.' : txt(res, 'msg'));
        Navigator.of(context).pop();
      }
    } on ApiError catch (e) {
      if (mounted) _avisar(context, e.sinRed ? e.avisoCorto : e.mensaje, error: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final ubics = (widget.datosNotifier.value['ubicaciones'] is List
            ? widget.datosNotifier.value['ubicaciones'] as List
            : const [])
        .map((e) => aMapa(e))
        .toList();
    final meta = [
      if (txt(widget.usuario, 'username').isNotEmpty) '@${txt(widget.usuario, 'username')}',
      txt(widget.usuario, 'cargo').isNotEmpty ? txt(widget.usuario, 'cargo') : txt(widget.usuario, 'rol'),
    ].where((s) => s.isNotEmpty).join(' · ');

    return Column(
      children: [
        _CabeceraHojaUbic(titulo: txt(widget.usuario, 'nombre_completo'), alCerrar: () => Navigator.of(context).pop()),
        Divider(height: 1, thickness: 0.75, color: p.sep.withValues(alpha: 0.4)),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              if (meta.isNotEmpty) ...[
                Text(meta, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.label2)),
                const SizedBox(height: 12),
              ],
              FcToque(
                alTocar: () {
                  HapticFeedback.selectionClick();
                  setState(() => _todas = !_todas);
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _todas ? ubicPurpuraSoft(p) : p.card,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _todas ? ubicPurpuraInk(p) : p.sep.withValues(alpha: 0.4),
                      width: _todas ? 1.25 : 0.75,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Todas las ubicaciones',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _todas ? ubicPurpuraInk(p) : p.label),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Acceso global a todas las sedes activas',
                              style: TextStyle(fontSize: 12.5, color: p.label2),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _todas ? ubicPurpuraInk(p) : Colors.transparent,
                          border: _todas ? null : Border.all(color: p.label3, width: 1.5),
                        ),
                        child: _todas ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              for (final s in ubics) ...[
                Builder(
                  builder: (_) {
                    final lid = aInt(s['id']);
                    final on = _todas || _locIds.contains(lid);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Opacity(
                        opacity: _todas ? 0.65 : 1.0,
                        child: FcToque(
                          habilitado: !_todas,
                          alTocar: _todas
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    if (_locIds.contains(lid)) {
                                      _locIds.remove(lid);
                                    } else {
                                      _locIds.add(lid);
                                    }
                                  });
                                },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: on && !_todas ? p.tintSoft : p.card,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: on && !_todas ? p.tint : p.sep.withValues(alpha: 0.35),
                                width: on && !_todas ? 1.25 : 0.75,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: on ? p.tint : Colors.transparent,
                                    border: on ? null : Border.all(color: p.label3, width: 1.5),
                                  ),
                                  child: on ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
                                ),
                                const SizedBox(width: 10),
                                UbicLogoCaja(
                                  api: widget.api,
                                  logoUrl: txt(s, 'logo_url'),
                                  iniciales: txt(s, 'iniciales'),
                                  size: 36,
                                  radio: 10,
                                  conPersonal: on,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        txt(s, 'nombre'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label),
                                      ),
                                      if (txt(s, 'ciudad').isNotEmpty)
                                        Text(txt(s, 'ciudad'), style: TextStyle(fontSize: 12, color: p.label2)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(context).bottom + 12),
          decoration: BoxDecoration(
            color: p.card,
            border: Border(top: BorderSide(color: p.sep.withValues(alpha: 0.4))),
          ),
          child: Row(
            children: [
              Expanded(
                child: _BotonPieUbic(
                  icono: Icons.close_rounded,
                  etiqueta: 'Cancelar',
                  primario: false,
                  onTap: () => Navigator.of(context).pop(),
                  p: p,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _BotonPieUbic(
                  icono: Icons.check_rounded,
                  etiqueta: _guardando ? 'Guardando...' : 'Guardar ubicaciones',
                  primario: true,
                  onTap: _guardando ? null : _guardar,
                  p: p,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BotonPieUbic extends StatelessWidget {
  const _BotonPieUbic({
    required this.icono,
    required this.etiqueta,
    required this.primario,
    required this.onTap,
    required this.p,
  });

  final IconData icono;
  final String etiqueta;
  final bool primario;
  final VoidCallback? onTap;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    final habilitado = onTap != null;
    return Opacity(
      opacity: habilitado ? 1.0 : 0.48,
      child: FcToque(
        alTocar: onTap,
        habilitado: habilitado,
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: primario ? p.tint : p.fill,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icono, size: 18, color: primario ? Colors.white : p.label),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  etiqueta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: primario ? Colors.white : p.label),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
