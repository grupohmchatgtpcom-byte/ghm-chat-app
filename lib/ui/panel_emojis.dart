import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';

import 'apariencia.dart';

/// El panel de emojis, como el de Telegram en la web (16 oct 2026): las categorías arriba, los usados hace poco
/// primero, el tono de piel manteniendo un emoji y un buscador con los nombres en español. En la conversación ocupa el
/// sitio del teclado ([controlador] = la caja de escribir: inserta donde está el cursor y borra con su tecla).
class PanelEmojis extends StatelessWidget {
  const PanelEmojis({super.key, this.controlador, this.alElegir, this.alto = 280, this.conBorrar = true});

  final TextEditingController? controlador;
  final void Function(String emoji)? alElegir;
  final double alto;

  /// La tecla de borrar abajo a la derecha: en la caja de escribir sí, al reaccionar no.
  final bool conBorrar;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: alto,
      child: EmojiPicker(
        textEditingController: controlador,
        onEmojiSelected: alElegir == null ? null : (categoria, emoji) => alElegir!(emoji.emoji),
        config: Config(
          height: alto,
          locale: const Locale('es'),
          checkPlatformCompatibility: true,
          emojiViewConfig: EmojiViewConfig(
            columns: 8,
            emojiSizeMax: 30,
            backgroundColor: pal.tarjeta,
            recentsLimit: 32,
            noRecents: Text('Aquí salen los que más usas', style: TextStyle(fontSize: 14, color: pal.gris)),
          ),
          skinToneConfig: SkinToneConfig(dialogBackgroundColor: Colors.white, indicatorColor: pal.gris2),
          categoryViewConfig: CategoryViewConfig(
            backgroundColor: pal.superficie,
            indicatorColor: pal.azulPrimario,
            iconColor: pal.gris2,
            iconColorSelected: pal.azulPrimario,
            backspaceColor: pal.azulPrimario,
            dividerColor: pal.borde,
          ),
          bottomActionBarConfig: BottomActionBarConfig(
            backgroundColor: pal.superficie,
            buttonColor: pal.superficie,
            buttonIconColor: pal.gris,
            showBackspaceButton: conBorrar,
          ),
          searchViewConfig: SearchViewConfig(backgroundColor: pal.superficie, buttonIconColor: pal.gris, hintText: 'Buscar emoji'),
        ),
      ),
    );
  }
}

/// Todos los emojis para reaccionar (la «⌄» de la barra rápida, como Telegram). Devuelve el elegido, o null.
Future<String?> elegirEmojiParaReaccionar(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => SafeArea(
      top: false,
      child: PanelEmojis(alto: 360, conBorrar: false, alElegir: (e) => Navigator.of(hoja).pop(e)),
    ),
  );
}
