import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../config.dart' show apiBase;
import '../estado/cashea_estado.dart' show czNumero, czPlural;
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart' show abrirEnlace;
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import 'visor_imagenes.dart';

// «Colaboradores» de Mi panel (app 0.9.15, 3 nov 2026). Marcos: la gente del grupo como en el teléfono, por caras, y la
// ficha de cada uno con un resumen «más completo, fácil e intuitivo» (la línea de vida no se entendió). Es la página del
// teléfono de la web (`chat/colaboradores.blade.php`) en nativo: la cuadrícula de caras con el anillo ámbar de quien pide
// atención (contrato vencido o por vencer, sin rostro), los filtros por estado y tienda y el buscador; al tocar una cara,
// la foto crece hasta la ficha (el único vuelo de la pantalla): cómo contactarlo, lo que viene, su resumen por temas —
// tocar uno abre su detalle en una hoja— y sus datos.
//
// Todo lo cuenta el servidor (`App\Colaboradores\EnMiPanel`, por `mi-panel/colaboradores/*` con los métodos de la web):
// cada parte de la ficha sale solo a quien tiene su permiso de siempre. La foto y los documentos van con el token
// (la web los sirve con la sesión), y subir un documento es el `documentoSubir` de la web.

// ── El mundo de la página (`:root` de `chat/colaboradores.blade.php`), con sus capas de noche ──

Color get _cSuelo => pal.pantalla(const Color(0xFFF1F5F9));
Color get _cPapel => pal.tarjeta;
Color get _cHueco => pal.claro(const Color(0xFFF8FAFC));
Color get _cTinta => pal.tinta;
Color get _cTinta2 => pal.oscuro(const Color(0xFF334155));
Color get _cGris => pal.oscuro(const Color(0xFF475569));
Color get _cGris2 => pal.oscuro(const Color(0xFF64748B));
Color get _cLinea => pal.claro(const Color(0xFFE2E8F0));
Color get _cLinea2 => pal.claro(const Color(0xFFCBD5E1));
Color get _cAzul => pal.oscuro(const Color(0xFF1D4ED8));
Color get _cAzulVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _cVerde => pal.oscuro(const Color(0xFF15803D));
Color get _cVerdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get _cAmbar => pal.oscuro(const Color(0xFFB45309));
const _cAnillo = Color(0xFFD97706);
Color get _cAmbarVelo => pal.claro(const Color(0xFFFEF3C7));
Color get _cAmbarFondo => pal.claro(const Color(0xFFFFFBEB));
Color get _cAmbarBorde => pal.claro(const Color(0xFFFCD34D));
Color get _cRojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _cRojoVelo => pal.claro(const Color(0xFFFEE2E2));
Color get _cVioleta => pal.oscuro(const Color(0xFF6D28D9));
Color get _cVioletaVelo => pal.claro(const Color(0xFFEDE9FE));
Color get _cCian => pal.oscuro(const Color(0xFF0E7490));
Color get _cCianVelo => pal.claro(const Color(0xFFCFFAFE));
Color get _cRosa => pal.oscuro(const Color(0xFF9D174D));
Color get _cRosaVelo => pal.claro(const Color(0xFFFCE7F3));
Color get _cCeleste => pal.oscuro(const Color(0xFF075985));
Color get _cCelesteVelo => pal.claro(const Color(0xFFE0F2FE));

const _tabular = [FontFeature.tabularFigures()];

/// La curva fuerte de salida de la web (`--ease`).
const _salida = Cubic(0.23, 1, 0.32, 1);

/// `--sombra-2` de la web; de noche las tarjetas llevan además su borde, porque la sombra no se ve.
List<BoxShadow> get _sombra => const [
      BoxShadow(color: Color(0x0D0F172A), blurRadius: 2, offset: Offset(0, 1)),
      BoxShadow(color: Color(0x380F172A), blurRadius: 28, spreadRadius: -16, offset: Offset(0, 12)),
    ];
Border? get _bordeNoche => pal.nocturno ? Border.all(color: _cLinea) : null;

/// Los tonos de las iniciales cuando no hay foto (fondo, letra): siempre el mismo para la misma persona (`TINTES`).
const _tintes = [
  (Color(0xFFDBEAFE), Color(0xFF1E40AF)),
  (Color(0xFFDCFCE7), Color(0xFF166534)),
  (Color(0xFFFEF3C7), Color(0xFF92400E)),
  (Color(0xFFFCE7F3), Color(0xFF9D174D)),
  (Color(0xFFEDE9FE), Color(0xFF5B21B6)),
  (Color(0xFFE0F2FE), Color(0xFF075985)),
  (Color(0xFFFFEDD5), Color(0xFF9A3412)),
];

(Color, Color) _tinte(int id) {
  final t = _tintes[id.abs() % _tintes.length];
  return (pal.claro(t.$1), pal.oscuro(t.$2));
}

// ── Los nombres, como la web (`primero`, `apellido`, `bonito`, `frase`, `corto`) ──

const _sinTilde = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n', 'à': 'a', 'è': 'e', 'ì': 'i', 'ò': 'o', 'ù': 'u'};

/// Para buscar: en minúsculas y sin tildes («Pérez» y «perez» son lo mismo).
String _norm(String s) {
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    b.write(_sinTilde[ch] ?? ch);
  }
  return b.toString();
}

String _primero(String s) {
  final w = s.trim().split(RegExp(r'\s+'));
  return w.isEmpty ? '' : w.first;
}

/// El primer apellido entero: «De León», «Del Valle», no «De».
String _apellido(String s) {
  final out = <String>[];
  for (final w in s.trim().split(RegExp(r'\s+'))) {
    if (w.isEmpty) continue;
    out.add(w);
    if (!RegExp(r'^(de|del|la|las|los|y|da|di)$', caseSensitive: false).hasMatch(w)) break;
  }
  return out.join(' ');
}

bool _todoMayus(String s) => s.isNotEmpty && s == s.toUpperCase() && RegExp(r'[A-ZÁÉÍÓÚÑ]{2}').hasMatch(s);

/// Lo escrito todo en MAYÚSCULAS se enseña como lo demás, palabra por palabra: «HENRY MAURERA» → «Henry Maurera»,
/// «Henry DE LA CRUZ» → «Henry de la Cruz». La búsqueda sigue usando lo guardado.
String colabBonito(String s) {
  var i = 0;
  return s.trim().splitMapJoin(
    RegExp(r'\S+'),
    onMatch: (m) {
      final w = m[0]!;
      final primera = i++ == 0;
      if (!_todoMayus(w)) return w;
      final l = w.toLowerCase();
      if (!primera && RegExp(r'^(de|del|la|las|los|y)$').hasMatch(l)) return l;
      return l[0].toUpperCase() + l.substring(1);
    },
    onNonMatch: (n) => n,
  );
}

/// Un cargo o un texto en MAYÚSCULAS, en frase: «VENDEDOR DE CALLE» → «Vendedor de calle».
String _frase(String s) {
  final t = s.trim();
  return _todoMayus(t) ? t[0] + t.substring(1).toLowerCase() : t;
}

/// Como se ve en la cuadrícula: el primer nombre y el primer apellido entero (`corto` de la web).
String colabNombreCorto(String nombre, String apellido) => colabBonito('${_primero(nombre)} ${_apellido(apellido)}'.trim());

String _cortoDe(Map<String, dynamic> p) => colabNombreCorto(txt(p, 'nombre'), txt(p, 'apellido'));

String _iniciales(Map<String, dynamic> p) {
  final a = _primero(txt(p, 'nombre'));
  final b = _primero(txt(p, 'apellido'));
  final s = '${a.isEmpty ? '' : a[0]}${b.isEmpty ? '' : b[0]}'.toUpperCase();
  return s.isEmpty ? '?' : s;
}

List<String> _avisos(Map<String, dynamic> p) =>
    p['avisos'] is List ? [for (final a in p['avisos'] as List) if (aTexto(a).trim().isNotEmpty) aTexto(a).trim()] : const <String>[];

/// Los estados del contrato (7 nov 2026, `Contrato::estadoDe` del servidor), en el orden de los chips.
const _estadosContrato = [('vigente', 'Contrato vigente'), ('por_vencer', 'Por vencer'), ('vencido', 'Vencido'), ('sin', 'Sin contrato')];

/// El estado del contrato de un activo (`vigente`, `por_vencer`, `vencido` o `sin`), o '' si no se sabe (un servidor de antes).
String _estadoContrato(Map<String, dynamic> p) => txt(p, 'estado') == 'activo' && p['contrato'] is Map ? txt(aMapa(p['contrato']), 'estado') : '';

