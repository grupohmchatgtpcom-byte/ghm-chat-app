import 'dart:async';

import 'package:flutter/material.dart';

import '../config.dart';
import '../estado/campana_estado.dart';
import '../estado/chats_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/notificacion.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/fechas.dart';
import '../ui/ficha_comun.dart';
import 'comentarios.dart';
import 'devolucion_factura.dart';
import 'ficha_pedido.dart';
import 'proceso_devoluciones.dart';

/// La campana de la cabecera de Chats (app 0.9.7, 28 oct 2026), como la 🔔 del chat web: con los avisos sin leer en
/// una insignia roja, que se va cuando no queda ninguno.
class BotonCampana extends StatelessWidget {
  const BotonCampana({super.key, required this.campana, required this.alTocar});

  final CampanaEstado campana;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: campana,
      builder: (context, _) {
        final n = campana.noLeidas;
        return IconButton(
          tooltip: 'Notificaciones',
          onPressed: alTocar,
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(n > 0 ? Icons.notifications_rounded : Icons.notifications_none_rounded, color: pal.tgIconoGris, size: 25),
              if (n > 0)
                Positioned(
                  right: -7,
                  top: -6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444),
                      borderRadius: BorderRadius.circular(9),
                      // Recortada sobre la cabecera, como las insignias de Telegram.
                      border: Border.all(color: pal.fondo, width: 1.5),
                    ),
                    child: Text(n > 99 ? '99+' : '$n',
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, height: 1.1)),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// La lista de la campana: lo que le toca hacer a cada quien (pedidos por autorizar, cargas por verificar…), la más
/// nueva primero, con las que no ha leído resaltadas. Tocar una la marca como leída y lleva a donde diga
/// ([destinoDeAviso]): sus comentarios, la ficha del pedido o su página del sistema. «Marcar todas como leídas» arriba,
/// y abajo «Ver todas en el sistema» (la pantalla de notificaciones, con filtros), como el pie de la campana web.
class NotificacionesPantalla extends StatefulWidget {
  const NotificacionesPantalla({super.key, required this.campana, this.chats});

  final CampanaEstado campana;

  /// La lista de chats: dice si la ficha de un pedido está en un grupo mío.
  final ChatsEstado? chats;

  @override
  State<NotificacionesPantalla> createState() => _NotificacionesPantallaState();
}

class _NotificacionesPantallaState extends State<NotificacionesPantalla> {
  CampanaEstado get _c => widget.campana;

