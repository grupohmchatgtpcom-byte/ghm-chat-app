import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../estado/prospectos_estado.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import '../ui/prospectos_comun.dart';
import 'visor_imagenes.dart';

// La ficha completa de un prospecto en «Prospectos» de Mi panel (app 0.9.11): lo de `EnMiPanel::ficha`, que es lo de
// `prospectos/show.blade.php`, en el orden en que RRHH lo mira: quién es y cómo contactarlo, su camino en cinco pasos,
// qué mandarle, sus datos, el formulario complementario, la prueba, los documentos, las propuestas y las notas. La
// barra de abajo decide como la de «Revisar» (con «Deshacer» en la pantalla de la lista, a la que vuelve).

class ProspectoFichaPantalla extends StatefulWidget {
  const ProspectoFichaPantalla({super.key, required this.e, required this.id});

  final ProspectosEstado e;
  final int id;

  @override
  State<ProspectoFichaPantalla> createState() => _ProspectoFichaPantallaState();
}

class _ProspectoFichaPantallaState extends State<ProspectoFichaPantalla> {
  Map<String, dynamic>? _f;
  String? _error;
  bool _ocupada = false;

  /// La clave del envío que se está pidiendo (su botón espera).
  String? _enviando;
  bool _subiendo = false;

  ProspectosEstado get e => widget.e;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar({bool forzar = false}) async {
    setState(() => _error = null);
    try {
      final f = await e.ficha(widget.id, forzar: forzar);
      if (mounted) setState(() => _f = f);
    } on ApiError catch (x) {
      if (mounted) setState(() => _error = x.sinRed ? '${x.avisoCorto}. Toca para reintentar.' : x.mensaje);
    }
  }

  void _decir(String t, {bool mal = false}) {
    if (mounted) avisoCorto(context, t, mal: mal);
  }

  // ── Decidir ────────────────────────────────────────────────