/// El color del punto de cada estado del contrato.
Color _colorContrato(String estado) => switch (estado) {
      'vigente' => _cVerde,
      'por_vencer' => _cAnillo,
      'vencido' => _cRojo,
      _ => _cGris2,
    };

/// La cara viene como la dirección de la web (`/chat/mi-panel/colaboradores/foto/{id}?v=…`, con la sesión); la app la
/// pide a la del token, con la misma marca de tiempo (una foto nueva es otra dirección).
String _urlFoto(String u) {
  if (u.isEmpty) return '';
  final m = RegExp(r'/colaboradores/foto/(\d+)').firstMatch(u);
  if (m == null) return urlDelSitio(u);
  final v = Uri.tryParse(u)?.queryParameters['v'] ?? '';
  return '$apiBase/mi-panel/colaboradores/foto/${m.group(1)}${v.isEmpty ? '' : '?v=${Uri.encodeQueryComponent(v)}'}';
}

String _iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _fechaCorta(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _peso(int bytes) {
  final mb = bytes / 1048576;
  return mb < 0.1 ? '${math.max(1, (bytes / 1024).round())} KB' : '${czNumero(mb, 1)} MB';
}

/// Los archivos que acepta `documentoSubir` (`Documento::EXTENSIONES`) y su tope (30 MB, `max:30720`).
const colabExtensiones = ['pdf', 'doc', 'docx', 'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'odt', 'rtf', 'txt'];
const colabTopeMb = 30;

String _mimeDe(String ext) => switch (ext) {
      'pdf' => 'application/pdf',
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'bmp' => 'image/bmp',
      'doc' => 'application/msword',
      'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'odt' => 'application/vnd.oasis.opendocument.text',
      'rtf' => 'application/rtf',
      _ => 'text/plain',
    };

// ── El botón de Mi panel ──

/// Lo que dice el botón: los activos y cuántos piden atención (`EnMiPanel::resumen`). Sin señal, null: el botón se
/// queda sin número, nunca con un 0 falso.
Future<({int activos, int atencion})?> pedirResumenColaboradores(Api api) async {
  try {
    final r = exigirExito(await api.get('/mi-panel/colaboradores/resumen'));
    if (!r.containsKey('activos')) return null;
    return (activos: aInt(r['activos']), atencion: aInt(r['atencion']));
  } on ApiError {
    return null;
  }
}

/// El botón «Colaboradores» de Mi panel, como el de la web: el 📇, los activos y, debajo, cuántos piden atención (en
/// ámbar) o «Activos, todo al día». El número llega después de pintarse el panel; [vez] cambia cada vez que el panel se
/// pone al día y entonces lo vuelve a pedir.
class BotonColaboradoresPanel extends StatefulWidget {
  const BotonColaboradoresPanel({super.key, required this.api, required this.alTocar, this.vez});

  final Api api;
  final VoidCallback alTocar;
  final Object? vez;

  @override
  State<BotonColaboradoresPanel> createState() => _BotonColaboradoresPanelState();
}

class _BotonColaboradoresPanelState extends State<BotonColaboradoresPanel> {
  ({int activos, int atencion})? _r;

  @override
  void initState() {
    super.initState();
    _pedir();
  }

  @override
  void didUpdateWidget(covariant BotonColaboradoresPanel old) {
    super.didUpdateWidget(old);
    if (!identical(old.vez, widget.vez)) _pedir();
  }

  Future<void> _pedir() async {
    final r = await pedirResumenColaboradores(widget.api);
    if (mounted && r != null) setState(() => _r = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final at = r?.atencion ?? 0;
    final sub = r == null ? 'La gente del grupo' : (at > 0 ? (at == 1 ? '1 pide atención' : '${czNumero(at, 0)} piden atención') : 'Activos, todo al día');
    final etiqueta = r == null ? 'Colaboradores' : 'Colaboradores: ${r.activos} activos${at > 0 ? ', $at ${at == 1 ? 'pide' : 'piden'} atención' : ''}';
    return Semantics(
      button: true,
      label: etiqueta,
      excludeSemantics: true,
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: widget.alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 118),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: pal.claro(const Color(0xFFE7E9EC))),
              boxShadow: const [BoxShadow(color: Color(0x0D11111A), blurRadius: 2, offset: Offset(0, 1))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _cCelesteVelo, borderRadius: BorderRadius.circular(13)),
                      child: const Text('📇', style: TextStyle(fontSize: 21)),
                    ),
                    const Spacer(),
                    if (r != null)
                      Text(czNumero(r.activos, 0), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: _tabular)),
                  ],
                ),
                const SizedBox(height: 10),
                Text('Colaboradores', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2)),
                const SizedBox(height: 4),
                Text(sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: at > 0 ? _cAmbar : _cGris2, fontFeatures: _tabular)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── La cara ──

/// La cara de una persona: las iniciales en su tinte siempre debajo (mientras la foto carga, o si no carga, se ve quién
/// es, no un círculo gris), la foto encima y, si pide atención, el anillo ámbar separado por un aro del papel.
class _Cara extends StatelessWidget {
  const _Cara({required this.p, required this.lado, required this.cabeceras});

  final Map<String, dynamic> p;
  final double lado;
  final Map<String, String> cabeceras;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = _tinte(aInt(p['id']));
    final url = _urlFoto(txt(p, 'foto'));
    final at = _avisos(p).isNotEmpty;
    return Container(
      width: lado,
      height: lado,
      decoration: BoxDecoration(
        color: fondo,
        shape: BoxShape.circle,
        // La primera sombra se pinta debajo: el ámbar de 3 px por fuera y el aro del papel de 3 px por dentro.
        boxShadow: at ? [const BoxShadow(color: _cAnillo, spreadRadius: 6), BoxShadow(color: _cPapel, spreadRadius: 3)] : null,
      ),
      child: ClipOval(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Text(_iniciales(p), style: TextStyle(fontSize: lado * 0.34, fontWeight: FontWeight.w800, color: letra, letterSpacing: -0.5)),
            ),
            if (url.isNotEmpty)
              Image.network(
                url,
                headers: cabeceras,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                frameBuilder: (context, hijo, frame, sincronica) => frame == null && !sincronica ? const SizedBox.shrink() : hijo,
                errorBuilder: (context, error, pila) => const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}

// ── La cuadrícula ──

class ColaboradoresPantalla extends StatefulWidget {
  const ColaboradoresPantalla({super.key, required this.api});

  final Api api;

  @override
  State<ColaboradoresPantalla> createState() => _ColaboradoresPantallaState();
}

class _ColaboradoresPantallaState extends State<ColaboradoresPantalla> {
  List<Map<String, dynamic>> _gente = const [];
  List<Map<String, dynamic>> _tiendas = const [];
  String _hoy = '';
  bool _cargada = false;
  bool _cargando = false;
  String? _error;

  /// `activo`, `suspendido`, `retirado`, `egreso` o `todos`.
  String _estado = 'activo';
  bool _atencion = false;

  /// El estado del contrato que se filtra (de los activos), o '' para todos.
  String _contrato = '';
  int? _tienda;
  String _q = '';

  final _buscar = TextEditingController();
  Timer? _espera;
  final _lista = ScrollController();

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _buscar.dispose();
    _lista.dispose();
    super.dispose();
  }

  String _mensaje(ApiError e) => e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;

  Future<void> _cargar() async {
    if (_cargando) return;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/colaboradores/lista'));
      _gente = aListaDeMapas(r['gente']);
      _tiendas = aListaDeMapas(r['tiendas']);
      _hoy = txt(r, 'hoy');
      _cargada = true;
      if (_tienda != null && !_tiendas.any((t) => aInt(t['id']) == _tienda)) _tienda = null;
    } on ApiError catch (e) {
      _error = _mensaje(e);
      if (_cargada && mounted) avisoCorto(context, _error!, mal: true);
    }
    if (mounted) setState(() => _cargando = false);
  }

  bool _enTienda(Map<String, dynamic> p) => _tienda == null || aInt(p['tienda_id']) == _tienda;

  bool _coincide(Map<String, dynamic> p) {
    if (_q.isEmpty) return true;
    final q = _norm(_q);
    return _norm('${txt(p, 'nombre')} ${txt(p, 'apellido')}').contains(q) ||
        _norm(txt(p, 'cedula')).contains(q) ||
        _norm(txt(p, 'cargo')).contains(q) ||
        _norm(txt(p, 'tienda')).contains(q);
  }

