import 'package:flutter/material.dart';

/// El azul de la PWA del chat (`theme_color` del manifiesto en
/// `ChatController`): la app y la web se ven de la misma marca.
const azulGhm = Color(0xFF00286A);

void main() {
  runApp(const ChatGhmApp());
}

class ChatGhmApp extends StatelessWidget {
  const ChatGhmApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GHM Chat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: azulGhm, useMaterial3: true),
      home: const PantallaInicio(),
    );
  }
}

/// Fase 0: solo demuestra que la app se compila, se firma y se instala.
/// La vinculación del teléfono llega en la fase 2, sobre la API de la fase 1.
class PantallaInicio extends StatelessWidget {
  const PantallaInicio({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: azulGhm,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.chat_bubble_rounded, size: 72, color: Colors.white),
                const SizedBox(height: 16),
                Text(
                  'GHM Chat',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Muy pronto: vincula este teléfono y chatea sin volver a iniciar sesión.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