  @override
  void initState() {
    super.initState();
    _c.abierta = true;
    // Al abrirla se pide otra vez, como la web: lo que se ve es lo de ahora. Después del primer cuadro: avisar a la
    // campana de la cabecera en plena construcción de esta pantalla rompería el cuadro.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _c.cargar();
    });
  }

  @override
  void dispose() {
    _c.abierta = false;
    super.dispose();
  }

  bool _tengoElChat(int conv) => widget.chats?.conversaciones.any((c) => c.id == conv) ?? false;

  Future<void> _abrir(Notificacion n) async {
    unawaited(_c.marcarLeida(n));
    final d = destinoDeAviso(n, tengoElChat: _tengoElChat);
    switch (d.abre) {
      case AbreAviso.comentarios:
        await abrirComentarios(context, _c.api, tipo: d.tipo, id: d.id, titulo: n.partes.titulo);
      case AbreAviso.fichaPedido:
        await abrirFichaPedido(context, _c.api, mensajeId: d.id);
      case AbreAviso.devolucion:
        await abrirProcesoDevolucion(context, _c.api, id: d.id);
      case AbreAviso.solicitarDevolucion:
        final msg = await abrirDevolucionFactura(context, api: _c.api, facturaInicialId: d.id > 0 ? d.id : null);
        if (mounted && msg != null && msg.isNotEmpty) avisoCorto(context, msg);
      case AbreAviso.enlace:
        await abrirEnlace(context, urlDelSitio(n.link));
      case AbreAviso.nada:
        break;
    }
  }

  Future<void> _marcarTodas() async {
    final error = await _c.marcarTodas();
    if (!mounted) return;
    avisoCorto(context, error ?? 'Todas quedaron como leídas.', mal: error != null);
  }

  @override
  Widget build(BuildContext context) {
    return TemaDelChat(
      child: ListenableBuilder(
        listenable: _c,
        builder: (context, _) {
          final n = _c.noLeidas;
          return Scaffold(
            backgroundColor: pal.fondo,
            appBar: AppBar(
              backgroundColor: pal.barra,
              title: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Notificaciones', maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (_c.cargada)
                    Text(
                      n == 0 ? 'Todo leído' : (n == 1 ? '1 sin leer' : '$n sin leer'),
                      maxLines: 1,
                      style: TextStyle(fontSize: 12.5, color: pal.gris, fontWeight: FontWeight.w500),
                    ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Marcar todas como leídas',
                  onPressed: n > 0 ? _marcarTodas : null,
                  icon: const Icon(Icons.done_all_rounded),
                ),
              ],
            ),
            body: _cuerpo(),
          );
        },
      ),
    );
  }

  Widget _cuerpo() {
    if (!_c.cargada) {
      // La primera vez sin respuesta: el error con «Reintentar»; si no, cargando.
      return CargandoFicha(error: _c.cargando ? null : _c.error, alReintentar: _c.cargar);
    }
    final abajo = MediaQuery.paddingOf(context).bottom;
    final filas = <Widget>[
      if (_c.error != null)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(color: pal.claro(const Color(0xFFFFFBEB)), borderRadius: BorderRadius.circular(10)),
          child: Text('${_c.error} Se muestra lo último que llegó.', style: TextStyle(color: pal.oscuro(const Color(0xFF92400E)), fontSize: 12.5)),
        ),
      if (_c.items.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 72, 32, 24),
          child: Column(
            children: [
              Icon(Icons.notifications_none_rounded, size: 56, color: pal.gris2),
              const SizedBox(height: 12),
              Text('No tienes notificaciones.', textAlign: TextAlign.center, style: TextStyle(color: pal.tgMensaje, fontSize: 15)),
            ],
          ),
        ),
      for (final aviso in _c.items) ...[
        if (!identical(aviso, _c.items.first)) Divider(height: 1, thickness: 1, indent: 70, color: pal.rayaSuave),
        _FilaAviso(aviso: aviso, pista: _pista(aviso), alTocar: () => _abrir(aviso)),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Center(
          child: TextButton.icon(
            onPressed: () => abrirEnlace(context, '$servidor/notificaciones'),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Ver todas en el sistema'),
          ),
        ),
      ),
    ];
    return RefreshIndicator(
      color: pal.tgAzul,
      onRefresh: _c.cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: abajo + 16),
        children: filas,
      ),
    );
  }

  /// Lo que dice debajo de la hora de a dónde lleva (la web: «toca para ver la ficha»).
  String _pista(Notificacion n) {
    final d = destinoDeAviso(n, tengoElChat: _tengoElChat);
    return switch (d.abre) {
      AbreAviso.comentarios => 'Toca para ver los comentarios',
      AbreAviso.fichaPedido => 'Toca para ver la ficha',
      AbreAviso.devolucion => 'Toca para ver la devolución',
      AbreAviso.solicitarDevolucion => d.id > 0 ? 'Toca para solicitar devolución' : 'Toca para abrir devoluciones',
      _ => '',
    };
  }
}

/// Una fila de la campana: el emoji del aviso en su círculo, el título (lo de antes de los dos puntos), el detalle a
/// dos líneas y hace cuánto llegó. Sin leer: el fondo del tema, la franja azul a la izquierda (la de la web), el
/// título en negrita y el punto azul.
class _FilaAviso extends StatelessWidget {
  const _FilaAviso({required this.aviso, required this.pista, required this.alTocar});

  final Notificacion aviso;
  final String pista;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final p = aviso.partes;
    final nueva = !aviso.leida;
    final f = aviso.fecha;
    final cuando = f == null ? aviso.fechaTexto : haceCuanto(f);
    final pie = [if (cuando.isNotEmpty) cuando, if (pista.isNotEmpty) pista].join(' · ');
    return Material(
      color: nueva ? pal.seleccion : Colors.transparent,
      child: InkWell(
        onTap: alTocar,
        child: Container(
          decoration: BoxDecoration(border: Border(left: BorderSide(color: nueva ? pal.tgAzul : Colors.transparent, width: 3))),
          padding: const EdgeInsets.fromLTRB(13, 12, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: pal.claro(const Color(0xFFF1F5F9)), shape: BoxShape.circle),
                child: Text(aviso.icono, style: const TextStyle(fontSize: 20)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.titulo,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, height: 1.3, fontWeight: nueva ? FontWeight.w700 : FontWeight.w500, color: pal.tgNombre),
                    ),
                    if (p.detalle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(p.detalle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.35, color: pal.tgMensaje)),
                    ],
                    if (pie.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        pie,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: nueva ? pal.tgAzulTexto : pal.tgHora, fontWeight: nueva ? FontWeight.w600 : FontWeight.w400),
                      ),
                    ],
                  ],
                ),
              ),
              if (nueva)
                Padding(
                  padding: const EdgeInsets.only(left: 8, top: 6),
                  child: Container(width: 9, height: 9, decoration: BoxDecoration(color: pal.tgAzul, shape: BoxShape.circle)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
