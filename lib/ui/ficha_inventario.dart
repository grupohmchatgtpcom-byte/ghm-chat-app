import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../modelos/conteo.dart' show conteoDelEnlace, urlFotoConteo;
import '../pantallas/compra_telefono.dart';
import '../pantallas/conteo_contar.dart';
import '../pantallas/conteo_panel.dart';
import '../pantallas/inventario_panel.dart' show InventarioDetallePantalla;
import 'abrir_archivo.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;
import 'galeria_soportes.dart';

// La ficha de una solicitud de carga de compra (`solicitud_carga`) y la de una descarga de inventario (`descarga`),
// 27 oct 2026: llegan a los grupos «Cargas de compra» y «Descargas de inventario» por las Reglas de notificación. Es
// `renderizarTarjetaInventario` de la web (`chat/index.blade.php`); el snapshot lo arman `App\Inventario\AvisoCarga::ficha`
// y `AvisoDescarga::ficha`, con las mismas claves los dos.
//
// Abajo van sus botones, que son los de su pantalla según el permiso de quien mira (`App\Inventario\AccionesDelChat`):
// la ficha los pide al aparecer (`GET ajax/ficha_inventario`, una petición por tipo con todas las de la pantalla) y,
// con la respuesta, el estado que enseña es el de HOY, no el del paso que la mandó. Cada botón hace el MISMO paso de la
// pantalla (`POST ajax/ficha_inventario`); hecho o no, los botones de esa ficha se vuelven a pedir.
//
// El conteo de inventario (`conteo`, 29 oct 2026, `App\Inventario\AvisoConteo::ficha`) va en la MISMA tarjeta: en vez de
// productos y unidades dice cuánto falta y cuánto sobra en dinero, y la neta (en rojo si falta más de lo que sobra: es
// lo que se le carga al líder de la tienda al aplicarlo); de sus productos solo llegan los que tienen diferencia.

