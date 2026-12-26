import 'mensaje.dart';
import 'util.dart';

/// Las herramientas que se le pueden poner a un grupo: las 23 de `CHAT_HERRAMIENTAS_VALIDAS` (`chat_helpers.php`),
/// con el icono y el nombre de la web (`ajax_integraciones.php`). Abrirlas desde la app llega en la fase 6; aquí sirven
/// para crear el grupo y cambiar las suyas.
const herramientasDeGrupo = <(String clave, String icono, String nombre)>[
  ('mi_aviso', '⏰', 'Avisar a RRHH'),
  ('olvido_marca', '🕒', 'Reportar marca / olvido'),
  ('mi_planificacion', '📅', 'Mi planificación'),
  ('planificacion_diaria', '📋', 'Planificación diaria'),
  ('panel_equipo', '👥', 'Panel del equipo'),
  ('pedido', '🛒', 'Nuevo pedido'),
  ('pedido_pop', '📦', 'Solicitud de POP'),
  ('pedido_comodato', '🤝', 'Solicitud de comodato'),
  ('cotizacion', '📄', 'Cotización'),
  ('pos', '🧾', 'POS (vender)'),
  ('catalogo', '🏷️', 'Catálogo de productos'),
  ('mi_ruta', '🗺️', 'Mis clientes'),
  ('planificar_rutas', '🧭', 'Planificar rutas'),
  ('cobro', '💵', 'Registrar un cobro'),
  ('descuento', '🏷️', 'Solicitar descuento'),
  ('solicitud_pago', '💰', 'Solicitud de pago'),
  ('egreso', '💳', 'Egreso'),
  ('ingreso', '💰', 'Nuevo ingreso'),
  ('presupuesto', '📋', 'Presupuesto'),
  ('asistencia', '🕒', 'Tomar asistencia'),
  ('observacion', '📝', 'Escribir una observación'),
  ('cierre_cajas', '🧾', 'Cierre de cajas'),
  ('cierre_tienda', '🏪', 'Cerrar mi caja'),
  ('devolucion_factura', '↩️', 'Devolución de factura'),
  ('carga_compra', '📦', 'Solicitud de carga de compra'),
  ('solicitud_ajuste', '🔧', 'Solicitud de ajuste'),
  ('solicitud_traslado', '🚚', 'Solicitud de traslado'),
  ('checkin_diario', '🚐', 'Check-in diario del vehículo'),
  ('lavado_vehiculo', '🧽', 'Lavado de carro'),
  ('salida_vehiculo', '🚗', 'Marcar salida'),
  ('carga_combustible', '⛽', 'Carga de combustible'),
  ('descarga_combustible', '🛢️', 'Descarga de combustible'),
  ('checkin_equipos', '💻', 'Checkin de equipos'),
  ('checkin_vehiculos', '🚚', 'Checkin de vehículos'),
  ('descuentos_dia', '🏷️', 'Descuentos del día'),
  ('cambio_negociacion', '🔁', 'Cambio de negociación'),
  ('cambio_retiro_entrega', '🚚', 'Cambio de retiro y entrega'),
  ('revision_gratis', '🔧', 'Revisión gratis'),
  ('conteo_inventario', '🧮', 'Conteo de inventario'),
  ('codigos_barras', '🔖', 'Códigos de barras'),
  ('checkin_llaves', '🔑', 'Checkin de llaves'),
  ('checkin_supervisor_tienda', '🛡️', 'Checkin Supervisor de Tienda'),
  ('deuda_colaborador', '🧾', 'Deuda de colaborador'),
  ('solicitud_deuda', '🧾', 'Solicitud de carga de deuda'),
  ('hacer_entrega', '📦', 'Hacer entrega'),
];

/// El nombre de una herramienta por su clave (la clave cruda si no se conoce).
String nombreDeHerramienta(String clave) {
  for (final h in herramientasDeGrupo) {
    if (h.$1 == clave) return '${h.$2} ${h.$3}';
  }
  return clave;
}

/// Un miembro de un grupo, como lo da `ajax/conv_detalle` (con su rol y si está en línea).
class MiembroGrupo {
  MiembroGrupo({
    required this.id,
    required this.nombre,
    required this.cargo,
    required this.correo,
    required this.rolGrupo,
    required this.esYo,
    required this.enLinea,
    this.foto = '',
    this.esDuenoServidor = false,
    this.soloPropios = false,
  });

  factory MiembroGrupo.fromJson(Map<String, dynamic> j) => MiembroGrupo(
        id: aInt(j['usuario_id']),
        nombre: aTexto(j['nombre_display']).trim(),
        cargo: aTexto(j['cargo']).isNotEmpty ? aTexto(j['cargo']) : aTexto(j['rol']),
        correo: aTexto(j['correo']),
        rolGrupo: aTexto(j['rol_grupo']),
        esYo: aBool(j['es_yo']),
        enLinea: aBool(j['en_linea']),
        foto: aTexto(j['foto']),
        esDuenoServidor: aBool(j['es_dueno']),
        soloPropios: aBool(j['solo_propios']),
      );

  final int id;
  final String nombre;
  final String cargo;
  final String correo;