  Future<void> _decidir(String hacia, {String tipo = 'estado'}) async {
    if (_ocupada) return;
    final ok = await decidirProspecto(context, e, widget.id, hacia, tipo: tipo);
    // Vuelve a la lista, donde está su «Deshacer».
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _mas() async {
    final f = _f;
    if (f == null) return;
    final r = await hojaMasAcciones(context, e, f);
    if (r == null || !mounted) return;
    if (r.startsWith('estado:')) return _decidir(r.substring(7));
    if (r == 'restablecer') return _decidir('activo', tipo: 'restablecer');
    setState(() => _ocupada = true);
    final cambio = await pasoInmediato(context, e, f, r);
    if (!mounted) return;
    setState(() => _ocupada = false);
    if (cambio) await _cargar(forzar: true);
  }

  // ── Enviar ─────────────────────────────────────────────────

  Future<void> _enviar(Map<String, dynamic> envio, String via) async {
    final clave = aTexto(envio['clave']);
    if (_enviando != null) return;
    setState(() => _enviando = '$clave|$via');
    try {
      final r = await e.enviar(widget.id, clave, via);
      final texto = aTexto(r['texto']);
      final url = aTexto(r['url']);
      if (!mounted) return;
      if (via == 'whatsapp') {
        await abrirEnlace(context, aTexto(r['whatsapp']));
      } else if (via == 'copiar') {
        await Clipboard.setData(ClipboardData(text: texto.isEmpty ? url : texto));
        _decir('Copiado: pégalo en el chat del candidato.');
      } else {
        await SharePlus.instance.share(ShareParams(text: texto.isEmpty ? url : texto, subject: aTexto(envio['titulo'])));
      }
      if (via == 'whatsapp' && aTexto(r['msg']).isNotEmpty) _decir(aTexto(r['msg']));
      await _cargar(forzar: true);
    } on ApiError catch (x) {
      _decir(x.mensaje, mal: true);
    }
    if (mounted) setState(() => _enviando = null);
  }

  Future<void> _marcarEnviado(bool v) async {
    try {
      await e.marcarEnviado(widget.id, v);
      await _cargar(forzar: true);
    } on ApiError catch (x) {
      _decir(x.mensaje, mal: true);
    }
  }

  Future<void> _reiniciarPrueba() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Reiniciar la prueba?'),
        content: const Text('Se borran sus respuestas y su nota, y puede volver a presentarla. Esto no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Reiniciar')),
        ],
      ),
    );
    if (si != true) return;
    try {
      _decir(await e.reiniciarPrueba(widget.id));
      await _cargar(forzar: true);
    } on ApiError catch (x) {
      _decir(x.mensaje, mal: true);
    }
  }

  // ── Documentos ─────────────────────────────────────────────

  Future<void> _abrirDocumento(Map<String, dynamic> d, List<Map<String, dynamic>> todos) async {
    if (aBool(d['es_imagen'])) {
      final imagenes = todos.where((x) => aBool(x['es_imagen'])).toList();
      final i = imagenes.indexWhere((x) => aInt(x['id']) == aInt(d['id']));
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => VisorImagenes(
          titulo: aTexto(d['nombre']),
          inicial: i < 0 ? 0 : i,
          imagenes: [for (final x in imagenes) NetworkImage(urlDeProspectos(aTexto(x['url'])), headers: e.api.cabeceras)],
        ),
      ));
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final ext = aTexto(d['ext']).isEmpty ? 'pdf' : aTexto(d['ext']);
      final f = await e.api.descargar(urlDeProspectos(aTexto(d['url'])), File('${dir.path}/prospecto-doc-${aInt(d['id'])}.$ext'));
      final r = await OpenFilex.open(f.path);
      if (r.type == ResultType.noAppToOpen) {
        _decir('No hay en el teléfono una app que abra este archivo.', mal: true);
      } else if (r.type != ResultType.done) {
        _decir(r.message.isEmpty ? 'No se pudo abrir el archivo.' : r.message, mal: true);
      }
    } on ApiError catch (x) {
      _decir(x.sinRed ? '${x.avisoCorto}: el archivo no se pudo bajar.' : x.mensaje, mal: true);
    } catch (_) {
      _decir('No se pudo abrir el archivo.', mal: true);
    }
  }

  Future<void> _subirDocumento() async {
    if (_subiendo) return;
    final eleccion = await showModalBottomSheet<(String, String)>(
      context: context,
      showDragHandle: true,
      backgroundColor: prPapel,
      builder: (_) => _HojaSubir(tipos: e.tiposDocumento),
    );
    if (eleccion == null || !mounted) return;
    final (tipo, fuente) = eleccion;
    File? archivo;
    var nombre = '';
    String? mime;
    try {
      if (fuente == 'archivo') {
        final r = await FilePicker.pickFiles(
          type: e.extensiones.isEmpty ? FileType.any : FileType.custom,
          allowedExtensions: e.extensiones.isEmpty ? null : e.extensiones,
          allowMultiple: false,
        );
        final p = r?.files.firstOrNull;
        if (p?.path == null) return;
        archivo = File(p!.path!);
        nombre = p.name.isEmpty ? archivo.uri.pathSegments.last : p.name;
      } else {
        if (!mounted) return;
        final x = await pedirFoto(context, fuente == 'camara' ? ImageSource.camera : ImageSource.gallery, frontal: tipo == 'foto' && fuente == 'camara');
        if (x == null) return;
        archivo = File(x.path);
        nombre = '${tipo == 'foto' ? 'foto' : tipo}_${DateTime.now().millisecondsSinceEpoch}.jpg';
        mime = 'image/jpeg';
      }
    } on PlatformException {
      _decir('No se pudo abrir el selector.', mal: true);
      return;
    }
    final doc = archivo;
    if (doc == null) return;
    final problema = e.problemaDelDocumento(nombre, await doc.length());
    if (problema != null) {
      _decir(problema, mal: true);
      return;
    }
    if (!mounted) return;
    setState(() => _subiendo = true);
    try {
      final r = await e.subirDocumento(widget.id, doc, nombre, tipo, mime: mime);
      _decir(aTexto(r['msg']).isEmpty ? 'Documento subido.' : aTexto(r['msg']));
      await _cargar(forzar: true);
    } on ApiError catch (x) {
      _decir(x.mensaje, mal: true);
    }
    if (mounted) setState(() => _subiendo = false);
  }

  // ── La pantalla ────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final f = _f;
    final web = aMapa(f?['web']);
    return Scaffold(
      backgroundColor: prSuelo,
      appBar: AppBar(
        backgroundColor: prSuelo,
        title: Text(f == null ? 'Prospecto' : primerNombreDe(aTexto(f['nombre'])), overflow: TextOverflow.ellipsis),
        actions: [
          if (f != null)
            PopupMenuButton<String>(
              tooltip: 'En el sistema',
              onSelected: (u) => abrirEnlace(context, u),
              itemBuilder: (_) => [
                if (aTexto(web['ver']).isNotEmpty) PopupMenuItem(value: aTexto(web['ver']), child: const Text('Abrir en el sistema')),
                if (aTexto(web['editar']).isNotEmpty) PopupMenuItem(value: aTexto(web['editar']), child: const Text('Editar en el sistema')),
                if (aTexto(web['imprimir']).isNotEmpty) PopupMenuItem(value: aTexto(web['imprimir']), child: const Text('Imprimir la ficha')),
              ],
            ),
        ],
      ),
      body: f == null
          ? CargandoFicha(error: _error, alReintentar: _cargar)
          : RefreshIndicator(
              onRefresh: () => _cargar(forzar: true),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
                children: [
                  _Cabecera(e: e, f: f),
                  _Proceso(pasos: aListaDeMapas(f['proceso'])),
                  if (aListaDeMapas(f['envios']).isNotEmpty)
                    _Seccion(
                      titulo: 'Mandarle',
                      icono: Icons.send_outlined,
                      abierta: true,
                      hijos: [
                        for (final env in aListaDeMapas(f['envios']))
                          _Envio(
                            envio: env,
                            conWhatsapp: aTexto(aMapa(f['contacto'])['whatsapp']).isNotEmpty,
                            enviando: _enviando,
                            alEnviar: (via) => _enviar(env, via),
                            enviado: aTexto(env['clave']) == 'complementario' && aBool(aMapa(f['acciones'])['enviado']) ? aBool(f['enviado']) : null,
                            alMarcar: _marcarEnviado,
                          ),
                      ],
                    ),
                  for (final s in aListaDeMapas(f['secciones']))
                    _Seccion(titulo: aTexto(s['titulo']), icono: _iconoSeccion(aTexto(s['clave'])), hijos: [_Filas(filas: aListaDeMapas(s['filas']))]),
                  if (aMapa(f['complementario']).isNotEmpty) _Complementario(c: aMapa(f['complementario'])),
                  if (aMapa(f['prueba']).isNotEmpty)
                    _Prueba(p: aMapa(f['prueba']), alReiniciar: aBool(aMapa(f['acciones'])['reiniciar_prueba']) ? _reiniciarPrueba : null),
                  _Documentos(
                    e: e,
                    documentos: aListaDeMapas(f['documentos']),
                    alAbrir: _abrirDocumento,
                    alSubir: aBool(aMapa(f['acciones'])['documentos']) ? _subirDocumento : null,
                    subiendo: _subiendo,
                  ),
                  for (final p in aListaDeMapas(f['propuestas'])) _Propuesta(p: p),
                  if (aListaDeMapas(f['notas']).isNotEmpty) _Notas(notas: aListaDeMapas(f['notas'])),
                ],
              ),
            ),
      bottomNavigationBar: f == null || !e.puedeEditar
          ? null
          : _barra(f),
    );
  }

  Widget? _barra(Map<String, dynamic> f) {
    final a = aMapa(f['acciones']);
    final siguiente = aTexto(a['siguiente']).isEmpty ? null : aTexto(a['siguiente']);
    if (siguiente == null && !aBool(a['no_califica']) && !tieneMasAcciones(a, siguiente)) return null;
    return Material(
      color: prPapel,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: BarraDecision(e: e, acciones: a, ocupada: _ocupada, alDecidir: (h) => _decidir(h), alMas: _mas),
        ),
      ),
    );
  }
}

