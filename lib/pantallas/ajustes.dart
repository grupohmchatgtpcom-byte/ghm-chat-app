import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/actualizador.dart';
import '../api/gestor_colas_offline.dart';
import '../api/novedades.dart';
import '../api/sincronizador_offline.dart';
import '../config.dart';
import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/tarjeta_version.dart';
import 'ajustes_chats.dart';
import 'almacenamiento_pantalla.dart';
import 'cuentas.dart';

/// «Ajustes» (26 oct 2026, como Telegram): se abre desde el botón del Perfil. Arriba la cuenta, luego los ajustes de
/// chats, datos y almacenamiento, y la versión de la app y cerrar sesión. Sale con el modo (diurno o nocturno).
class AjustesPantalla extends StatelessWidget {
  const AjustesPantalla({super.key, this.cuentas});

  /// El bloque «Cuentas» (cambiar de cuenta, para los Admin); sin él, [BloqueCuentas].
  final Widget? cuentas;

  @override
  Widget build(BuildContext context) {
    final bloqueCuentas = cuentas ?? const BloqueCuentas();
    final otra = context.watch<AppEstado>().suplantada;
    return TemaDelChat(
      child: Scaffold(
        backgroundColor: pal.fondoAgrupado,
        appBar: AppBar(title: const Text('Ajustes'), backgroundColor: pal.barra),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
          children: [
            bloqueCuentas,
            GrupoAjustes(
              hijos: [
                FilaAjuste(
                  icono: Icons.person_rounded,
                  color: const Color(0xFF3E8FE0),
                  titulo: 'Cuenta',
                  subtitulo: 'Nombre, usuario y tus datos',
                  alTocar: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CuentaPantalla())),
                ),
                FilaAjuste(
                  icono: Icons.chat_bubble_rounded,
                  color: const Color(0xFFF1A33C),
                  titulo: 'Ajustes de chats',
                  subtitulo: 'Fondo, modo nocturno, temas y texto',
                  alTocar: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AjustesChatsPantalla())),
                ),
                FilaAjuste(
                  icono: Icons.pie_chart_rounded,
                  color: const Color(0xFF3FB868),
                  titulo: 'Datos y almacenamiento',
                  subtitulo: 'La caché de fotos, videos y archivos',
                  alTocar: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AlmacenamientoPantalla())),
                ),
              ],
            ),
            const _BloqueOffline(),
            GrupoAjustes(
              hijos: [
                FilaAjuste(
                  icono: Icons.system_update_rounded,
                  color: const Color(0xFF8E6BE8),
                  titulo: 'GHM Chat para Android',
                  subtitulo: 'Versión $versionApp · toca para buscar una nueva',
                  alTocar: () => buscarVersion(context),
                ),
                FilaAjuste(
                  icono: Icons.celebration_rounded,
                  color: const Color(0xFFE05A8A),
                  titulo: 'Novedades de esta versión',
                  subtitulo: 'Lo que trae la $versionApp',
                  alTocar: () => verNovedades(context),
                ),
              ],
            ),
            GrupoAjustes(
              hijos: [
                FilaAjuste(
                  icono: otra == null ? Icons.logout_rounded : Icons.keyboard_return_rounded,
                  color: const Color(0xFFE5534B),
                  titulo: otra == null ? 'Cerrar sesión' : 'Volver a mi cuenta',
                  subtitulo: otra == null ? 'Desvincula este teléfono de tu cuenta' : 'Sales de la cuenta de ${otra.usuario.nombre}',
                  peligro: true,
                  alTocar: () => cerrarSesion(context),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Bloque «Modo sin conexión» en Ajustes: interruptor para descarga automática en Wi-Fi y estado/botón manual.
class _BloqueOffline extends StatefulWidget {
  const _BloqueOffline();

  @override
  State<_BloqueOffline> createState() => _BloqueOfflineState();
}

class _BloqueOfflineState extends State<_BloqueOffline> {
  @override
  void initState() {
    super.initState();
    final app = context.read<AppEstado>();
    SincronizadorOffline.instancia.cargarPreferencia(app.local, usuarioId: app.arranque?.usuarioId ?? 0);
  }

  ChatsEstado? _chatsOpcionales() {
    try {
      return Provider.of<ChatsEstado?>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  String _horaCorta(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final hh = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final mm = dt.minute.toString().padLeft(2, '0');
    final ap = dt.hour < 12 ? 'a. m.' : 'p. m.';
    final hoy = DateTime.now();
    final esHoy = dt.year == hoy.year && dt.month == hoy.month && dt.day == hoy.day;
    return esHoy ? 'hoy $hh:$mm $ap' : '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} $hh:$mm $ap';
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppEstado>();
    final uid = app.arranque?.usuarioId ?? 0;
    return ListenableBuilder(
      listenable: Listenable.merge([
        SincronizadorOffline.instancia,
        GestorColasOffline.instancia.cambios,
      ]),
      builder: (context, _) {
        final sync = SincronizadorOffline.instancia;
        final colas = GestorColasOffline.instancia.resumenMemoria(uid, chats: _chatsOpcionales());
        final hora = sync.ultimaSincronizacionIso == null ? '' : _horaCorta(sync.ultimaSincronizacionIso!);
        final resumen = sync.ultimoResumen ?? '';
        final subActual = sync.ultimoError != null && sync.ultimoError!.isNotEmpty
            ? sync.ultimoError!
            : (resumen.isNotEmpty
                ? (hora.isNotEmpty ? '$resumen · $hora' : resumen)
                : 'Toca para preparar todo el material ahora');
        return GrupoAjustes(
          titulo: 'Modo sin conexión',
          pie: 'Como WhatsApp, el material offline se descarga automáticamente por Wi-Fi a las 12:00 del mediodía y a la 1:00 a. m. (menús, proceso, predespacho, pedidos, ventas, metas, ruta, cobros y catálogo). El resto del día puedes actualizarlo manualmente cuando quieras.',
          hijos: [
            if (colas.hayPendientes)
              FilaAjuste(
                icono: colas.hayErrores ? Icons.error_outline_rounded : Icons.cloud_upload_rounded,
                color: colas.hayErrores ? const Color(0xFFE5534B) : const Color(0xFFF59E0B),
                titulo: 'Envíos pendientes (${colas.total})',
                subtitulo: '${colas.resumenCorto} · toca para subir ahora',
                alTocar: () async {
                  final subidos = await GestorColasOffline.instancia.sincronizarTodo(
                    app.api,
                    uid,
                    local: app.local,
                    chats: _chatsOpcionales(),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        subidos > 0
                            ? 'Se subieron $subidos envío(s) pendientes.'
                            : 'Aún quedan envíos por subir (revisa tu conexión).',
                      ),
                    ),
                  );
                },
              ),
            FilaAjuste(
              icono: Icons.wifi_rounded,
              color: const Color(0xFF0EA5E9),
              titulo: 'Descarga automática (12:00 p. m. y 1:00 a. m.)',
              subtitulo: sync.activo
                  ? 'Encendido · automático en Wi-Fi a las 12:00 p. m. y 1:00 a. m.'
                  : 'Apagado · solo descarga manual y lo que vayas abriendo',
              alTocar: () => sync.ponerActivo(
                !sync.activo,
                local: app.local,
                api: app.api,
                arranque: app.arranque,
                chats: _chatsOpcionales(),
              ),
              derecha: Switch.adaptive(
                key: const ValueKey('ajuste_offline_wifi_switch'),
                value: sync.activo,
                onChanged: (v) => sync.ponerActivo(
                  v,
                  local: app.local,
                  api: app.api,
                  arranque: app.arranque,
                  chats: _chatsOpcionales(),
                ),
              ),
            ),
            if (sync.descargando)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            sync.etapaActual.isEmpty ? 'Preparando material…' : sync.etapaActual,
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta),
                          ),
                        ),
                        if (sync.progreso != null)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Text(
                              '${(sync.progreso!.clamp(0.0, 1.0) * 100).floor().clamp(0, 99)} %',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: pal.tinta,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        TextButton(
                          onPressed: () => sync.detener(),
                          child: const Text('Detener'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: sync.progreso, minHeight: 5),
                    ),
                  ],
                ),
              )
            else
              FilaAjuste(
                icono: resumen.isNotEmpty ? Icons.cloud_done_rounded : Icons.cloud_download_rounded,
                color: const Color(0xFF2563EB),
                titulo: 'Actualizar material ahora',
                subtitulo: subActual,
                alTocar: app.arranque == null
                    ? null
                    : () => sync.descargarAhora(
                          api: app.api,
                          local: app.local,
                          arranque: app.arranque,
                          chats: _chatsOpcionales(),
                        ),
              ),
          ],
        );
      },
    );
  }
}

