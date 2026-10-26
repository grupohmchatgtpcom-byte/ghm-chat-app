import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
// Con prefijo: el editor trae su propia copia del panel de emojis y nombres como `Emoji` o `Category` chocarían con
// los de `emoji_picker_flutter`.
import 'package:pro_image_editor/pro_image_editor.dart' as editor;

/// El editor de fotos, como el de la web (dibujar, texto, recortar y girar, emojis), más filtros y desenfoque para
/// tapar un dato. Lo que sale es un JPG de 1600 px como mucho, el mismo tope con que la web achica las fotos antes de
/// subirlas (`ED_MAX`). Devuelve la ruta de la foto editada, o null si se cerró sin cambios.
Future<String?> editarFoto(BuildContext context, String ruta) async {
  Uint8List? hecha;
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (pantalla) => editor.ProImageEditor.file(
      File(ruta),
      configs: _configuracion,
      callbacks: editor.ProImageEditorCallbacks(
        onImageEditingComplete: (bytes) async {
          hecha = bytes;
        },
        // Lo llama al terminar y al cerrar sin cambios; sin esto el editor no se quita solo.
        onCloseEditor: (_) {
          if (Navigator.of(pantalla).canPop()) Navigator.of(pantalla).pop();
        },
      ),
    ),
  ));
  final bytes = hecha;
  if (bytes == null || bytes.isEmpty) return null;
  final dir = await getTemporaryDirectory();
  final destino = File('${dir.path}/foto-editada-${DateTime.now().millisecondsSinceEpoch}.jpg');
  await destino.writeAsBytes(bytes, flush: true);
  return destino.path;
}

/// La foto de perfil o de un grupo (26 oct 2026): el editor se abre directo en el RECORTE, redondo y cuadrado (1:1),
/// como Telegram; solo se puede girar. Sale un JPG de 720 px (el tamaño con que la guarda el servidor). Devuelve la
/// ruta de la foto recortada, o null si se cerró sin aceptar.
Future<String?> recortarFotoDePerfil(BuildContext context, String ruta) async {
  Uint8List? hecha;
  final llave = GlobalKey<editor.ProImageEditorState>();
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (pantalla) => editor.ProImageEditor.file(
      File(ruta),
      key: llave,
      configs: _configuracionPerfil,
      callbacks: editor.ProImageEditorCallbacks(
        onImageEditingComplete: (bytes) async {
          hecha = bytes;
        },
        onCloseEditor: (_) {
          if (Navigator.of(pantalla).canPop()) Navigator.of(pantalla).pop();
        },
        // Directo al recorte: es lo único que se hace con una foto de perfil.
        mainEditorCallbacks: editor.MainEditorCallbacks(onAfterViewInit: () => llave.currentState?.openCropRotateEditor()),
      ),
    ),
  ));
  final bytes = hecha;
  if (bytes == null || bytes.isEmpty) return null;
  final dir = await getTemporaryDirectory();
  final destino = File('${dir.path}/foto-perfil-${DateTime.now().millisecondsSinceEpoch}.jpg');
  await destino.writeAsBytes(bytes, flush: true);
  return destino.path;
}

const _configuracionPerfil = editor.ProImageEditorConfigs(
  i18n: _espanol,
  imageGeneration: editor.ImageGenerationConfigs(
    outputFormat: editor.OutputFormat.jpg,
    jpegQuality: 88,
    maxOutputSize: Size(720, 720),
  ),
  mainEditor: editor.MainEditorConfigs(tools: [editor.SubEditorMode.cropRotate]),
  cropRotateEditor: editor.CropRotateEditorConfigs(
    initAspectRatio: 1,
    aspectRatios: [editor.AspectRatioItem(text: '1:1', value: 1)],
    initialCropMode: editor.CropMode.oval,
    tools: [editor.CropRotateTool.rotate],
  ),
);