  /// `propietario` o `miembro`.
  final String rolGrupo;
  final bool esYo;
  final bool enLinea;

  /// Su foto (la de su usuario del sistema); vacía si no tiene.
  final String foto;
  final bool esDuenoServidor;
  final bool soloPropios;

  bool get esDueno => rolGrupo == 'propietario' || esDuenoServidor;
}

/// Un enlace que alguien compartió en el chat.
class EnlaceCompartido {
  EnlaceCompartido({required this.url, required this.fecha});

  factory EnlaceCompartido.fromJson(Map<String, dynamic> j) => EnlaceCompartido(url: aTexto(j['url']), fecha: aFecha(j['fecha']));

  final String url;
  final DateTime? fecha;
}

/// La información de un chat (`ajax/conv_detalle?conv=`): en un grupo, su descripción, sus miembros y sus
/// herramientas; en un privado, la ficha de la otra persona; en los dos, lo que se compartió (fotos, archivos y
/// enlaces, lo último primero).
class DetalleChat {
  DetalleChat({
    required this.id,
    required this.esGrupo,
    required this.titulo,
    required this.descripcion,
    required this.esAdmin,
    required this.puedeHerramientas,
    required this.herramientas,
    required this.miembros,
    required this.persona,
    required this.esPropia,
    required this.fotos,
    required this.archivos,
    required this.enlaces,
    this.foto = '',
    this.puedeFoto = false,
    this.vistaRestringida = false,
    this.miVistaRestringida = false,
    this.puedeConfigurarVista = false,
    this.creadoPor = 0,
  });

  factory DetalleChat.fromJson(Map<String, dynamic> j) {
    final h = j['herramientas'];
    return DetalleChat(
      id: aInt(j['id']),
      esGrupo: aTexto(j['tipo']) == 'grupo',
      titulo: aTexto(j['titulo']),
      descripcion: aTexto(j['descripcion']),
      esAdmin: aBool(j['es_admin']),
      puedeHerramientas: aBool(j['puede_herramientas']),
      herramientas: h is List ? h.map((x) => x is Map ? aTexto(x['clave'] ?? x['clave_integracion']) : aTexto(x)).where((s) => s.isNotEmpty).toList() : const [],
      miembros: aListaDeMapas(j['miembros']).map(MiembroGrupo.fromJson).toList(),
      persona: j['usuario'] is Map<String, dynamic> ? j['usuario'] as Map<String, dynamic> : null,
      esPropia: aBool(j['es_propia']),
      fotos: aListaDeMapas(j['multimedia']).map(_adjuntoDe).toList(),
      archivos: aListaDeMapas(j['archivos']).map(_adjuntoDe).toList(),
      enlaces: aListaDeMapas(j['enlaces']).map(EnlaceCompartido.fromJson).toList(),
      // La del grupo, o la de la otra persona en un privado.
      foto: aTexto(j['tipo']) == 'grupo' ? aTexto(j['foto_url']) : aTexto(j['usuario'] is Map ? (j['usuario'] as Map)['foto'] : null),
      puedeFoto: aBool(j['puede_foto']),
      vistaRestringida: aBool(j['vista_restringida']),
      miVistaRestringida: aBool(j['mi_vista_restringida']),
      puedeConfigurarVista: aBool(j['puede_configurar_vista']),
      creadoPor: aInt(j['creado_por']),
    );
  }

  /// Las filas de `chat_adjuntos` tal como las devuelve la consulta (`nombre_original`, `mime_type`…).
  static Adjunto _adjuntoDe(Map<String, dynamic> f) {
    final nombre = aTexto(f['nombre_original']);
    final ext = aTexto(f['extension']).isNotEmpty ? aTexto(f['extension']) : (nombre.contains('.') ? nombre.split('.').last.toLowerCase() : '');
    return Adjunto(
      id: aInt(f['id']),
      nombre: nombre,
      mime: aTexto(f['mime_type']),
      tamanio: aInt(f['tamanio_bytes']),
      ext: ext,
    );
  }

  final int id;
  final bool esGrupo;
  final String titulo;
  final String descripcion;

  /// Administra el chat (o lo creó): puede eliminar el grupo.
  final bool esAdmin;

  /// El dueño del grupo, quien administra grupos o el Admin: puede cambiar el nombre, la descripción y las
  /// herramientas (la misma regla de `ajax_grupos.php`).
  final bool puedeHerramientas;
  final List<String> herramientas;
  final List<MiembroGrupo> miembros;

  /// En un privado: id, nombre, cedula, cargo, correo, telefono, en_linea.
  final Map<String, dynamic>? persona;
  final bool esPropia;
  final List<Adjunto> fotos;
  final List<Adjunto> archivos;
  final List<EnlaceCompartido> enlaces;

  /// La foto del grupo (o de la otra persona en un privado); vacía si no tiene.
  final String foto;

  /// Puede cambiar la foto del grupo: la misma regla que el nombre (`Fotos::puedeEditarGrupo`).
  final bool puedeFoto;
  final bool vistaRestringida;
  final bool miVistaRestringida;
  final bool puedeConfigurarVista;
  final int creadoPor;
}