/// «Cuenta»: tus datos, como los guarda el sistema (se cambian allá: el chat solo los enseña).
class CuentaPantalla extends StatelessWidget {
  const CuentaPantalla({super.key});

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppEstado>().arranque;
    final p = a?.perfil ?? const <String, dynamic>{};
    String dato(String k) => aTexto(p[k]).trim();
    final filas = <(IconData, Color, String, String)>[
      if (dato('telefono').isNotEmpty) (Icons.phone_rounded, const Color(0xFF3FB868), dato('telefono'), 'Teléfono'),
      if ((a?.username ?? '').isNotEmpty) (Icons.alternate_email_rounded, const Color(0xFFF1A33C), '@${a!.username}', 'Nombre de usuario'),
      if (dato('correo').isNotEmpty) (Icons.mail_rounded, const Color(0xFF3E8FE0), dato('correo'), 'Correo'),
      if ((a?.cargo ?? '').isNotEmpty) (Icons.badge_rounded, const Color(0xFF8E6BE8), a!.cargo, 'Cargo'),
      if (dato('cedula').isNotEmpty) (Icons.credit_card_rounded, const Color(0xFF26A69A), dato('cedula'), 'Cédula'),
      if (dato('desde').isNotEmpty) (Icons.event_rounded, const Color(0xFFE05A8A), dato('desde'), 'En la empresa desde'),
    ];
    return TemaDelChat(
      child: Scaffold(
        backgroundColor: pal.fondoAgrupado,
        appBar: AppBar(title: const Text('Cuenta'), backgroundColor: pal.barra),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
          children: [
            GrupoAjustes(
              titulo: 'Tu nombre',
              hijos: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Text(a?.nombre ?? '', style: TextStyle(fontSize: 16.5, color: pal.tinta)),
                ),
              ],
            ),
            GrupoAjustes(
              titulo: 'Tu información',
              pie: 'Tu nombre y tus datos se cambian en el sistema. Tu foto, desde el Perfil.',
              hijos: [
                for (final f in filas) FilaAjuste(icono: f.$1, color: f.$2, titulo: f.$3, subtitulo: f.$4),
                if (filas.isEmpty)
                  Padding(padding: const EdgeInsets.all(16), child: Text('Sin datos en tu ficha.', style: TextStyle(color: pal.gris))),
              ],
            ),
            GrupoAjustes(
              hijos: [
                FilaAjuste(
                  icono: Icons.logout_rounded,
                  color: const Color(0xFFE5534B),
                  titulo: context.watch<AppEstado>().enOtraCuenta ? 'Volver a mi cuenta' : 'Cerrar sesión',
                  peligro: true,
                  alTocar: () => cerrarSesion(context),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Un grupo de filas de los ajustes: una tarjeta redondeada sobre el fondo gris, con su título en el color del tema.
class GrupoAjustes extends StatelessWidget {
  const GrupoAjustes({super.key, this.titulo, required this.hijos, this.pie});

  final String? titulo;
  final List<Widget> hijos;

  /// Una nota gris debajo de la tarjeta.
  final String? pie;

  @override
  Widget build(BuildContext context) {
    final t = titulo;
    final nota = pie;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (t != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                        child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tgAzulTexto)),
                      ),
                    ...hijos,
                  ],
                ),
              ),
            ),
          ),
          if (nota != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
              child: Text(nota, style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35)),
            ),
        ],
      ),
    );
  }
}

