import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../estado/app_estado.dart';
import '../ui/tema.dart';
import '../ui/apariencia.dart';

/// Vincular el teléfono: usuario y contraseña, UNA vez. Quien exige
/// dispositivo vinculado da además el enlace de «Teléfono» que le manda el
/// administrador (Usuarios › Dispositivos).
class VincularPantalla extends StatefulWidget {
  const VincularPantalla({super.key, this.modelo});

  /// Solo para las pruebas: así no se le pregunta al teléfono.
  final String? modelo;

  @override
  State<VincularPantalla> createState() => _VincularPantallaState();
}

class _VincularPantallaState extends State<VincularPantalla> {
  final _usuario = TextEditingController();
  final _clave = TextEditingController();
  final _enlace = TextEditingController();
  bool _verClave = false;
  bool _pideEnlace = false;
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _usuario.dispose();
    _clave.dispose();
    _enlace.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    if (_usuario.text.trim().isEmpty || _clave.text.isEmpty) {
      setState(() => _error = 'Escribe tu usuario y tu contraseña.');
      return;
    }
    if (_pideEnlace && _enlace.text.trim().isEmpty) {
      setState(() => _error = 'Pega el enlace de «Teléfono» que te mandó el administrador.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    final r = await context.read<AppEstado>().vincular(
          _usuario.text,
          _clave.text,
          enlace: _pideEnlace ? _enlace.text : null,
          modelo: widget.modelo,
        );
    if (!mounted) return;
    setState(() {
      _enviando = false;
      if (!r.ok) {
        _error = r.error;
        if (r.motivo == 'requiere_enlace') {
          _pideEnlace = true;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final aviso = context.watch<AppEstado>().avisoSalida;
    return Scaffold(
      backgroundColor: azulGhm,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.chat_bubble_rounded, size: 64, color: Colors.white),
                  const SizedBox(height: 12),
                  const Text('GHM Chat',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  const Text('Entra una vez y este teléfono queda vinculado.',
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 24),
                  if (aviso != null) _Aviso(texto: aviso),
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _usuario,
                              enabled: !_enviando,
                              autocorrect: false,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.username],
                              decoration: const InputDecoration(labelText: 'Usuario', prefixIcon: Icon(Icons.person_outline)),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _clave,
                              enabled: !_enviando,
                              obscureText: !_verClave,
                              autofillHints: const [AutofillHints.password],
                              textInputAction: _pideEnlace ? TextInputAction.next : TextInputAction.done,
                              onSubmitted: (_) => _pideEnlace ? null : _entrar(),
                              decoration: InputDecoration(
                                labelText: 'Contraseña',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: _verClave ? 'Ocultar' : 'Mostrar',
                                  icon: Icon(_verClave ? Icons.visibility_off : Icons.visibility),
                                  onPressed: () => setState(() => _verClave = !_verClave),
                                ),
                              ),
                            ),
                            if (_pideEnlace) ...[
                              const SizedBox(height: 12),
                              TextField(
                                key: const Key('campo_enlace'),
                                controller: _enlace,
                                enabled: !_enviando,
                                autocorrect: false,
                                onSubmitted: (_) => _entrar(),
                                decoration: const InputDecoration(
                                  labelText: 'Enlace de «Teléfono»',
                                  helperText: 'Te lo manda el administrador desde Usuarios › Dispositivos.',
                                  helperMaxLines: 2,
                                  prefixIcon: Icon(Icons.link),
                                ),
                              ),
                            ],
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Text(_error!, style: TextStyle(color: pal.oscuro(Color(0xFFB91C1C)))),
                            ],
                            const SizedBox(height: 18),
                            FilledButton(
                              onPressed: _enviando ? null : _entrar,
                              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                              child: _enviando
                                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                                  : const Text('Entrar', style: TextStyle(fontSize: 16)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.claro(Color(0xFFFFFBEB)), borderRadius: BorderRadius.circular(12)),
      child: Text(texto, style: TextStyle(color: pal.oscuro(Color(0xFF92400E)))),
    );
  }
}
