import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart';
import '../ui/ficha_comun.dart';
import '../ui/rutas_comun.dart';
import 'armar_ruta.dart';

const _verde = Color(0xFF15803D);

/// Abre «Cambiar chofer» de una ruta. Si se cambió, dice lo que contestó el servidor y devuelve true: quien la abrió pone
/// sus listas al día, porque la ruta ya no es de quien la llevaba.
Future<bool> abrirCambioDeChofer(BuildContext context, Api api, int rutaId) async {
  final msg = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => CambiarChoferPantalla(api: api, rutaId: rutaId)));
  if (msg == null) return false;
  if (context.mounted) avisoCorto(context, msg);
  return true;
}

/// Pasar una ruta a otra persona (12 nov 2026, `App\Entregas\CambioDeChofer`), como la hoja de `pf_ruta_js.blade.php`
/// (`abrirCambioDeChofer`), mientras nadie haya recibido mercancía de ella. La que ya le llegó a alguien vuelve a «Por
/// aceptar» a nombre del nuevo, que la recibe como una ruta nueva; la abierta cambia de manos y sigue abierta. Lo hace quien
/// arma rutas (a los demás, un 403), con la misma gente de siempre al armar una, sin quien ya la lleva.
class CambiarChoferPantalla extends StatefulWidget {
  const CambiarChoferPantalla({super.key, required this.api, required this.rutaId});

  final Api api;
  final int rutaId;

  @override
  State<CambiarChoferPantalla> createState() => _CambiarChoferPantallaState();
}

class _CambiarChoferPantallaState extends State<CambiarChoferPantalla> {
  Map<String, dynamic>? _d;
  String? _error;

  /// Un 403 (no arma rutas) o un 404 (la ruta ya no está) no se arreglan pidiéndolo otra vez.
  bool _reintentable = true;
  int? _elegido;
  bool _verOtros = false;
  bool _ocupado = false;