/// Una fila de los ajustes: el icono en su cuadro de color (como Telegram), el título y una línea gris.
class FilaAjuste extends StatelessWidget {
  const FilaAjuste({
    super.key,
    required this.icono,
    required this.color,
    required this.titulo,
    this.subtitulo,
    this.alTocar,
    this.derecha,
    this.peligro = false,
  });

  final IconData icono;
  final Color color;
  final String titulo;
  final String? subtitulo;
  final VoidCallback? alTocar;

  /// Lo de la derecha (un número, un interruptor…).
  final Widget? derecha;
  final bool peligro;

  @override
  Widget build(BuildContext context) {
    final sub = subtitulo;
    final aLaDerecha = derecha;
    return InkWell(
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
              child: Icon(icono, size: 18, color: Colors.white),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, style: TextStyle(fontSize: 15.5, color: pal.oscuro(peligro ? const Color(0xFFE5534B) : pal.tinta))),
                  if (sub != null && sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(sub, style: TextStyle(fontSize: 13, color: pal.gris)),
                    ),
                ],
              ),
            ),
            if (aLaDerecha != null) aLaDerecha,
          ],
        ),
      ),
    );
  }
}

/// Buscar una versión nueva de la app.
Future<void> buscarVersion(BuildContext context) async {
  final app = context.read<AppEstado>();
  final mensajero = ScaffoldMessenger.of(context);
  final actualizador = Actualizador(app.api, local: app.local);
  final v = await actualizador.buscar();
  if (!context.mounted) return;
  if (v == null) {
    mensajero.showSnackBar(const SnackBar(content: Text('Ya tienes la última versión.')));
    return;
  }
  await mostrarActualizacion(context, actualizador, v);
}

