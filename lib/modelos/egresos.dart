import 'fichas.dart' as f show bolivares, usd;
import 'util.dart';

// «Egresos por aprobar» (app 0.9.45, 20 nov 2026, `App\Gastos\AprobacionEgresos`, Jesús: «todo egreso que se haga en el
// sistema debe ser aprobado por administración: María, Fabiola o Henry Maurera; un apartado donde salgan para aprobar, y en
// el chat también»). Todo egreso registrado a mano nace «Por aprobar»; lo aprueba o lo rechaza (con motivo) quien tiene
// `gastos.aprobar_egresos`. Aquí va lo que se lee del servidor y las cuentas de la pantalla, sin Flutter.

/// Las tres vistas, en el orden de sus pestañas (`?estado=` de `mi-panel/egresos`).
const vistasEgresos = ['por_aprobar', 'rechazado', 'aprobado'];

const nombreVistaEgresos = {'por_aprobar': 'Por aprobar', 'rechazado': 'Rechazados', 'aprobado': 'Aprobados'};

/// La decisión de un egreso, como la pinta el servidor (`AprobacionEgresos::fila`): «Aprobado» por quién y cuándo, la nota
/// (el motivo de un rechazo) y, si es automático, el módulo donde se aprobó («Nómina»).
class AprobacionEgreso {
  const AprobacionEgreso({required this.estado, this.label = '', this.por = '', this.cuando = '', this.nota = '', this.modulo = ''});

  /// `por_aprobar`, `aprobado` o `rechazado`.
  final String estado;
  final String label;
  final String por;

  /// Ya formateado por el servidor («20/11/2026 3:04 pm»).
  final String cuando;
  final String nota;
  final String modulo;

  bool get porAprobar => estado == 'por_aprobar';
  bool get aprobado => estado == 'aprobado';
  bool get rechazado => estado == 'rechazado';

  static AprobacionEgreso? deJson(dynamic v) {
    if (v is! Map<String, dynamic>) return null;
    final estado = aTexto(v['estado']);
    if (!vistasEgresos.contains(estado)) return null;
    return AprobacionEgreso(
      estado: estado,
      label: aTexto(v['label']).trim(),
      por: aTexto(v['por']).trim(),
      cuando: aTexto(v['cuando']).trim(),
      nota: aTexto(v['nota']).trim(),
      modulo: aTexto(v['modulo']).trim(),
    );
  }
}

/// Lo que dice una ficha del chat de su egreso HOY (`egresos/estados`): la ficha guardada es de cuando se publicó.
class EstadoEgreso {
  const EstadoEgreso({this.aprobacion, this.texto = '', this.puedeDecidir = false, this.esMio = false});

  factory EstadoEgreso.fromJson(Map<String, dynamic> j) => EstadoEgreso(
        aprobacion: AprobacionEgreso.deJson(j['aprobacion']),
        texto: aTexto(j['texto']).trim(),
        puedeDecidir: aBool(j['puede_decidir']),
        esMio: aBool(j['es_mio']),
      );

  /// Null en un egreso de antes de la aprobación (o uno que no es egreso): la ficha no pinta nada.
  final AprobacionEgreso? aprobacion;

  /// «Por aprobar», «Aprobado por María Figueroa», «Aprobado en Nómina por Iván Gil», «Rechazado por …».
  final String texto;
  final bool puedeDecidir;
  final bool esMio;
}

class Egreso {
  const Egreso({
    required this.id,
    this.tipo = 'Egreso',
    this.fecha = '',
    this.fechaIso = '',
    this.hora = '',
    required this.descripcion,
    this.categoria = '',
    this.cuenta = '',
    this.formaPago = '',
    this.referencia = '',
    this.beneficiario = '',
    this.observacion = '',
    this.bs = 0,
    this.usd = 0,
    this.comision = 0,
    this.tasa = 0,
    this.registro = '',
    this.esMio = false,
    this.soportes = const [],
    this.aprobacion,
    this.texto = '',
    this.puedeDecidir = false,
  });

