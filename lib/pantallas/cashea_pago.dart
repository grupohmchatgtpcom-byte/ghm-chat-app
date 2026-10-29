import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../estado/cashea_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import 'cashea.dart';

// «Registrar pago de Cashea» (quien tiene `cashea.pagos`), como la hoja del teléfono de la web: la fecha, los Bs y la
// tasa BCV (la del día llega sola), cuánto es en dólares, la referencia del banco, el soporte (obligatorio) y a qué
// semanas va, repartido solo de la más vieja a la más nueva. Debajo, siempre a la vista, lo que falta para guardar.
// El servidor lo valida todo otra vez (`App\Cashea\Pagos::registrar`); aquí solo se guía.

/// Abre la hoja del pago. Guardado, avisa abajo y pone la página al día (lo que debe Cashea y los pagos cambian).
Future<void> abrirPagoCashea(BuildContext context, CasheaEstado e) async {
  final msg = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // Arrastrarla hacia abajo la cerraría sin preguntar, con lo escrito: se cierra con su ✕, «Cancelar» o el «atrás».
    enableDrag: false,
    backgroundColor: czTarjeta,
    constraints: const BoxConstraints(maxWidth: 640),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (_) => PagoCasheaHoja(api: e.api, hoy: e.hoy, decimal: e.decimal, filtros: e.query()),
  );
  if (msg == null || !context.mounted) return;
  avisoCorto(context, msg);
  e.trasPagar();
}

/// Los montos como en una caja registradora: los dígitos entran por los céntimos, y el campo enseña «1.234,56». Así no
/// hay que adivinar si un punto es de miles o de decimales (el teclado pone uno u otro según el idioma).
class MascaraCz extends TextInputFormatter {
  MascaraCz(this.decimales);

