import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/auditoria_previa.dart';
import '../modelos/auditoria_previa.dart';
import '../modelos/mensaje.dart';
import 'apariencia.dart';
import 'selector_buscable.dart';
import 'tema.dart';

/// Banner que se pinta encima de una burbuja/ficha cuando tiene un registro de Auditoría previa.
class BannerAuditoriaPreviaBurbuja extends StatelessWidget {
  const BannerAuditoriaPreviaBurbuja({
    super.key,
    required this.auditoria,
    this.alTocar,
  });

  final AuditoriaPreviaMensaje auditoria;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final enAud = auditoria.enAuditoria;
    final fondo = enAud ? const Color(0xFFFEF2F2) : const Color(0xFFF0FDF4);
    final borde = enAud ? const Color(0xFFFCA5A5) : const Color(0xFF86EFAC);
    final acento = enAud ? const Color(0xFFB91C1C) : const Color(0xFF15803D);

    final contenido = Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borde, width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(enAud ? Icons.gpp_maybe_rounded : Icons.verified_user_rounded, size: 16, color: acento),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  enAud
                      ? 'EN AUDITORÍA PREVIA #${auditoria.id}'
                      : 'AUDITORÍA PREVIA APROBADA #${auditoria.id}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: acento,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              if (enAud)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: acento.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Bloqueado',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: acento),
                  ),
                ),
            ],
          ),
          if (auditoria.motivo.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              auditoria.motivo.trim(),
              style: TextStyle(fontSize: 12, color: pal.texto, height: 1.25),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 3),
          Text(
            enAud
                ? 'Acciones bloqueadas hasta aprobación de Presidencia${auditoria.enviadoPorNombre.isNotEmpty ? ' · Enviado por ${auditoria.enviadoPorNombre}' : ''}'
                : '${auditoria.aprobadaPorNombre != null ? 'Aprobada por ${auditoria.aprobadaPorNombre}' : 'Liberada por Presidencia'}${auditoria.notaAprobacion != null ? ' · ${auditoria.notaAprobacion}' : ''}',
            style: TextStyle(fontSize: 10.5, color: pal.gris, height: 1.2),
          ),
        ],
      ),
    );

    if (alTocar == null) return contenido;
    return InkWell(
      onTap: alTocar,
      borderRadius: BorderRadius.circular(10),
      child: contenido,
    );
  }
}

/// Hoja modal para enviar un mensaje/ficha del chat a Auditoría previa con prioridad y asignación opcional.
Future<AuditoriaPreviaMensaje?> mostrarModalEnviarAuditoriaPrevia(
  BuildContext context, {
  required Api api,
  required Mensaje mensaje,
}) {
  return showModalBottomSheet<AuditoriaPreviaMensaje>(
    context: context,
    isScrollControlled: true,
    backgroundColor: pal.fondo,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _HojaEnviarAuditoriaPrevia(api: api, mensaje: mensaje),
  );
}

class _HojaEnviarAuditoriaPrevia extends StatefulWidget {
  const _HojaEnviarAuditoriaPrevia({required this.api, required this.mensaje});

  final Api api;
  final Mensaje mensaje;

  @override
  State<_HojaEnviarAuditoriaPrevia> createState() => _HojaEnviarAuditoriaPreviaState();
}