/// Las novedades de esta versión.
Future<void> verNovedades(BuildContext context) async {
  final e = await Novedades.deEstaVersion();
  if (!context.mounted) return;
  if (e == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Esta versión no trae notas.')));
    return;
  }
  await mostrarNovedades(context, [e]);
}

/// Cerrar la sesión de este teléfono: verifica TODAS las colas sin conexión antes de limpiar los datos locales,
/// permitiendo subir lo pendiente primero para no perder pedidos, visitas, cobros, entregas o asistencias.
Future<void> cerrarSesion(BuildContext context) async {
  final app = context.read<AppEstado>();
  if (app.enOtraCuenta) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    await app.volverAMiCuenta();
    return;
  }
  ChatsEstado? chats;
  try {
    chats = Provider.of<ChatsEstado?>(context, listen: false);
  } catch (_) {}

  final uid = app.arranque?.usuarioId ?? 0;
  var pendientes = const <ItemBandejaOffline>[];
  try {
    pendientes = await GestorColasOffline.instancia.listarTodo(
      uid,
      local: app.local,
      chats: chats,
    );
  } catch (_) {}

  if (!context.mounted) return;

  final porModulo = <String, int>{};
  var marcasAsistencia = 0;
  for (final it in pendientes) {
    porModulo[it.modulo] = (porModulo[it.modulo] ?? 0) + 1;
    if (it.idUnico.startsWith('asi_')) marcasAsistencia++;
  }
  final desglose = [
    for (final e in porModulo.entries) '• ${e.value} en ${e.key}',
  ].join('\n');

  final accion = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(pendientes.isNotEmpty ? '⚠️ Tienes envíos sin subir' : '¿Cerrar sesión en este teléfono?'),
      content: Text(
        pendientes.isNotEmpty
            ? 'Quedan ${pendientes.length} registro(s) guardados sin señal en este teléfono:\n\n$desglose\n\n'
                '${marcasAsistencia == pendientes.length ? 'Las marcas de asistencia no se subirán hasta que vuelvas a entrar con tu cuenta. ' : 'Si cierras sesión ahora, los pedidos, visitas, cobros y entregas sin subir se borrarán de este teléfono. '}'
                'Te recomendamos subirlos antes de salir.'
            : 'Para volver a entrar tendrás que escribir tu usuario y tu contraseña.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, 'cancelar'),
          child: const Text('Cancelar'),
        ),
        if (pendientes.isNotEmpty)
          FilledButton.tonal(
            onPressed: () => Navigator.pop(ctx, 'subir'),
            child: const Text('Intentar subir ahora'),
          ),
        FilledButton(
          style: pendientes.isNotEmpty ? FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C)) : null,
          onPressed: () => Navigator.pop(ctx, 'cerrar'),
          child: Text(pendientes.isNotEmpty ? 'Cerrar sesión igual' : 'Cerrar sesión'),
        ),
      ],
    ),
  );

  if (accion == 'subir' && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Intentando subir envíos pendientes…')));
    final subidos = await GestorColasOffline.instancia.sincronizarTodo(
      app.api,
      uid,
      local: app.local,
      chats: chats,
    );
    if (!context.mounted) return;
    final restantes = await GestorColasOffline.instancia.listarTodo(uid, local: app.local, chats: chats);
    if (!context.mounted) return;
    if (restantes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('¡Listo! Se subieron $subidos envío(s). Cerrando sesión…')));
      Navigator.of(context).popUntil((r) => r.isFirst);
      await app.cerrarSesion();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Se subieron $subidos, pero aún quedan ${restantes.length} pendiente(s) por falta de señal o validación.'),
        ),
      );
    }
    return;
  }

  if (accion == 'cerrar' && context.mounted) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    await app.cerrarSesion();
  }
}