  List<Map<String, dynamic>> get _visibles => [
        for (final p in _gente)
          if ((_estado == 'todos' || txt(p, 'estado') == _estado) &&
              (!_atencion || _avisos(p).isNotEmpty) &&
              (_contrato.isEmpty || _estadoContrato(p) == _contrato) &&
              _enTienda(p) &&
              _coincide(p))
            p,
      ];

  void _arriba() {
    if (_lista.hasClients) _lista.jumpTo(0);
  }

  void _elegirEstado(String e) {
    setState(() {
      _estado = e;
      if (e != 'activo') {
        _atencion = false;
        _contrato = '';
      }
    });
    _arriba();
  }

  /// Ver solo los activos con ese estado del contrato; tocar el elegido lo quita.
  void _alternarContrato(String k) {
    setState(() {
      _contrato = _contrato == k ? '' : k;
      if (_contrato.isNotEmpty) _estado = 'activo';
    });
    _arriba();
  }

  void _alternarAtencion() {
    setState(() {
      _atencion = !_atencion;
      if (_atencion) _estado = 'activo';
    });
    _arriba();
  }

  void _alBuscar(String v) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 90), () {
      if (!mounted) return;
      final t = v.trim();
      setState(() => _q = t.length > 60 ? t.substring(0, 60) : t);
    });
  }

  Future<void> _elegirTienda() async {
    final cuenta = <int, int>{};
    for (final p in _gente) {
      final t = aInt(p['tienda_id']);
      if (txt(p, 'estado') == 'activo' && t > 0) cuenta[t] = (cuenta[t] ?? 0) + 1;
    }
    final elegida = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: _cPapel,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
              child: Text('Ver la gente de', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _cTinta, letterSpacing: -0.3)),
            ),
            _OpcionTienda(clave: 'c_tienda_0', nombre: 'Todas las tiendas', marcada: _tienda == null, alTocar: () => Navigator.of(ctx).pop(0)),
            Divider(height: 12, color: _cLinea),
            for (final t in _tiendas)
              _OpcionTienda(
                clave: 'c_tienda_${aInt(t['id'])}',
                nombre: txt(t, 'nombre'),
                cuenta: czPlural(cuenta[aInt(t['id'])] ?? 0, 'activo', 'activos'),
                marcada: _tienda == aInt(t['id']),
                alTocar: () => Navigator.of(ctx).pop(aInt(t['id'])),
              ),
          ],
        ),
      ),
    );
    if (elegida == null || !mounted) return;
    setState(() => _tienda = elegida == 0 ? null : elegida);
    _arriba();
  }

  void _abrir(Map<String, dynamic> p) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ColaboradorFichaPantalla(api: widget.api, persona: p, hoy: _hoy)));
  }

  // ── Los chips: cada estado con su número (de la tienda elegida), «Piden atención» y la tienda ──

  List<Widget> _chips() {
    final cuenta = <String, int>{'todos': 0};
    final contratos = <String, int>{};
    var atencion = 0;
    for (final p in _gente) {
      if (!_enTienda(p)) continue;
      final e = txt(p, 'estado');
      cuenta[e] = (cuenta[e] ?? 0) + 1;
      cuenta['todos'] = cuenta['todos']! + 1;
      if (_avisos(p).isNotEmpty) atencion++;
      final k = _estadoContrato(p);
      if (k.isNotEmpty) contratos[k] = (contratos[k] ?? 0) + 1;
    }
    Widget? estado(String k, String nombre) {
      final n = cuenta[k] ?? 0;
      if (k != 'activo' && k != 'todos' && n == 0 && _estado != k) return null;
      return _Chip(clave: 'c_estado_$k', texto: nombre, numero: n, pulsado: _estado == k, alTocar: () => _elegirEstado(k));
    }

    Map<String, dynamic>? tienda;
    for (final t in _tiendas) {
      if (aInt(t['id']) == _tienda) tienda = t;
    }
    // Lo que más se usa va primero: «Activos», «Piden atención» y la tienda se ven sin deslizar la fila.
    final chips = <Widget>[
      estado('activo', 'Activos')!,
      if (atencion > 0 || _atencion)
        _Chip(clave: 'c_atencion', texto: 'Piden atención', numero: atencion, pulsado: _atencion, ambar: true, icono: Icons.warning_amber_rounded, alTocar: _alternarAtencion),
      if (_tiendas.length > 1 || _tienda != null)
        _Chip(
          clave: 'c_tiendas',
          texto: tienda == null ? 'Todas las tiendas' : txt(tienda, 'nombre'),
          pulsado: _tienda != null,
          icono: Icons.storefront_outlined,
          flecha: true,
          alTocar: _elegirTienda,
        ),
      // El contrato de los activos (7 nov 2026), con su punto de color; un servidor de antes no lo manda y no salen.
      if (_gente.any((p) => p['contrato'] is Map))
        for (final (k, nombre) in _estadosContrato)
          if ((contratos[k] ?? 0) > 0 || _contrato == k)
            _Chip(clave: 'c_contrato_$k', texto: nombre, numero: contratos[k] ?? 0, pulsado: _contrato == k, punto: _colorContrato(k), alTocar: () => _alternarContrato(k)),
    ];
    for (final (k, n) in const [('suspendido', 'Suspendidos'), ('retirado', 'Retirados'), ('egreso', 'Egreso'), ('todos', 'Todos')]) {
      final c = estado(k, n);
      if (c != null) chips.add(c);
    }
    return chips;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _cSuelo,
      appBar: AppBar(
        backgroundColor: _cSuelo,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: const Text('Colaboradores'),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(_cargada ? 112 : 64),
          child: Column(
            children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 2, 16, 10), child: _buscador()),
              if (_cargada)
                SizedBox(
                  height: 36,
                  child: ListView(
                    key: const ValueKey('c_chips'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final (i, c) in _chips().indexed) ...[if (i > 0) const SizedBox(width: 8), c],
                    ],
                  ),
                ),
              if (_cargada) const SizedBox(height: 10),
              SizedBox(height: 2, child: _cargando && _cargada ? const LinearProgressIndicator(minHeight: 2) : null),
            ],
          ),
        ),
      ),
      body: !_cargada ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar) : _cuadricula(),
    );
  }

  Widget _buscador() {
    return TextField(
      key: const ValueKey('c_q'),
      controller: _buscar,
      onChanged: (v) {
        setState(() {});
        _alBuscar(v);
      },
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 16, color: _cTinta),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: _cPapel,
        hintText: 'Nombre, cédula, cargo o tienda',
        hintStyle: TextStyle(color: _cGris2),
        prefixIcon: Icon(Icons.search_rounded, color: _cGris2, size: 21),
        suffixIcon: _buscar.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Borrar la búsqueda',
                icon: Icon(Icons.close_rounded, color: _cGris2, size: 20),
                onPressed: () {
                  _buscar.clear();
                  _espera?.cancel();
                  setState(() => _q = '');
                },
              ),
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _cLinea)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _cLinea)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _cAzul, width: 2)),
      ),
    );
  }

  Widget _cuadricula() {
    final lista = _visibles;
    final at = lista.where((p) => _avisos(p).isNotEmpty).length;
    final cuenta = '${czPlural(lista.length, 'persona', 'personas')}${at > 0 && !_atencion ? ' · ${czPlural(at, 'pide atención', 'piden atención')}' : ''}';
    final filas = (lista.length / 3).ceil();
    final cabeceras = widget.api.cabeceras;
    return RefreshIndicator(
      onRefresh: _cargar,
      child: CustomScrollView(
        key: const ValueKey('c_lista'),
        controller: _lista,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
            sliver: SliverToBoxAdapter(
              child: Text(cuenta, key: const ValueKey('c_cuenta'), style: TextStyle(fontSize: 13.5, color: _cGris, fontFeatures: _tabular)),
            ),
          ),
          if (lista.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              sliver: SliverToBoxAdapter(
                child: _Vacio(
                  titulo: _q.isNotEmpty ? 'Nadie coincide con «$_q»' : 'Nadie aquí',
                  texto: _q.isNotEmpty ? 'Prueba con otra parte del nombre, la cédula o el cargo.' : 'No hay colaboradores con estos filtros.',
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(10, 0, 10, 28 + MediaQuery.paddingOf(context).bottom),
              sliver: SliverList.builder(
                itemCount: filas,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var k = 0; k < 3; k++)
                        Expanded(
                          child: i * 3 + k < lista.length ? _Celda(p: lista[i * 3 + k], cabeceras: cabeceras, alTocar: () => _abrir(lista[i * 3 + k])) : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.clave,
    required this.texto,
    required this.pulsado,
    required this.alTocar,
    this.numero,
    this.ambar = false,
    this.icono,
    this.flecha = false,
    this.punto,
  });

  final String clave;
  final String texto;
  final int? numero;
  final bool pulsado;
  final bool ambar;
  final IconData? icono;
  final bool flecha;

  /// El punto de color delante del texto (el estado del contrato).
  final Color? punto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    // Pulsado: la tinta (o el ámbar fijo) de fondo; el texto, el papel. El ámbar pulsado no cambia de noche: es su
    // propio fondo y el blanco se lee encima.
    final Color fondo;
    final Color letra;
    final Color cifra;
    final Color? borde;
    if (pulsado) {
      fondo = ambar ? const Color(0xFFB45309) : _cTinta;
      letra = ambar ? Colors.white : _cPapel;
      cifra = ambar ? const Color(0xFFFDE68A) : _cPapel.withAlpha(0xB8);
      borde = null;
    } else {
      fondo = ambar ? _cAmbarFondo : _cPapel;
      letra = ambar ? _cAmbar : _cTinta2;
      cifra = ambar ? _cAmbar : _cGris2;
      borde = ambar ? _cAmbarBorde : _cLinea;
    }
    return Semantics(
      button: true,
      selected: pulsado,
      child: Material(
        key: ValueKey(clave),
        color: fondo,
        shape: StadiumBorder(side: borde == null ? BorderSide.none : BorderSide(color: borde, width: 1.5)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icono != null) ...[Icon(icono, size: 17, color: letra), const SizedBox(width: 6)],
                if (punto != null) ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: punto, shape: BoxShape.circle, border: pulsado ? Border.all(color: Colors.white.withAlpha(0xD9), width: 1.5) : null),
                  ),
                  const SizedBox(width: 7),
                ],
                Text(texto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: letra)),
                if (numero != null) ...[
                  const SizedBox(width: 6),
                  Text(czNumero(numero!, 0), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: cifra, fontFeatures: _tabular)),
                ],
                if (flecha) ...[const SizedBox(width: 2), Icon(Icons.expand_more_rounded, size: 18, color: pulsado ? cifra : _cGris2)],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OpcionTienda extends StatelessWidget {
  const _OpcionTienda({required this.clave, required this.nombre, required this.marcada, required this.alTocar, this.cuenta});

  final String clave;
  final String nombre;
  final String? cuenta;
  final bool marcada;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: marcada ? _cHueco : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: ValueKey(clave),
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Expanded(child: Text(nombre, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: _cTinta, height: 1.25))),
                if (cuenta != null) Text(cuenta!, style: TextStyle(fontSize: 14, color: _cGris, fontFeatures: _tabular)),
                const SizedBox(width: 10),
                Icon(Icons.check_rounded, size: 22, color: marcada ? _cAzul : Colors.transparent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Celda extends StatelessWidget {
  const _Celda({required this.p, required this.cabeceras, required this.alTocar});

  final Map<String, dynamic> p;
  final Map<String, String> cabeceras;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final id = aInt(p['id']);
    final avisos = _avisos(p);
    final cumple = p['cumple'] == null ? null : aInt(p['cumple']);
    // El contrato que no está vigente va debajo del cargo, en su color; si está vigente, lo demás que pide atención.
    final k = _estadoContrato(p);
    final dias = p['contrato'] is Map ? aInt(aMapa(p['contrato'])['dias']) : 0;
    final kTexto = switch (k) {
      'vencido' => 'Vencido',
      'sin' => 'Sin contrato',
      'por_vencer' => dias == 0 ? 'Vence hoy' : 'Vence en $dias ${dias == 1 ? 'día' : 'días'}',
      _ => '',
    };
    final cargo = _frase(txt(p, 'cargo'));
    final debajo = cargo.isNotEmpty ? cargo : txt(p, 'tienda');
    final etiqueta = '${txt(p, 'nombre')} ${txt(p, 'apellido')}'
        '${txt(p, 'cargo').isEmpty ? '' : ', ${txt(p, 'cargo')}'}'
        '${txt(p, 'tienda').isEmpty ? '' : ', ${txt(p, 'tienda')}'}'
        '${avisos.isEmpty ? '' : '. Pide atención: ${avisos.join(', ')}'}'
        '${cumple == 0 ? '. Cumple años hoy' : ''}';
    return Semantics(
      button: true,
      label: etiqueta,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('c_cara_$id'),
        borderRadius: BorderRadius.circular(20),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Hero(tag: 'colab-$id', child: _Cara(p: p, lado: 84, cabeceras: cabeceras)),
                  if (cumple != null)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Tooltip(
                        message: cumple == 0 ? 'Cumple años hoy' : 'Cumple años en $cumple ${cumple == 1 ? 'día' : 'días'}',
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(color: _cRosaVelo, shape: BoxShape.circle, boxShadow: [BoxShadow(color: _cSuelo, spreadRadius: 3)]),
                          child: Icon(Icons.cake_outlined, size: 16, color: _cRosa),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(_cortoDe(p),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _cTinta, height: 1.25)),
              const SizedBox(height: 2),
              Text(debajo.isEmpty ? ' ' : debajo, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: _cGris)),
              if (kTexto.isNotEmpty)
                Container(
                  key: ValueKey('c_contrato_cara_$id'),
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: switch (k) { 'vencido' => _cRojoVelo, 'por_vencer' => _cAmbarVelo, _ => _cLinea },
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(kTexto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: switch (k) { 'vencido' => _cRojo, 'por_vencer' => _cAmbar, _ => _cTinta2 })),
                )
              else if (avisos.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(avisos.first,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _cAmbar, height: 1.3)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Vacio extends StatelessWidget {
  const _Vacio({required this.titulo, required this.texto});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(color: _cPapel, borderRadius: BorderRadius.circular(18), border: _bordeNoche),
      child: Column(
        children: [
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _cTinta)),
          const SizedBox(height: 4),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: _cGris, height: 1.4)),
        ],
      ),
    );
  }
}