  final int decimales;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue viejo, TextEditingValue nuevo) {
    final t = czDeEnteros(czDigitos(nuevo.text), decimales);
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

class PagoCasheaHoja extends StatefulWidget {
  const PagoCasheaHoja({super.key, required this.api, required this.hoy, required this.decimal, this.filtros = const {}, this.estado});

  final Api api;
  final String hoy;
  final String decimal;
  final Map<String, String> filtros;

  /// Solo para las pruebas: el formulario ya armado.
  final PagoCasheaEstado? estado;

  @override
  State<PagoCasheaHoja> createState() => _PagoCasheaHojaState();
}

class _PagoCasheaHojaState extends State<PagoCasheaHoja> {
  late final PagoCasheaEstado _e = widget.estado ?? PagoCasheaEstado(api: widget.api, hoy: widget.hoy, decimal: widget.decimal, filtros: widget.filtros);
  final _bs = TextEditingController();
  final _tasa = TextEditingController();
  final _ref = TextEditingController();
  final _nota = TextEditingController();
  List<TextEditingController> _rep = [];
  final _picker = ImagePicker();
  int _vez = -1;

  @override
  void initState() {
    super.initState();
    _bs.text = czDeEnteros(_e.bs, 2);
    _ref.text = _e.referencia;
    _nota.text = _e.nota;
    _sincronizar();
    _e.addListener(_alCambiar);
    if (widget.estado == null) _e.abrir();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    if (widget.estado == null) _e.dispose();
    for (final c in [_bs, _tasa, _ref, _nota, ..._rep]) {
      c.dispose();
    }
    super.dispose();
  }

  void _alCambiar() {
    if (!mounted) return;
    _sincronizar();
    setState(() {});
  }

  /// Lo que la app (no el teclado) cambió: la tasa que llegó y el reparto automático vuelven a los campos.
  void _sincronizar() {
    if (_rep.length != _e.reparto.length) {
      final viejos = _rep;
      _rep = [for (final _ in _e.reparto) TextEditingController()];
      _vez = -1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final c in viejos) {
          c.dispose();
        }
      });
    }
    if (_vez == _e.vezCampos) return;
    _vez = _e.vezCampos;
    _poner(_tasa, czDeEnteros(_e.tasa, 4));
    for (var i = 0; i < _rep.length; i++) {
      _poner(_rep[i], czDeEnteros(_e.reparto[i], 2));
    }
  }

  static void _poner(TextEditingController c, String t) {
    if (c.text != t) c.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }

  Future<void> _fecha() async {
    final hoy = czDia(_e.hoy) ?? DateTime.now();
    final actual = czDia(_e.fecha) ?? hoy;
    final d = await showDatePicker(context: context, firstDate: DateTime(2000), lastDate: hoy, initialDate: actual.isAfter(hoy) ? hoy : actual, helpText: 'Fecha del pago');
    if (d == null) return;
    _e.ponerFecha('${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
  }

  Future<void> _elegirSoporte() async {
    final que = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: czTarjeta,
      builder: (hoja) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (clave, icono, texto) in const [
              ('camara', Icons.photo_camera_outlined, 'Tomar una foto'),
              ('galeria', Icons.photo_library_outlined, 'Elegir de la galería'),
              ('pdf', Icons.picture_as_pdf_outlined, 'Elegir un PDF'),
            ])
              ListTile(
                leading: Icon(icono, color: czTinta),
                title: Text(texto, style: TextStyle(fontWeight: FontWeight.w700, color: czTinta)),
                onTap: () => Navigator.of(hoja).pop(clave),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (que == null || !mounted) return;
    try {
      File archivo;
      String nombre;
      if (que == 'pdf') {
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], allowMultiple: false);
        final f = r?.files.firstOrNull;
        if (f?.path == null) return;
        archivo = File(f!.path!);
        nombre = f.name.isEmpty ? 'soporte.pdf' : f.name;
      } else {
        // Achicada por Android antes de subir, como el resto de la app (1.600 px).
        final x = await _picker.pickImage(source: que == 'camara' ? ImageSource.camera : ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 75);
        if (x == null) return;
        archivo = File(x.path);
        final n = x.name.isNotEmpty ? x.name : x.path.split('/').last;
        nombre = n.contains('.') ? n : 'soporte.jpg';
      }
      final aviso = await _e.ponerSoporte(archivo, nombre);
      if (aviso != null && mounted) avisoCorto(context, aviso, mal: true);
    } on PlatformException {
      if (mounted) {
        avisoCorto(context, que == 'camara' ? 'No se pudo abrir la cámara.' : (que == 'pdf' ? 'No se pudo abrir el selector de archivos.' : 'No se pudo abrir la galería.'), mal: true);
      }
    }
  }

  Future<void> _guardar() async {
    FocusScope.of(context).unfocus();
    final msg = await _e.guardar();
    if (msg != null && mounted) Navigator.of(context).pop(msg);
  }

  Future<void> _alSalir() async {
    if (_e.enviando) return;
    final salir = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Salir sin guardar el pago?'),
        content: const Text('Lo que escribiste se pierde.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Seguir aquí')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Salir sin guardar')),
        ],
      ),
    );
    if (salir == true && mounted) Navigator.of(context).pop();
  }

  Widget _etiqueta(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: czTinta2)),
      );

  Widget _numero(TextEditingController c, {required Key llave, required int decimales, required String pista, required ValueChanged<int> alCambiar, bool mal = false}) {
    return TextField(
      key: llave,
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: [MascaraCz(decimales)],
      textAlign: TextAlign.right,
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: mal ? czRojo : czTinta, fontFeatures: const [FontFeature.tabularFigures()]),
      decoration: campoCz(pista: pista, mal: mal),
      onChanged: (t) => alCambiar(czDigitos(t)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final est = _e.estado;
    final error = _e.errorEnvio;
    final abajo = MediaQuery.paddingOf(context).bottom;
    final (fondo, letra) = error != null || est.mal
        ? (czRojoVelo, czRojo)
        : est.listo
            ? (czVerdeVelo, czVerde)
            : (czSuelo, czTinta2);
    return PopScope(
      canPop: !_e.escrito && !_e.enviando,
      onPopInvokedWithResult: (hecho, _) {
        if (!hecho) _alSalir();
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.92),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text('Registrar pago de Cashea', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.35, color: czTinta)),
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.of(context).maybePop(),
                      style: IconButton.styleFrom(backgroundColor: czSuelo, foregroundColor: czTinta),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _etiqueta('Fecha del pago'),
                      OutlinedButton.icon(
                        onPressed: _e.enviando ? null : _fecha,
                        icon: Icon(Icons.calendar_today_rounded, size: 18, color: czTinta2),
                        label: Text(czFechaLarga(_e.fecha), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: czTinta)),
                        style: OutlinedButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          minimumSize: const Size.fromHeight(48),
                          backgroundColor: czTarjeta,
                          side: BorderSide(color: czLinea, width: 1.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: MergeSemantics(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [_etiqueta('Monto en Bs'), _numero(_bs, llave: const Key('cz_bs'), decimales: 2, pista: '0,00', alCambiar: _e.ponerBs)],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: MergeSemantics(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [_etiqueta('Tasa BCV'), _numero(_tasa, llave: const Key('cz_tasa'), decimales: 4, pista: '0,0000', alCambiar: _e.ponerTasa)],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        decoration: BoxDecoration(color: czAmVelo, borderRadius: BorderRadius.circular(14)),
                        child: Text.rich(TextSpan(
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: czAmTexto),
                          children: [
                            const TextSpan(text: 'Son '),
                            TextSpan(text: czUsd(_e.total / 100), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: czTinta, letterSpacing: -0.4)),
                          ],
                        )),
                      ),
                      const SizedBox(height: 14),
                      MergeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _etiqueta('Referencia del banco'),
                            TextField(
                              key: const Key('cz_ref'),
                              controller: _ref,
                              maxLength: 80,
                              textCapitalization: TextCapitalization.characters,
                              autocorrect: false,
                              enableSuggestions: false,
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: czTinta),
                              decoration: campoCz(pista: 'El número de la transferencia'),
                              onChanged: _e.ponerReferencia,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _etiqueta('Soporte del pago'),
                      _BotonSoporte(soporte: _e.soporte, alTocar: _e.enviando ? null : _elegirSoporte),
                      const SizedBox(height: 16),
                      _etiqueta('¿A qué semanas va?'),
                      ..._reparto(),
                      const SizedBox(height: 14),
                      MergeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _etiqueta('Nota (opcional)'),
                            TextField(
                              controller: _nota,
                              maxLength: 500,
                              minLines: 2,
                              maxLines: 4,
                              style: TextStyle(fontSize: 15, color: czTinta),
                              decoration: campoCz(),
                              onChanged: _e.ponerNota,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Lo que falta para guardar, siempre a la vista, y los dos botones.
              Container(
                padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + abajo),
                decoration: BoxDecoration(color: czTarjeta, border: Border(top: BorderSide(color: czLinea))),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
                        decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(14)),
                        child: Text(error ?? est.texto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: letra, height: 1.35)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _e.enviando ? null : () => Navigator.of(context).maybePop(),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: czTinta,
                              backgroundColor: czSuelo,
                              minimumSize: const Size.fromHeight(48),
                              side: BorderSide(color: czLinea),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                            ),
                            child: const Text('Cancelar'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: _e.puedeGuardar ? _guardar : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: czTinta,
                              foregroundColor: czSobreTinta,
                              disabledBackgroundColor: czPista,
                              disabledForegroundColor: czGris,
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                            ),
                            child: _e.enviando
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2.2, color: czGris)),
                                      const SizedBox(width: 8),
                                      const Flexible(child: Text('Guardando…', maxLines: 1, overflow: TextOverflow.ellipsis)),
                                    ],
                                  )
                                : const Text('Guardar pago'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Las semanas con saldo, cada una con lo que le va; o por qué no hay ninguna.
  List<Widget> _reparto() {
    if (_e.cargandoSemanas) {
      return [Container(height: 64, decoration: BoxDecoration(color: czSuelo, borderRadius: BorderRadius.circular(14)))];
    }
    if (_e.errorSemanas != null) {
      return [
        Container(
          padding: const EdgeInsets.fromLTRB(13, 10, 8, 10),
          decoration: BoxDecoration(color: czRojoVelo, borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              Expanded(child: Text(_e.errorSemanas!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: czRojo))),
              TextButton(onPressed: _e.reintentarSemanas, style: TextButton.styleFrom(foregroundColor: czRojo), child: const Text('Reintentar')),
            ],
          ),
        ),
      ];
    }
    if (_e.semanas.isEmpty) {
      return [
        Container(
          padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
          decoration: BoxDecoration(color: czSuelo, borderRadius: BorderRadius.circular(14)),
          child: Text('Ninguna semana tiene saldo: ahora mismo Cashea no debe nada a qué aplicar un pago.', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: czTinta2)),
        ),
      ];
    }
    return [
      for (var i = 0; i < _e.semanas.length && i < _rep.length; i++) _filaReparto(i),
      if (_e.manual)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _e.repartirSolo,
            style: TextButton.styleFrom(foregroundColor: czTinta, textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, decoration: TextDecoration.underline)),
            child: const Text('Repartir de la semana más vieja a la más nueva'),
          ),
        ),
    ];
  }

  Widget _filaReparto(int i) {
    final s = _e.semanas[i];
    final estado = aMapa(s['estado']);
    final clave = aTexto(estado['clave']);
    final pasa = _e.reparto[i] > _e.saldoDe(i);
    final etiqueta = aTexto(s['etiqueta']);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(color: czSuelo, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(etiqueta, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: czTinta)),
                Text('Debe ${czUsd(s['saldo'])} · ${clave == 'vencida' ? 'vencida' : aTexto(estado['texto']).toLowerCase()}',
                    style: TextStyle(fontSize: 12, color: pasa ? czRojo : czGris)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 132,
            child: Semantics(
              label: 'Lo que va a la semana del $etiqueta',
              child: _numero(_rep[i], llave: Key('cz_rep_$i'), decimales: 2, pista: '0,00', mal: pasa, alCambiar: (v) => _e.ponerReparto(i, v)),
            ),
          ),
        ],
      ),
    );
  }
}

