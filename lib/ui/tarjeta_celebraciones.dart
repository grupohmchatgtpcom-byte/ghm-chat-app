import 'package:flutter/material.dart';

import '../estado/celebraciones_estado.dart';
import 'apariencia.dart';
import 'avatar.dart';

/// La tarjeta de cumpleaños y aniversarios de arriba de la lista de chats (29 oct 2026), como la de Telegram: el
/// avatar, «¡Hoy es el cumpleaños de Ana! 🎂» con el nombre en azul, qué hacer debajo y la X. Con una sola persona que
/// tiene chat, tocarla abre su chat ([alFelicitar]); con varias, o sin chat, la lista ([alVer]).
class TarjetaCelebraciones extends StatelessWidget {
  const TarjetaCelebraciones({
    super.key,
    required this.celebraciones,
    required this.alFelicitar,
    required this.alVer,
    required this.alCerrar,
  });

  final List<Celebracion> celebraciones;
  final ValueChanged<Celebracion> alFelicitar;
  final VoidCallback alVer;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) {
    // Una persona puede cumplir años y aniversario el mismo día: se cuentan personas, no celebraciones.
    final personas = <int, List<Celebracion>>{};
    for (final c in celebraciones) {
      (personas[c.colaboradorId] ??= []).add(c);
    }
    final primera = celebraciones.first;
    final suya = personas[primera.colaboradorId]!;
    final sola = personas.length == 1;
    final cumple = suya.any((c) => c.esCumpleanos);
    final aniversario = suya.where((c) => !c.esCumpleanos).firstOrNull;
    final nombre = TextStyle(fontWeight: FontWeight.w700, color: pal.tgAzulTexto);

    final List<InlineSpan> frase;
    final String debajo;
    if (sola) {
      final anos = aniversario == null ? '' : '${aniversario.anos} ${aniversario.anos == 1 ? 'año' : 'años'} en la empresa';
      frase = cumple
          ? [
              const TextSpan(text: '¡Hoy es el cumpleaños de '),
              TextSpan(text: primera.nombre, style: nombre),
              TextSpan(text: aniversario == null ? '! 🎂' : ' y cumple $anos! 🎂'),
            ]
          : [
              const TextSpan(text: '¡Hoy '),
              TextSpan(text: primera.nombre, style: nombre),
              TextSpan(text: ' cumple $anos! 🏅'),
            ];
      debajo = primera.usuarioId > 0 ? 'Envíale un mensaje.' : primera.cargo;
    } else {
      final todosCumplen = celebraciones.every((c) => c.esCumpleanos);
      final otra = personas.length == 2 ? personas.values.elementAt(1).first.nombre : null;
      frase = [
        TextSpan(text: todosCumplen ? '¡Hoy cumplen años ' : '¡Hoy celebran '),
        TextSpan(text: primera.nombre, style: nombre),
        const TextSpan(text: ' y '),
        if (otra != null) TextSpan(text: otra, style: nombre) else TextSpan(text: '${personas.length - 1} más'),
        TextSpan(text: todosCumplen ? '! 🎂' : '! 🎉'),
      ];
      debajo = 'Toca para felicitarlos.';
    }
    final abreSuChat = sola && primera.usuarioId > 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Material(
        color: pal.tarjeta,
        elevation: 0,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: abreSuChat ? () => alFelicitar(primera) : alVer,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: pal.borde),
            ),
            padding: const EdgeInsets.fromLTRB(10, 9, 4, 9),
            child: Row(
              children: [
                _Avatares(personas: [for (final l in personas.values.take(2)) l.first]),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text.rich(
                        TextSpan(children: frase),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, color: pal.tinta, height: 1.25),
                      ),
                      if (debajo.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(debajo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.gris)),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar hasta mañana',
                  onPressed: alCerrar,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close_rounded, size: 20, color: pal.tgIconoGris),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Uno o dos avatares, el segundo asomando detrás del primero.
class _Avatares extends StatelessWidget {
  const _Avatares({required this.personas});

  final List<Celebracion> personas;

  static Widget _de(Celebracion c) => Avatar(
        id: c.usuarioId > 0 ? c.usuarioId : c.colaboradorId,
        titulo: c.nombre,
        radio: 18,
        foto: c.foto.isEmpty ? null : c.foto,
        usuarioId: c.usuarioId > 0 ? c.usuarioId : null,
      );

  @override
  Widget build(BuildContext context) {
    if (personas.length < 2) return _de(personas.first);
    return SizedBox(
      width: 50,
      height: 36,
      child: Stack(
        children: [
          Positioned(left: 14, child: _de(personas[1])),
          // El de delante, con un aro del color de la tarjeta para separarlos.
          Container(
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: pal.tarjeta, width: 2)),
            child: _de(personas.first),
          ),
        ],
      ),
    );
  }
}

/// La lista de quienes celebran hoy, con «Felicitar» para quien tiene chat.
Future<void> verCelebraciones(BuildContext context, List<Celebracion> lista, ValueChanged<Celebracion> alFelicitar) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (hoja) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(hoja).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Hoy celebran', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: pal.tinta)),
            ),
            for (final c in lista)
              ListTile(
                leading: _Avatares._de(c),
                title: Text(c.nombre, style: TextStyle(color: pal.tinta, fontWeight: FontWeight.w600)),
                subtitle: Text(
                  '${c.esCumpleanos ? '🎂' : '🏅'} ${c.motivo}${c.cargo.isEmpty ? '' : ' · ${c.cargo}'}',
                  style: TextStyle(color: pal.gris),
                ),
                trailing: c.usuarioId > 0
                    ? TextButton(
                        onPressed: () {
                          Navigator.of(hoja).pop();
                          alFelicitar(c);
                        },
                        child: const Text('Felicitar'),
                      )
                    : null,
              ),
          ],
        ),
      ),
    ),
  );
}