IconData _iconoSeccion(String clave) => switch (clave) {
      'personales' => Icons.person_outline,
      'domicilio' => Icons.home_outlined,
      'postulacion' => Icons.work_outline,
      'experiencia' => Icons.timeline,
      'referencias' => Icons.groups_outlined,
      _ => Icons.info_outline,
    };

// ── Las partes de la ficha ───────────────────────────────────

class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.e, required this.f});

  final ProspectosEstado e;
  final Map<String, dynamic> f;

  @override
  Widget build(BuildContext context) {
    final est = e.estado(aTexto(f['estado']));
    final contacto = aMapa(f['contacto']);
    final foto = aTexto(f['foto']);
    final partes = <String>[
      if (aTexto(f['cedula']).isNotEmpty) 'C.I. ${aTexto(f['cedula'])}',
      if (aInt(f['edad']) > 0) '${aInt(f['edad'])} años',
    ];
    final postulacion = aInt(f['num_postulacion']);
    final hace = aTexto(f['hace']);
    final alerta = aTexto(f['alerta']);
    final motivo = aTexto(f['motivo_no_califica']);
    final colaborador = aMapa(f['colaborador']);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: prPapel, borderRadius: BorderRadius.circular(22), boxShadow: prSombra),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: foto.isEmpty
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => VisorImagenes(titulo: aTexto(f['nombre']), imagenes: [NetworkImage(urlDeProspectos(foto), headers: e.api.cabeceras)]),
                        )),
                child: FotoProspecto(
                  api: e.api,
                  url: aTexto(f['foto_mini']).isNotEmpty ? aTexto(f['foto_mini']) : foto,
                  iniciales: aTexto(f['iniciales']),
                  lado: 84,
                  color: est?.color,
                  redondo: false,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(aTexto(f['nombre']), style: TextStyle(fontSize: 20, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: prTinta)),
                    const SizedBox(height: 6),
                    PastillaEstado(estado: est, texto: aTexto(f['estado_label']).isEmpty ? (est?.label ?? '') : aTexto(f['estado_label'])),
                    if (aTexto(f['cargo']).isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(aTexto(f['cargo']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: prTinta2)),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (partes.isNotEmpty) Text(partes.join(' · '), style: TextStyle(fontSize: 14, color: prGris, fontFeatures: prTabular)),
          if (hace.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('Se postuló $hace${postulacion > 1 ? ' · postulación #$postulacion' : ''}', style: TextStyle(fontSize: 14, color: prGris)),
            ),
          if (aTexto(contacto['whatsapp']).isNotEmpty || aTexto(contacto['llamar']).isNotEmpty || aTexto(contacto['email']).isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (aTexto(contacto['whatsapp']).isNotEmpty)
                  _BotonContacto(icono: Icons.chat_outlined, texto: 'WhatsApp', color: prWa, alTocar: () => abrirEnlace(context, aTexto(contacto['whatsapp']))),
                if (aTexto(contacto['llamar']).isNotEmpty)
                  _BotonContacto(icono: Icons.call_outlined, texto: 'Llamar', color: prAzul, alTocar: () => abrirEnlace(context, aTexto(contacto['llamar']))),
                if (aTexto(contacto['email']).isNotEmpty)
                  _BotonContacto(icono: Icons.mail_outline, texto: 'Correo', color: prTinta2, alTocar: () => abrirEnlace(context, 'mailto:${aTexto(contacto['email'])}')),
              ],
            ),
          ],
          if (alerta.isNotEmpty) _Aviso(icono: Icons.warning_amber_rounded, texto: alerta, tinta: prAmbar, fondo: prAmbarVelo),
          if (motivo.isNotEmpty) _Aviso(icono: Icons.block, texto: 'No califica: $motivo', tinta: prRojo, fondo: prRojoVelo),
          if (colaborador.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: OutlinedButton.icon(
                onPressed: () => abrirEnlace(context, aTexto(colaborador['url'])),
                icon: const Icon(Icons.badge_outlined),
                label: Text('Ya es colaborador${aTexto(f['cargo_final']).isEmpty ? '' : ' (${aTexto(f['cargo_final'])})'}: abrir su ficha'),
              ),
            ),
        ],
      ),
    );
  }
}

