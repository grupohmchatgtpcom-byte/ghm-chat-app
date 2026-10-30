import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../pantallas/cobro.dart' show cobAmbar, cobAmbarT, cobRojo, cobRojoT, cobTexto;
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'tema.dart';

/// La solicitud de eliminación de un DESCUENTO, o de un COBRO todavía registrado, de CxC2 (28 y 30 oct 2026,
/// `zonaEliminacion` de `public/chat-cobro.js`): quien lo pidió la pide con su motivo y CxC (`cxc2.aprobar_eliminacion`)
/// la aprueba o la rechaza. Un cobro verificado o procesado, o una nota, no: a esos el servidor les manda
/// `puede_solicitar` y `puede_resolver` en false. Quién puede qué lo dice el servidor en `eliminacion`
/// (`App\Cxc2\EliminacionCobro::paraLasFichas`), y qué es en `que` (`cobro` o `descuento`); aquí solo se pinta y se manda.
Map<String, ({String titulo, String pista, String boton, int minimo, bool peligro})> _modosDe(String que) => {
      'solicitar': (titulo: 'Solicitar eliminación', pista: '¿Por qué hay que eliminar este $que?', boton: 'Enviar a CxC', minimo: 5, peligro: false),
      'aprobar': (titulo: 'Aprobar y eliminar el $que', pista: 'Nota para el vendedor (opcional)', boton: 'Eliminar el $que', minimo: 0, peligro: true),
      'rechazar': (titulo: 'No eliminar', pista: '¿Por qué no se elimina?', boton: 'Responder', minimo: 3, peligro: false),
    };

/// Manda el paso (`solicitar`, `aprobar` o `rechazar`) a `ajax/cobro` y devuelve lo que dijo el servidor con la ficha al
/// día; la de un cobro que se acaba de borrar trae `existe: false`. Un 422/403/404 llega como [ApiError] con su texto.
Future<({String msg, Map<String, dynamic> cobro})> enviarEliminacionCobro(Api api, String modo, int id, String texto) async {
  final r = exigirExito(await api.post('/ajax/cobro', {'accion': '${modo}_eliminacion', 'id': '$id', 'texto': texto}));
  return (msg: txt(r, 'msg'), cobro: aMapa(r['cobro']));
}

/// Lo que dice la ficha de un cobro que se eliminó a pedido de alguien (`textoEliminado` de la web); vacío si no fue así.
String textoCobroEliminado(Map<String, dynamic> s) {
  final u = aMapa(aMapa(s['eliminacion'])['ultima']);
  if (txt(u, 'estado') != 'aprobada') return '';
  final quien = 'Se eliminó a pedido de ${txt(u, 'por')}'
      '${txt(u, 'resolvio').isEmpty ? '' : '; lo aprobó ${txt(u, 'resolvio')}'}'
      '${txt(u, 'fecha').isEmpty ? '' : ' · ${fechaErp(txt(u, 'fecha'))}'}';
  // La hora ya acaba en «p. m.»: sin otro punto detrás.
  return '$quien${quien.endsWith('.') ? '' : '.'}${txt(u, 'motivo').isEmpty ? '' : ' «${txt(u, 'motivo')}»'}';
}

/// Los avisos y los botones de la eliminación, en la ficha del cobro y en su detalle. Sin nada que enseñar, no ocupa.
class ZonaEliminacionCobro extends StatefulWidget {
  const ZonaEliminacionCobro({super.key, required this.api, required this.id, required this.eliminacion, required this.alResponder});

  final Api api;
  final int id;
  final Map<String, dynamic> eliminacion;

  /// Con la ficha al día que devolvió el servidor, para repintar sin otra vuelta.
  final ValueChanged<Map<String, dynamic>> alResponder;

  @override
  State<ZonaEliminacionCobro> createState() => _ZonaEliminacionCobroState();
}

class _ZonaEliminacionCobroState extends State<ZonaEliminacionCobro> {
  bool _enviando = false;

  /// Qué se elimina, como lo dice el servidor (uno de antes no lo manda: entonces era siempre un descuento).
  String get _que => txt(widget.eliminacion, 'que') == 'cobro' ? 'cobro' : 'descuento';

  /// Quien aprueba tiene que saber antes lo que pasa al borrar (lo mismo que avisa CxC2).
  List<String> get _avisosAlAprobar => [
        if (aBool(widget.eliminacion['procesado'])) 'Está procesado: al eliminarlo se quita de la factura y esta vuelve a deber ese monto.',
        if (aInt(widget.eliminacion['en_cierre']) > 0)
          'Está en el cierre de cobranza #${aInt(widget.eliminacion['en_cierre'])}: eliminarlo no cambia ese cierre. Avisa a Administración.',
      ];

