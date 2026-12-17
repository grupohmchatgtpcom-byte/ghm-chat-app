import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../estado/juego_llaves_estado.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/checkin_piezas.dart';
import '../ui/ficha_comun.dart';
import 'visor_imagenes.dart';

// Registrar y editar un juego de llaves (app 0.9.35, 11 nov 2026), un paso a la vez: dónde están, el juego, cuántas puertas
// abre, cada puerta con su nombre y sus dos fotos, y revisar. Al editar se entra por «Revisar», con todo a la vista. Las
// fotos, con la cámara DE LA APP y al tamaño de los checkins (1280 px, calidad 40).

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFF1D4ED8));
Color get _acentoVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _verdeVelo => pal.claro(const Color(0xFFDCFCE7));

const _azulBoton = Color(0xFF1D4ED8);
const _verdeBoton = Color(0xFF15803D);

/// Cómo quedó: el aviso («Juego LLV-00007 registrado.»), el juego y si se pidió hacerle el checkin ya.
class JuegoRegistrado {
  const JuegoRegistrado({required this.aviso, required this.id, required this.codigo, this.hacerCheckin = false, this.juego});

  final String aviso;
  final int id;
  final String codigo;

  /// «Hacer el checkin ahora».
  final bool hacerCheckin;

  /// El juego como quedó (JuegoDetalle), si el servidor lo mandó.
  final Map<String, dynamic>? juego;
}

/// Abre el registro de un juego, o su edición con [juego] (un JuegoDetalle). Null si se salió sin guardar.
Future<JuegoRegistrado?> abrirJuegoLlaves(BuildContext context, {required Api api, int conv = 0, Map<String, dynamic>? juego}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push<JuegoRegistrado>(MaterialPageRoute<JuegoRegistrado>(
    builder: (_) => JuegoLlavesFormulario(estado: JuegoLlavesEstado(api, juego: juego, conv: conv, local: app?.local, miId: app?.arranque?.usuarioId ?? 0)),
  ));
}

class JuegoLlavesFormulario extends StatefulWidget {
  const JuegoLlavesFormulario({super.key, required this.estado});

  final JuegoLlavesEstado estado;

  @override
  State<JuegoLlavesFormulario> createState() => _JuegoLlavesFormularioState();
}

class _JuegoLlavesFormularioState extends State<JuegoLlavesFormulario> {
  // El estado se guarda UNA vez: el `builder` de la ruta vuelve a correr cuando se reconstruye el Navigator (al
  // cambiar la apariencia, p. ej. el modo noche automático) y trae un estado nuevo, sin abrir (18 nov 2026).
  late final JuegoLlavesEstado _e = widget.estado;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.abrir();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.cerrar();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  bool get _conPie => _e.paso != PasoJuego.listo;