class _BotonContacto extends StatelessWidget {
  const _BotonContacto({required this.icono, required this.texto, required this.color, required this.alTocar});

  final IconData icono;
  final String texto;
  final Color color;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: alTocar,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(0, 44),
        side: BorderSide(color: color.withValues(alpha: 0.45), width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      icon: Icon(icono, size: 19),
      label: Text(texto, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.icono, required this.texto, required this.tinta, required this.fondo});

  final IconData icono;
  final String texto;
  final Color tinta;
  final Color fondo;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 20, color: tinta),
          const SizedBox(width: 10),
          Expanded(child: Text(texto, style: TextStyle(fontSize: 14, height: 1.4, color: tinta, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}

/// El camino en cinco pasos (`EnMiPanel::proceso`): Postulación, Formulario, Prueba, Entrevista y Decisión.
class _Proceso extends StatelessWidget {
  const _Proceso({required this.pasos});

  final List<Map<String, dynamic>> pasos;

  @override
  Widget build(BuildContext context) {
    if (pasos.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: BoxDecoration(color: prPapel, borderRadius: BorderRadius.circular(22), boxShadow: prSombra),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Su proceso', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: prTinta)),
          const SizedBox(height: 10),
          for (var i = 0; i < pasos.length; i++) _Paso(paso: pasos[i], ultimo: i == pasos.length - 1),
        ],
      ),
    );
  }
}

