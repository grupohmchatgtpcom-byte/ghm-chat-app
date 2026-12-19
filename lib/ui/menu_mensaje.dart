import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../api/archivos.dart';
import '../estado/conversacion_estado.dart';
import '../modelos/conversacion.dart';
import '../modelos/mensaje.dart';
import '../modelos/ubicacion.dart';
import '../pantallas/auditoria_previa.dart';
import '../pantallas/info_mensaje.dart';
import '../pantallas/reenviar.dart';
import 'auditoria_previa_ui.dart';
import 'compartir_contenido.dart';
import 'panel_emojis.dart';
import 'tema.dart';
import 'texto_con_formato.dart';
import 'apariencia.dart';

/// La barra rápida de reacciones, la misma de la web. La «⌄» abre todos los emojis (fase 3).
const reaccionesRapidas = ['👍', '❤️', '✅', '❗', '🔥', '😂', '🙏'];

/// El menú de un mensaje (pulsación larga), como la PWA: la barra de reacciones en una pastilla blanca y, debajo,
/// una tarjeta con «Info. del mensaje», responder, reaccionar, reenviar, fijar, copiar y —si el rol administra el
/// chat— eliminar. Se ancla a la burbuja ([ancla]): debajo si cabe, si no encima. Sin ancla, abajo en el centro.
Future<void> mostrarMenuMensaje(
  BuildContext context, {
  required Mensaje mensaje,
  required ConversacionEstado estado,
  required bool puedeBorrar,
  required List<Conversacion> destinos,
  Archivos? archivos,
  Rect? ancla,
  Api? api,
  bool puedeAuditoriaPrevia = false,
  bool puedeVerAuditoriaPrevia = false,
}) async {
  final m = mensaje;
  if (m.esProvisional || m.esSistema || m.esEliminado) return;
  final mensajero = ScaffoldMessenger.of(context);
  final navegador = Navigator.of(context);
  void avisar(String? error, [String? bien]) {
    if (error != null) {
      mensajero.showSnackBar(SnackBar(content: Text(error)));
    } else if (bien != null) {
      mensajero.showSnackBar(SnackBar(content: Text(bien), duration: const Duration(seconds: 2)));
    }
  }

  final mia = m.reacciones.where((r) => r.esMio).map((r) => r.emoji).firstOrNull;
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Cerrar el menú',
    barrierColor: const Color(0x33000000),
    transitionDuration: const Duration(milliseconds: 140),
    transitionBuilder: (context, animacion, secundaria, hijo) => FadeTransition(
      opacity: CurvedAnimation(parent: animacion, curve: Curves.easeOut),
      child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(CurvedAnimation(parent: animacion, curve: Curves.easeOut)), child: hijo),
    ),
    pageBuilder: (dialogo, animacion, secundaria) {
      void cerrar() => Navigator.of(dialogo).pop();
      final opciones = <_Opcion>[
        _Opcion('ℹ️', 'Info. del mensaje', () {
          cerrar();
          mostrarInfoMensaje(context, mensaje: m, estado: estado);
        }),
        _Opcion('↩️', 'Responder', () {
          cerrar();
          estado.responderA(m);
        }),
        // Editar, como WhatsApp (27 oct 2026): un texto mío, hasta 10 minutos después de que otro lo vio.
        if (m.sePuedeEditar())
          _Opcion('✏️', 'Editar', () {
            cerrar();
            estado.editar(m);
          }),
        _Opcion('↪️', 'Reenviar', () {
          cerrar();
          navegador.push(MaterialPageRoute<void>(
            builder: (_) => ReenviarPantalla(conversaciones: destinos, alReenviar: (ids) => estado.reenviar(m, ids)),
          ));
        }),
        _Opcion('📤', 'Compartir', () {
          cerrar();
          CompartirContenido.compartirMensaje(context, m, archivos: archivos);
        }),
        if (!estado.miVistaRestringida)
          _Opcion('📌', m.fijado ? 'Desfijar' : 'Fijar', () async {
            cerrar();
            avisar(await estado.fijar(m));
          }),
        if (m.tipo != 'accion')
          _Opcion('📋', 'Copiar', () async {
            cerrar();
            // Una ubicación deja su dirección y el enlace del mapa (14 nov 2026), lo que sirve pegado en cualquier lado.
            await Clipboard.setData(ClipboardData(text: DatosUbicacion.deMensaje(m)?.textoParaCopiar ?? sinFormato(m.resumen)));
            avisar(null, 'Copiado');
          }),
        if (api != null && m.enAuditoriaPrevia && puedeVerAuditoriaPrevia)
          _Opcion('🛡️', 'Ver auditoría previa', () {
            cerrar();
            navegador.push(MaterialPageRoute<void>(
              builder: (_) => AuditoriaPreviaPantalla(
                api: api,
                auditoriaInicialId: m.auditoriaPrevia?.id,
              ),
            ));
          }),
        if (api != null && !m.enAuditoriaPrevia && puedeAuditoriaPrevia)
          _Opcion('🛡️', 'Auditoría previa', () async {
            cerrar();
            final res = await mostrarModalEnviarAuditoriaPrevia(context, api: api, mensaje: m);
            if (res != null) {
              estado.marcarAuditoriaPrevia(m.id, res);
              avisar(null, 'Enviado a Auditoría previa.');
            }
          }),
        if (puedeBorrar)
          _Opcion('🗑️', 'Eliminar para todos', () async {
            cerrar();
            final ok = await showDialog<bool>(
              context: context,
              builder: (d) => AlertDialog(
                title: const Text('¿Eliminar este mensaje?'),
                content: const Text('Se borra para todos los del chat.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
                  FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Eliminar')),
                ],
              ),
            );
            if (ok == true) avisar(await estado.eliminar(m));
          }, peligro: true),
      ];
      return _PanelDelMenu(
        ancla: ancla,
        alDerecha: m.esMio,
        reacciones: _BarraReacciones(
          elegida: mia,
          alElegir: (e) async {
            cerrar();
            avisar(await estado.reaccionar(m, e));
          },
          alMas: () async {
            cerrar();
            final e = await elegirEmojiParaReaccionar(context);
            if (e != null) avisar(await estado.reaccionar(m, e));
          },
        ),
        opciones: opciones,
      );
    },
  );
}