  factory Egreso.fromJson(Map<String, dynamic> j) {
    final id = aInt(j['id']);
    return Egreso(
      id: id,
      tipo: aTexto(j['tipo']).trim().isEmpty ? 'Egreso' : aTexto(j['tipo']).trim(),
      fecha: aTexto(j['fecha']).trim(),
      fechaIso: aTexto(j['fecha_iso']).trim(),
      hora: aTexto(j['hora']).trim(),
      descripcion: aTexto(j['descripcion']).trim().isEmpty ? 'Egreso #$id' : aTexto(j['descripcion']).trim(),
      categoria: aTexto(j['categoria']).trim(),
      cuenta: aTexto(j['cuenta']).trim(),
      formaPago: aTexto(j['forma_pago']).trim(),
      referencia: aTexto(j['referencia']).trim(),
      beneficiario: aTexto(j['beneficiario']).trim(),
      observacion: aTexto(j['observacion']).trim(),
      bs: aNum(j['bs']).toDouble(),
      usd: aNum(j['usd']).toDouble(),
      comision: aNum(j['comision']).toDouble(),
      tasa: aNum(j['tasa']).toDouble(),
      registro: aTexto(j['registro']).trim(),
      esMio: aBool(j['es_mio']),
      soportes: [for (final s in (j['soportes'] is List ? j['soportes'] as List : const [])) aTexto(s).trim()].where((s) => s.isNotEmpty).toList(),
      aprobacion: AprobacionEgreso.deJson(j['aprobacion']),
      texto: aTexto(j['texto']).trim(),
      puedeDecidir: aBool(j['puede_decidir']),
    );
  }

  final int id;

  /// «Egreso» o «Reembolso».
  final String tipo;

  /// «20/11/2026», y su ISO (`2026-11-20`) para agrupar por día.
  final String fecha;
  final String fechaIso;

  /// Cuándo se registró («3:04 pm»).
  final String hora;
  final String descripcion;
  final String categoria;
  final String cuenta;
  final String formaPago;
  final String referencia;
  final String beneficiario;
  final String observacion;
  final double bs;
  final double usd;
  final double comision;
  final double tasa;

  /// Quién lo registró.
  final String registro;
  final bool esMio;

  /// Direcciones relativas; las que terminan en `.pdf` son PDF y las demás, fotos.
  final List<String> soportes;
  final AprobacionEgreso? aprobacion;
  final String texto;
  final bool puedeDecidir;

  /// El estado en que está, aunque el servidor no mandara la aprobación (una lista de «Por aprobar» la trae siempre).
  String get estado => aprobacion?.estado ?? 'por_aprobar';

  /// Lo que se ve de cuánto fue: en Bs con su equivalente en $ debajo, o solo en $ (`monto` de la web).
  ({String uno, String dos}) get monto => bs > 0 ? (uno: f.bolivares(bs), dos: usd > 0 ? f.usd(usd) : '') : (uno: f.usd(usd), dos: '');

  /// «Categoría · forma de pago · cuenta», lo que va debajo del título en la fila.
  String get meta => [categoria, formaPago, cuenta].where((t) => t.isNotEmpty).join(' · ');

  /// Todo lo que el buscador mira, en minúsculas y sin acentos (`filtrados` de la web).
  String get busqueda => normalEgr([
        '#$id',
        descripcion,
        categoria,
        cuenta,
        formaPago,
        referencia,
        beneficiario,
        registro,
        texto,
        aprobacion?.nota ?? '',
      ].join(' '));
}

/// La lista de una vista (`mi-panel/egresos?estado=`).
class DatosEgresos {
  const DatosEgresos({
    required this.estado,
    required this.puedeAprobar,
    required this.porAprobar,
    required this.rechazados,
    required this.aprobadosHoy,
    required this.hayMas,
    required this.tope,
    required this.egresos,
  });

  factory DatosEgresos.fromJson(Map<String, dynamic> j) {
    final c = aMapa(j['cuantos']);
    final estado = aTexto(j['estado']);
    return DatosEgresos(
      estado: vistasEgresos.contains(estado) ? estado : 'por_aprobar',
      puedeAprobar: aBool(j['puede_aprobar']),
      porAprobar: aInt(c['por_aprobar']),
      rechazados: aInt(c['rechazado']),
      aprobadosHoy: aInt(c['aprobados_hoy']),
      hayMas: aBool(j['hay_mas']),
      tope: aInt(j['tope']),
      egresos: aListaDeMapas(j['egresos']).map(Egreso.fromJson).where((e) => e.id > 0).toList(),
    );
  }

  final String estado;
  final bool puedeAprobar;

  /// Los que esperan en el negocio, los rechazados que siguen así y los aprobados hoy en Flujo de caja.
  final int porAprobar;
  final int rechazados;
  final int aprobadosHoy;
  final bool hayMas;
  final int tope;
  final List<Egreso> egresos;