  Map<String, dynamic> get _ruta => aMapa(_d?['ruta']);
  List<Map<String, dynamic>> get _gente => aListaDeMapas(_d?['gente']);
  String get _noCambiaPor => _d == null ? '' : txt(_d!, 'no_cambia_por');
  String get _chofer => txt(_ruta, 'chofer');
  Map<String, dynamic>? get _elegida => _gente.where((c) => aInt(c['id']) == _elegido).firstOrNull;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  /// [quieto]: tras un «no» del servidor se vuelve a leer sin tapar lo que se ve; si falla, se queda como estaba.
  Future<void> _cargar({bool quieto = false}) async {
    if (!quieto) setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/rutas/${widget.rutaId}/chofer'));
      if (!mounted) return;
      setState(() {
        _d = r;
        // Quien se eligió y ya no se ofrece (se desactivó, o es quien la lleva ahora) deja de estar elegido.
        if (_elegida == null) _elegido = null;
      });
    } on ApiError catch (e) {
      if (!mounted || quieto) return;
      setState(() {
        _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
        _reintentable = e.sinRed || (e.status != 403 && e.status != 404);
      });
    }
  }

  Future<void> _pasar() async {
    final c = _elegida;
    if (c == null) {
      avisoCorto(context, 'Elige quién la lleva.', mal: true);
      return;
    }
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.api.post('/mi-panel/rutas/${widget.rutaId}/chofer', {'chofer_id': '${aInt(c['id'])}'}));
      if (!mounted) return;
      Navigator.of(context).pop(txt(r, 'msg').isEmpty ? 'Listo.' : txt(r, 'msg'));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se cambió. Inténtalo de nuevo.' : e.mensaje, mal: true);
      // Un «no» del servidor (ya cargó algo, ya salió) cambia lo que hay que enseñar: se vuelve a leer.
      if (!e.sinRed) unawaited(_cargar(quieto: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final noCambia = _noCambiaPor;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: const Text('Cambiar chofer')),
      body: d == null
          ? CargandoFicha(error: _error, alReintentar: _error != null && _reintentable ? _cargar : null)
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                _laRuta(),
                if (noCambia.isNotEmpty) _noSePuede(noCambia) else BloqueCheckin(titulo: '¿Quién la lleva ahora?', child: _quien()),
              ],
            ),
      bottomNavigationBar: d == null || noCambia.isNotEmpty || _gente.isEmpty ? null : _pie(),
    );
  }

  /// Cuál es: su estado, a quién va, con qué facturas y quién la lleva.
  Widget _laRuta() {
    final r = _ruta;
    final clientes = clientesDeRuta(r, 3, ' · ');
    final sub = [documentosDeRuta(r), if (_chofer.isNotEmpty) 'La lleva $_chofer'].where((x) => x.isNotEmpty).join(' · ');
    return BloqueCheckin(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelloDeRuta(ruta: r),
          const SizedBox(height: 8),
          Text(
            clientes.isEmpty ? pluralDe(aInt(r['paradas']), 'entrega', 'entregas') : clientes,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.25, color: pal.tinta),
          ),
          if (sub.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(sub, style: TextStyle(fontSize: 13, height: 1.35, color: pal.gris)),
            ),
        ],
      ),
    );
  }

  /// Ya no se puede: por qué, en vez de la lista.
  Widget _noSePuede(String porQue) {
    final letra = pal.oscuro(const Color(0xFF92400E));
    return Container(
      key: const ValueKey('cc_no_se_puede'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: pal.claro(const Color(0xFFFFFBEB)), borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.claro(const Color(0xFFFDE68A)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline_rounded, size: 20, color: letra),
          const SizedBox(width: 10),
          Expanded(child: Text(porQue, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.4, color: letra))),
        ],
      ),
    );
  }

  Widget _quien() {
    final gente = _gente;
    if (gente.isEmpty) return Text('No hay a quién pasársela.', style: TextStyle(fontSize: 14, color: pal.gris));
    final choferes = gente.where((c) => aBool(c['chofer'])).toList();
    final otros = gente.where((c) => !aBool(c['chofer'])).toList();
    // Si quien se eligió es de los otros, la lista se queda abierta.
    final ver = _verOtros || otros.any((c) => aInt(c['id']) == _elegido);
    final nota = txt(_ruta, 'estado') == 'abierta'
        ? 'La ruta sigue abierta: le llegará al cerrarla.'
        : 'Le llega como una ruta nueva, para que la acepte${_chofer.isEmpty ? '.' : ', y $_chofer deja de verla.'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in choferes.isEmpty ? otros : choferes) _persona(c),
        if (choferes.isNotEmpty && otros.isNotEmpty) ...[
          TextButton(
            key: const ValueKey('cc_otros'),
            onPressed: () => setState(() => _verOtros = !ver),
            style: TextButton.styleFrom(alignment: Alignment.centerLeft, minimumSize: const Size(0, 44)),
            child: Text('${ver ? '▾' : '▸'} Otros usuarios · ${otros.length}'),
          ),
          if (ver)
            for (final c in otros) _persona(c),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(nota, key: const ValueKey('cc_nota'), style: TextStyle(fontSize: 12.5, height: 1.4, color: pal.gris)),
        ),
      ],
    );
  }

  Widget _persona(Map<String, dynamic> c) {
    final id = aInt(c['id']);
    return FilaDePersona(
      clave: ValueKey('cc_persona_$id'),
      on: _elegido == id,
      persona: c,
      alTocar: _ocupado ? null : () => setState(() => _elegido = id),
      debajo: Text(cargaDe(aListaDeMapas(c['rutas'])), style: TextStyle(fontSize: 12.5, color: pal.gris)),
    );
  }

  Widget _pie() {
    final c = _elegida;
    final texto = _ocupado ? 'Pasando la ruta…' : (c == null ? 'Elige quién la lleva' : 'Pasar la ruta a ${txt(c, 'nombre')}');
    return Material(
      color: pal.tarjeta,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: FilledButton(
            key: const ValueKey('cc_pasar'),
            onPressed: c == null || _ocupado ? null : _pasar,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: _verde,
              foregroundColor: Colors.white,
              // Mientras se manda sigue verde: apagado del todo parecería que se borró lo elegido.
              disabledBackgroundColor: _ocupado ? _verde.withValues(alpha: .7) : null,
              disabledForegroundColor: _ocupado ? Colors.white : null,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}