class _Paso extends StatelessWidget {
  const _Paso({required this.paso, required this.ultimo});

  final Map<String, dynamic> paso;
  final bool ultimo;

  @override
  Widget build(BuildContext context) {
    final estado = aTexto(paso['estado']);
    final (icono, tinta, fondo) = switch (estado) {
      'hecho' => (Icons.check, prVerde, prVerdeVelo),
      'en_curso' => (Icons.more_horiz, prAmbar, prAmbarVelo),
      'no' => (Icons.close, prRojo, prRojoVelo),
      _ => (Icons.circle_outlined, prGris, prHueco),
    };
    final detalle = aTexto(paso['detalle']);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: fondo, shape: BoxShape.circle),
                child: Icon(icono, size: 17, color: tinta),
              ),
              if (!ultimo) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 3), color: prLinea)),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aTexto(paso['titulo']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: estado == 'pendiente' ? prGris : prTinta)),
                  if (detalle.isNotEmpty) Text(detalle, style: TextStyle(fontSize: 14, height: 1.35, color: prGris)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Una tarjeta de la ficha que se pliega (los datos, el formulario, la prueba…).
class _Seccion extends StatelessWidget {
  const _Seccion({required this.titulo, required this.icono, required this.hijos, this.abierta = false, this.derecha});

  final String titulo;
  final IconData icono;
  final List<Widget> hijos;
  final bool abierta;
  final Widget? derecha;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: prPapel, borderRadius: BorderRadius.circular(22), boxShadow: prSombra),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: abierta,
          leading: Icon(icono, color: prTinta2),
          title: Text(titulo, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: prTinta)),
          trailing: derecha,
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: hijos,
        ),
      ),
    );
  }
}

/// Filas `{k, v}` de la ficha: la etiqueta arriba, en gris, y el valor debajo.
class _Filas extends StatelessWidget {
  const _Filas({required this.filas});

  final List<Map<String, dynamic>> filas;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final f in filas)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(aTexto(f['k']), style: TextStyle(fontSize: 13, color: prGris)),
                SelectableText(_valor(f['v']), style: TextStyle(fontSize: 15.5, height: 1.35, color: prTinta)),
              ],
            ),
          ),
      ],
    );
  }

  static String _valor(dynamic v) => v is bool ? (v ? 'Sí' : 'No') : aTexto(v);
}