// ── La ficha ──

class ColaboradorFichaPantalla extends StatefulWidget {
  const ColaboradorFichaPantalla({super.key, required this.api, required this.persona, this.hoy = ''});

  final Api api;

  /// Lo que ya se sabe de la cuadrícula (nombre, cargo, foto, avisos): la cabecera se pinta antes de que llegue la ficha.
  final Map<String, dynamic> persona;
  final String hoy;

  @override
  State<ColaboradorFichaPantalla> createState() => _ColaboradorFichaPantallaState();
}

class _ColaboradorFichaPantallaState extends State<ColaboradorFichaPantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  int _vez = 0;

  /// Solo la primera vez que llega la ficha entra con su movimiento; al ponerse al día (un documento subido), no.
  bool _primera = true;

  final _scroll = ScrollController();
  bool _barra = false;

  int get _id => aInt(widget.persona['id']);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final b = _scroll.hasClients && _scroll.offset > 150;
      if (b != _barra) setState(() => _barra = b);
    });
    _cargar();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _decir(String t, {bool mal = false}) {
    if (mounted) avisoCorto(context, t, mal: mal);
  }

  Future<void> _cargar() async {
    final vez = ++_vez;
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/colaboradores/ficha/$_id'));
      if (vez != _vez || !mounted) return;
      setState(() {
        if (_d != null) _primera = false;
        _d = r;
      });
    } on ApiError catch (e) {
      if (vez != _vez || !mounted) return;
      final msg = e.status == 404 ? 'Ese colaborador ya no está.' : (e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      if (_d != null) {
        _decir(msg, mal: true);
      } else {
        setState(() => _error = msg);
      }
    }
  }

  /// La persona como se pinta: lo de la cuadrícula, y lo de la ficha en cuanto llega.
  Map<String, dynamic> get _p {
    final d = _d;
    if (d == null) return widget.persona;
    return {...widget.persona, for (final k in const ['nombre', 'apellido', 'cargo', 'tienda', 'foto']) k: d[k]};
  }

  // ── Abrir lo que enlaza una fila ──

  /// Un documento del colaborador se baja con el token (la web lo sirve con la sesión) y se abre: una foto en el visor,
  /// lo demás con la app del teléfono. Otro enlace (el contrato para imprimir) va a la web.
  Future<void> _abrirUrl(String url, String titulo) async {
    final m = RegExp(r'/colaboradores/documentos/(\d+)/ver').firstMatch(url);
    if (m == null) return abrirEnlace(context, urlDelSitio(url));
    final doc = m.group(1)!;
    try {
      final dir = await getTemporaryDirectory();
      if (!mounted) return;
      final bajado = await _conEspera(widget.api.descargar('$apiBase/mi-panel/colaboradores/documento/$doc', File('${dir.path}/colab-doc-$doc.bin')));
      final ext = await _extensionDe(bajado);
      final destino = await bajado.rename('${dir.path}/colab-doc-$doc.$ext');
      if (!mounted) return;
      if (const ['jpg', 'png', 'gif', 'bmp', 'webp'].contains(ext)) {
        await verImagenes(context, [FileImage(destino)], titulo: titulo);
        return;
      }
      final r = await OpenFilex.open(destino.path, type: _mimeDe(ext));
      if (r.type == ResultType.noAppToOpen) {
        _decir('No hay en el teléfono una app que abra este archivo.', mal: true);
      } else if (r.type != ResultType.done) {
        _decir(r.message.isEmpty ? 'No se pudo abrir el archivo.' : r.message, mal: true);
      }
    } on ApiError catch (x) {
      _decir(x.status == 403 ? 'Tu rol no ve los documentos.' : (x.sinRed ? '${x.avisoCorto}: el documento no se pudo bajar.' : x.mensaje), mal: true);
    } catch (_) {
      _decir('No se pudo abrir el documento.', mal: true);
    }
  }

  /// Mientras baja, un aviso que no se puede quitar: el documento puede tardar con datos móviles.
  Future<T> _conEspera<T>(Future<T> f) async {
    final nav = Navigator.of(context, rootNavigator: true);
    var abierto = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: Center(
          child: Material(
            color: _cPapel,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                  const SizedBox(width: 14),
                  Text('Bajando el documento…', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _cTinta)),
                ],
              ),
            ),
          ),
        ),
      ),
    ).then((_) => abierto = false);
    try {
      return await f;
    } finally {
      if (abierto) nav.pop();
    }
  }

  /// Qué es lo bajado, por sus primeros bytes: la dirección no lo dice.
  static Future<String> _extensionDe(File f) async {
    final raf = await f.open();
    final b = await raf.read(8);
    await raf.close();
    bool es(List<int> firma) => b.length >= firma.length && [for (var i = 0; i < firma.length; i++) b[i] == firma[i]].every((x) => x);
    if (es(const [0x25, 0x50, 0x44, 0x46])) return 'pdf';
    if (es(const [0xFF, 0xD8, 0xFF])) return 'jpg';
    if (es(const [0x89, 0x50, 0x4E, 0x47])) return 'png';
    if (es(const [0x47, 0x49, 0x46])) return 'gif';
    if (es(const [0x52, 0x49, 0x46, 0x46])) return 'webp';
    if (es(const [0x42, 0x4D])) return 'bmp';
    if (es(const [0x50, 0x4B, 0x03, 0x04])) return 'docx';
    if (es(const [0xD0, 0xCF, 0x11, 0xE0])) return 'doc';
    if (es('{\\rtf'.codeUnits)) return 'rtf';
    return 'txt';
  }

  // ── El detalle de un tema y subir un documento ──

  Future<void> _verTema(String clave) async {
    final d = _d;
    if (d == null) return;
    final det = aMapa(aMapa(d['detalles'])[clave]);
    if (det.isEmpty) return;
    final conSubir = txt(det, 'accion') == 'subir' && aBool(aMapa(d['puede'])['subir_doc']);
    final r = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _cPapel,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.35,
        maxChildSize: 0.95,
        builder: (ctx, scroll) => _HojaTema(det: det, scroll: scroll, conSubir: conSubir, alAbrir: _abrirUrl),
      ),
    );
    if (r == 'subir' && mounted) await _subir();
  }

  Future<void> _subir() async {
    final d = _d;
    if (d == null || !aBool(aMapa(d['puede'])['subir_doc'])) return;
    final tipos = <String, String>{for (final e in aMapa(d['tipos_doc']).entries) e.key: aTexto(e.value)};
    final msg = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _cPapel,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _HojaSubir(api: widget.api, id: _id, para: _cortoDe(_p), tipos: tipos, hoy: DateTime.tryParse(widget.hoy)),
    );
    if (msg == null || !mounted) return;
    _decir(msg);
    await _cargar();
  }

  // ── La pantalla ──

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final p = _p;
    final web = d == null ? '' : txt(d, 'web');
    final animar = _primera && !MediaQuery.of(context).disableAnimations;
    var i = 0;
    Widget entra(Widget w) => _Entrada(indice: i++, animar: animar, child: w);
    return Scaffold(
      backgroundColor: _cSuelo,
      appBar: AppBar(
        backgroundColor: _cSuelo,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: true,
        shape: Border(bottom: BorderSide(color: _barra ? _cLinea : Colors.transparent)),
        title: AnimatedOpacity(
          opacity: _barra ? 1 : 0,
          duration: const Duration(milliseconds: 160),
          child: Text(_cortoDe(p), overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _cTinta)),
        ),
        actions: [
          if (web.isNotEmpty)
            IconButton(tooltip: 'Ver la ficha completa en el sistema', icon: const Icon(Icons.open_in_new_rounded), onPressed: () => abrirEnlace(context, urlDelSitio(web))),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(
          key: const ValueKey('c_ficha_lista'),
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            _heroe(p, d),
            const SizedBox(height: 16),
            if (d == null)
              _error == null ? const _Esqueleto() : _ErrorFicha(texto: _error!, alReintentar: _cargar)
            else ...[
              entra(_acciones(d)),
              if (aListaDeMapas(d['proximo']).isNotEmpty) ...[const SizedBox(height: 14), entra(_proximo(aListaDeMapas(d['proximo'])))],
              if (aListaDeMapas(d['resumen']).isNotEmpty) ...[const SizedBox(height: 18), entra(_temas(aListaDeMapas(d['resumen'])))],
              if (aListaDeMapas(d['secciones']).any((s) => aListaDeMapas(s['filas']).isNotEmpty)) ...[const SizedBox(height: 14), entra(_datos(aListaDeMapas(d['secciones'])))],
              if (web.isNotEmpty) ...[
                const SizedBox(height: 10),
                entra(Center(
                  child: TextButton.icon(
                    key: const ValueKey('c_web'),
                    onPressed: () => abrirEnlace(context, urlDelSitio(web)),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Ver la ficha completa en el sistema'),
                    style: TextButton.styleFrom(foregroundColor: _cAzul, textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700), minimumSize: const Size(0, 44)),
                  ),
                )),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _heroe(Map<String, dynamic> p, Map<String, dynamic>? d) {
    final nombre = colabBonito('${txt(p, 'nombre')} ${txt(p, 'apellido')}'.trim());
    final sub = [_frase(txt(p, 'cargo')), txt(p, 'tienda')].where((s) => s.isNotEmpty).join(' · ');
    final estado = d == null ? '' : txt(d, 'estado');
    final punto = switch (estado) {
      'activo' => _cVerde,
      'suspendido' => _cAnillo,
      'egreso' => _cRojo,
      _ => _cGris2,
    };
    return Column(
      children: [
        Hero(tag: 'colab-$_id', child: _Cara(p: p, lado: 112, cabeceras: widget.api.cabeceras)),
        const SizedBox(height: 14),
        Semantics(
          header: true,
          child: Text(nombre.isEmpty ? 'Colaborador' : nombre,
              textAlign: TextAlign.center, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, color: _cTinta, letterSpacing: -0.6, height: 1.15)),
        ),
        if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: _cGris))),
        if (d != null && txt(d, 'estado_texto').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              key: const ValueKey('c_estado'),
              height: 28,
              padding: const EdgeInsets.fromLTRB(10, 0, 12, 0),
              decoration: BoxDecoration(color: _cPapel, borderRadius: BorderRadius.circular(999), border: Border.all(color: _cLinea)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(color: punto, shape: BoxShape.circle)),
                  const SizedBox(width: 7),
                  Text(txt(d, 'estado_texto'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _cTinta2)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _acciones(Map<String, dynamic> d) {
    final c = aMapa(d['contacto']);
    final tel = txt(c, 'telefono').replaceAll(RegExp(r'[^\d+]'), '');
    final wa = txt(c, 'whatsapp');
    final correo = txt(c, 'correo');
    final sube = aBool(aMapa(d['puede'])['subir_doc']);
    return Row(
      children: [
        Expanded(child: _Accion(clave: 'c_llamar', icono: Icons.call_outlined, texto: 'Llamar', alTocar: tel.isEmpty ? null : () => abrirEnlace(context, 'tel:$tel'))),
        const SizedBox(width: 8),
        Expanded(child: _Accion(clave: 'c_whatsapp', icono: Icons.chat_outlined, texto: 'WhatsApp', alTocar: wa.isEmpty ? null : () => abrirEnlace(context, wa))),
        const SizedBox(width: 8),
        Expanded(child: _Accion(clave: 'c_correo', icono: Icons.mail_outline_rounded, texto: 'Correo', alTocar: correo.isEmpty ? null : () => abrirEnlace(context, 'mailto:$correo'))),
        const SizedBox(width: 8),
        Expanded(child: _Accion(clave: 'c_documento', icono: Icons.upload_file_outlined, texto: 'Documento', alTocar: sube ? _subir : null)),
      ],
    );
  }

  Widget _proximo(List<Map<String, dynamic>> lista) {
    return _Tarjeta(
      titulo: 'Lo que viene',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
        child: Column(
          children: [
            for (final (i, x) in lista.indexed) ...[
              if (i > 0) Divider(height: 1, color: _cLinea),
              _FilaProximo(x: x),
            ],
          ],
        ),
      ),
    );
  }

  Widget _temas(List<Map<String, dynamic>> temas) {
    final filas = <Widget>[];
    for (var i = 0; i < temas.length; i += 2) {
      if (i > 0) filas.add(const SizedBox(height: 10));
      filas.add(IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _Tema(t: temas[i], alTocar: () => _verTema(txt(temas[i], 'clave')))),
            const SizedBox(width: 10),
            Expanded(child: i + 1 < temas.length ? _Tema(t: temas[i + 1], alTocar: () => _verTema(txt(temas[i + 1], 'clave'))) : const SizedBox.shrink()),
          ],
        ),
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text('Su resumen', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _cTinta, letterSpacing: -0.2))),
              const SizedBox(height: 2),
              Text('Toca un tema para ver el detalle.', style: TextStyle(fontSize: 13.5, color: _cGris)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        ...filas,
      ],
    );
  }

  Widget _datos(List<Map<String, dynamic>> secciones) {
    final con = secciones.where((s) => aListaDeMapas(s['filas']).isNotEmpty).toList();
    return _Tarjeta(
      titulo: 'Sus datos',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Column(
          children: [
            for (final (i, s) in con.indexed) ...[
              if (i > 0) Divider(height: 1, color: _cLinea),
              _Seccion(clave: txt(s, 'clave'), titulo: txt(s, 'titulo'), filas: aListaDeMapas(s['filas']), abierta: i == 0),
            ],
          ],
        ),
      ),
    );
  }
}

