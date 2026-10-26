import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/actualizador.dart';
import '../asistencia/cola_asistencia.dart';
import '../api/novedades.dart';
import '../config.dart';
import '../estado/app_estado.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';
import '../ui/tarjeta_version.dart';
import '../ui/tema.dart';

/// La pestaña «Perfil»: quién eres en el chat (tu avatar, tu nombre, tu cargo y tu usuario), la versión de la app y
/// cerrar la sesión de este teléfono.
class PerfilPantalla extends StatelessWidget {
  const PerfilPantalla({super.key});

  Future<void> _salir(BuildContext context) async {
    // Las marcas de asistencia tomadas sin señal suben con la cuenta de quien las tomó: se avisa si queda alguna.
    var sinSubir = 0;
    try {
      sinSubir = (await ColaAsistencia().pendientes(operador: context.read<AppEstado>().arranque?.usuarioId ?? 0)).length;
    } catch (_) {}
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Cerrar sesión en este teléfono?'),
        content: Text(sinSubir > 0
            ? 'Tienes $sinSubir ${sinSubir == 1 ? 'marca de asistencia' : 'marcas de asistencia'} sin subir: no se subirán hasta que vuelvas a '
                'entrar con tu cuenta en este teléfono. Para volver a entrar tendrás que escribir tu usuario y tu contraseña.'
            : 'Para volver a entrar tendrás que escribir tu usuario y tu contraseña.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cerrar sesión')),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await context.read<AppEstado>().cerrarSesion();
    }
  }

  Future<void> _buscarVersion(BuildContext context) async {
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

  Future<void> _novedades(BuildContext context) async {
    final e = await Novedades.deEstaVersion();
    if (!context.mounted) return;
    if (e == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Esta versión no trae notas.')));
      return;
    }
    await mostrarNovedades(context, [e]);
  }

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppEstado>().arranque;
    final nombre = a?.nombre ?? '';
    return Scaffold(
      backgroundColor: pal.superficie,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(2, 0, 0, 14),
              child: Text('Perfil', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: pal.tinta)),
            ),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
              child: Column(
                children: [
                  Avatar(id: a?.usuarioId ?? 0, titulo: nombre, radio: 40, color: a?.color, foto: (a?.foto ?? '').isEmpty ? null : a?.foto, usuarioId: a?.usuarioId),
                  const SizedBox(height: 12),
                  Text(nombre, textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: pal.tinta)),
                  if ((a?.cargo ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(a!.cargo, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris)),
                    ),
                  if ((a?.username ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(999)),
                        child: Text('@${a!.username}', style: TextStyle(fontSize: 12.5, color: pal.tinta2, fontWeight: FontWeight.w600)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
              child: Column(
                children: [
                  ListTile(
                    leading: const Text('📱', style: TextStyle(fontSize: 20)),
                    title: Text('GHM Chat para Android', style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
                    subtitle: Text('Versión $versionApp · toca para buscar una nueva', style: TextStyle(color: pal.gris)),
                    onTap: () => _buscarVersion(context),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Text('🎉', style: TextStyle(fontSize: 20)),
                    title: Text('Novedades de esta versión', style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
                    subtitle: Text('Lo que trae la $versionApp', style: TextStyle(color: pal.gris)),
                    onTap: () => _novedades(context),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Text('🚪', style: TextStyle(fontSize: 20)),
                    title: const Text('Cerrar sesión', style: TextStyle(fontWeight: FontWeight.w600, color: Color(0xFFB91C1C))),
                    subtitle: Text('Desvincula este teléfono de tu cuenta.', style: TextStyle(color: pal.gris)),
                    onTap: () => _salir(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