/// Un envío (`envios` de la ficha): qué es, si ya lo hizo y cómo mandárselo. El complementario lleva además la marca
/// «Enviado», que se quita a mano.
class _Envio extends StatelessWidget {
  const _Envio({required this.envio, required this.conWhatsapp, required this.enviando, required this.alEnviar, required this.enviado, required this.alMarcar});

  final Map<String, dynamic> envio;
  final bool conWhatsapp;
  final String? enviando;
  final void Function(String via) alEnviar;
  final bool? enviado;
  final void Function(bool) alMarcar;

  @override
  Widget build(BuildContext context) {
    final clave = aTexto(envio['clave']);
    final hecho = aBool(envio['hecho']);
    final hechoTexto = aTexto(envio['hecho_texto']);
    final aviso = aTexto(envio['aviso']);
    final descripcion = aTexto(envio['descripcion']);
    final ocupado = enviando != null;
    Widget boton(String via, IconData icono, String texto, {bool principal = false}) {
      final esEste = enviando == '$clave|$via';
      final hijo = esEste ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : Icon(icono, size: 18);
      if (principal) {
        return FilledButton.icon(
          onPressed: ocupado ? null : () => alEnviar(via),
          style: FilledButton.styleFrom(backgroundColor: prWa, foregroundColor: Colors.white, minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          icon: hijo,
          label: Text(texto, style: const TextStyle(fontWeight: FontWeight.w700)),
        );
      }
      return OutlinedButton.icon(
        onPressed: ocupado ? null : () => alEnviar(via),
        style: OutlinedButton.styleFrom(foregroundColor: prTinta, minimumSize: const Size(0, 44), side: BorderSide(color: prLinea, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        icon: hijo,
        label: Text(texto, style: const TextStyle(fontWeight: FontWeight.w700)),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: prHueco, borderRadius: BorderRadius.circular(16), border: Border.all(color: prLinea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(aTexto(envio['titulo']), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: prTinta))),
              if (hecho) Icon(Icons.check_circle, size: 20, color: prVerde),
            ],
          ),
          if (descripcion.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(descripcion, style: TextStyle(fontSize: 13.5, height: 1.35, color: prGris))),
          if (hechoTexto.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(hechoTexto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: hecho ? prVerde : prTinta2)),
            ),
          if (aviso.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(aviso, style: TextStyle(fontSize: 13.5, height: 1.35, color: prAmbar))),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (conWhatsapp) boton('whatsapp', Icons.chat_outlined, 'WhatsApp', principal: true),
              boton('copiar', Icons.copy, 'Copiar'),
              boton('compartir', Icons.share_outlined, 'Compartir'),
            ],
          ),
          if (enviado != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: enviado!,
              onChanged: alMarcar,
              title: Text('Marcado como enviado', style: TextStyle(fontSize: 14.5, color: prTinta)),
              subtitle: Text('Mandarlo por WhatsApp lo marca solo.', style: TextStyle(fontSize: 13, color: prGris)),
            ),
        ],
      ),
    );
  }
}

class _Complementario extends StatelessWidget {
  const _Complementario({required this.c});

  final Map<String, dynamic> c;

  @override
  Widget build(BuildContext context) {
    final estado = aTexto(c['estado']);
    final (tinta, fondo) = switch (estado) {
      'firmado' => (prVerde, prVerdeVelo),
      'rechazado' => (prRojo, prRojoVelo),
      _ => (prAmbar, prAmbarVelo),
    };
    return _Seccion(
      titulo: 'Formulario complementario',
      icono: Icons.assignment_outlined,
      hijos: [
        Container(
          padding: const EdgeInsets.all(10),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(12)),
          child: Text(aTexto(c['detalle']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tinta)),
        ),
        for (final g in aListaDeMapas(c['grupos'])) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 6, top: 2),
            child: Text(aTexto(g['titulo']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: prTinta2)),
          ),
          _Filas(filas: aListaDeMapas(g['filas'])),
        ],
      ],
    );
  }
}

