import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../modelos/cuentas.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';
import 'ajustes.dart';

/// El bloque «Cuentas» de Ajustes (26 oct 2026, como el de Telegram): la cuenta propia marcada «Principal», en la que
/// está ahora con su ✓, las últimas en que entró y «Entrar en otra cuenta». Solo para el Admin del negocio (o quien ya
/// está dentro de otra cuenta, para poder volver).
class BloqueCuentas extends StatelessWidget {
  const BloqueCuentas({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppEstado>();
    final a = app.arranque;
    final otra = app.suplantada;
    if (a == null || (!a.puedeCambiarCuenta && otra == null)) return const SizedBox.shrink();
    // La propia: dentro de otra cuenta, el arranque es de esa persona y el Admin viene en `suplantada_por`.
    final propia = otra == null
        ? UsuarioDeCuenta(id: a.usuarioId, nombre: a.nombre, username: a.username, foto: a.foto)
        : (a.suplantadaPor ?? const UsuarioDeCuenta(id: 0, nombre: 'Mi cuenta'));
    final recientes = app.recientes.where((u) => u.id != propia.id && u.id != otra?.usuario.id).take(3).toList();
    return GrupoAjustes(
      titulo: 'Cuentas',
      pie: 'Dentro de otra cuenta la app es esa persona: lo que leas queda leído y lo que escribas sale a su nombre. '
          'Todo queda anotado en la auditoría a tu nombre.',
      hijos: [
        FilaCuenta(
          usuario: propia,
          detalle: 'Principal',
          actual: otra == null,
          alTocar: otra == null ? null : () => app.volverAMiCuenta(),
        ),
        if (otra != null) FilaCuenta(usuario: otra.usuario, detalle: otra.usuario.rol, actual: true),
        for (final u in recientes) FilaCuenta(usuario: u, detalle: u.rol, alTocar: () => entrarEnCuenta(context, u)),
        FilaAjuste(
          icono: Icons.person_add_alt_1_rounded,
          color: pal.tgAzul,
          titulo: 'Entrar en otra cuenta',
          subtitulo: 'Cualquiera de tu negocio',
          alTocar: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ElegirCuentaPantalla())),
        ),
      ],
    );
  }
}

/// Una cuenta en la lista: su foto, su nombre, «Principal» o su rol y, la que está abierta, con el ✓ azul.
class FilaCuenta extends StatelessWidget {
  const FilaCuenta({super.key, required this.usuario, this.detalle = '', this.actual = false, this.alTocar, this.apagada = false});

  final UsuarioDeCuenta usuario;
  final String detalle;
  final bool actual;
  final bool apagada;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final sub = [if (usuario.username.isNotEmpty) '@${usuario.username}', if (detalle.isNotEmpty) detalle].join(' · ');
    return InkWell(
      onTap: alTocar,
      child: Opacity(
        opacity: apagada ? 0.5 : 1,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Row(
            children: [
              Avatar(id: usuario.id, titulo: usuario.nombre, radio: 19, foto: usuario.foto),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(usuario.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, color: pal.tinta)),
                    if (sub.isNotEmpty)
                      Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.gris)),
                  ],
                ),
              ),
              if (actual) Icon(Icons.check_circle_rounded, color: pal.tgAzul, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pregunta y entra en la cuenta de [u]. Al entrar, la app vuelve al principio ya como esa persona.
Future<void> entrarEnCuenta(BuildContext context, UsuarioDeCuenta u) async {
  final app = context.read<AppEstado>();
  final mensajero = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text('¿Entrar en la cuenta de ${u.nombre}?'),
      content: const Text('Verás sus chats y harás todo como esa persona hasta que vuelvas a la tuya. Queda anotado a tu nombre.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Entrar')),
      ],
    ),
  );
  if (ok != true) return;
  final error = await app.entrarEnCuenta(u);
  if (error != null) mensajero.showSnackBar(SnackBar(content: Text(error)));
}

/// «Entrar en otra cuenta»: buscar a alguien del negocio por nombre o usuario. Las que no se pueden abrir salen
/// apagadas con el motivo.
class ElegirCuentaPantalla extends StatefulWidget {
  const ElegirCuentaPantalla({super.key});

  @override
  State<ElegirCuentaPantalla> createState() => _ElegirCuentaPantallaState();
}

class _ElegirCuentaPantallaState extends State<ElegirCuentaPantalla> {
  final _buscar = TextEditingController();
  Timer? _espera;
  ListaDeCuentas? _lista;
  String? _error;
  int _pedido = 0;

  @override
  void initState() {
    super.initState();
    _pedir('');
  }

  @override
  void dispose() {
    _espera?.cancel();
    _buscar.dispose();
    super.dispose();
  }

  void _alEscribir(String texto) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 300), () => _pedir(texto));
  }

  Future<void> _pedir(String texto) async {
    final vez = ++_pedido;
    try {
      final l = await context.read<AppEstado>().buscarCuentas(texto);
      if (!mounted || vez != _pedido) return;
      setState(() {
        _lista = l;
        _error = null;
      });
    } on ApiError catch (e) {
      if (!mounted || vez != _pedido) return;
      setState(() => _error = e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _lista;
    final enOtra = context.watch<AppEstado>().suplantada?.usuario.id;
    return TemaDelChat(
      child: Scaffold(
        backgroundColor: pal.fondoAgrupado,
        appBar: AppBar(
          backgroundColor: pal.barra,
          title: TextField(
            controller: _buscar,
            autofocus: true,
            onChanged: _alEscribir,
            textInputAction: TextInputAction.search,
            style: TextStyle(color: pal.tinta, fontSize: 17),
            decoration: InputDecoration(border: InputBorder.none, hintText: 'Buscar por nombre o usuario', hintStyle: TextStyle(color: pal.gris)),
          ),
        ),
        body: _error != null && l == null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.gris))))
            : l == null
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                : ListView(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
                    children: [
                      GrupoAjustes(
                        pie: l.hayMas ? 'Hay más: escribe parte del nombre para encontrar a quien buscas.' : null,
                        hijos: [
                          for (final u in l.usuarios)
                            FilaCuenta(
                              usuario: u,
                              detalle: u.puede ? u.rol : u.motivo,
                              actual: u.id == enOtra,
                              apagada: !u.puede,
                              alTocar: !u.puede || u.id == enOtra ? null : () => entrarEnCuenta(context, u),
                            ),
                          if (l.usuarios.isEmpty)
                            Padding(padding: const EdgeInsets.all(18), child: Text('Nadie con ese nombre.', style: TextStyle(color: pal.gris))),
                        ],
                      ),
                    ],
                  ),
      ),
    );
  }
}