  void _aviso(String t, {bool mal = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(14, 0, 14, _conPie ? 84 : 14),
        backgroundColor: mal ? const Color(0xFF991B1B) : null,
      ));
  }

  /// Sale de verdad: desde el primer paso, o desde «Revisar» al editar.
  bool get _sale => _e.paso == PasoJuego.donde || (_e.editando && _e.paso == PasoJuego.revisar);

  void _atras() {
    if (_e.enviando) return;
    if (_e.paso == PasoJuego.listo) {
      _terminar(hacerCheckin: false);
      return;
    }
    if (_sale || !_e.atras()) Navigator.of(context).pop();
  }

  void _terminar({required bool hacerCheckin}) {
    final r = _e.hecho ?? const <String, dynamic>{};
    Navigator.of(context).pop(JuegoRegistrado(
      aviso: _e.avisoGuardado,
      id: aInt(r['id']) > 0 ? aInt(r['id']) : _e.id,
      codigo: _e.codigoGuardado,
      hacerCheckin: hacerCheckin,
      juego: r['juego'] is Map ? aMapa(r['juego']) : null,
    ));
  }

  void _siguiente() {
    FocusScope.of(context).unfocus();
    if (_e.paso == PasoJuego.revisar) {
      _guardar();
      return;
    }
    final f = _e.siguiente();
    if (f != null) {
      HapticFeedback.mediumImpact();
      _aviso(f, mal: true);
    }
  }

  Future<void> _guardar() async {
    final fallo = await _e.guardar();
    if (!mounted) return;
    if (fallo != null) {
      HapticFeedback.mediumImpact();
      _aviso(fallo, mal: true);
      return;
    }
    HapticFeedback.lightImpact();
    // Registrado: queda en «listo», que ofrece hacerle el checkin. Editado: de vuelta con el aviso.
    if (_e.editando) _terminar(hacerCheckin: false);
  }

  Future<void> _tomar(ImageSource fuente, Future<void> Function(File) poner) async {
    final x = await pedirFoto(context, fuente, lado: 1280, calidad: 40);
    if (x == null || !mounted) return;
    await poner(File(x.path));
  }

  Future<void> _deCero() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Empezar de cero?'),
        content: const Text('Se pierde lo que llevabas sin guardar.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Seguir con ello')),
          FilledButton(key: const ValueKey('lj_de_cero_si'), onPressed: () => Navigator.of(d).pop(true), child: const Text('Empezar de cero')),
        ],
      ),
    );
    if (si == true) await _e.empezarDeCero();
  }

  Future<void> _quitarPuerta(int k) async {
    final nombre = _e.puertas[k].nombre.trim();
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(nombre.isEmpty ? '¿Quitar esta puerta?' : '¿Quitar «$nombre»?'),
        content: Text(_e.editando && _e.puertas[k].id > 0 ? 'Sale del juego al guardar. Sus revisiones de antes no se tocan.' : 'Se quita de la lista.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          TextButton(key: const ValueKey('lj_quitar_si'), onPressed: () => Navigator.of(d).pop(true), child: Text('Quitar', style: TextStyle(color: _rojo, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (si == true) _e.quitarPuerta(k);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _sale && !_e.enviando,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _atras();
      },
      child: Scaffold(
        backgroundColor: _suelo,
        body: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  _cabecera(),
                  Expanded(
                    child: EntraCheckin(
                      key: ValueKey(_e.paso == PasoJuego.puerta ? 'p${_e.i}' : _e.paso.name),
                      atras: _e.haciaAtras,
                      child: _cuerpo(),
                    ),
                  ),
                  if (_conPie) _pie(),
                ],
              ),
              if (_e.enviando) VentanaEnvioCheckin(titulo: _e.enviandoTitulo, texto: _e.enviandoTexto, detalle: _e.enviandoDetalle, avance: _e.enviandoAvance),
            ],
          ),
        ),
      ),
    );
  }

  // ── La cabecera y el pie ───────────────────────────────────

  /// El número de este paso y cuántos hay: dónde, el juego, las puertas, cada puerta y revisar.
  (int, int) get _numeroDePaso {
    final total = 4 + _e.puertas.length;
    final n = switch (_e.paso) {
      PasoJuego.donde => 1,
      PasoJuego.juego => 2,
      PasoJuego.puertas => 3,
      PasoJuego.puerta => 4 + _e.i,
      _ => total,
    };
    return (n, total);
  }

  Widget _cabecera() {
    final listo = _e.paso == PasoJuego.listo;
    final (n, total) = _numeroDePaso;
    final titulo = listo ? 'Juego registrado' : (_e.editando ? 'Editar juego de llaves' : 'Registrar juego de llaves');
    final subtitulo = listo ? '' : (_e.editando ? _e.codigo : 'Paso $n de $total');
    return Container(
      color: _papel,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 8),
      child: Column(
        children: [
          Row(
            children: [
              if (listo)
                const SizedBox(width: 14)
              else
                IconButton(tooltip: _sale ? 'Cerrar' : 'Atrás', onPressed: _atras, icon: Icon(_sale ? Icons.close_rounded : Icons.arrow_back_rounded, color: _tinta)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                    if (subtitulo.isNotEmpty) Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
                  ],
                ),
              ),
              if (!listo) ...[const SizedBox(width: 6), BotonObservacionCheckin(api: _e.api)],
            ],
          ),
          if (!listo && !_e.editando)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 0, 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: n / total),
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  builder: (context, v, hijo) => LinearProgressIndicator(value: v, minHeight: 5, color: _tinta, backgroundColor: _linea),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Lo que falta en el paso de ahora, para que el botón se vea apagado (y diga qué falta al tocarlo).
  bool get _pasoCompleto => switch (_e.paso) {
        PasoJuego.donde => _e.faltaEnDonde() == null,
        PasoJuego.juego => _e.faltaEnJuego() == null,
        PasoJuego.puerta => _e.puertaCompleta(_e.i),
        _ => true,
      };

  Widget _pie() {
    final revisar = _e.paso == PasoJuego.revisar;
    final texto = revisar ? (_e.editando ? 'Guardar cambios' : 'Guardar el juego') : 'Siguiente';
    return Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SizedBox(
          height: 54,
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('lj_seguir'),
            onPressed: _e.enviando ? null : _siguiente,
            style: FilledButton.styleFrom(
              backgroundColor: (revisar ? _verdeBoton : _azulBoton).withValues(alpha: _pasoCompleto ? 1 : 0.5),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (revisar) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.check_rounded, size: 20)),
                Flexible(child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                if (!revisar) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.chevron_right_rounded, size: 22)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cuerpo() => switch (_e.paso) {
        PasoJuego.donde => _donde(),
        PasoJuego.juego => _juego(),
        PasoJuego.puertas => _cuantasPuertas(),
        PasoJuego.puerta => _puerta(_e.i),
        PasoJuego.revisar => _revisar(),
        PasoJuego.listo => _listo(),
      };

  // ── Piezas ─────────────────────────────────────────────────

  Widget _h(String t, {String? sub}) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t, style: TextStyle(fontSize: 23, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: _tinta)),
            if (sub != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub, style: TextStyle(fontSize: 14.5, height: 1.35, color: _gris))),
          ],
        ),
      );

  Widget _rotulo(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _suave)),
      );

  /// «Recuperamos lo que llevabas»: hasta que se avanza un paso.
  List<Widget> _recuperado() => [
        if (_e.recuperado)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            decoration: BoxDecoration(color: _acentoVelo, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Expanded(child: Text('Recuperamos lo que llevabas sin guardar.', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _acento))),
                TextButton(key: const ValueKey('lj_de_cero'), onPressed: _deCero, child: const Text('Empezar de cero')),
              ],
            ),
          ),
      ];

  ListView _pagina(List<Widget> hijos) => ListView(padding: const EdgeInsets.fromLTRB(14, 18, 14, 24), children: [..._recuperado(), ...hijos]);

  // ── Los pasos ──────────────────────────────────────────────

  Widget _donde() => _pagina([
        _h('¿Dónde están las llaves?', sub: 'El sitio y su dirección, para que cualquiera las encuentre.'),
        _Campo(
          clave: 'lj_ubicacion',
          rotulo: 'Ubicación',
          pista: 'ej. Tienda Maturín Centro',
          valor: _e.ubicacion,
          max: 150,
          accion: TextInputAction.next,
          alCambiar: (t) => _e.cambiar(() => _e.ubicacion = t),
        ),
        _Campo(
          clave: 'lj_direccion',
          rotulo: 'Dirección',
          pista: 'ej. Av. Bolívar, local 4, frente a la plaza',
          valor: _e.direccion,
          max: 255,
          lineas: 2,
          alCambiar: (t) => _e.cambiar(() => _e.direccion = t),
        ),
      ]);

  Widget _juego() => _pagina([
        _h('El juego de llaves', sub: '¿Cuántas llaves tiene?'),
        _Contador(
          clave: 'lj_llaves',
          valor: _e.llaves,
          singular: 'llave',
          plural: 'llaves',
          minimo: 1,
          maximo: JuegoLlavesEstado.maxLlaves,
          alCambiar: _e.cambiarLlaves,
        ),
        const SizedBox(height: 22),
        _rotulo('Foto del juego'),
        _FotoGrande(
          clave: 'lj_foto_juego',
          archivo: _e.fotoJuego,
          url: _e.urlJuego,
          titulo: 'Tomar la foto',
          pista: 'Todas las llaves juntas, que se vean bien',
          alTomar: (fuente) => _tomar(fuente, _e.ponerFotoJuego),
          alQuitar: _e.fotoJuego == null ? null : _e.quitarFotoJuego,
        ),
      ]);

  Widget _cuantasPuertas() => _pagina([
        _h('¿Cuántas puertas abre?', sub: 'Después le pones a cada una su nombre y sus fotos.'),
        _Contador(
          clave: 'lj_puertas',
          valor: _e.puertas.length,
          singular: 'puerta',
          plural: 'puertas',
          minimo: 1,
          maximo: JuegoLlavesEstado.maxPuertas,
          alCambiar: _e.cambiarPuertas,
        ),
        if (_e.editando)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              'Si bajas el número, salen las últimas de la lista. Para quitar otra, ábrela y toca «Quitar esta puerta».',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, height: 1.4, color: _gris),
            ),
          ),
      ]);

  Widget _puerta(int k) {
    final p = _e.puertas[k];
    final n = _e.puertas.length;
    return _pagina([
      Text('Puerta ${k + 1} de $n', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gris)),
      const SizedBox(height: 4),
      _h('¿Cómo se llama esta puerta?'),
      _Campo(
        clave: 'lj_nombre_$k',
        rotulo: '',
        pista: 'ej. Santamaría principal',
        valor: p.nombre,
        max: 120,
        alCambiar: (t) => _e.cambiar(() => p.nombre = t),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final f in frasesDeNombre)
            FraseCheckin(
              texto: f,
              elegida: p.nombre == f,
              alTocar: () {
                HapticFeedback.selectionClick();
                _e.cambiar(() => p.nombre = f);
              },
            ),
        ],
      ),
      const SizedBox(height: 22),
      _rotulo('Foto de la puerta'),
      _FotoGrande(
        clave: 'lj_foto_puerta_$k',
        archivo: p.fotoPuerta,
        url: p.urlPuerta,
        titulo: 'Foto de la puerta',
        pista: 'La puerta entera, de frente',
        alTomar: (fuente) => _tomar(fuente, (f) => _e.ponerFotoPuerta(k, f)),
        alQuitar: p.fotoPuerta == null ? null : () => _e.quitarFotoPuerta(k),
      ),
      const SizedBox(height: 18),
      _rotulo('Foto de la llave frente a su puerta'),
      _FotoGrande(
        clave: 'lj_foto_llave_$k',
        archivo: p.fotoLlave,
        url: p.urlLlave,
        titulo: 'Foto de la llave',
        pista: 'La llave delante de su cerradura',
        alTomar: (fuente) => _tomar(fuente, (f) => _e.ponerFotoLlave(k, f)),
        alQuitar: p.fotoLlave == null ? null : () => _e.quitarFotoLlave(k),
      ),
      if (n > 1)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Center(
            child: TextButton.icon(
              key: const ValueKey('lj_quitar_puerta'),
              onPressed: () => _quitarPuerta(k),
              style: TextButton.styleFrom(foregroundColor: _rojo),
              icon: const Icon(Icons.delete_outline_rounded, size: 19),
              label: const Text('Quitar esta puerta'),
            ),
          ),
        ),
    ]);
  }

  Widget _miniatura(File? archivo, String url) {
    final hueco = Container(width: 52, height: 52, color: _linea, alignment: Alignment.center, child: Icon(Icons.photo_camera_outlined, size: 20, color: _gris));
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: archivo != null
          ? Image.file(archivo, width: 52, height: 52, fit: BoxFit.cover, cacheWidth: 156, errorBuilder: (context, error, pila) => hueco)
          : (url.isNotEmpty ? FotoDeRed(urlDelSitio(url), alto: 52, ancho: 52) : hueco),
    );
  }

  Widget _tarjeta({required Key key, required VoidCallback alTocar, required List<Widget> hijos}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: _papel,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(16),
            onTap: alTocar,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
              child: Row(
                children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: hijos)),
                  const SizedBox(width: 8),
                  Icon(Icons.edit_outlined, size: 20, color: _gris),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _revisar() {
    final n = _e.puertas.length;
    return _pagina([
      _h(_e.editando ? 'Revisa y guarda los cambios' : 'Revisa y guarda', sub: 'Toca lo que quieras cambiar.'),
      _tarjeta(
        key: const ValueKey('lj_revisar_donde'),
        alTocar: () => _e.irA(PasoJuego.donde),
        hijos: [
          Text(_e.ubicacion.trim().isEmpty ? 'Falta la ubicación' : _e.ubicacion.trim(), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _e.ubicacion.trim().isEmpty ? _rojo : _tinta)),
          if (_e.direccion.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(_e.direccion.trim(), style: TextStyle(fontSize: 13.5, height: 1.35, color: _gris))),
        ],
      ),
      _tarjeta(
        key: const ValueKey('lj_revisar_juego'),
        alTocar: () => _e.irA(PasoJuego.juego),
        hijos: [
          Row(
            children: [
              _miniatura(_e.fotoJuego, _e.urlJuego),
              const SizedBox(width: 12),
              Expanded(
                child: Text('🔑 ${_e.llaves} ${_e.llaves == 1 ? 'llave' : 'llaves'}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ],
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 2, 0, 6),
        child: Row(
          children: [
            Expanded(child: Text(n == 1 ? 'La puerta' : 'Las $n puertas', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _suave))),
            TextButton(key: const ValueKey('lj_revisar_puertas'), onPressed: () => _e.irA(PasoJuego.puertas), child: const Text('Cambiar cuántas')),
          ],
        ),
      ),
      Container(
        margin: const EdgeInsets.only(bottom: 16),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              for (final (k, p) in _e.puertas.indexed)
                InkWell(
                  key: ValueKey('lj_revisar_puerta_$k'),
                  onTap: () => _e.irA(PasoJuego.puerta, k),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(border: k == 0 ? null : Border(top: BorderSide(color: _linea))),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.nombre.trim().isEmpty ? 'Puerta ${k + 1} sin nombre' : p.nombre.trim(), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.nombre.trim().isEmpty ? _rojo : _tinta)),
                              if (!_e.puertaCompleta(k)) Text(_e.faltaEnPuerta(k)!, style: TextStyle(fontSize: 12.5, color: _rojo)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _miniatura(p.fotoPuerta, p.urlPuerta),
                        const SizedBox(width: 6),
                        _miniatura(p.fotoLlave, p.urlLlave),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      _rotulo('Nota · opcional'),
      CampoObsCheckin(key: const ValueKey('lj_nota'), valor: _e.nota, alCambiar: (t) => _e.cambiar(() => _e.nota = t), pista: 'ej. La llave de la reja tiene una cinta roja', max: 500),
    ]);
  }

  Widget _listo() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.86, end: 1),
                duration: const Duration(milliseconds: 420),
                curve: const Cubic(0.23, 1, 0.32, 1),
                builder: (_, t, hijo) => Opacity(opacity: ((t - 0.86) / 0.14).clamp(0.0, 1.0), child: Transform.scale(scale: t, child: hijo)),
                child: Container(
                  width: 88,
                  height: 88,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: _verdeVelo),
                  child: const Text('🔑', style: TextStyle(fontSize: 40)),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('Juego ${_e.codigoGuardado} registrado', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, height: 1.25, fontWeight: FontWeight.w800, color: _tinta)),
            const SizedBox(height: 4),
            Text(_e.ubicacion.trim(), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: _gris)),
            const SizedBox(height: 6),
            Text('Ya puedes hacerle su primer checkin.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.35, color: _suave)),
            const SizedBox(height: 24),
            SizedBox(
              height: 54,
              child: FilledButton.icon(
                key: const ValueKey('lj_ahora'),
                onPressed: () => _terminar(hacerCheckin: true),
                icon: const Icon(Icons.door_front_door_outlined, size: 20),
                label: const Text('Hacer el checkin ahora', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 52,
              child: OutlinedButton(
                key: const ValueKey('lj_listo'),
                onPressed: () => _terminar(hacerCheckin: false),
                style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Text('Listo', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un campo con su rótulo encima, de letra grande. Lo que le llega de fuera (una frase tocada, lo recuperado) pisa lo
/// escrito; lo que se teclea sube y vuelve igual, sin mover el cursor. [clave] es la del campo de texto.
class _Campo extends StatefulWidget {
  const _Campo({required this.clave, required this.rotulo, required this.pista, required this.valor, required this.max, required this.alCambiar, this.lineas = 1, this.accion});

  final String clave;
  final String rotulo;
  final String pista;
  final String valor;
  final int max;
  final ValueChanged<String> alCambiar;
  final int lineas;
  final TextInputAction? accion;

  @override
  State<_Campo> createState() => _CampoState();
}

class _CampoState extends State<_Campo> {
  late final _c = TextEditingController(text: widget.valor);

  @override
  void didUpdateWidget(_Campo antes) {
    super.didUpdateWidget(antes);
    if (widget.valor != _c.text) _c.text = widget.valor;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.rotulo.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(widget.rotulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _suave))),
            TextField(
              key: ValueKey(widget.clave),
              controller: _c,
              maxLength: widget.max,
              minLines: widget.lineas,
              maxLines: widget.lineas == 1 ? 1 : 4,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: widget.accion,
              style: TextStyle(fontSize: 16, color: _tinta),
              onChanged: widget.alCambiar,
              decoration: decoracionCheckin(widget.pista).copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15)),
            ),
          ],
        ),
      );
}

