import 'util.dart';

/// Emojis sugeridos al crear o editar una comunidad (estilo WhatsApp Communities).
const emojisDeComunidad = ['🏘️', '🏢', '🏪', '📢', '📦', '🚚', '💼', '📊', '🔧', '⭐', '🎯', '🤝'];

/// Una comunidad compartida del chat (`ajax/comunidades` y `ajax/poll`):
/// agrupa varios grupos corporativos e incluye un canal de «Avisos» donde solo
/// los administradores pueden escribir.
class Comunidad {
  const Comunidad({
    required this.id,
    required this.nombre,
    required this.descripcion,
    required this.icono,
    required this.orden,
    required this.avisosConvId,
    required this.grupos,
    required this.misGrupos,
    required this.totalGrupos,
  });

  factory Comunidad.fromJson(Map<String, dynamic> j) {
    List<int> listaIds(dynamic v) =>
        (v is List) ? v.map(aInt).where((i) => i > 0).toList() : const <int>[];
    final avisos = aInt(j['avisos_conv_id']);
    final g = listaIds(j['grupos']);
    final mg = j['mis_grupos'] is List ? listaIds(j['mis_grupos']) : g;
    return Comunidad(
      id: aInt(j['id']),
      nombre: aTexto(j['nombre']),
      descripcion: aTexto(j['descripcion']),
      icono: aTexto(j['icono']).isEmpty ? '🏘️' : aTexto(j['icono']),
      orden: aInt(j['orden']),
      avisosConvId: avisos > 0 ? avisos : null,
      grupos: g,
      misGrupos: mg,
      totalGrupos: j.containsKey('total_grupos') ? aInt(j['total_grupos']) : g.length,
    );
  }

  final int id;
  final String nombre;
  final String descripcion;
  final String icono;
  final int orden;

  /// ID de la conversación del canal de Avisos (`solo_admins_escriben = 1`).
  final int? avisosConvId;

  /// IDs de los subgrupos visibles para quien consulta (todos si es gestor).
  final List<int> grupos;

  /// IDs de los subgrupos en los que el usuario es miembro activo.
  final List<int> misGrupos;

  /// Total de subgrupos asignados a la comunidad.
  final int totalGrupos;

  /// Todos los IDs de conversaciones que pertenecen a esta comunidad (Avisos + subgrupos).
  Set<int> get todosLosIds => {
        if (avisosConvId != null && avisosConvId! > 0) avisosConvId!,
        ...grupos,
        ...misGrupos,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'nombre': nombre,
        'descripcion': descripcion,
        'icono': icono,
        'orden': orden,
        'avisos_conv_id': avisosConvId,
        'grupos': grupos,
        'mis_grupos': misGrupos,
        'total_grupos': totalGrupos,
      };
}

/// Un grupo corporativo disponible para asignar a una comunidad (`ajax/comunidades?accion=grupos_disponibles`).
class GrupoDisponibleComunidad {
  const GrupoDisponibleComunidad({
    required this.id,
    required this.nombre,
    required this.descripcion,
    required this.miembros,
    required this.enEsta,
    required this.comunidadId,
    required this.comunidadNombre,
  });

  factory GrupoDisponibleComunidad.fromJson(Map<String, dynamic> j) {
    final cid = aInt(j['comunidad_id']);
    return GrupoDisponibleComunidad(
      id: aInt(j['id']),
      nombre: aTexto(j['nombre']),
      descripcion: aTexto(j['descripcion']),
      miembros: aInt(j['miembros']),
      enEsta: aBool(j['en_esta']),
      comunidadId: cid > 0 ? cid : null,
      comunidadNombre: aTexto(j['comunidad_nombre']),
    );
  }

  final int id;
  final String nombre;
  final String descripcion;
  final int miembros;
  final bool enEsta;
  final int? comunidadId;
  final String comunidadNombre;

  bool get enOtraComunidad => !enEsta && comunidadNombre.isNotEmpty;
}