/// La tarjeta de una carga, de una descarga o de un conteo, con sus botones.
class TarjetaInventario extends StatefulWidget {
  const TarjetaInventario({super.key, required this.ficha, required this.c, this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;

  /// El botón de comentarios de las demás fichas (`_Comentar` de `ficha_tarjetas.dart`, que es privado allí).
  final Widget? comentar;

  @override
  State<TarjetaInventario> createState() => _TarjetaInventarioState();
}

class _TarjetaInventarioState extends State<TarjetaInventario> {
  /// Lo que el servidor contestó de cada ficha (`tipo:id`), cuándo y con qué cuenta: lo de hace menos de 20 segundos
  /// no se vuelve a pedir, y lo de otra cuenta (tras cambiarla) no vale.
  static final _hoy = <String, ({DateTime cuando, String? token, Map<String, dynamic> datos})>{};

  /// Las que esperan respuesta, por tipo: las que se pintan en el mismo cuadro salen en la misma petición.
  static final _cola = <String, Set<int>>{};
  static final _avisar = StreamController<String>.broadcast();
  static bool _programado = false;
  static Api? _api;

  static const _oscuro = Color(0xFF0F172A);
  static const _letra = Color(0xFF1E293B);
  static const _gris = Color(0xFF64748B);
  static const _raya = Color(0xFFEEF2F7);

  StreamSubscription<String>? _escucha;
  bool _haciendo = false;

  /// Lo que no es una carga, un conteo ni un ajuste se pinta como descarga, como en la web.
  static String _tipoDe(FichaAccion f) => switch (f.entidadTipo) {
        'solicitud_carga' => 'solicitud_carga',
        'conteo' => 'conteo',
        'ajuste_solicitud' => 'ajuste_solicitud',
        _ => 'descarga',
      };

  static int _idDe(FichaAccion f) => aInt(f.snapshot['id']) > 0 ? aInt(f.snapshot['id']) : f.entidadId;

  /// El tipo de la ficha (`solicitud_carga`/`descarga`) al del dashboard de Mi panel (`carga`/`descarga`,
  /// `App\Inventario\EnMiPanel::TIPOS`): el conteo no tiene dashboard por esta puerta, va por
  /// `abrirConteoDelPanel`.
  static String? _tipoPanel(String tipo) => switch (tipo) {
        'solicitud_carga' => 'carga',
        'descarga' => 'descarga',
        _ => null,
      };

  String get _tipo => _tipoDe(widget.ficha);

  int get _id => _idDe(widget.ficha);

  /// Dentro del hilo de comentarios la ficha va sin botones, como en la web.
  bool get _conBotones => !widget.c.enHilo && _id > 0;

  @override
  void initState() {
    super.initState();
    _escucha = _avisar.stream.listen((tipo) {
      if (mounted && tipo == _tipo) setState(() {});
    });
    if (_conBotones) _pedir(widget.c.api, _tipo, _id);
  }

  @override
  void didUpdateWidget(TarjetaInventario viejo) {
    super.didUpdateWidget(viejo);
    if (_conBotones && (_tipoDe(viejo.ficha) != _tipo || _idDe(viejo.ficha) != _id)) _pedir(widget.c.api, _tipo, _id);
  }

  @override
  void dispose() {
    _escucha?.cancel();
    super.dispose();
  }

  static Map<String, dynamic>? _deHoy(Api api, String tipo, int id) {
    final h = _hoy['$tipo:$id'];
    return h != null && h.token == api.token ? h.datos : null;
  }

  static void _pedir(Api api, String tipo, int id, {bool otraVez = false}) {
    final h = _hoy['$tipo:$id'];
    if (!otraVez && h != null && h.token == api.token && DateTime.now().difference(h.cuando) < const Duration(seconds: 20)) {
      return;
    }
    _api = api;
    (_cola[tipo] ??= <int>{}).add(id);
    if (_programado) return;
    _programado = true;
    scheduleMicrotask(_refrescar);
  }

  static Future<void> _refrescar() async {
    _programado = false;
    final api = _api;
    if (api == null) return;
    final token = api.token;
    for (final tipo in _cola.keys.toList()) {
      final todas = _cola.remove(tipo)?.toList() ?? const <int>[];
      // El servidor contesta 60 de una vez (`AccionesDelChat::TOPE`).
      for (var i = 0; i < todas.length; i += 60) {
        final ids = todas.skip(i).take(60).toList();
        try {
          final r = exigirExito(await api.get('/ajax/ficha_inventario', query: {'tipo': tipo, 'ids': ids.join(',')}));
          final fichas = aMapa(r['fichas']);
          final ahora = DateTime.now();
          for (final id in ids) {
            final f = fichas['$id'];
            if (f is Map<String, dynamic>) _hoy['$tipo:$id'] = (cuando: ahora, token: token, datos: f);
          }
          _avisar.add(tipo);
        } on ApiError {
          // Sin red la ficha se queda como llegó; los botones salen la próxima vez que se pinte.
        }
      }
    }
  }

  /// «Verificar y cargar como compra» de una carga (28 oct 2026): su flujo NATIVO por pasos, el mismo de la hoja de Mi
  /// panel (`CompraTelefonoPantalla`). Otro paso con enlace sigue siendo la pantalla del sistema.
  bool _esCompraNativa(Map<String, dynamic> a) => _tipo == 'solicitud_carga' && txt(a, 'enlace').isNotEmpty;

  /// Hecho o no un paso, los botones de esa ficha se vuelven a pedir: el paso ya no toca, o lo hizo otro. Mientras
  /// llegan, se quitan los de antes (en todas las fichas de ese documento), como la web, para no repetir el paso.
  static void _volverAPedir(Api api, String tipo, int id) {
    final viejo = _hoy['$tipo:$id'];
    if (viejo != null) {
      _hoy['$tipo:$id'] = (cuando: viejo.cuando, token: viejo.token, datos: {...viejo.datos, 'acciones': const <Object>[]});
      _avisar.add(tipo);
    }
    _pedir(api, tipo, id, otraVez: true);
  }

  /// La compra se carga en su flujo nativo. Guardada, avisa con el mensaje del servidor, el chat repasa sus mensajes (la
  /// carga manda su ficha nueva al grupo) y los botones se vuelven a pedir, como tras un paso. Si esa compra lleva lo
  /// que el flujo no sabe (`no_soportado`: lotes, vencimientos…), la pantalla web sin cabecera ni menú (`embedded=1`).
  Future<void> _cargarComoCompra(String enlace) async {
    final mensajero = ScaffoldMessenger.maybeOf(context);
    final api = widget.c.api;
    final alCambiar = widget.c.alCambiar;
    final tipo = _tipo;
    final id = _id;
    // Lo de la ficha, antes de abrir: mientras la compra está abierta, la burbuja puede rehacerse o irse.
    final local = widget.c.local;
    final miId = widget.c.miId;
    final numero = txt(widget.ficha.snapshot, 'numero');
    final r = await Navigator.of(context).push<ResultadoCompraTelefono>(MaterialPageRoute<ResultadoCompraTelefono>(
      builder: (_) => CompraTelefonoPantalla(api: api, id: id, local: local, miId: miId, numero: numero),
    ));
    if (r == null) return;
    if (r.usarWeb case final motivo?) {
      mensajero
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(motivo)));
      if (mounted) await abrirEnlace(context, urlDelSitio('$enlace${enlace.contains('?') ? '&' : '?'}embedded=1'));
      return;
    }
    final error = r.error;
    if (error == null) alCambiar?.call();
    mensajero
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(error == null ? '✅ ${r.msg}' : '⚠️ $error'), backgroundColor: error == null ? null : const Color(0xFF991B1B)));
    _volverAPedir(api, tipo, id);
  }

  /// Del conteo, los pasos que se hacen en su pantalla nativa: «Continuar» (su `enlace` es la de contar) y «Revisar y
  /// enviar a aprobación», que no se hace desde la ficha (revisar ES mirar las cajas y corregir lo que haga falta, y la
  /// ficha enseña seis líneas): se abre su detalle con el cuadro del paso, como la web a quien entra al conteo.
  bool _enPantallaDelConteo(Map<String, dynamic> a) => _tipo == 'conteo' && (txt(a, 'enlace').isNotEmpty || txt(a, 'clave') == 'analizar');

  /// Abre la pantalla del conteo de ese paso; al volver, los botones de la ficha se vuelven a pedir (el paso pudo hacerse).
  Future<void> _abrirDelConteo(Map<String, dynamic> a) async {
    final api = widget.c.api;
    final tipo = _tipo;
    final id = _id;
    final enlace = txt(a, 'enlace');
    if (enlace.isNotEmpty) {
      final n = conteoDelEnlace(enlace);
      await abrirContarConteo(context, api, id: n > 0 ? n : id, local: widget.c.local, miId: widget.c.miId);
    } else {
      await abrirConteoDelPanel(context, api, id, paso: txt(a, 'clave'), local: widget.c.local, miId: widget.c.miId, enlaceWeb: txt(widget.ficha.snapshot, 'link'));
    }
    _volverAPedir(api, tipo, id);
  }

  Future<void> _tocar(Map<String, dynamic> a) async {
    final enlace = txt(a, 'enlace');
    if (_enPantallaDelConteo(a)) {
      await _abrirDelConteo(a);
      return;
    }
    if (_esCompraNativa(a)) {
      await _cargarComoCompra(enlace);
      return;
    }
    if (enlace.isNotEmpty) {
      await abrirEnlace(context, urlDelSitio(enlace));
      return;
    }
    final resp = await pedirPasoConOpciones(context, a);
    if (resp == null || !mounted) return;
    final mensajero = ScaffoldMessenger.maybeOf(context);
    final api = widget.c.api;
    final alCambiar = widget.c.alCambiar;
    final tipo = _tipo;
    final id = _id;
    setState(() => _haciendo = true);
    var texto = '';
    var mal = false;
    try {
      final campos = <String, String>{'tipo': tipo, 'id': '$id', 'accion': txt(a, 'clave'), 'nota': resp.nota};
      if (resp.afectaDeuda != null) {
        campos['afecta_deuda'] = jsonEncode(resp.afectaDeuda);
      }
      final r = exigirExito(await api.post('/ajax/ficha_inventario', campos));
      texto = '✅ ${txt(r, 'msg').isEmpty ? 'Listo.' : txt(r, 'msg')}';
      // El paso manda su ficha nueva al grupo: que el chat repase sus mensajes.
      alCambiar?.call();
    } on ApiError catch (e) {
      mal = true;
      texto = '⚠️ ${e.sinRed ? '${e.avisoCorto}: el paso no se hizo.' : e.mensaje}';
    }
    if (mounted) setState(() => _haciendo = false);
    mensajero
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto), backgroundColor: mal ? const Color(0xFF991B1B) : null));
    _volverAPedir(api, tipo, id);
  }

  /// Fotos/soportes del documento (del refresco en vivo si ya llegó, o del snapshot), listos para [GaleriaSoportes].
  List<Soporte> _construirSoportes(
    BuildContext context, {
    required bool conteo,
    required Map<String, dynamic>? hoy,
    required Map<String, dynamic> snap,
  }) {
    final fuente = (hoy != null && hoy['fotos'] is List && (hoy['fotos'] as List).isNotEmpty)
        ? hoy['fotos'] as List
        : (snap['fotos'] is List && (snap['fotos'] as List).isNotEmpty
            ? snap['fotos'] as List
            : (snap['soportes'] is List ? snap['soportes'] as List : const <Object>[]));
    if (fuente.isEmpty) return const <Soporte>[];

    final api = widget.c.api;
    final vistos = <String>{};
    final out = <Soporte>[];
    for (final item in fuente) {
      String path = '';
      String rawUrl = '';
      var pdf = false;
      if (item is String) {
        rawUrl = item.trim();
      } else if (item is Map) {
        final m = Map<String, dynamic>.from(item);
        path = txt(m, 'path');
        rawUrl = txt(m, 'url').isNotEmpty ? txt(m, 'url') : txt(m, 'foto');
        pdf = aBool(m['pdf']);
      }
      if (conteo) {
        if (path.isEmpty && rawUrl.isNotEmpty) {
          path = Uri.tryParse(rawUrl)?.queryParameters['p'] ?? '';
        }
        if (path.isEmpty || !vistos.add(path)) continue;
        final fullUrl = urlFotoConteo(path);
        final thumbUrl = urlFotoConteo(path, miniatura: true);
        out.add(Soporte(
          imagen: NetworkImage(fullUrl, headers: api.cabeceras),
          miniatura: NetworkImage(thumbUrl, headers: api.cabeceras),
          alAbrirAparte: () => abrirEnlace(context, fullUrl),
        ));
      } else {
        final url = urlDelSitio(rawUrl);
        if (url.isEmpty || !vistos.add(url)) continue;
        final esDocPdf = pdf || esPdf(url);
        out.add(Soporte(
          imagen: esDocPdf ? null : NetworkImage(url),
          pdf: esDocPdf,
          alAbrirAparte: () => abrirEnlace(context, url),
        ));
      }
    }
    return out;
  }

  /// «Abrir»: el dashboard NATIVO de Mi panel (carga o descarga, 3 nov 2026: antes abría la pantalla web del
  /// sistema). «Ver el conteo» ya lo hacía (`abrirConteoDelPanel`). A quien no tiene permiso para Mi panel
  /// (`App\Inventario\EnMiPanel::puedeVer`) el detalle le ofrece el mismo error que la web; al volver, los
  /// botones de la ficha se vuelven a pedir.
  Future<void> _verDocumento(String link) async {
    final tipo = _tipo;
    final id = _id;
    if (tipo == 'conteo' && id > 0) {
      await abrirConteoDelPanel(context, widget.c.api, id, local: widget.c.local, miId: widget.c.miId, enlaceWeb: link);
      if (_conBotones) _volverAPedir(widget.c.api, 'conteo', id);
      return;
    }
    final panel = _tipoPanel(tipo);
    if (panel == null || id <= 0) {
      await abrirEnlace(context, urlDelSitio(link));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => InventarioDetallePantalla(
        api: widget.c.api,
        tipo: panel,
        item: {'id': id},
        local: widget.c.local,
        miId: widget.c.miId,
      ),
    ));
    if (_conBotones) _volverAPedir(widget.c.api, tipo, id);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ficha.snapshot;
    final descarga = _tipo == 'descarga';
    final conteo = _tipo == 'conteo';
    final ajuste = _tipo == 'ajuste_solicitud';
    final mostrarCifras = conteo || aBool(s['mostrar_cifras']);
    final hoy = _conBotones ? _deHoy(widget.c.api, _tipo, _id) : null;
    final borrado = hoy != null && hoy['existe'] == false;
    // El estado de HOY si ya llegó; si no, el de la ficha.
    final e = hoy != null && !borrado ? hoy : s;
    final estado = txt(e, 'estado');
    final tono = tonoDeInventario(txt(e, 'estado_color'));
    final presidencia = txt(e, 'presidencia');
    final presHecha = aBool(e['presidencia_hecho']);
    final tonoPres = tonoDePresidencia(presHecha);
    // El detalle del estado es el del paso que mandó la ficha: si el estado ya es otro, no se enseña. Del conteo, sin el
    // sello de una devolución o un rechazo.
    final detalleEstado = estado != txt(s, 'estado') ? '' : (conteo ? sinSelloDelConteo(txt(s, 'estado_detalle')) : txt(s, 'estado_detalle'));
    // Lo que se escribió en el paso, salvo que ya lo diga la línea del estado (el motivo de un rechazo o de una
    // devolución llega en las dos): del conteo, si está DENTRO de ella (le queda «Ana: motivo»); de la carga y la
    // descarga, solo si es la misma, porque su línea es un texto fijo y una nota corta («ok») cabría dentro.
    final nota = txt(s, 'detalle');
    final notaRepetida = nota.isNotEmpty && (conteo ? detalleEstado.contains(nota) : detalleEstado.trim() == nota.trim());
    final acciones = hoy != null && !borrado ? aListaDeMapas(hoy['acciones']) : const <Map<String, dynamic>>[];

    final titulo = (txt(s, 'titulo').isNotEmpty
            ? txt(s, 'titulo')
            : (conteo
                ? 'Conteo de inventario'
                : (ajuste ? 'Solicitud de ajuste de inventario' : (descarga ? 'Solicitud de descarga' : 'Solicitud de carga'))))
        .toUpperCase();
    final emoji = txt(s, 'emoji').isNotEmpty ? txt(s, 'emoji') : (conteo ? '📋' : (ajuste ? '🔧' : '🚚'));
    final numero = txt(s, 'numero').isNotEmpty
        ? txt(s, 'numero')
        : '${conteo ? 'Conteo' : (ajuste ? 'Ajuste' : (descarga ? 'Descarga' : 'Carga'))} #$_id';
    final sub = [
      txt(s, 'tienda'),
      if (txt(s, 'solicitante').isNotEmpty) 'Pidió ${txt(s, 'solicitante')}',
    ].where((x) => x.isNotEmpty).join(' · ');
    final datos = <(String, String)>[
      (txt(s, 'contraparte_et').isNotEmpty ? txt(s, 'contraparte_et') : (conteo ? 'Analista' : ((descarga || ajuste) ? 'Motivo' : 'Proveedor')), txt(s, 'contraparte')),
      // Del conteo y del ajuste, a quién se le carga lo que falta al aplicarlo.
      if (conteo || ajuste) ('Líder de tienda', txt(s, 'lider')),
      (txt(s, 'documento_et').isEmpty ? (descarga ? 'Ajuste de stock' : 'Factura') : txt(s, 'documento_et'), txt(s, 'documento')),
      ('Compra', txt(s, 'compra')),
    ].where((d) => d.$2.isNotEmpty).toList();
    final lineas = aListaDeMapas(s['lineas']);
    final mas = aInt(s['mas_lineas']);
    final unidades = txt(s, 'unidades');
    final quien = txt(s, 'quien');
    final cuando = txt(s, 'cuando');
    final link = txt(s, 'link');
    final soportesGaleria = _construirSoportes(context, conteo: conteo, hoy: borrado ? null : hoy, snap: s);

    final estiloEt = TextStyle(fontSize: 12.5, color: pal.oscuro(_letra), height: 1.3);
    final estiloValor = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      color: pal.oscuro(_letra),
      height: 1.3,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // `.ccj-fila`: una raya fina arriba, la etiqueta y el valor en negrita a la derecha (o en bloque si es largo).
    Widget fila(List<Widget> hijos) => Container(
          padding: const EdgeInsets.symmetric(vertical: 3.5),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(_raya)))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: hijos),
        );
    Widget dato(String et, String valor) => FilaDatoFicha(
          etiqueta: et,
          valorTexto: valor,
          estiloEtiqueta: TextStyle(fontSize: 12.5, color: pal.oscuro(_gris), fontWeight: FontWeight.w600, height: 1.3),
          estiloValor: estiloValor,
          colorBorde: pal.claro(_raya),
          padding: const EdgeInsets.symmetric(vertical: 4),
        );
    // [color]: el de la cantidad (del conteo, rojo lo que falta y verde lo que sobra).
    Widget linea(String producto, String cantidad, {Color? color}) => fila([
          Expanded(child: Text(producto, style: estiloEt)),
          if (cantidad.isNotEmpty) ...[
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 125),
              child: Text(cantidad, textAlign: TextAlign.right, style: color == null ? estiloValor : estiloValor.copyWith(color: pal.oscuro(color))),
            ),
          ],
        ]);
    // `.ccj-sec`.
    Widget seccion(String t) => Padding(
          padding: const EdgeInsets.only(top: 9, bottom: 3),
          child: Text(t.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(_gris), letterSpacing: 0.3)),
        );

    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // `.ccj-cab`: el color del paso, con la letra blanca.
          Container(
            color: _cabeceraLegible(aColor(s['color_cab']) ?? const Color(0xFF334155)),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              '$emoji $titulo',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (soportesGaleria.isNotEmpty)
                  GaleriaSoportes(
                    key: const ValueKey('ficha_inventario_fotos'),
                    soportes: soportesGaleria,
                    titulo: conteo ? 'Foto del conteo' : 'Soporte',
                  ),
                Text(numero, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(_oscuro))),
                if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 1), child: Text(sub, style: TextStyle(fontSize: 11.5, color: pal.oscuro(_gris)))),
                // `.inv-estado`: el estado y, si ya le toca, la presidencia.
                if (estado.isNotEmpty || presidencia.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        if (estado.isNotEmpty) Pastilla(estado, fondo: tono.fondo, letra: tono.letra, grande: true),
                        if (presidencia.isNotEmpty)
                          Pastilla('${presHecha ? '🏛️ ' : ''}$presidencia', fondo: tonoPres.fondo, letra: tonoPres.letra, grande: true),
                      ],
                    ),
                  ),
                if (detalleEstado.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text(detalleEstado, style: TextStyle(fontSize: 11.5, color: pal.oscuro(_gris)))),
                if (datos.isNotEmpty) const SizedBox(height: 6),
                for (final d in datos) dato(d.$1, d.$2),
                // Del conteo y del ajuste con faltante/sobrante, cuánto falta y cuánto sobra en dinero, la neta y los
                // productos con su sentido («Falta», «Sacar», «Sobra», «Añadir»).
                if (mostrarCifras) ...[
                  seccion('${aInt(s['productos'])} producto${aInt(s['productos']) == 1 ? '' : 's'}${unidades.isEmpty ? '' : ' · $unidades'}'),
                  CifrasDelConteo(faltante: aNum(s['monto_faltante']), sobrante: aNum(s['monto_sobrante']), neta: aNum(s['neta'])),
                  const SizedBox(height: 4),
                  for (final l in lineas)
                    linea(
                      txt(l, 'producto'),
                      txt(l, 'cantidad'),
                      color: (txt(l, 'cantidad').startsWith('Falta') || txt(l, 'cantidad').startsWith('Sacar'))
                          ? const Color(0xFFDC2626)
                          : ((txt(l, 'cantidad').startsWith('Sobra') || txt(l, 'cantidad').startsWith('Añadir'))
                              ? const Color(0xFF15803D)
                              : null),
                    ),
                  if (mas > 0) linea('y $mas producto${mas == 1 ? '' : 's'} más${conteo ? ' con diferencia' : ''}', ''),
                ] else if (lineas.isNotEmpty || mas > 0) ...[
                  seccion('Productos · ${aInt(s['productos'])}${unidades.isEmpty ? '' : ' ($unidades)'}'),
                  for (final l in lineas) linea(txt(l, 'producto'), txt(l, 'cantidad')),
                  if (mas > 0) linea('y $mas producto${mas == 1 ? '' : 's'} más', ''),
                ],
                // `.ccj-obs`: la nota del paso.
                if (nota.isNotEmpty && !notaRepetida)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
                    ),
                    child: Text('📝 $nota', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_letra), height: 1.35)),
                  ),
                // `.ccj-pie`: quién (en negrita), cuándo y el enlace a su pantalla.
                if (quien.isNotEmpty || cuando.isNotEmpty || link.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 9),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text.rich(
                          TextSpan(children: [
                            if (quien.isNotEmpty) TextSpan(text: quien, style: TextStyle(fontWeight: FontWeight.w700, color: pal.oscuro(_oscuro))),
                            if (quien.isNotEmpty && cuando.isNotEmpty) const TextSpan(text: ' · '),
                            if (cuando.isNotEmpty) TextSpan(text: cuando),
                            if ((quien.isNotEmpty || cuando.isNotEmpty) && link.isNotEmpty) const TextSpan(text: ' · '),
                          ]),
                          style: TextStyle(fontSize: 11.5, color: pal.oscuro(_gris), height: 1.4),
                        ),
                        if (link.isNotEmpty)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _verDocumento(link),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(conteo ? 'Ver el conteo ↗' : 'Abrir ↗', style: TextStyle(fontSize: 11.5, height: 1.4, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF2563EB)))),
                            ),
                          ),
                      ],
                    ),
                  ),
                // `.inv-acc`: los botones de quien mira.
                if (_conBotones && borrado)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text('Este documento ya no existe.', style: TextStyle(fontSize: 11.5, color: pal.oscuro(_gris))),
                  ),
                if (acciones.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final a in acciones)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: BotonDelPaso(
                              // La ↗ dice «se abre en el sistema»: «cargar como compra» y contar son flujos de la app.
                              texto: txt(a, 'enlace').isEmpty || _esCompraNativa(a) || _enPantallaDelConteo(a)
                                  ? txt(a, 'etiqueta')
                                  : '${txt(a, 'etiqueta')} ↗',
                              estilo: txt(a, 'estilo'),
                              alTocar: _haciendo ? null : () => _tocar(a),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (widget.comentar != null) widget.comentar!,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La línea del estado de un conteo sin el sello del servidor: «DEVUELTO A OPERACIONES 28/10/2026 10:05 por Henry: …» y
/// «Devuelto de "analizado" a "aceptado" por Henry: …» se quedan en «Henry: …», como la web: el chip ya dice dónde está.
String sinSelloDelConteo(String s) => s
    .replaceFirst(RegExp(r'^(?:DEVUELTO A OPERACIONES|RECHAZADO) \d{2}/\d{2}/\d{4} \d{2}:\d{2} por '), '')
    .replaceFirst(RegExp(r'^Devuelto de "[^"]*" a "[^"]*" por '), '');

/// El dinero de un conteo (`.ccj-cifras` de la web): faltante y sobrante de a dos y, debajo a todo el ancho, la
/// diferencia neta (sobrante − faltante), teñida de rojo si falta más de lo que sobra y de verde si sobra más. Un monto
/// enorme baja de línea en vez de salirse.
class CifrasDelConteo extends StatelessWidget {
  const CifrasDelConteo({super.key, required this.faltante, required this.sobrante, required this.neta});

  final double faltante;
  final double sobrante;
  final double neta;

  static const _rojo = Color(0xFFDC2626);
  static const _verde = Color(0xFF15803D);

  /// «−$12,50»: el signo de menos de la web, no un guion.
  static String monto(double n) => '${n < 0 ? '−' : ''}${usd(n.abs())}';

  @override
  Widget build(BuildContext context) {
    final etiqueta = TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: pal.gris, letterSpacing: 0.2);
    TextStyle valor(Color? color, {double tam = 12.5}) => TextStyle(
          fontSize: tam,
          fontWeight: FontWeight.w800,
          color: color == null ? pal.tinta : pal.oscuro(color),
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    Widget caja(String et, double n, Color? color) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
            decoration: BoxDecoration(color: pal.rayaSuave, borderRadius: BorderRadius.circular(8)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(et.toUpperCase(), style: etiqueta), Text(monto(n), style: valor(color))],
            ),
          ),
        );
    final colorNeta = neta < 0 ? _rojo : (neta > 0 ? _verde : null);
    final fondoNeta = neta < 0 ? pal.claro(const Color(0xFFFEF2F2)) : (neta > 0 ? pal.claro(const Color(0xFFF0FDF4)) : pal.rayaSuave);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              caja('Faltante', faltante, faltante > 0 ? _rojo : null),
              const SizedBox(width: 6),
              caja('Sobrante', sobrante, sobrante > 0 ? _verde : null),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(color: fondoNeta, borderRadius: BorderRadius.circular(8)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('DIFERENCIA NETA', style: etiqueta),
                const SizedBox(width: 8),
                Expanded(child: Text(monto(neta), textAlign: TextAlign.right, style: valor(colorNeta, tam: 14))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La cabecera lleva letra blanca: un color del paso demasiado claro para ella (el cian de «verificada») se oscurece lo
/// justo para que se lea (4,5:1), de día y de noche.
Color _cabeceraLegible(Color c) {
  if (Paleta.contraste(Colors.white, c) >= Paleta.contrasteMinimo) return c;
  var h = HSLColor.fromColor(c);
  for (var i = 0; i < 30 && Paleta.contraste(Colors.white, h.toColor()) < Paleta.contrasteMinimo; i++) {
    h = h.withLightness(h.lightness - 0.025 < 0.05 ? 0.05 : h.lightness - 0.025);
  }
  return h.toColor();
}

/// Un botón de la ficha (`.inv-btn`): a lo ancho; lleno en azul el principal, con el borde naranja el de aviso y rojo el
/// de peligro. Mientras se hace un paso, todos apagados. También el pie de la hoja de «Carga de compra» y «Descarga de
/// inventario» de Mi panel (27 oct 2026), [grande]: más alto y con la letra del pulgar.
class BotonDelPaso extends StatelessWidget {
  const BotonDelPaso({super.key, required this.texto, required this.estilo, required this.alTocar, this.grande = false});

  final String texto;
  final String estilo;
  final VoidCallback? alTocar;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final lleno = estilo == 'principal';
    final (borde, letra) = switch (estilo) {
      'principal' => (const Color(0xFF1D4ED8), Colors.white),
      'aviso' => (const Color(0xFFFDBA74), const Color(0xFF9A3412)),
      'peligro' => (const Color(0xFFFECACA), const Color(0xFFB91C1C)),
      _ => (const Color(0xFFCBD5E1), const Color(0xFF0F172A)),
    };
    // De noche, el borde claro de la web no se vería sobre la tarjeta: va del color de la letra, más suave.
    final raya = lleno ? borde : (pal.nocturno ? pal.oscuro(letra).withValues(alpha: 0.5) : borde);
    return Opacity(
      opacity: alTocar == null ? 0.6 : 1,
      child: Material(
        color: lleno ? borde : (pal.nocturno ? pal.superficie : Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(grande ? 12 : 9), side: BorderSide(color: raya, width: grande ? 1.5 : 1)),
        child: InkWell(
          borderRadius: BorderRadius.circular(grande ? 12 : 9),
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: grande ? 48 : 40),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Text(
                  texto,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: grande ? 14 : 12.5, fontWeight: FontWeight.w800, color: lleno ? Colors.white : pal.oscuro(letra)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pide lo que necesita un paso ([accion] de `AccionesDelChat::paraLaPantalla`) en su cuadro: la nota (vacía si no pide
/// ninguna) o null si se canceló. Lo usan la ficha del chat y la hoja de Mi panel (27 oct 2026), con el mismo cuadro.
Future<String?> pedirNotaDelPaso(BuildContext context, Map<String, dynamic> accion) async {
  final r = await pedirPasoConOpciones(context, accion);
  return r?.nota;
}

/// Igual que [pedirNotaDelPaso], pero además devuelve el mapa `afecta_deuda` por ítem si la acción trae `items_deuda`.
Future<({String nota, Map<String, int>? afectaDeuda})?> pedirPasoConOpciones(
  BuildContext context,
  Map<String, dynamic> accion,
) =>
    showDialog<({String nota, Map<String, int>? afectaDeuda})>(
      context: context,
      builder: (_) => _CuadroDelPaso(accion: accion),
    );

/// El cuadro de un paso (`.inv-form` de la web): lo que pide —obligatorio u opcional—, checks de deuda si aplica, su
/// ayuda y «Confirmar».
class _CuadroDelPaso extends StatefulWidget {
  const _CuadroDelPaso({required this.accion});

  final Map<String, dynamic> accion;

  @override
  State<_CuadroDelPaso> createState() => _CuadroDelPasoState();
}

class _CuadroDelPasoState extends State<_CuadroDelPaso> {
  final _nota = TextEditingController();
  late final List<Map<String, dynamic>> _itemsDeuda;
  final Map<String, bool> _afectaDeuda = {};

  @override
  void initState() {
    super.initState();
    // Lo que trae escrito el paso (`borrador`): del conteo, el análisis de Operaciones que administración le devolvió.
    _nota.text = txt(widget.accion, 'borrador');
    _itemsDeuda = aListaDeMapas(widget.accion['items_deuda']);
    for (final it in _itemsDeuda) {
      final id = aInt(it['id']);
      if (id > 0) {
        _afectaDeuda['$id'] = it['afecta_deuda'] == null ? true : aBool(it['afecta_deuda']);
      }
    }
  }

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  double _calcularDeuda() {
    final porLoc = <int, ({double falt, double sobr})>{};
    for (final it in _itemsDeuda) {
      final id = aInt(it['id']);
      if (id <= 0 || _afectaDeuda['$id'] == false) continue;
      final loc = aInt(it['location_id']);
      final prev = porLoc[loc] ?? (falt: 0.0, sobr: 0.0);
      final monto = aNum(it['monto_usd']);
      final acc = txt(it, 'accion');
      if (acc == 'sacar_sistema') {
        porLoc[loc] = (falt: prev.falt + monto, sobr: prev.sobr);
      } else if (acc == 'agregar_sistema') {
        porLoc[loc] = (falt: prev.falt, sobr: prev.sobr + monto);
      }
    }
    var total = 0.0;
    for (final v in porLoc.values) {
      final neta = ((v.falt - v.sobr) * 100).round() / 100.0;
      if (neta > 0) total += neta;
    }
    return (total * 100).round() / 100.0;
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.accion;
    final pide = aBool(a['pide_texto']);
    final obligatoria = pide && aBool(a['obligatoria']);
    final pregunta = txt(a, 'pregunta');
    final tieneDeudaItems = _itemsDeuda.isNotEmpty;
    final deudaCalc = tieneDeudaItems ? _calcularDeuda() : 0.0;
    final ayuda = tieneDeudaItems
        ? (deudaCalc > 0
            ? 'Se aplicarán los movimientos de stock/traslados sobre el inventario. Además se cargará \$${deudaCalc.toStringAsFixed(2)} como deuda al líder.'
            : 'Se aplicarán los movimientos de stock/traslados sobre el inventario. No se cargará deuda al líder.')
        : txt(a, 'ayuda');
    final falta = obligatoria && _nota.text.trim().isEmpty;
    final peligro = txt(a, 'estilo') == 'peligro';
    // El tope es el de su método (`max`; sin él, 2000): el análisis de un conteo admite 5000.
    final tope = aInt(a['max']) > 0 ? aInt(a['max']) : 2000;
    return AlertDialog(
      title: Text(txt(a, 'etiqueta').isEmpty ? 'Confirmar' : txt(a, 'etiqueta')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tieneDeudaItems) ...[
              Text('Ítems que afectan la deuda del líder', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.tinta2)),
              const SizedBox(height: 6),
              Material(
                color: pal.superficie,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: pal.borde),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < _itemsDeuda.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: pal.rayaSuave),
                      Builder(
                        builder: (_) {
                          final it = _itemsDeuda[i];
                          final id = aInt(it['id']);
                          final esFalta = txt(it, 'accion') == 'sacar_sistema';
                          final sede = txt(it, 'location_nombre');
                          final sku = txt(it, 'sku');
                          final titulo = '${sede.isNotEmpty ? '[$sede] ' : ''}${sku.isNotEmpty ? '$sku · ' : ''}${txt(it, 'producto')}';
                          final monto = aNum(it['monto_usd']).toStringAsFixed(2);
                          final cant = aNum(it['cantidad']);
                          final cantTxt = cant == cant.roundToDouble() ? '${cant.toInt()}' : '$cant';
                          return CheckboxListTile(
                            key: ValueKey('inv_deuda_$id'),
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                            value: _afectaDeuda['$id'] ?? true,
                            onChanged: (v) => setState(() => _afectaDeuda['$id'] = v ?? false),
                            title: Text(titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                            subtitle: Text(
                              '${esFalta ? 'Falta' : 'Sobra'} · $cantTxt · \$$monto',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: esFalta ? const Color(0xFFB91C1C) : const Color(0xFF15803D)),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (pide) ...[
              if (pregunta.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(pregunta, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.tinta2, height: 1.35)),
                ),
              TextField(
                controller: _nota,
                autofocus: !tieneDeudaItems,
                minLines: 2,
                maxLines: tope > 2000 ? 8 : 5,
                maxLength: tope,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: obligatoria ? 'Obligatorio' : 'Opcional',
                  counterText: '',
                  border: const OutlineInputBorder(),
                ),
              ),
            ] else if (ayuda.isEmpty)
              Text('¿Seguir con este paso?', style: TextStyle(fontSize: 14, color: pal.gris)),
            if (ayuda.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(ayuda, style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          onPressed: falta
              ? null
              : () => Navigator.of(context).pop((
                    nota: _nota.text.trim(),
                    afectaDeuda: tieneDeudaItems
                        ? {for (final e in _afectaDeuda.entries) e.key: e.value ? 1 : 0}
                        : null,
                  )),
          style: peligro ? FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C), foregroundColor: Colors.white) : null,
          child: const Text('Confirmar'),
        ),
      ],
    );
  }
}