/// Un número con − y + grandes, como un contador.
class _Contador extends StatelessWidget {
  const _Contador({required this.clave, required this.valor, required this.singular, required this.plural, required this.minimo, required this.maximo, required this.alCambiar});

  final String clave;
  final int valor;
  final String singular;
  final String plural;
  final int minimo;
  final int maximo;
  final ValueChanged<int> alCambiar;

  Widget _boton(String sufijo, IconData icono, String etiqueta, bool puede, int delta) => Semantics(
        button: true,
        enabled: puede,
        label: etiqueta,
        excludeSemantics: true,
        child: Material(
          color: puede ? _acentoVelo : _linea,
          shape: const CircleBorder(),
          child: InkWell(
            key: ValueKey('${clave}_$sufijo'),
            customBorder: const CircleBorder(),
            onTap: puede
                ? () {
                    HapticFeedback.selectionClick();
                    alCambiar(delta);
                  }
                : null,
            child: SizedBox(width: 68, height: 68, child: Icon(icono, size: 32, color: puede ? _acento : _gris)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(20), border: Border.all(color: _linea)),
        child: Row(
          children: [
            _boton('menos', Icons.remove_rounded, 'Una $singular menos', valor > minimo, -1),
            Expanded(
              child: Column(
                children: [
                  Text('$valor', key: ValueKey('${clave}_n'), style: TextStyle(fontSize: 48, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.2, color: _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(height: 4),
                  Text(valor == 1 ? singular : plural, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _gris)),
                ],
              ),
            ),
            _boton('mas', Icons.add_rounded, 'Una $singular más', valor < maximo, 1),
          ],
        ),
      );
}

/// La foto de un paso: el hueco grande que abre la cámara, o la foto (la nueva o la que ya había) con «Cambiar» y, si es
/// nueva, «Quitar» (al editar, quitarla deja la de antes).
class _FotoGrande extends StatelessWidget {
  const _FotoGrande({required this.clave, required this.archivo, required this.url, required this.titulo, required this.pista, required this.alTomar, required this.alQuitar});

  final String clave;
  final File? archivo;
  final String url;
  final String titulo;
  final String pista;
  final void Function(ImageSource) alTomar;
  final VoidCallback? alQuitar;

  @override
  Widget build(BuildContext context) {
    final nueva = archivo;
    if (nueva == null && url.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: _acentoVelo,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              key: ValueKey(clave),
              borderRadius: BorderRadius.circular(18),
              onTap: () => alTomar(ImageSource.camera),
              child: SizedBox(
                height: 150,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.photo_camera_outlined, size: 36, color: _acento),
                    const SizedBox(height: 8),
                    Text(titulo, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: _acento)),
                    const SizedBox(height: 2),
                    Text(pista, style: TextStyle(fontSize: 13, color: _acento)),
                  ],
                ),
              ),
            ),
          ),
          Center(child: TextButton(key: ValueKey('${clave}_galeria'), onPressed: () => alTomar(ImageSource.gallery), child: const Text('o elegir de la galería'))),
        ],
      );
    }
    final hueco = Container(color: _linea, alignment: Alignment.center, child: Icon(Icons.image_not_supported_outlined, color: _gris));
    final imagen = nueva != null
        ? Image.file(nueva, fit: BoxFit.cover, cacheWidth: 720, errorBuilder: (context, error, pila) => hueco)
        : FotoDeRed(urlDelSitio(url));
    return Container(
      key: ValueKey('${clave}_lista'),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: () => verImagenes(context, [nueva != null ? FileImage(nueva) : NetworkImage(urlDelSitio(url))], titulo: titulo),
            child: ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(height: 190, child: imagen)),
          ),
          if (nueva == null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('La que ya tiene. Cambiarla es opcional.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: _gris))),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    key: ValueKey('${clave}_cambiar'),
                    onPressed: () => alTomar(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: Text(nueva != null ? 'Repetir' : 'Cambiar'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: alQuitar != null
                      ? OutlinedButton(key: ValueKey('${clave}_quitar'), onPressed: alQuitar, child: Text(url.isNotEmpty ? 'Dejar la de antes' : 'Quitar'))
                      : OutlinedButton(onPressed: () => alTomar(ImageSource.gallery), child: const Text('Galería')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