class _Prueba extends StatelessWidget {
  const _Prueba({required this.p, required this.alReiniciar});

  final Map<String, dynamic> p;
  final VoidCallback? alReiniciar;

  @override
  Widget build(BuildContext context) {
    final hayNota = p['score'] != null;
    final (tinta, fondo) = tonoDePrueba(aTexto(p['tono']));
    final enlace = aMapa(p['enlace']);
    final desglose = aListaDeMapas(p['desglose']);
    return _Seccion(
      titulo: 'Prueba psicotécnica',
      icono: Icons.psychology_outlined,
      abierta: hayNota,
      derecha: hayNota
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
              child: Text('${aInt(p['score'])}/100', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: tinta, fontFeatures: prTabular)),
            )
          : null,
      hijos: [
        if (hayNota) ...[
          Text(aTexto(p['clasificacion']), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: tinta)),
          Text(
            [
              if (!aBool(p['hecha'])) 'La empezó y no la terminó',
              if (p['correctas'] != null) '${aInt(p['correctas'])} de ${aInt(p['total'])} correctas',
              if (aTexto(p['fecha']).isNotEmpty) aTexto(p['fecha']),
            ].join(' · '),
            style: TextStyle(fontSize: 14, color: prGris, fontFeatures: prTabular),
          ),
          const SizedBox(height: 10),
        ],
        if (enlace.isNotEmpty) ...[
          Text('Tiene un enlace vigente hasta el ${aTexto(enlace['expira'])}.', style: TextStyle(fontSize: 14, color: prTinta2)),
          const SizedBox(height: 10),
        ],
        if (desglose.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('Ver las respuestas', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: prAzul)),
              children: [for (final d in desglose) _Respuesta(d: d)],
            ),
          ),
        if (alReiniciar != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: alReiniciar, icon: const Icon(Icons.restart_alt), label: const Text('Reiniciar la prueba')),
          ),
      ],
    );
  }
}

class _Respuesta extends StatelessWidget {
  const _Respuesta({required this.d});

  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final ok = d['ok'];
    final (icono, tinta) = ok == true ? (Icons.check_circle, prVerde) : (ok == false ? (Icons.cancel, prRojo) : (Icons.remove_circle_outline, prGris));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 20, color: tinta),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${aInt(d['n'])}. ${aTexto(d['texto'])}', style: TextStyle(fontSize: 14.5, height: 1.35, color: prTinta)),
                Text(aTexto(d['dada']).isEmpty ? 'Sin responder' : 'Respondió: ${aTexto(d['dada'])}', style: TextStyle(fontSize: 13.5, color: tinta)),
                if (ok != true) Text('Correcta: ${aTexto(d['correcta'])}', style: TextStyle(fontSize: 13.5, color: prGris)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Documentos extends StatelessWidget {
  const _Documentos({required this.e, required this.documentos, required this.alAbrir, required this.alSubir, required this.subiendo});

  final ProspectosEstado e;
  final List<Map<String, dynamic>> documentos;
  final void Function(Map<String, dynamic> d, List<Map<String, dynamic>> todos) alAbrir;
  final VoidCallback? alSubir;
  final bool subiendo;

  @override
  Widget build(BuildContext context) {
    if (documentos.isEmpty && alSubir == null) return const SizedBox.shrink();
    return _Seccion(
      titulo: documentos.isEmpty ? 'Documentos' : 'Documentos (${documentos.length})',
      icono: Icons.folder_outlined,
      abierta: documentos.isNotEmpty,
      hijos: [
        if (documentos.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('Todavía no tiene documentos.', style: TextStyle(color: prGris))),
        for (final d in documentos)
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => alAbrir(d, documentos),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    aBool(d['es_imagen']) && aTexto(d['mini']).isNotEmpty
                        ? FotoProspecto(api: e.api, url: aTexto(d['mini']), iniciales: '', lado: 52, redondo: false)
                        : Container(
                            width: 52,
                            height: 52,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: prHueco, borderRadius: BorderRadius.circular(12), border: Border.all(color: prLinea)),
                            child: Text(aTexto(d['ext']).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: prTinta2)),
                          ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(aTexto(d['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: prTinta)),
                          Text([aTexto(d['tipo_label']), aTexto(d['fecha'])].where((t) => t.isNotEmpty).join(' · '), style: TextStyle(fontSize: 13, color: prGris)),
                        ],
                      ),
                    ),
                    Icon(aBool(d['es_imagen']) ? Icons.zoom_in : Icons.open_in_new, color: prGris),
                  ],
                ),
              ),
            ),
          ),
        if (alSubir != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              onPressed: subiendo ? null : alSubir,
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              icon: subiendo ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : const Icon(Icons.upload_file),
              label: Text(subiendo ? 'Subiendo…' : 'Subir un documento'),
            ),
          ),
      ],
    );
  }
}