class _HojaEnviarAuditoriaPreviaState extends State<_HojaEnviarAuditoriaPrevia> {
  final _motivo = TextEditingController();
  String _prioridad = 'alta';
  String _destinoTipo = '';
  int? _userId;
  int? _seccionId;
  DestinosAuditoriaPrevia? _destinos;
  bool _cargandoDestinos = true;
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargarDestinos();
  }

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  Future<void> _cargarDestinos() async {
    try {
      final d = await AuditoriaPreviaApi(widget.api).destinos();
      if (!mounted) return;
      setState(() {
        _destinos = d;
        _cargandoDestinos = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _cargandoDestinos = false);
    }
  }

  Future<void> _enviar() async {
    final motivo = _motivo.text.trim();
    if (motivo.isEmpty) {
      setState(() => _error = 'Indica el motivo por el cual se envía a Auditoría previa.');
      return;
    }
    if (_destinoTipo == 'persona' && (_userId == null || _userId! <= 0)) {
      setState(() => _error = 'Selecciona la persona asignada.');
      return;
    }
    if (_destinoTipo == 'departamento' && (_seccionId == null || _seccionId! <= 0)) {
      setState(() => _error = 'Selecciona el departamento asignado.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await AuditoriaPreviaApi(widget.api).enviar(
        mensajeId: widget.mensaje.id,
        motivo: motivo,
        prioridad: _prioridad,
        destinoTipo: _destinoTipo,
        asignadoUserId: _destinoTipo == 'persona' ? _userId : null,
        asignadoSeccionId: _destinoTipo == 'departamento' ? _seccionId : null,
      );
      if (!mounted) return;
      final estado = r.estado ??
          AuditoriaPreviaMensaje(
            id: 0,
            estado: 'en_auditoria',
            motivo: motivo,
            prioridad: _prioridad,
          );
      Navigator.of(context).pop(estado);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.of(context).viewInsets.bottom;
    final dest = _destinos;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 14, 16, 16 + insets),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(color: pal.borde, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Row(
              children: [
                const Icon(Icons.gpp_maybe_rounded, color: Color(0xFFB91C1C)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Enviar a Auditoría previa',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.texto),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'La ficha o soporte quedará bloqueado en el chat hasta la aprobación de Presidencia.',
              style: TextStyle(fontSize: 12.5, color: pal.gris),
            ),
            const SizedBox(height: 12),
            Text('Prioridad', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.texto)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final p in const [('alta', 'Alta'), ('media', 'Media'), ('baja', 'Baja')])
                  ChoiceChip(
                    label: Text(p.$2),
                    selected: _prioridad == p.$1,
                    onSelected: _enviando ? null : (_) => setState(() => _prioridad = p.$1),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Asignar a (opcional)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.texto)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final d in const [('', 'Sin asignar'), ('persona', 'Persona'), ('departamento', 'Departamento')])
                  ChoiceChip(
                    label: Text(d.$2),
                    selected: _destinoTipo == d.$1,
                    onSelected: _enviando
                        ? null
                        : (_) => setState(() {
                              _destinoTipo = d.$1;
                              _userId = null;
                              _seccionId = null;
                            }),
                  ),
              ],
            ),
            if (_destinoTipo == 'persona') ...[
              const SizedBox(height: 8),
              if (_cargandoDestinos)
                const LinearProgressIndicator()
              else
                SelectorBuscable<int>(
                  valor: _userId,
                  hintTexto: 'Seleccionar persona…',
                  tituloHoja: 'Asignar a persona',
                  opciones: [
                    for (final u in dest?.usuarios ?? const <DestinoPersonaAuditoria>[]) (u.id, u.nombre),
                  ],
                  alElegir: (id) => setState(() => _userId = id),
                ),
            ],
            if (_destinoTipo == 'departamento') ...[
              const SizedBox(height: 8),
              if (_cargandoDestinos)
                const LinearProgressIndicator()
              else
                SelectorBuscable<int>(
                  valor: _seccionId,
                  hintTexto: 'Seleccionar departamento…',
                  tituloHoja: 'Asignar a departamento',
                  opciones: [
                    for (final s in dest?.secciones ?? const <DestinoSeccionAuditoria>[])
                      (s.id, '${s.nombre}${s.responsablesCount > 0 ? ' (${s.responsablesCount})' : ''}'),
                  ],
                  alElegir: (id) => setState(() => _seccionId = id),
                ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _motivo,
              maxLines: 3,
              enabled: !_enviando,
              decoration: const InputDecoration(
                labelText: 'Motivo de la auditoría *',
                hintText: 'Explica qué observación o validación se requiere…',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12.5)),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C)),
                onPressed: _enviando ? null : _enviar,
                icon: _enviando
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.gpp_maybe_rounded, size: 18),
                label: Text(_enviando ? 'Enviando…' : 'Enviar a Auditoría previa'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Diálogo para reportar solución, comentar o aprobar un caso de Auditoría previa.
Future<String?> mostrarDialogoNotaAuditoria(
  BuildContext context, {
  required String titulo,
  required String etiquetaBoton,
  String hint = 'Escribe el detalle…',
  bool obligatoria = true,
  Color colorBoton = azulPrimario,
}) async {
  final ctrl = TextEditingController();
  String? err;
  final res = await showDialog<String>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setD) => AlertDialog(
        title: Text(titulo),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              maxLines: 3,
              autofocus: true,
              decoration: InputDecoration(
                hintText: hint,
                border: const OutlineInputBorder(),
              ),
            ),
            if (err != null) ...[
              const SizedBox(height: 6),
              Text(err!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12)),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colorBoton),
            onPressed: () {
              final t = ctrl.text.trim();
              if (obligatoria && t.isEmpty) {
                setD(() => err = 'Este campo es obligatorio.');
                return;
              }
              Navigator.pop(d, t);
            },
            child: Text(etiquetaBoton),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
  return res;
}