/// El soporte: la captura o el PDF. Elegido, su miniatura (o su nombre) y «toca para cambiarlo».
class _BotonSoporte extends StatelessWidget {
  const _BotonSoporte({required this.soporte, required this.alTocar});

  final SoporteCashea? soporte;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final s = soporte;
    final Widget icono;
    final String titulo;
    final String sub;
    if (s == null) {
      icono = Icon(Icons.photo_camera_outlined, size: 26, color: czTinta);
      titulo = 'Adjuntar la captura o el PDF';
      sub = 'Una foto de la transferencia sirve';
    } else if (s.pdf) {
      icono = Icon(Icons.picture_as_pdf_outlined, size: 26, color: czTinta);
      titulo = s.nombre;
      sub = 'Toca para cambiarlo';
    } else {
      icono = ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.file(s.archivo, width: 44, height: 44, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Icons.image_outlined, size: 26, color: czTinta)),
      );
      titulo = 'Soporte listo';
      sub = '${(s.bytes / 1024).round().clamp(1, 1 << 30)} KB · toca para cambiarlo';
    }
    return Material(
      color: s == null ? czSuelo : czTarjeta,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: s == null ? pal.claro(const Color(0xFFCFCEC5)) : czTinta, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(
              children: [
                icono,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: czTinta)),
                      Text(sub, style: TextStyle(fontSize: 12.5, color: czGris)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