/// Las partes de la ficha entran una tras otra, subiendo un poco (como la web: 300 ms, 35 ms entre una y otra).
class _Entrada extends StatefulWidget {
  const _Entrada({required this.indice, required this.animar, required this.child});

  final int indice;
  final bool animar;
  final Widget child;

  @override
  State<_Entrada> createState() => _EntradaState();
}

class _EntradaState extends State<_Entrada> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final CurvedAnimation _t;

  @override
  void initState() {
    super.initState();
    final retraso = math.min(widget.indice, 6) * 35;
    final total = 300 + retraso;
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: total));
    _t = CurvedAnimation(parent: _c, curve: Interval(retraso / total, 1, curve: _salida));
    if (widget.animar) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _t.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (_, hijo) => Opacity(opacity: _t.value, child: Transform.translate(offset: Offset(0, 10 * (1 - _t.value)), child: hijo)),
    );
  }
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.titulo, required this.child});

  final String titulo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: _cPapel, borderRadius: BorderRadius.circular(22), boxShadow: _sombra, border: _bordeNoche),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
            child: Semantics(header: true, child: Text(titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _cTinta, letterSpacing: -0.2))),
          ),
          child,
        ],
      ),
    );
  }
}

class _Accion extends StatelessWidget {
  const _Accion({required this.clave, required this.icono, required this.texto, required this.alTocar});

