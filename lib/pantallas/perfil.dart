import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../estado/app_estado.dart';
import '../ui/avatar.dart';
import '../ui/tema.dart';

/// La pestaña «Perfil»: quién eres en el chat (tu avatar, tu nombre, tu cargo y tu usuario), la versión de la app y
/// cerrar la sesión de este teléfono.
class PerfilPantalla extends StatelessWidget {
  const PerfilPantalla({super.key});

  Future<void> _salir(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Cerrar sesión en este teléfono?'),
        content: const Text('Para volver a entrar tendrás que escribir tu usuario y tu contraseña.'),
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

  @override
  Widget build(BuildContext context) {
    final a = context.watch<AppEstado>().arranque;
    final nombre = a?.nombre ?? '';
    return Scaffold(
      backgroundColor: superficie,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(2, 0, 0, 14),
              child: Text('Perfil', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: tinta)),
            ),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: borde)),
              child: Column(
                children: [
                  Avatar(id: a?.usuarioId ?? 0, titulo: nombre, radio: 40, color: a?.color),
                  const SizedBox(height: 12),
                  Text(nombre, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: tinta)),
                  if ((a?.cargo ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(a!.cargo, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13.5, color: gris)),
                    ),
                  if ((a?.username ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(999)),
                        child: Text('@${a!.username}', style: const TextStyle(fontSize: 12.5, color: tinta2, fontWeight: FontWeight.w600)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: borde)),
              child: Column(
                children: [
                  const ListTile(
                    leading: Text('📱', style: TextStyle(fontSize: 20)),
                    title: Text('GHM Chat para Android', style: TextStyle(fontWeight: FontWeight.w600, color: tinta)),
                    subtitle: Text('Versión $versionApp', style: TextStyle(color: gris)),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Text('🚪', style: TextStyle(fontSize: 20)),
                    title: const Text('Cerrar sesión', style: TextStyle(fontWeight: FontWeight.w600, color: Color(0xFFB91C1C))),
                    subtitle: const Text('Desvincula este teléfono de tu cuenta.', style: TextStyle(color: gris)),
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
