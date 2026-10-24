import 'package:flutter/material.dart';

import '../estado/chats_estado.dart';
import '../ui/ficha_comun.dart';
import '../ui/transiciones.dart';
import 'conversacion.dart';

/// Abre un chat por su número (el que devuelve `ajax/buscar_contactos` al «Escribirle» desde una ficha). Si la lista
/// todavía no lo tiene —es nuevo—, se pide otra vez.
Future<void> abrirConversacionPorId(BuildContext context, ChatsEstado chats, int id) async {
  var c = chats.conversaciones.where((x) => x.id == id).firstOrNull;
  if (c == null) {
    await chats.cargar();
    if (!context.mounted) return;
    c = chats.conversaciones.where((x) => x.id == id).firstOrNull;
  }
  if (c == null) {
    avisoCorto(context, 'No se encontró esa conversación.');
    return;
  }
  final conv = c;
  await Navigator.of(context).push(RutaChat<void>(builder: (_) => ConversacionPantalla(conversacion: conv, chats: chats)));
}