  final String clave;
  final IconData icono;
  final String texto;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final activa = alTocar != null;
    return Semantics(
      button: true,
      enabled: activa,
      label: activa ? texto : '$texto: no hay dato',
      excludeSemantics: true,
      child: Material(
        key: ValueKey(clave),
        color: activa ? _cPapel : _cHueco,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: activa ? _bordeNoche : Border.all(color: _cLinea),
              boxShadow: activa ? const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))] : null,
            ),
            child: Column(
              children: [
                Icon(icono, size: 24, color: activa ? _cAzul : _cLinea2),
                const SizedBox(height: 6),
                Text(texto,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: activa ? _cTinta2 : _cGris2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// El icono y los dos tonos (velo, color) de cada aviso de «Lo que viene».
(IconData, Color, Color) _estiloProximo(Map<String, dynamic> x) {
  final icono = switch (txt(x, 'tipo')) {
    'contrato' => Icons.history_edu_outlined,
    'cumple' => Icons.cake_outlined,
    'rostro' => Icons.face_outlined,
    'perfil' => Icons.person_outline_rounded,
    _ => Icons.warning_amber_rounded,
  };
  return switch (txt(x, 'tono')) {
    'aviso' => (icono, _cAmbarVelo, _cAmbar),
    'mal' => (icono, _cRojoVelo, _cRojo),
    'bien' => (icono, _cRosaVelo, _cRosa),
    _ => (icono, _cHueco, _cTinta2),
  };
}

class _FilaProximo extends StatelessWidget {
  const _FilaProximo({required this.x});

  final Map<String, dynamic> x;

  @override
  Widget build(BuildContext context) {
    final (icono, velo, color) = _estiloProximo(x);
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: velo, borderRadius: BorderRadius.circular(11)),
            child: Icon(icono, size: 19, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(x, 'titulo'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _cTinta, height: 1.3)),
                if (txt(x, 'detalle').isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 1), child: Text(txt(x, 'detalle'), style: TextStyle(fontSize: 13.5, color: _cGris, height: 1.4))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// El icono y los dos tonos de cada tema del resumen: asistencia verde, nómina azul, documentos pizarra, manuales
/// violeta, contrato ámbar, planificación cian, amonestaciones rojo, dotaciones rosa, «En el grupo» en tinta.
(IconData, Color, Color) _estiloTema(String clave) => switch (clave) {
      'grupo' => (Icons.flag_outlined, _cTinta, _cPapel),
      'asistencia' => (Icons.schedule_rounded, _cVerdeVelo, _cVerde),
      'planificacion' => (Icons.checklist_rounded, _cCianVelo, _cCian),
      'manuales' => (Icons.menu_book_outlined, _cVioletaVelo, _cVioleta),
      'amonestaciones' => (Icons.warning_amber_rounded, _cRojoVelo, _cRojo),
      'nomina' => (Icons.payments_outlined, _cAzulVelo, _cAzul),
      'documentos' => (Icons.description_outlined, _cLinea, _cTinta2),
      'contrato' => (Icons.history_edu_outlined, _cAmbarVelo, _cAmbar),
      'dotaciones' => (Icons.checkroom_outlined, _cRosaVelo, _cRosa),
      'postulacion' => (Icons.work_outline_rounded, _cCelesteVelo, _cCeleste),
      _ => (Icons.flag_outlined, _cLinea, _cTinta2),
    };

Color _colorTono(String tono, Color normal) => switch (tono) {
      'bien' => _cVerde,
      'aviso' => _cAmbar,
      'mal' => _cRojo,
      _ => normal,
    };

class _Tema extends StatelessWidget {
  const _Tema({required this.t, required this.alTocar});

  final Map<String, dynamic> t;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final clave = txt(t, 'clave');
    final (icono, velo, color) = _estiloTema(clave);
    return Semantics(
      button: true,
      label: '${txt(t, 'titulo')}: ${txt(t, 'valor')}, ${txt(t, 'sub')}. Ver el detalle',
      excludeSemantics: true,
      child: Material(
        key: ValueKey('c_tema_$clave'),
        color: _cPapel,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: _sombra, border: _bordeNoche),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(color: velo, borderRadius: BorderRadius.circular(10)),
                      child: Icon(icono, size: 18, color: color),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(txt(t, 'titulo'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _cGris)),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 18, color: _cLinea2),
                  ],
                ),
                const SizedBox(height: 8),
                Text(txt(t, 'valor'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _cTinta, letterSpacing: -0.4, height: 1.15, fontFeatures: _tabular)),
                const SizedBox(height: 4),
                Text(txt(t, 'sub'), style: TextStyle(fontSize: 12.5, color: _colorTono(txt(t, 'tono'), _cGris), height: 1.4)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Una sección de «Sus datos», que se abre y se cierra (la primera, abierta).
class _Seccion extends StatefulWidget {
  const _Seccion({required this.clave, required this.titulo, required this.filas, required this.abierta});

  final String clave;
  final String titulo;
  final List<Map<String, dynamic>> filas;
  final bool abierta;

  @override
  State<_Seccion> createState() => _SeccionState();
}

class _SeccionState extends State<_Seccion> {
  late bool _abierta = widget.abierta;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _abierta,
          child: InkWell(
            key: ValueKey('c_sec_${widget.clave}'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _abierta = !_abierta),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Expanded(child: Text(widget.titulo, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: _cTinta))),
                    Text('${widget.filas.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _cGris2, fontFeatures: _tabular)),
                    const SizedBox(width: 10),
                    AnimatedRotation(
                      turns: _abierta ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      curve: _salida,
                      child: Icon(Icons.expand_more_rounded, size: 20, color: _cGris2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: _salida,
          alignment: Alignment.topCenter,
          child: !_abierta
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                  child: Column(
                    children: [
                      for (final (i, f) in widget.filas.indexed)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(border: i == widget.filas.length - 1 ? null : Border(bottom: BorderSide(color: _cLinea))),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Flexible(flex: 46, fit: FlexFit.tight, child: Text(txt(f, 'rotulo'), style: TextStyle(fontSize: 14, color: _cGris))),
                              const SizedBox(width: 16),
                              Flexible(
                                flex: 54,
                                fit: FlexFit.tight,
                                child: Text(txt(f, 'valor'), textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _cTinta)),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _Esqueleto extends StatelessWidget {
  const _Esqueleto();

  @override
  Widget build(BuildContext context) {
    Widget barra(double alto, {double? ancho}) => Container(height: alto, width: ancho, decoration: BoxDecoration(color: _cLinea, borderRadius: BorderRadius.circular(10)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: Container(height: 70, decoration: BoxDecoration(color: _cPapel, borderRadius: BorderRadius.circular(18)))),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: _cPapel, borderRadius: BorderRadius.circular(22)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [barra(16, ancho: 120), const SizedBox(height: 14), barra(44), const SizedBox(height: 10), barra(44)],
          ),
        ),
      ],
    );
  }
}

class _ErrorFicha extends StatelessWidget {
  const _ErrorFicha({required this.texto, required this.alReintentar});

  final String texto;
  final VoidCallback alReintentar;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(color: _cPapel, borderRadius: BorderRadius.circular(18), border: _bordeNoche),
      child: Column(
        children: [
          Text('No se pudo abrir su ficha', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _cTinta)),
          const SizedBox(height: 4),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: _cGris, height: 1.4)),
          const SizedBox(height: 12),
          OutlinedButton(key: const ValueKey('c_reintentar'), onPressed: alReintentar, child: const Text('Reintentar')),
        ],
      ),
    );
  }
}

// ── La hoja del detalle de un tema ──

class _HojaTema extends StatelessWidget {
  const _HojaTema({required this.det, required this.scroll, required this.conSubir, required this.alAbrir});

  final Map<String, dynamic> det;
  final ScrollController scroll;
  final bool conSubir;
  final Future<void> Function(String url, String titulo) alAbrir;

  @override
  Widget build(BuildContext context) {
    final grupos = aListaDeMapas(det['grupos']);
    return ListView(
      controller: scroll,
      padding: EdgeInsets.fromLTRB(16, 0, 16, 18 + MediaQuery.paddingOf(context).bottom),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(txt(det, 'titulo'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _cTinta, letterSpacing: -0.3, height: 1.25)),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Cerrar',
              style: IconButton.styleFrom(backgroundColor: _cSuelo, foregroundColor: _cTinta, minimumSize: const Size(38, 38)),
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        if (txt(det, 'nota').isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 2, bottom: 4), child: Text(txt(det, 'nota'), style: TextStyle(fontSize: 13.5, color: _cGris, height: 1.45))),
        const SizedBox(height: 8),
        if (grupos.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: _cHueco, borderRadius: BorderRadius.circular(16)),
            child: Text('Todavía no hay nada que mostrar aquí.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: _cGris)),
          ),
        for (final (i, g) in grupos.indexed) ...[
          if (i > 0) const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(bottom: 6, left: 2),
            child: Text(txt(g, 'titulo'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _cTinta2)),
          ),
          Container(
            decoration: BoxDecoration(color: _cHueco, borderRadius: BorderRadius.circular(16), border: Border.all(color: _cLinea)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (k, f) in aListaDeMapas(g['filas']).indexed) ...[
                  if (k > 0) Divider(height: 1, color: _cLinea),
                  _FilaDetalle(f: f, alAbrir: txt(f, 'url').isEmpty ? null : () => alAbrir(txt(f, 'url'), txt(f, 't'))),
                ],
              ],
            ),
          ),
        ],
        if (conSubir) ...[
          const SizedBox(height: 18),
          FilledButton.icon(
            key: const ValueKey('c_tema_subir'),
            onPressed: () => Navigator.of(context).pop('subir'),
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('Subir un documento'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF1D4ED8),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ],
    );
  }
}