const _configuracion = editor.ProImageEditorConfigs(
  i18n: _espanol,
  imageGeneration: editor.ImageGenerationConfigs(
    outputFormat: editor.OutputFormat.jpg,
    jpegQuality: 85,
    maxOutputSize: Size(1600, 1600),
  ),
  mainEditor: editor.MainEditorConfigs(
    tools: [
      editor.SubEditorMode.paint,
      editor.SubEditorMode.text,
      editor.SubEditorMode.cropRotate,
      editor.SubEditorMode.emoji,
      editor.SubEditorMode.filter,
      editor.SubEditorMode.blur,
    ],
  ),
);

const _espanol = editor.I18n(
  cancel: 'Cancelar',
  undo: 'Deshacer',
  redo: 'Rehacer',
  done: 'Listo',
  remove: 'Quitar',
  doneLoadingMsg: 'Aplicando los cambios',
  importStateHistoryMsg: 'Abriendo el editor',
  layerInteraction: editor.I18nLayerInteraction(remove: 'Quitar', edit: 'Editar', rotateScale: 'Girar y escalar'),
  paintEditor: editor.I18nPaintEditor(
    moveAndZoom: 'Mover',
    bottomNavigationBarText: 'Dibujar',
    freestyle: 'Libre',
    freestyleArrowStart: 'Libre con flecha al inicio',
    freestyleArrowEnd: 'Libre con flecha al final',
    freestyleArrowStartEnd: 'Libre con flechas',
    arrow: 'Flecha',
    line: 'Línea',
    rectangle: 'Rectángulo',
    circle: 'Círculo',
    dashLine: 'Línea discontinua',
    dashDotLine: 'Línea de puntos',
    hexagon: 'Hexágono',
    polygon: 'Polígono',
    blur: 'Desenfocar',
    pixelate: 'Pixelar',
    lineWidth: 'Grosor',
    eraser: 'Borrador',
    toggleFill: 'Relleno',
    changeOpacity: 'Opacidad',
    undo: 'Deshacer',
    redo: 'Rehacer',
    done: 'Listo',
    back: 'Atrás',
    smallScreenMoreTooltip: 'Más',
    opacity: 'Opacidad',
    color: 'Color',
    strokeWidth: 'Grosor',
    fill: 'Relleno',
    cancel: 'Cancelar',
  ),
  textEditor: editor.I18nTextEditor(
    inputHintText: 'Escribe un texto',
    bottomNavigationBarText: 'Texto',
    back: 'Atrás',
    done: 'Listo',
    textAlign: 'Alinear',
    fontScale: 'Tamaño',
    backgroundMode: 'Fondo',
    smallScreenMoreTooltip: 'Más',
  ),
  cropRotateEditor: editor.I18nCropRotateEditor(
    bottomNavigationBarText: 'Recortar',
    rotate: 'Girar',
    flip: 'Voltear',
    ratio: 'Proporción',
    back: 'Atrás',
    done: 'Listo',
    cancel: 'Cancelar',
    undo: 'Deshacer',
    redo: 'Rehacer',
    smallScreenMoreTooltip: 'Más',
    reset: 'Restablecer',
  ),
  filterEditor: editor.I18nFilterEditor(bottomNavigationBarText: 'Filtros', back: 'Atrás', done: 'Listo'),
  blurEditor: editor.I18nBlurEditor(bottomNavigationBarText: 'Desenfoque', back: 'Atrás', done: 'Listo'),
  emojiEditor: editor.I18nEmojiEditor(
    bottomNavigationBarText: 'Emojis',
    search: 'Buscar',
    categoryRecent: 'Recientes',
    categorySmileys: 'Caras y personas',
    categoryAnimals: 'Animales y naturaleza',
    categoryFood: 'Comida y bebida',
    categoryActivities: 'Actividades',
    categoryTravel: 'Viajes y destinos',
    categoryObjects: 'Objetos',
    categorySymbols: 'Símbolos',
    categoryFlags: 'Banderas',
  ),
  various: editor.I18nVarious(
    loadingDialogMsg: 'Un momento…',
    closeEditorWarningTitle: '¿Salir del editor?',
    closeEditorWarningMessage: 'Se pierden los cambios que hiciste a la foto.',
    closeEditorWarningConfirmBtn: 'Salir',
    closeEditorWarningCancelBtn: 'Seguir editando',
  ),
);