class _Opcion {
  _Opcion(this.icono, this.texto, this.alTocar, {this.peligro = false});

  final String icono;
  final String texto;
  final VoidCallback alTocar;
  final bool peligro;
}

/// Coloca la barra de reacciones y la tarjeta junto a la burbuja, dentro de la pantalla.
class _PanelDelMenu extends StatelessWidget {
  const _PanelDelMenu({required this.ancla, required this.alDerecha, required this.reacciones, required this.opciones});

  final Rect? ancla;
  final bool alDerecha;
  final Widget reacciones;
  final List<_Opcion> opciones;

  static const _altoBarra = 56.0;
  static const _altoOpcion = 46.0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final pantalla = mq.size;
    final arriba = mq.padding.top + 8;
    final abajo = pantalla.height - mq.padding.bottom - 8;
    final altoPanel = _altoBarra + 8 + opciones.length * _altoOpcion + 12;
    final anchoTarjeta = min(260.0, pantalla.width - 24);

    final contenido = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alDerecha ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        reacciones,
        const SizedBox(height: 8),
        _Tarjeta(
          ancho: anchoTarjeta,
          radio: 16,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final o in opciones)
                  InkWell(
                    onTap: o.alTocar,
                    child: SizedBox(
                      height: _altoOpcion,
                      child: Row(
                        children: [
                          const SizedBox(width: 18),
                          SizedBox(width: 26, child: Text(o.icono, style: const TextStyle(fontSize: 18))),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(o.texto,
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: o.peligro ? pal.oscuro(Color(0xFFB91C1C)) : pal.tinta)),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );

    final a = ancla;
    double? top;
    double? bottom;
    if (a == null || a == Rect.zero) {
      bottom = mq.padding.bottom + 24;
    } else if (a.bottom + 6 + altoPanel <= abajo) {
      top = a.bottom + 6;
    } else if (a.top - 6 - altoPanel >= arriba) {
      bottom = pantalla.height - a.top + 6;
    } else {
      top = max(arriba, (pantalla.height - altoPanel) / 2);
    }
    final sinAncla = a == null || a == Rect.zero;
    // `showGeneralDialog` no pone un Material debajo, como sí hacen las hojas y los diálogos: sin él, cada InkWell
    // del menú revienta («No Material widget found») y en el teléfono sale la pantalla gris.
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned(
            top: top,
            bottom: bottom,
            left: sinAncla ? 12 : (alDerecha ? null : 12),
            right: sinAncla ? 12 : (alDerecha ? 12 : null),
            child: sinAncla ? Center(child: contenido) : contenido,
          ),
        ],
      ),
    );
  }
}

/// Una tarjeta blanca con sombra cuyo fondo es un Material, para que el toque de cada opción se vea encima del
/// blanco y no por debajo.
class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.radio, required this.child, this.ancho, this.anchoMaximo});

  final double radio;
  final Widget child;
  final double? ancho;
  final double? anchoMaximo;

  @override
  Widget build(BuildContext context) {
    final maximo = anchoMaximo;
    return Container(
      width: ancho,
      constraints: maximo == null ? null : BoxConstraints(maxWidth: maximo),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(radio), boxShadow: sombraSuave),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(radio),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// La pastilla blanca con las reacciones rápidas y el «⌄» que abre todos los emojis.
class _BarraReacciones extends StatelessWidget {
  const _BarraReacciones({required this.elegida, required this.alElegir, required this.alMas});

  final String? elegida;
  final void Function(String emoji) alElegir;
  final VoidCallback alMas;

  Widget _emoji(String e) => InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => alElegir(e),
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: elegida == e ? pal.claro(Color(0xFFDBEAFE)) : null, shape: BoxShape.circle),
          child: Text(e, style: const TextStyle(fontSize: 25)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.of(context).size.width - 24;
    final propia = elegida != null && !reaccionesRapidas.contains(elegida) ? elegida : null;
    return _Tarjeta(
      anchoMaximo: ancho,
      radio: 28,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in reaccionesRapidas) _emoji(e),
              // La mía, si no es de las rápidas: tocarla la quita.
              if (propia != null) _emoji(propia),
              const SizedBox(width: 2),
              InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: alMas,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: pal.claro(Color(0xFFF1F5F9)), shape: BoxShape.circle),
                  child: Icon(Icons.keyboard_arrow_down_rounded, color: pal.tinta2, semanticLabel: 'Más reacciones'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