class _FilaDetalle extends StatelessWidget {
  const _FilaDetalle({required this.f, required this.alAbrir});

  final Map<String, dynamic> f;
  final VoidCallback? alAbrir;

  @override
  Widget build(BuildContext context) {
    final m = txt(f, 'm');
    final d = txt(f, 'd');
    final cuerpo = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(txt(f, 't'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _cTinta, height: 1.3))),
              if (m.isNotEmpty || alAbrir != null) const SizedBox(width: 12),
              if (m.isNotEmpty)
                Text(m, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _colorTono(txt(f, 'tono'), _cTinta2), fontFeatures: _tabular)),
              if (alAbrir != null) Padding(padding: const EdgeInsets.only(left: 4, top: 1), child: Icon(Icons.open_in_new_rounded, size: 16, color: _cGris2)),
            ],
          ),
          if (d.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(d, style: TextStyle(fontSize: 13, color: _cGris, height: 1.45))),
        ],
      ),
    );
    if (alAbrir == null) return cuerpo;
    return Material(color: Colors.transparent, child: InkWell(onTap: alAbrir, child: cuerpo));
  }
}

// ── La hoja de subir un documento (al `documentoSubir` de la web) ──

class _HojaSubir extends StatefulWidget {
  const _HojaSubir({required this.api, required this.id, required this.para, required this.tipos, this.hoy});

  final Api api;
  final int id;
  final String para;
  final Map<String, String> tipos;
  final DateTime? hoy;

  @override
  State<_HojaSubir> createState() => _HojaSubirState();
}

class _HojaSubirState extends State<_HojaSubir> {
  String? _tipo;
  File? _archivo;
  String _nombreArchivo = '';
  String? _mime;
  int _bytes = 0;
  bool _esImagen = false;
  final _nombre = TextEditingController();
  DateTime? _fecha;
  String? _error;
  double? _progreso;
  bool _enviando = false;

  @override
  void dispose() {
    _nombre.dispose();
    super.dispose();
  }

  void _fallo(String? m) => setState(() => _error = m);

  Future<void> _tomarFoto() async {
    _fallo(null);
    final x = await pedirFoto(context, ImageSource.camera, lado: 2000, calidad: 85);
    if (x == null || !mounted) return;
    await _poner(File(x.path), '${_tipo ?? 'documento'}_${DateTime.now().millisecondsSinceEpoch}.jpg', 'image/jpeg');
  }