/// Qué documento y de dónde: el tipo (los de `DocumentoProspecto::TIPOS`) y la cámara, la galería o un archivo.
class _HojaSubir extends StatefulWidget {
  const _HojaSubir({required this.tipos});

  final List<({String clave, String nombre})> tipos;

  @override
  State<_HojaSubir> createState() => _HojaSubirState();
}

class _HojaSubirState extends State<_HojaSubir> {
  late String _tipo = widget.tipos.isEmpty ? 'otro' : widget.tipos.first.clave;

  @override
  Widget build(BuildContext context) {
    Widget fuente(String clave, IconData icono, String texto) => Expanded(
          child: OutlinedButton(
            key: ValueKey('fuente_$clave'),
            onPressed: () => Navigator.of(context).pop((_tipo, clave)),
            style: OutlinedButton.styleFrom(
              foregroundColor: prTinta,
              padding: const EdgeInsets.symmetric(vertical: 14),
              side: BorderSide(color: prLinea, width: 1.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: Column(children: [Icon(icono, size: 26), const SizedBox(height: 6), Text(texto, style: const TextStyle(fontWeight: FontWeight.w700))]),
          ),
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Subir un documento', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: prTinta)),
            const SizedBox(height: 12),
            Text('¿Qué es?', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: prGris)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in widget.tipos)
                  ChoiceChip(label: Text(t.nombre), selected: _tipo == t.clave, onSelected: (_) => setState(() => _tipo = t.clave)),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                fuente('camara', Icons.photo_camera_outlined, 'Cámara'),
                const SizedBox(width: 8),
                fuente('galeria', Icons.photo_library_outlined, 'Galería'),
                const SizedBox(width: 8),
                fuente('archivo', Icons.description_outlined, 'Archivo'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Propuesta extends StatelessWidget {
  const _Propuesta({required this.p});

  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    return _Seccion(
      titulo: 'Propuesta: ${aTexto(p['cargo'])}',
      icono: Icons.question_answer_outlined,
      hijos: [
        if (aTexto(p['fecha']).isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Respondida el ${aTexto(p['fecha'])}', style: TextStyle(fontSize: 13, color: prGris))),
        for (final r in aListaDeMapas(p['respuestas']))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(aTexto(r['pregunta']), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: prGris)),
                SelectableText(aTexto(r['respuesta']), style: TextStyle(fontSize: 15, height: 1.35, color: prTinta)),
              ],
            ),
          ),
      ],
    );
  }
}

class _Notas extends StatelessWidget {
  const _Notas({required this.notas});

  final List<Map<String, dynamic>> notas;

  @override
  Widget build(BuildContext context) {
    return _Seccion(
      titulo: 'Notas (${notas.length})',
      icono: Icons.sticky_note_2_outlined,
      hijos: [
        for (final n in notas)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [aTexto(n['marca']), aTexto(n['fecha'])].where((t) => t.isNotEmpty).join(' · '),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: prTinta2),
                ),
                if (aTexto(n['texto']).isNotEmpty) SelectableText(aTexto(n['texto']), style: TextStyle(fontSize: 15, height: 1.4, color: prTinta)),
              ],
            ),
          ),
      ],
    );
  }
}