  Future<void> _abrir(String modo) async {
    final texto = await showDialog<String>(
      context: context,
      builder: (_) => _DialogoEliminacion(modo: _modosDe(_que)[modo]!, avisos: modo == 'aprobar' ? _avisosAlAprobar : const []),
    );
    if (texto == null || !mounted) return;
    final mensajero = ScaffoldMessenger.maybeOf(context);
    setState(() => _enviando = true);
    try {
      final r = await enviarEliminacionCobro(widget.api, modo, widget.id, texto);
      mensajero
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('✅ ${r.msg.isEmpty ? 'Listo.' : r.msg}')));
      if (mounted) setState(() => _enviando = false);
      widget.alResponder(r.cobro);
    } on ApiError catch (e) {
      mensajero
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('⚠️ ${e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje}'),
          backgroundColor: const Color(0xFF991B1B),
        ));
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.eliminacion;
    final pendiente = e['pendiente'] is Map ? aMapa(e['pendiente']) : null;
    final ultima = e['ultima'] is Map ? aMapa(e['ultima']) : null;
    final resuelve = pendiente != null && aBool(e['puede_resolver']);
    final hijos = <Widget>[
      if (pendiente != null)
        _Aviso(
          icono: Icons.delete_outline_rounded,
          fondo: cobAmbarT,
          letra: cobAmbar,
          child: Text.rich(TextSpan(children: [
            const TextSpan(text: 'Eliminación pedida', style: TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: ' por ${txt(pendiente, 'por')}${txt(pendiente, 'fecha').isEmpty ? '' : ' · ${fechaErp(txt(pendiente, 'fecha'))}'}'),
            if (txt(pendiente, 'motivo').isNotEmpty) TextSpan(text: '\n«${txt(pendiente, 'motivo')}»'),
            if (!resuelve) const TextSpan(text: '\nEsperando la respuesta de CxC.', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
          ])),
        ),
      if (resuelve) ...[
        if (aBool(e['procesado']))
          _Aviso(icono: Icons.warning_amber_rounded, fondo: cobRojoT, letra: cobRojo, child: Text(_avisosAlAprobar.first)),
        if (aInt(e['en_cierre']) > 0) _Aviso(icono: Icons.warning_amber_rounded, fondo: cobAmbarT, letra: cobAmbar, child: Text(_avisosAlAprobar.last)),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _Boton(icono: Icons.delete_outline_rounded, texto: 'Aprobar y eliminar', peligro: true, alTocar: _enviando ? null : () => _abrir('aprobar')),
          _Boton(texto: 'No eliminar', alTocar: _enviando ? null : () => _abrir('rechazar')),
        ]),
      ] else if (pendiente == null && ultima != null && txt(ultima, 'estado') == 'rechazada')
        Text(
          'No se eliminó${txt(ultima, 'resolvio').isEmpty ? '' : ' (${txt(ultima, 'resolvio')})'}${txt(ultima, 'nota').isEmpty ? '' : ': «${txt(ultima, 'nota')}»'}',
          style: TextStyle(fontSize: 13, height: 1.4, color: pal.nocturno ? pal.tinta2 : cobTexto),
        ),
      if (aBool(e['puede_solicitar']))
        Align(
          alignment: Alignment.centerLeft,
          child: _Boton(icono: Icons.delete_outline_rounded, texto: 'Solicitar eliminación', alTocar: _enviando ? null : () => _abrir('solicitar')),
        ),
    ];
    if (hijos.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < hijos.length; i++) ...[if (i > 0) const SizedBox(height: 6), hijos[i]],
        ],
      ),
    );
  }
}

/// El motivo o la nota, con su mínimo de letras (el mismo que exige el servidor); quien aprueba ve antes sus avisos.
class _DialogoEliminacion extends StatefulWidget {
  const _DialogoEliminacion({required this.modo, required this.avisos});

  final ({String titulo, String pista, String boton, int minimo, bool peligro}) modo;
  final List<String> avisos;

  @override
  State<_DialogoEliminacion> createState() => _DialogoEliminacionState();
}

class _DialogoEliminacionState extends State<_DialogoEliminacion> {
  final _campo = TextEditingController();

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.modo;
    final listo = _campo.text.trim().length >= m.minimo;
    return AlertDialog(
      title: Text(m.titulo),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final a in widget.avisos) ...[
              _Aviso(icono: Icons.warning_amber_rounded, fondo: cobRojoT, letra: cobRojo, child: Text(a)),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _campo,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(hintText: m.pista, border: const OutlineInputBorder()),
            ),
            if (m.minimo > 0 && !listo)
              Text('Escribe el motivo (al menos ${m.minimo} letras).', style: TextStyle(fontSize: 12.5, color: pal.gris)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          style: m.peligro ? FilledButton.styleFrom(backgroundColor: cobRojo, foregroundColor: Colors.white) : null,
          onPressed: listo ? () => Navigator.of(context).pop(_campo.text.trim()) : null,
          child: Text(m.boton),
        ),
      ],
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.icono, required this.fondo, required this.letra, required this.child});

  final IconData icono;
  final Color fondo;
  final Color letra;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 18, color: pal.oscuro(letra)),
          const SizedBox(width: 8),
          Expanded(
            child: DefaultTextStyle.merge(
              style: TextStyle(fontSize: 13, height: 1.4, fontWeight: FontWeight.w600, color: pal.oscuro(letra)),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

/// Como los botones de la ficha del cobro; el de borrar, en rojo.
class _Boton extends StatelessWidget {
  const _Boton({this.icono, required this.texto, required this.alTocar, this.peligro = false});

  final IconData? icono;
  final String texto;
  final VoidCallback? alTocar;
  final bool peligro;

  @override
  Widget build(BuildContext context) {
    final letra = pal.oscuro(peligro ? cobRojo : azulGhm);
    return Opacity(
      opacity: alTocar == null ? 0.55 : 1,
      child: Material(
        color: pal.claro(peligro ? cobRojoT : const Color(0xFFF4F6FA)),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icono != null) ...[Icon(icono, size: 15, color: letra), const SizedBox(width: 6)],
                  Flexible(child: Text(texto, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: letra))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