  Future<void> _elegirArchivo() async {
    _fallo(null);
    FilePickerResult? r;
    try {
      r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: colabExtensiones, allowMultiple: false);
    } on PlatformException {
      _fallo('No se pudo abrir el selector.');
      return;
    }
    final p = r?.files.firstOrNull;
    final ruta = p?.path;
    if (p == null || ruta == null || !mounted) return;
    var archivo = File(ruta);
    var nombre = p.name.isEmpty ? archivo.uri.pathSegments.last : p.name;
    final ext = nombre.contains('.') ? nombre.split('.').last.toLowerCase() : '';
    if (!colabExtensiones.contains(ext)) {
      _fallo('Ese tipo de archivo no se puede subir: usa PDF, Word o una foto.');
      return;
    }
    var mime = _mimeDe(ext);
    // Una foto grande se achica antes (lado mayor 2000 px, JPEG), como la web: las del teléfono pasan de 5 MB.
    if (const ['jpg', 'jpeg', 'png', 'webp', 'bmp'].contains(ext) && await archivo.length() > 1500000) {
      try {
        final chica = await achicarFoto(archivo.path, 2000, 85);
        if (chica != archivo.path) {
          archivo = File(chica);
          nombre = '${nombre.replaceFirst(RegExp(r'\.[^.]+$'), '')}.jpg';
          mime = 'image/jpeg';
        }
      } catch (_) {
        // Si no se pudo achicar, va la original: el servidor la acepta igual.
      }
    }
    await _poner(archivo, nombre, mime);
  }

  Future<void> _poner(File f, String nombre, String mime) async {
    final int bytes;
    try {
      bytes = await f.length();
    } on FileSystemException {
      if (mounted) _fallo('El archivo ya no está en el teléfono.');
      return;
    }
    if (!mounted) return;
    if (bytes > colabTopeMb * 1024 * 1024) {
      _fallo('Pesa ${czNumero(bytes / 1048576, 1)} MB y el tope es $colabTopeMb MB.');
      return;
    }
    setState(() {
      _archivo = f;
      _nombreArchivo = nombre;
      _mime = mime;
      _bytes = bytes;
      _esImagen = mime.startsWith('image/');
      _error = null;
    });
  }

  Future<void> _elegirFecha() async {
    final hoy = widget.hoy ?? DateTime.now();
    final f = await showDatePicker(context: context, initialDate: _fecha ?? hoy, firstDate: DateTime(1950), lastDate: hoy, helpText: 'Fecha del documento');
    if (f != null && mounted) setState(() => _fecha = f);
  }

  String _errorDe(ApiError e) {
    if (e.sinRed) return 'Sin conexión: revisa la señal y vuelve a intentar.';
    if (e.status == 403) return 'Tu rol no puede subir documentos.';
    if (e.status == 413) return 'El archivo pesa demasiado para el servidor.';
    if (e.status == 422) {
      final errores = aMapa(e.cuerpo?['errors']);
      final campo = errores['archivo_doc'];
      if (campo is List && campo.isNotEmpty) return aTexto(campo.first);
      return e.mensaje.isEmpty ? 'El archivo no es válido.' : e.mensaje;
    }
    if (e.status >= 500) return 'El servidor dio un error. Prueba otra vez.';
    return e.mensaje;
  }

  Future<void> _enviar() async {
    final tipo = _tipo;
    final archivo = _archivo;
    if (tipo == null) {
      _fallo('Elige qué documento es.');
      return;
    }
    if (archivo == null) {
      _fallo('Toma una foto o elige el archivo.');
      return;
    }
    setState(() {
      _enviando = true;
      _progreso = 0;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.enviarConArchivos(
        '/mi-panel/colaboradores/${widget.id}/documentos',
        campos: {
          'tipo_doc': tipo,
          'nombre_visible_doc': _nombre.text.trim(),
          'fecha_documento_doc': _fecha == null ? '' : _iso(_fecha!),
        },
        archivos: [(campo: 'archivo_doc', archivo: archivo, nombre: _nombreArchivo, tipo: _mime)],
        alProgreso: (p) {
          if (mounted) setState(() => _progreso = p);
        },
      ));
      if (mounted) Navigator.of(context).pop(txt(r, 'msg').isEmpty ? 'Documento subido.' : txt(r, 'msg'));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _progreso = null;
        _error = _errorDe(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final rotulo = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _cTinta2);
    final archivo = _archivo;
    return PopScope(
      canPop: !_enviando,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.fromLTRB(16, 0, 16, 18 + MediaQuery.paddingOf(context).bottom),
            children: [
              Semantics(
                header: true,
                child: Text('Documento para ${widget.para}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _cTinta, letterSpacing: -0.3, height: 1.25)),
              ),
              const SizedBox(height: 16),
              Text('Qué es', style: rotulo),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in widget.tipos.entries)
                    ChoiceChip(
                      key: ValueKey('c_tipo_${e.key}'),
                      label: Text(e.value),
                      selected: _tipo == e.key,
                      showCheckmark: false,
                      onSelected: _enviando ? null : (_) => setState(() => _tipo = e.key),
                      labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tipo == e.key ? _cPapel : _cTinta2),
                      backgroundColor: _cHueco,
                      selectedColor: _cTinta,
                      side: BorderSide(color: _tipo == e.key ? _cTinta : _cLinea, width: 1.5),
                      shape: const StadiumBorder(),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('El archivo', style: rotulo),
              const SizedBox(height: 8),
              if (archivo == null)
                Row(
                  children: [
                    Expanded(child: _BotonGrande(clave: 'c_sub_cam', icono: Icons.photo_camera_outlined, texto: 'Tomar foto', alTocar: _enviando ? null : _tomarFoto)),
                    const SizedBox(width: 10),
                    Expanded(child: _BotonGrande(clave: 'c_sub_arch', icono: Icons.description_outlined, texto: 'Elegir archivo', alTocar: _enviando ? null : _elegirArchivo)),
                  ],
                )
              else
                Container(
                  key: const ValueKey('c_sub_elegido'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: _cHueco, borderRadius: BorderRadius.circular(14), border: Border.all(color: _cLinea)),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: _esImagen
                            ? Image.file(archivo, width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (context, error, pila) => _iconoArchivo())
                            : _iconoArchivo(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_nombreArchivo, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _cTinta)),
                            Text(_peso(_bytes), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _cGris)),
                          ],
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('c_sub_cambiar'),
                        onPressed: _enviando ? null : () => setState(() => _archivo = null),
                        child: const Text('Cambiar'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              Text('Nombre (opcional)', style: rotulo),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('c_sub_nombre'),
                controller: _nombre,
                enabled: !_enviando,
                maxLength: 120,
                textCapitalization: TextCapitalization.sentences,
                decoration: _campo('Ej.: Cédula vigente'),
              ),
              const SizedBox(height: 8),
              Text('Fecha del documento (opcional)', style: rotulo),
              const SizedBox(height: 8),
              Material(
                color: _cPapel,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: _cLinea2)),
                child: InkWell(
                  key: const ValueKey('c_sub_fecha'),
                  customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  onTap: _enviando ? null : _elegirFecha,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                    child: Row(
                      children: [
                        Icon(Icons.event_outlined, size: 20, color: _cGris2),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(_fecha == null ? 'Elegir la fecha' : _fechaCorta(_fecha!),
                              style: TextStyle(fontSize: 15.5, color: _fecha == null ? _cGris2 : _cTinta, fontWeight: _fecha == null ? FontWeight.w400 : FontWeight.w700)),
                        ),
                        SizedBox(
                          height: 44,
                          child: _fecha == null
                              ? null
                              : IconButton(tooltip: 'Quitar la fecha', icon: Icon(Icons.close_rounded, size: 18, color: _cGris2), onPressed: () => setState(() => _fecha = null)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(_error!, key: const ValueKey('c_sub_error'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _cRojo, height: 1.4)),
                  ),
                ),
              if (_progreso != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: _progreso, minHeight: 6)),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('c_sub_enviar'),
                onPressed: _enviando ? null : _enviar,
                icon: _enviando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                    : const Icon(Icons.upload_rounded),
                label: Text(_enviando ? 'Subiendo…' : 'Subir documento'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF1D4ED8),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFF1D4ED8).withAlpha(0x99),
                  disabledForegroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _iconoArchivo() => Container(
        width: 48,
        height: 48,
        color: _cLinea,
        child: Icon(Icons.description_outlined, color: _cTinta2),
      );

  InputDecoration _campo(String pista) => InputDecoration(
        hintText: pista,
        hintStyle: TextStyle(color: _cGris2),
        counterText: '',
        isDense: true,
        filled: true,
        fillColor: _cPapel,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _cLinea2)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _cLinea2)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _cAzul, width: 2)),
      );
}

class _BotonGrande extends StatelessWidget {
  const _BotonGrande({required this.clave, required this.icono, required this.texto, required this.alTocar});

  final String clave;
  final IconData icono;
  final String texto;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: ValueKey(clave),
      onPressed: alTocar,
      icon: Icon(icono, size: 20),
      label: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        foregroundColor: _cAzul,
        backgroundColor: _cPapel,
        minimumSize: const Size.fromHeight(52),
        side: BorderSide(color: _cLinea2, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
      ),
    );
  }
}
