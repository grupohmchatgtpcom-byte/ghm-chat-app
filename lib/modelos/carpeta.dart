import 'util.dart';

/// Los emojis que ofrece la web para una carpeta (`CP_EMOJIS`).
const emojisDeCarpeta = ['📁', '💼', '🏪', '🛒', '📦', '🚚', '💰', '👥', '⭐', '🔧', '📢', '❤️'];

/// Una carpeta de chats (`ajax/carpetas`): sus chats ya no salen sueltos en
/// la lista, sino dentro de ella.
class Carpeta {
  Carpeta({required this.id, required this.nombre, required this.icono, required this.orden, required this.convs});

  factory Carpeta.fromJson(Map<String, dynamic> j) => Carpeta(
        id: aInt(j['id']),
        nombre: aTexto(j['nombre']),
        icono: aTexto(j['icono']).isEmpty ? '📁' : aTexto(j['icono']),
        orden: aInt(j['orden']),
        convs: (j['convs'] is List) ? (j['convs'] as List).map(aInt).where((i) => i > 0).toList() : <int>[],
      );

  final int id;
  final String nombre;
  final String icono;
  final int orden;

  /// Los ids de los chats que tiene.
  final List<int> convs;
}