  /// Lo mismo, con un egreso menos y los números al día: lo que se ve en cuanto se decide, sin esperar otra carga.
  DatosEgresos sinEl(int id, {required String quedo}) {
    final quitado = egresos.any((e) => e.id == id);
    return DatosEgresos(
      estado: estado,
      puedeAprobar: puedeAprobar,
      porAprobar: quitado && estado == 'por_aprobar' && porAprobar > 0 ? porAprobar - 1 : porAprobar,
      rechazados: quedo == 'rechazado' ? rechazados + 1 : rechazados,
      aprobadosHoy: quedo == 'aprobado' ? aprobadosHoy + 1 : aprobadosHoy,
      hayMas: hayMas,
      tope: tope,
      egresos: [for (final e in egresos) if (e.id != id) e],
    );
  }
}

/// En minúsculas y sin acentos («Débito» = «debito»), para buscar.
String normalEgr(String t) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñç';
  const a = 'aaaaeeeeiiiioooouuuunc';
  final b = StringBuffer();
  for (final r in t.toLowerCase().runes) {
    final ch = String.fromCharCode(r);
    final i = de.indexOf(ch);
    b.write(i >= 0 ? a[i] : ch);
  }
  return b.toString();
}

/// Los que deja el buscador.
List<Egreso> filtrarEgresos(List<Egreso> lista, String q) {
  final t = normalEgr(q).trim();
  if (t.isEmpty) return lista;
  return [for (final e in lista) if (e.busqueda.contains(t)) e];
}

/// Los días de la lista, en el orden en que llegan (por aprobar, los más viejos primero; lo decidido, lo último primero),
/// cada uno con sus egresos y lo que suman en $.
List<({String dia, List<Egreso> egresos, double usd})> porDiaEgresos(List<Egreso> lista) {
  final orden = <String>[];
  final grupos = <String, List<Egreso>>{};
  for (final e in lista) {
    if (!grupos.containsKey(e.fechaIso)) {
      orden.add(e.fechaIso);
      grupos[e.fechaIso] = [];
    }
    grupos[e.fechaIso]!.add(e);
  }
  return [
    for (final d in orden) (dia: d, egresos: grupos[d]!, usd: grupos[d]!.fold<double>(0, (s, e) => s + e.usd)),
  ];
}

/// Lo que suman en $ los egresos de una lista.
double sumaUsdEgresos(List<Egreso> lista) => lista.fold<double>(0, (s, e) => s + e.usd);

const _diasEgr = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
const _mesesEgr = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

/// El título de un día: «Hoy · Viernes 20 de noviembre», «Ayer · …», o «Lunes 3 de noviembre» (con el año si no es este),
/// como `diaLargo` de la web.
String diaLargoEgresos(String iso, DateTime hoy) {
  final d = DateTime.tryParse(iso);
  if (d == null) return 'Sin fecha';
  final h = DateTime(hoy.year, hoy.month, hoy.day);
  final dif = h.difference(DateTime(d.year, d.month, d.day)).inDays;
  final dia = _diasEgr[d.weekday - 1];
  var base = '${dia[0].toUpperCase()}${dia.substring(1)} ${d.day} de ${_mesesEgr[d.month - 1]}';
  if (dif == 0) return 'Hoy · $base';
  if (dif == 1) return 'Ayer · $base';
  if (d.year != h.year) base = '$base de ${d.year}';
  return base;
}

/// El que sigue después de aprobar [id] (`siguienteDe` de la web): el próximo de la lista que todavía se puede decidir,
/// o, si no queda ninguno después, el primero de los que quedan antes. Null si ya no queda ninguno.
Egreso? siguienteEgreso(List<Egreso> lista, int id) {
  final i = lista.indexWhere((e) => e.id == id);
  final resto = [for (final e in lista) if (e.id != id && e.puedeDecidir) e];
  if (resto.isEmpty) return null;
  final despues = [for (final e in lista.skip(i + 1)) if (e.puedeDecidir) e];
  return despues.isNotEmpty ? despues.first : resto.first;
}

/// Lo que dice la franja de una ficha debajo de su estado (`htmlEstado` de `chat-egresos.js`): el motivo y cuándo de lo
/// decidido; de uno que espera, qué hacer (a quien decide) o quién lo aprueba.
String detalleDeEstadoEgreso(EstadoEgreso e) {
  final a = e.aprobacion;
  if (a == null) return '';
  if (a.porAprobar) {
    return e.puedeDecidir ? 'Revisa el soporte y decide.' : 'Lo aprueban María, Fabiola o Henry. El día no se cierra mientras espere.';
  }
  return [if ((a.rechazado || a.aprobado) && a.nota.isNotEmpty) '«${a.nota}»', if (a.cuando.isNotEmpty) a.cuando].join(' · ');
}

/// El mínimo y el máximo de letras del motivo de un rechazo (`AprobacionEgresos::MOTIVO_MIN`/`MAX`).
const motivoMinEgreso = 5;
const motivoMaxEgreso = 500;
