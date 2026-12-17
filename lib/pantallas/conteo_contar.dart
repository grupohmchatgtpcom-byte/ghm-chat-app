import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/conteos_offline.dart';
import '../estado/conteo_contar_estado.dart';
import '../modelos/conteo.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart' show abrirEnlace;
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin;
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';
import 'conteo_panel.dart';
import 'conteo_reconocer.dart';
import 'visor_imagenes.dart';

// Contar inventario desde el teléfono (app 0.9.8, 29 oct 2026, Marcos: «contar desde el teléfono», de pie en el depósito
// y con una mano), como `chat/conteo_contar.blade.php`: se elige la tienda, se busca cada producto (por nombre, SKU o
// código de barras), se pone cuántos hay y se le toma su foto; se guarda solo, y al terminar pasa a la tienda. La lógica
// vive en `ConteoContarEstado`; aquí solo se pinta.

const _rojo = Color(0xFFB91C1C);
const _verde = Color(0xFF15803D);
const _ambar = Color(0xFFB45309);
const _azul = Color(0xFF1D4ED8);

/// Lo que devuelve contar cuando, terminado desde la herramienta del chat, se elige «Volver al chat».
const _alChat = -1;

/// Abre la pantalla nativa de contar: con [id], para seguir ese conteo abierto; sin él, uno nuevo. La tarjeta del chat la
/// usa para «Continuar». Terminado, «Ver el conteo» abre su detalle (si [abrirElDetalle]: la hoja del conteo, que ya
/// está detrás, no lo necesita). [desdeHerramienta] (la herramienta «Conteo de inventario» del chat, 10 nov 2026): al
/// terminar ofrece «Volver al chat», y entonces devuelve true.
Future<bool> abrirContarConteo(
  BuildContext context,
  Api api, {
  int? id,
  AlmacenLocal? local,
  int miId = 0,
  bool abrirElDetalle = true,
  List<Map<String, dynamic>>? fases,
  bool desdeHerramienta = false,
  bool ayudar = false,
  bool especifico = false,
}) async {
  final ver = await Navigator.of(context).push<int>(MaterialPageRoute<int>(
    builder: (_) => ContarConteoPantalla(api: api, id: id, local: local, miId: miId, desdeHerramienta: desdeHerramienta, ayudar: ayudar, especifico: especifico),
  ));
  if (ver == _alChat) return true;
  if (ver == null || !abrirElDetalle || !context.mounted) return false;
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => ConteoDetallePantalla(api: api, id: ver, fases: fases, local: local, miId: miId),
  ));
  return false;
}

/// Las tres vistas de lo contado (10 nov 2026, como la web): lo que falta por completar, lo listo y todo.
enum _Vista { falta, hecho, todo }

class ContarConteoPantalla extends StatefulWidget {
  const ContarConteoPantalla({super.key, required this.api, this.id, this.local, this.miId = 0, this.desdeHerramienta = false, this.ayudar = false, this.especifico = false});

  /// Desde «Ayudar» (el conteo abierto de otro, 16 nov 2026): se abre con `ayudar=1` y el primer guardado anota a quien ayuda.
  final bool ayudar;

  /// Conteo específico: cualquier producto y cierre sin exigir toda la tienda.
  final bool especifico;

  final Api api;

  /// Abierta desde la herramienta del chat: al terminar, «Volver al chat».
  final bool desdeHerramienta;

  /// El conteo abierto que se sigue; null, uno nuevo.
  final int? id;

  /// Dónde queda lo que no llegó al sistema (sin él, solo mientras la pantalla está abierta), y de quién es.
  final AlmacenLocal? local;
  final int miId;

  @override
  State<ContarConteoPantalla> createState() => _ContarConteoPantallaState();
}

class _ContarConteoPantallaState extends State<ContarConteoPantalla> with WidgetsBindingObserver {
  late final ConteoContarEstado _e = ConteoContarEstado(api: widget.api, local: widget.local, miId: widget.miId, id: widget.id, ayudar: widget.ayudar, especifico: widget.especifico);
  final _filtro = TextEditingController();
  final _filtroTiendas = TextEditingController();
  bool _saliendo = false;

  /// La vista de lo contado; null hasta que hay líneas (abre en «Falta» si algo está por completar).
  _Vista? _vista;

  /// En «Falta», las que se acaban de completar: se quedan 2,5 s sin tocarlas (o hasta tocar otra) y salen.
  final Map<int, Timer> _retenidas = {};

  /// Las que están saliendo (el anillo verde y se cierran).
  final Set<int> _salen = {};

  /// Las listas la última vez que se miró, para saber cuáles se acaban de completar.
  Set<int> _listasAntes = {};
  int? _conteoVisto;

  /// La fila cuya cantidad se está escribiendo (no sale mientras tanto) y si hay una hoja abierta (salen al cerrarla).
  int? _escribiendo;
  bool _hojaAbierta = false;

  /// Cada 20 s, con la pantalla a la vista y nada por guardar, se pone al día con lo que guardaron otras pantallas del
  /// mismo conteo (16 nov 2026).
  Timer? _alDia;
  bool _aLaVista = true;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    WidgetsBinding.instance.addObserver(this);
    _e.abrir();
    _alDia = Timer.periodic(const Duration(seconds: 20), (_) => _ponerseAlDia());
  }

  void _ponerseAlDia() {
    if (!mounted || !_aLaVista || _hojaAbierta || _e.sucio || ModalRoute.of(context)?.isCurrent == false) return;
    unawaited(_e.sincronizar());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _alDia?.cancel();
    _e.removeListener(_alCambiar);
    _e.dispose();
    _filtro.dispose();
    _filtroTiendas.dispose();
    for (final t in _retenidas.values) {
      t.cancel();
    }
    super.dispose();
  }

  void _alCambiar() {
    _revisarListas();
    if (!mounted) return;
    setState(() {});
    // Lo que llegó de otra pantalla: un aviso corto, que no tapa nada (pasa cada pocos segundos contando entre varios).
    final deOtra = _e.tomarAvisoDeOtra();
    if (deOtra.isNotEmpty) avisoCorto(context, deOtra);
    final n = _e.choques.length;
    if (n > _choquesVistos) HapticFeedback.heavyImpact();
    _choquesVistos = n;
  }

  int _choquesVistos = 0;

  // ── Lo que se completa en «Falta» ───────────────────────────────

  void _revisarListas() {
    final e = _e;
    if (e.etapa != EtapaContar.contando) return;
    final ahora = {for (final l in e.lineas) if (ConteoContarEstado.estaLista(l)) l.variationId};
    // Otro conteo (o el primero que se ve): lo que ya estaba listo no «se acaba de completar».
    if (_conteoVisto != (e.id ?? 0) || _vista == null) {
      _conteoVisto = e.id ?? 0;
      _listasAntes = ahora;
      if (e.lineas.isNotEmpty || e.id != null) {
        _vista ??= e.lineas.isNotEmpty && e.lineas.every(ConteoContarEstado.estaLista) ? _Vista.todo : _Vista.falta;
      }
      return;
    }
    for (final v in [..._retenidas.keys]) {
      if (!ahora.contains(v)) _retenidas.remove(v)?.cancel();
    }
    _salen.removeWhere((v) => !ahora.contains(v));
    if (_vista == _Vista.falta) {
      for (final v in ahora.difference(_listasAntes)) {
        if (!_salen.contains(v)) _retener(v);
      }
    }
    _listasAntes = ahora;
  }

  void _retener(int v) {
    _retenidas.remove(v)?.cancel();
    _retenidas[v] = Timer(const Duration(milliseconds: 2500), () => _soltar(v));
  }

  /// Que salga ya (con su anillo verde). Mientras se escribe su cantidad o con una hoja abierta, espera.
  void _soltar(int v) {
    if (!mounted || !_retenidas.containsKey(v) || _escribiendo == v || _hojaAbierta) return;
    _retenidas.remove(v)?.cancel();
    setState(() => _salen.add(v));
  }

  void _soltarTodas() {
    for (final v in [..._retenidas.keys]) {
      _soltar(v);
    }
  }

  /// Tocar una fila suelta las demás que esperaban, y a ella le vuelve a dar sus 2,5 s.
  void _tocar(int v) {
    for (final o in [..._retenidas.keys]) {
      if (o != v) _soltar(o);
    }
    if (_retenidas.containsKey(v)) _retener(v);
  }

  void _elegirVista(_Vista v) {
    if (v == _vista) return;
    HapticFeedback.selectionClick();
    for (final t in _retenidas.values) {
      t.cancel();
    }
    _retenidas.clear();
    _salen.clear();
    setState(() => _vista = v);
  }

  /// Al irse a segundo plano (otra app, la pantalla apagada) se guarda ya: Android puede cerrar la app.
  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if ((estado == AppLifecycleState.paused || estado == AppLifecycleState.resumed) && _e.sucio) _e.guardarYa();
    _aLaVista = estado == AppLifecycleState.resumed;
    // Al volver, lo que otras pantallas guardaron mientras tanto.
    if (estado == AppLifecycleState.resumed) _ponerseAlDia();
    // Al volver de hacer el checkin de una tienda, la lista deja de decir que le falta.
    if (estado == AppLifecycleState.resumed && _e.etapa == EtapaContar.tienda) _e.refrescarTiendas();
  }

  /// Salir: primero se guarda. Si no se pudo, lo contado queda en el teléfono y se pregunta.
  Future<void> _salir() async {
    if (_saliendo) return;
    final navegador = Navigator.of(context);
    if (_e.sucio) {
      avisoCorto(context, 'Guardando antes de salir…');
      final ok = await _e.antesDeSalir();
      if (!mounted) return;
      if (!ok) {
        final id = _e.id;
        final si = await _preguntar(
          titulo: 'No se pudo guardar',
          texto: '${id != null ? 'Lo contado quedó en este teléfono y se recupera al volver a abrir el conteo #$id.' : 'Lo contado quedó en este teléfono y se recupera al abrir «${_e.esEspecifico ? 'Iniciar conteo específico' : 'Nuevo conteo'}» otra vez.'} ¿Sales igual?',
          si: 'Salir',
          no: 'Seguir aquí',
        );
        if (si != true || !mounted) return;
      }
    }
    setState(() => _saliendo = true);
    navegador.pop();
  }

  /// Una pregunta con dos respuestas; null si se cerró sin elegir.
  Future<bool?> _preguntar({required String titulo, required String texto, required String si, required String no}) {
    return showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: Text(texto),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: Text(no)),
          FilledButton(onPressed: () => Navigator.of(c).pop(true), child: Text(si)),
        ],
      ),
    );
  }

  // ── La tienda ───────────────────────────────────────────────────

  Future<void> _elegirTienda(Map<String, dynamic> u) async {
    final b = _e.borrador;
    if (b != null && _e.id == null) {
      final r = await _preguntar(
        titulo: 'Tienes un conteo sin guardar en este teléfono',
        texto: '${_textoBorrador(b)}. Si empiezas otro en ${txt(u, 'tienda').isEmpty ? txt(u, 'nombre') : txt(u, 'tienda')}, lo del teléfono se descarta.',
        si: 'Recuperarlo',
        no: 'Empezar otro',
      );
      if (r == null || !mounted) return;
      if (r) {
        _e.recuperarBorrador();
        return;
      }
    }
    final ab = _e.abiertoEn(aInt(u['id']));
    if (ab != null) {
      final r = await _preguntar(
        titulo: 'Ya tienes un conteo abierto aquí',
        texto: '${txt(ab, 'numero')}, con ${aInt(ab['productos'])} ${aInt(ab['productos']) == 1 ? 'producto' : 'productos'}'
            '${txt(ab, 'hace').isEmpty ? '' : ', abierto ${txt(ab, 'hace')}'}. ¿Lo sigues o empiezas otro?',
        si: 'Seguir ese',
        no: 'Empezar otro',
      );
      if (r == null || !mounted) return;
      if (r) {
        if (b != null && _e.id == null) _e.descartarBorrador();
        await _e.seguir(aInt(ab['id']));
        return;
      }
    }
    // Sin el checkin de hoy de esa tienda no se empieza (18 nov 2026; la web, `chat/conteo_contar`). «Ya se hizo» deja
    // empezar: si de verdad falta, lo dice el primer guardado. Seguir uno abierto no lo pide.
    var elegida = u;
    final falta = ConteoContarEstado.faltaCheckinEn(u);
    if (falta.isNotEmpty) {
      final url = ConteoContarEstado.urlCheckinDe(u);
      final r = await _preguntar(titulo: 'Falta el checkin de hoy', texto: falta, si: url.isEmpty ? 'Entendido' : 'Hacer el checkin', no: 'Ya se hizo');
      if (r == null || !mounted) return;
      if (r) {
        if (url.isNotEmpty) await abrirEnlace(context, urlDelSitio(url));
        return;
      }
      elegida = _e.sinMarcaDeCheckin(u);
    }
    if (b != null && _e.id == null) _e.descartarBorrador();
    _e.empezarEn(elegida);
  }

  String _textoBorrador(Map<String, dynamic> b) {
    final n = aListaDeMapas(b['lineas']).length;
    final t = DateTime.fromMillisecondsSinceEpoch(aInt(b['t']));
    final u = aMapa(b['ubicacion']);
    final cuando = '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return '${txt(u, 'tienda').isEmpty ? txt(u, 'nombre') : txt(u, 'tienda')} · $n ${n == 1 ? 'producto' : 'productos'} · del $cuando';
  }

  // ── Los productos ───────────────────────────────────────────────

  /// Buscar (la lista de la tienda) o escribir el código (Enter): lo que se elige abre su hoja.
  Future<void> _buscar() async {
    if (_e.borrador != null) {
      avisoCorto(context, 'Primero decide qué hacer con los cambios de este teléfono: recupéralos o descártalos.', mal: true);
      return;
    }
    _hojaAbierta = true;
    final r = await showModalBottomSheet<_Elegido>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HojaBuscar(e: _e),
    );
    _hojaAbierta = false;
    _soltarTodas();
    if (r == null || !mounted) return;
    final ya = _e.lineaDe(r.variationId);
    if (ya != null) {
      if (r.porCodigo) _e.cambiar(ya, 1);
      await _abrirProducto(ya, sumado: r.porCodigo);
      return;
    }
    final p = r.producto;
    // Lo escaneado o tecleado por su código nace en 1 (está en la mano); lo elegido de la lista, en blanco hasta poner
    // cuántos hay (29 oct 2026, como la web).
    if (p != null) await _abrirProducto(LineaConteo.deProducto(p, r.porCodigo ? 1 : null), nuevo: true);
  }

  /// «📷 Reconocer» (12 nov 2026, como la web): la cámara con sus dos modos. Lo elegido abre su línea, o «Agregar al
  /// conteo» si no estaba, en blanco: no suma 1 solo, la cantidad la pone quien cuenta.
  Future<void> _reconocer() async {
    if (_e.borrador != null) {
      avisoCorto(context, 'Primero decide qué hacer con los cambios de este teléfono: recupéralos o descártalos.', mal: true);
      return;
    }
    if (_e.etapa != EtapaContar.contando || _e.ubicacion == null) return;
    _hojaAbierta = true;
    final r = await abrirReconocer(context, e: _e, local: widget.local, miId: widget.miId);
    _hojaAbierta = false;
    _soltarTodas();
    if (r == null || !mounted || _e.etapa != EtapaContar.contando) return;
    if (r.buscar) {
      await _buscar();
      return;
    }
    final p = r.producto;
    if (p == null) return;
    final ya = _e.lineaDe(aInt(p['variation_id']));
    if (ya != null) {
      await _abrirProducto(ya);
      return;
    }
    await _abrirProducto(LineaConteo.deProducto(p, null), nuevo: true);
  }

  /// «💾 Guardar borrador»: lo pendiente y su soporte al grupo del conteo; el aviso dice qué pasó.
  Future<void> _guardarBorrador() async {
    HapticFeedback.selectionClick();
    final r = await _e.guardarBorrador();
    if (!mounted || r.texto.isEmpty) return;
    avisoCorto(context, r.texto, mal: r.mal);
  }

  Future<void> _abrirProducto(LineaConteo l, {bool nuevo = false, bool sumado = false}) async {
    _hojaAbierta = true;
    final otro = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HojaProducto(e: _e, l: l, nuevo: nuevo, sumado: sumado),
    );
    _hojaAbierta = false;
    _soltarTodas();
    if (otro == true && mounted) await _buscar();
  }

  Future<void> _escribirCantidad(LineaConteo l) async {
    _escribiendo = l.variationId;
    final r = await _pedirCantidad(context, l.contado, titulo: l.nombre, etiqueta: '¿Cuántos hay?${l.unidad.isEmpty ? '' : ' (${l.unidad})'}');
    _escribiendo = null;
    if (r != null) _e.poner(l, r.cantidad);
    // Lo que esperaba mientras se escribía vuelve a contar sus 2,5 s desde ahora.
    if (_retenidas.containsKey(l.variationId)) _retener(l.variationId);
  }

  Future<void> _terminar() async {
    _soltarTodas();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HojaTerminar(e: _e, alArreglar: (l) => _abrirProducto(l)),
    );
  }

  // ── Pintar ──────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final e = _e;
    final contando = e.etapa == EtapaContar.contando;
    final sub = switch (e.etapa) {
      EtapaContar.tienda => 'Elige dónde vas a contar',
      EtapaContar.contando || EtapaContar.terminado =>
        '${e.lineas.length} ${e.lineas.length == 1 ? 'producto' : 'productos'}${e.nombreTienda.isEmpty ? '' : ' · ${e.nombreTienda}'}',
      _ => e.nombreTienda,
    };
    final estado = _estadoGuardado();
    return PopScope(
      canPop: _saliendo || !e.sucio,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _salir();
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.pantalla(pal.superficie),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.titulo),
              if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ],
          ),
          actions: [
            Padding(
              padding: EdgeInsets.only(right: estado != null ? 6 : 10),
              child: Center(child: BotonObservacionCheckin(api: widget.api, soloIcono: estado != null)),
            ),
            if (estado != null)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Center(
                  child: Text(estado.$1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(estado.$2))),
                ),
              ),
          ],
        ),
        body: switch (e.etapa) {
          EtapaContar.cargando => const CargandoFicha(),
          EtapaContar.error => _aviso(
              icono: e.errorDeTope ? '✋' : '⚠️',
              titulo: e.errorDeTope ? 'No puedes empezar otro conteo' : 'No se pudo abrir',
              texto: e.error,
              botones: [
                if (e.errorSinRed) FilledButton(onPressed: e.abrir, child: const Text('Reintentar')),
                OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Volver')),
              ],
            ),
          EtapaContar.tienda => _tiendas(),
          EtapaContar.contando => _contando(),
          EtapaContar.terminado => _terminado(),
          EtapaContar.cerrado => _aviso(
              icono: '!',
              titulo: 'Este conteo ya no está abierto',
              texto: e.msgCerrado.isNotEmpty
                  ? e.msgCerrado
                  : 'El conteo #${e.id} se terminó o cambió de paso en otro sitio: lo que no se había guardado desde este teléfono no se aplicó.',
              botones: [
                if (e.id != null) FilledButton(onPressed: () => Navigator.of(context).pop(e.id), child: const Text('Ver el conteo')),
                OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Volver')),
              ],
            ),
          EtapaContar.bloqueado => _aviso(
              icono: '!',
              titulo: 'Tienes un cierre de caja pendiente: hazlo antes de contar.',
              texto: '${e.msgBloqueo.isEmpty ? '' : '${e.msgBloqueo}\n\n'}Mientras esté pendiente, el sistema no deja guardar el conteo. Hazlo en Caja Tienda y vuelve a abrir esta pantalla.'
                  '${e.difiere ? '\n\nLo que contaste quedó en este teléfono: se recupera al volver a abrir el conteo.' : ''}',
              botones: [OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Volver a los conteos'))],
            ),
        },
        bottomNavigationBar: contando && e.lineas.isNotEmpty && e.borrador == null
            ? Material(
                color: pal.tarjeta,
                elevation: 8,
                shadowColor: const Color(0x330F172A),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    // Tres a lo ancho, con el icono sobre el nombre: caben en un teléfono de 360 dp con la letra grande.
                    child: Row(
                      children: [
                        Expanded(
                          child: _BotonBarra(
                            key: const ValueKey('cc_reconocer'),
                            icono: Icons.photo_camera_outlined,
                            texto: 'Reconocer',
                            dicho: 'Reconocer el producto con la cámara',
                            alTocar: _reconocer,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _BotonBarra(key: const ValueKey('cc_buscar'), icono: Icons.search_rounded, texto: 'Buscar', dicho: 'Buscar un producto', alTocar: _buscar),
                        ),
                        // Quien ayuda no termina el conteo de otro: le toca a su dueño (lo dice la nota de arriba).
                        if (!e.soloAyuda) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: _BotonBarra(
                              key: const ValueKey('cc_terminar'),
                              icono: Icons.flag_rounded,
                              texto: 'Terminar',
                              dicho: 'Terminar el conteo',
                              principal: true,
                              alTocar: _terminar,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }

  (String, Color)? _estadoGuardado() {
    final e = _e;
    if (e.etapa != EtapaContar.contando || (e.lineas.isEmpty && e.id == null)) return null;
    if (e.borrador != null) return ('Por decidir', _ambar);
    if (e.faltaCheckin.isNotEmpty) return ('Sin guardar', _rojo);
    if (e.guardando) return ('Guardando…', _ambar);
    if (e.errorGuardar != null && e.sucio) return ('Sin guardar', _rojo);
    if (e.sucio) return ('Por guardar…', _ambar);
    return (e.horaGuardado.isEmpty ? 'Guardado ✓' : 'Guardado ✓ ${e.horaGuardado}', _verde);
  }

  Widget _aviso({required String icono, required String titulo, required String texto, required List<Widget> botones}) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
      children: [
        Text(icono, textAlign: TextAlign.center, style: const TextStyle(fontSize: 34)),
        const SizedBox(height: 10),
        Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
        if (texto.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.tinta2, height: 1.4)),
          ),
        const SizedBox(height: 16),
        for (final b in botones) Padding(padding: const EdgeInsets.only(top: 8), child: b),
      ],
    );
  }

  /// Quiénes lo cuentan, cuando son más de uno, con lo que lleva cada quien (la web, 16 nov 2026).
  Widget _notaQuienesCuentan() {
    final q = _e.contando;
    return _nota(
      'Lo cuentan ${q.length} personas',
      [
        for (final p in q)
          '${txt(p, 'nombre')}${aBool(p['dueno']) ? ' (su conteo)' : ''}: ${aInt(p['productos'])} ${aInt(p['productos']) == 1 ? 'producto' : 'productos'}',
      ].join(' · '),
      _azul,
    );
  }

  /// Productos que se agregaron aquí y otra pantalla ya había contado: quedó lo de allá. No se va sola: la persona decide
  /// si es el mismo lote o hay que sumar.
  Widget _notaChoques() {
    final ch = _e.choques;
    final texto = [
      for (final c in ch)
        '«${c.nombre}»: allá lo contaron con ${cantConteo(c.alla)}'
            '${c.aqui == null ? '.' : ' y aquí pusiste ${cantConteo(c.aqui)}. Quedó en ${cantConteo(c.alla)}.'}',
      'Si es el mismo lote, déjalo así; si lo tuyo es otro, súmalo a mano.',
    ].join('\n');
    return Semantics(
      liveRegion: true,
      child: _nota(
        ch.length == 1 ? 'Un producto ya estaba contado en otra pantalla' : '${ch.length} productos ya estaban contados en otra pantalla',
        texto,
        _ambar,
        botones: [OutlinedButton(key: const ValueKey('cc_choques_ok'), onPressed: _e.olvidarChoques, child: const Text('Entendido'))],
      ),
    );
  }

  Widget _nota(String titulo, String texto, Color color, {List<Widget> botones = const []}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.claro(color.withValues(alpha: 0.10)), borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.claro(color.withValues(alpha: 0.35)))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(color))),
          if (texto.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(texto, style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35))),
          if (botones.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 8, runSpacing: 6, children: botones)),
        ],
      ),
    );
  }

  Widget _tiendas() {
    final e = _e;
    final f = _filtroTiendas.text.trim().toLowerCase();
    final lista = e.ubicaciones.where((u) => f.isEmpty || txt(u, 'nombre').toLowerCase().contains(f)).toList();
    final b = e.borrador;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 30),
      children: [
        if (b != null)
          _nota('Tienes un conteo sin guardar en este teléfono', _textoBorrador(b), _azul, botones: [
            FilledButton(onPressed: e.recuperarBorrador, child: const Text('Recuperarlo')),
            OutlinedButton(onPressed: e.descartarBorrador, child: const Text('Descartarlo')),
          ]),
        Text('¿Dónde vas a contar?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
        const SizedBox(height: 8),
        if (e.ubicaciones.length > 6)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: _filtroTiendas,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'Buscar la tienda', prefixIcon: Icon(Icons.search_rounded), isDense: true, border: OutlineInputBorder()),
            ),
          ),
        if (lista.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(f.isEmpty ? 'No hay tiendas donde contar.' : 'Ninguna con «${_filtroTiendas.text.trim()}». Prueba con otra parte del nombre.',
                textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
          ),
        for (final u in lista)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: pal.tarjeta,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _elegirTienda(u),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
                  child: Row(
                    children: [
                      const Text('🏬', style: TextStyle(fontSize: 20)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(txt(u, 'nombre'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                            if (e.abiertoEn(aInt(u['id'])) case final ab?)
                              Text('Tienes abierto el ${txt(ab, 'numero')}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(_ambar))),
                            if (aBool(u['cuenta_por_empaque'])) Text('Se cuenta por caja', style: TextStyle(fontSize: 12, color: pal.gris)),
                            if (ConteoContarEstado.faltaCheckinEn(u).isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Container(
                                  key: ValueKey('cc_falta_checkin_${aInt(u['id'])}'),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: pal.claro(_rojo.withValues(alpha: 0.10)),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: pal.claro(_rojo.withValues(alpha: 0.30))),
                                  ),
                                  child: Text('Falta el checkin de hoy', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: pal.gris),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _contando() {
    final e = _e;
    final f = _filtro.text.trim().toLowerCase();
    final todas = e.lineas.reversed.where((l) => switch (_vista ?? _Vista.todo) {
          // En «Falta», las que se acaban de completar se quedan hasta que salen.
          _Vista.falta => !ConteoContarEstado.estaLista(l) || _retenidas.containsKey(l.variationId) || _salen.contains(l.variationId),
          _Vista.hecho => ConteoContarEstado.estaLista(l),
          _Vista.todo => true,
        });
    final lista = todas.where((l) => f.isEmpty || '${l.nombre} ${l.sku} ${l.marca}'.toLowerCase().contains(f)).toList();
    final err = e.errorGuardar;
    final b = e.borrador;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 30),
      children: [
        if (e.soloAyuda)
          _nota('Estás ayudando a ${e.aQuienSeAyuda} a contar',
              'Lo que cuentes se suma a su conteo, sin borrar lo suyo. Terminarlo le toca a ${e.aQuienSeAyuda}.', _azul)
        else if (!e.esMio)
          _nota(
              'Este conteo es de ${e.supervisor.isEmpty ? 'otro analista' : e.supervisor}',
              e.entreVarios
                  ? 'Lo que cambies aquí se suma a lo que tenga guardado: avísale antes de tocarlo.'
                  : 'Lo que cambies aquí reemplaza lo que tenga guardado: avísale antes de tocarlo, y que no lo cuente a la vez desde otro equipo.',
              _ambar),
        if (e.contando.length > 1) _notaQuienesCuentan(),
        if (e.choques.isNotEmpty) _notaChoques(),
        if (b != null && e.id != null)
          _nota(
            'Hay cambios hechos en este teléfono que no llegaron al sistema',
            '${_textoBorrador(b)}. Si los recuperas, entran sobre lo que tiene el sistema; lo que el sistema tenga de más se queda. Decide antes de seguir contando.',
            _azul,
            botones: [
              FilledButton(onPressed: e.recuperarBorrador, child: const Text('Recuperarlos')),
              OutlinedButton(onPressed: e.descartarBorrador, child: const Text('Descartarlos')),
            ],
          ),
        if (e.faltaCheckin.isNotEmpty)
          Semantics(
            liveRegion: true,
            child: _nota(
              'Falta el checkin de hoy',
              '${e.faltaCheckin}\nLo contado está guardado en este teléfono.',
              _rojo,
              botones: [
                if (e.urlCheckin.isNotEmpty)
                  FilledButton(
                    key: const ValueKey('cc_hacer_checkin'),
                    onPressed: () => abrirEnlace(context, urlDelSitio(e.urlCheckin)),
                    child: const Text('Hacer el checkin'),
                  ),
                OutlinedButton(key: const ValueKey('cc_ya_checkin'), onPressed: e.reintentar, child: const Text('Ya se hizo: guardar')),
              ],
            ),
          ),
        if (err != null && e.sucio)
          _nota(
            'Sin guardar',
            err.sinRed
                ? 'Sin conexión: lo contado está en este teléfono y se guardará al volver la señal.'
                : (err.status >= 500 ? 'El sistema no respondió: se vuelve a intentar solo.' : 'No se guardó: ${err.mensaje}'),
            _rojo,
            botones: [OutlinedButton(onPressed: e.reintentar, child: const Text('Reintentar'))],
          ),
        if (e.id == null && e.lineas.isEmpty)
          _nota('Vas a contar en ${e.nombreTienda}', '', _azul, botones: [OutlinedButton(onPressed: e.cambiarTienda, child: const Text('Cambiar'))]),
        if (e.esEspecifico)
          _nota('Conteo específico', 'Puedes buscar o escanear cualquier producto y terminar el conteo sin contar todo lo que hay en la tienda.', _azul),
        if (e.porEmpaque) _nota('En esta tienda se cuenta por caja', 'El stock del sistema y lo que cuentes van en cajas del producto, no en unidades.', _ambar),
        if (e.lineas.isEmpty) ...[
          _nota(
            'Empieza a contar',
            '1. Toca «Reconocer» y apunta la cámara al producto o a su código de barras, o «Buscar o escribir el código» para buscarlo por su nombre, su SKU o su código (un lector de códigos por Bluetooth también sirve: escribe el código y «Enter»).\n'
                '2. A cada producto nuevo le pones cuántos hay y le tomas una foto.\n'
                '3. Si buscas uno que ya está, se abre para corregirlo.',
            _azul,
          ),
          FilledButton.icon(
            onPressed: b != null && e.id != null ? null : _buscar,
            icon: const Icon(Icons.search_rounded),
            label: const Text('Buscar o escribir el código'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('cc_reconocer_vacio'),
            onPressed: b != null && e.id != null ? null : _reconocer,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Reconocer con la cámara'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
          ),
        ] else ...[
          _avance(),
          _vistas(),
          if (e.lineas.length >= 5)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                controller: _filtro,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(hintText: 'Buscar en lo contado', prefixIcon: Icon(Icons.search_rounded), isDense: true, border: OutlineInputBorder()),
              ),
            ),
          if (lista.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                f.isNotEmpty
                    ? 'Nada con «${_filtro.text.trim()}». Busca por nombre, código o marca.'
                    : (_vista == _Vista.falta ? 'Nada por completar: todo tiene su cantidad y su foto.' : 'Nada aquí todavía.'),
                key: const ValueKey('cc_vista_vacia'),
                textAlign: TextAlign.center,
                style: TextStyle(color: pal.gris),
              ),
            ),
          IgnorePointer(
            ignoring: b != null,
            child: Opacity(
              opacity: b != null ? 0.5 : 1,
              child: Column(
                children: [
                  for (final l in lista)
                    _Saliente(
                      key: ValueKey(l.variationId),
                      saliendo: _salen.contains(l.variationId),
                      alTerminar: () {
                        if (mounted) setState(() => _salen.remove(l.variationId));
                      },
                      child: _FilaLinea(
                        l: l,
                        imagen: _e.imagenDe(l.variationId, l.imagen),
                        api: widget.api,
                        anillo: _salen.contains(l.variationId),
                        alAbrir: () {
                          _tocar(l.variationId);
                          _abrirProducto(l);
                        },
                        alMenos: () {
                          _tocar(l.variationId);
                          _e.cambiar(l, -1);
                        },
                        alMas: () {
                          _tocar(l.variationId);
                          _e.cambiar(l, 1);
                        },
                        alEscribir: () {
                          _tocar(l.variationId);
                          _escribirCantidad(l);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          OutlinedButton(
            key: const ValueKey('cc_borrador'),
            onPressed: e.enviandoBorrador || b != null ? null : _guardarBorrador,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            child: Text(e.enviandoBorrador ? 'Guardando…' : '💾 Guardar borrador'),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('${e.textoFaltaParaTerminar} «Guardar borrador» manda al grupo cómo va.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35)),
          ),
        ],
      ],
    );
  }

  /// «N de M listos», lo que falta, la barra y lo de la tienda sin agregar (10 nov 2026, como la web).
  Widget _avance() {
    final e = _e;
    final total = e.lineas.length;
    final listos = e.listos;
    final sinCantidad = e.sinContar.length;
    final sinFoto = e.sinFoto.length;
    final falta = [if (sinCantidad > 0) '$sinCantidad sin cantidad', if (sinFoto > 0) '$sinFoto sin foto'].join(' · ');
    final deLaTienda = e.deLaTienda ?? 0;
    return Container(
      key: const ValueKey('cc_avance'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: '$listos', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: pal.tinta)),
            TextSpan(text: ' de $total listos', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.gris)),
          ])),
          const SizedBox(height: 2),
          Text(
            falta.isEmpty ? 'Todo tiene su cantidad y su foto: ya puedes terminar.' : 'Falta: $falta',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(falta.isEmpty ? _verde : _ambar)),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(value: total > 0 ? listos / total : 0, minHeight: 8, backgroundColor: pal.claro(const Color(0xFFE2E8F0)), color: _verde),
          ),
          if (deLaTienda > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '$deLaTienda ${deLaTienda == 1 ? 'producto' : 'productos'} de la tienda sin agregar',
                      key: const ValueKey('cc_de_la_tienda'),
                      style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                    ),
                  ),
                  TextButton(onPressed: _e.borrador != null ? null : _buscar, child: const Text('Agregar')),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Falta · Hecho · Todo, con su número.
  Widget _vistas() {
    final e = _e;
    final hecho = e.listos;
    final opciones = [
      (_Vista.falta, 'Falta', e.lineas.length - hecho),
      (_Vista.hecho, 'Hecho', hecho),
      (_Vista.todo, 'Todo', e.lineas.length),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final o in opciones)
            ChoiceChip(
              key: ValueKey('cc_vista_${o.$1.name}'),
              selected: (_vista ?? _Vista.todo) == o.$1,
              onSelected: (_) => _elegirVista(o.$1),
              showCheckmark: false,
              label: Text('${o.$2} · ${o.$3}'),
            ),
        ],
      ),
    );
  }

  Widget _terminado() {
    final e = _e;
    final r = e.resumenFin ?? e.resumen();
    String enProductos(int n) => '$n ${n == 1 ? 'producto' : 'productos'}';
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 24, 14, 30),
      children: [
        Center(
          child: Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: pal.claro(const Color(0xFFDCFCE7)), shape: BoxShape.circle),
            child: Text('✓', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: pal.oscuro(_verde))),
          ),
        ),
        const SizedBox(height: 10),
        Text('Conteo #${e.id} terminado', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 14),
          child: Text(e.msgFin, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.tinta2, height: 1.4)),
        ),
        _Datos(filas: [
          ('Tienda', e.nombreTienda, null),
          ('Productos', '${r.productos}', null),
          ('Unidades contadas', cantConteo(r.unidades), null),
          ('Faltan', r.faltantes > 0 ? '${cantConteo(r.faltanU)} en ${enProductos(r.faltantes)} · ${dineroConteo(r.faltanM)}' : 'nada', r.faltantes > 0 ? _rojo : null),
          ('Sobran', r.sobrantes > 0 ? '${cantConteo(r.sobranU)} en ${enProductos(r.sobrantes)} · ${dineroConteo(r.sobranM)}' : 'nada', r.sobrantes > 0 ? _verde : null),
          ('Igual que el sistema', '${r.exactos}', null),
          ('Diferencia neta', dineroConteo(r.neta), null),
        ]),
        if (e.gruposFicha.isNotEmpty) ...[
          const SizedBox(height: 12),
          _nota(
            'La ficha salió en «${e.gruposFicha.join('», «')}»',
            'Ahí la revisan y le dan sus pasos: te avisan por el chat.',
            _verde,
          ),
        ],
        const SizedBox(height: 14),
        if (widget.desdeHerramienta) ...[
          FilledButton(
            key: const ValueKey('cc_al_chat'),
            onPressed: () => Navigator.of(context).pop(_alChat),
            child: const Text('Volver al chat'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => Navigator.of(context).pop(e.id), child: const Text('Ver el conteo')),
        ] else ...[
          FilledButton(onPressed: () => Navigator.of(context).pop(e.id), child: const Text('Ver el conteo')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Volver a los conteos')),
        ],
      ],
    );
  }
}

/// La fila que sale de «Falta» al completarse: el anillo verde un instante, se apaga y se cierra, y lo de abajo sube.
class _Saliente extends StatefulWidget {
  const _Saliente({super.key, required this.saliendo, required this.alTerminar, required this.child});

  final bool saliendo;
  final VoidCallback alTerminar;
  final Widget child;

  @override
  State<_Saliente> createState() => _SalienteState();
}

class _SalienteState extends State<_Saliente> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 720));
  late final Animation<double> _cerrar = CurvedAnimation(parent: _c, curve: const Interval(0.4, 1, curve: Curves.easeInOutCubic));

  @override
  void initState() {
    super.initState();
    if (widget.saliendo) _empezar();
  }

  @override
  void didUpdateWidget(_Saliente antes) {
    super.didUpdateWidget(antes);
    if (widget.saliendo && !antes.saliendo) _empezar();
    if (!widget.saliendo && antes.saliendo) _c.value = 0;
  }

  void _empezar() {
    _c.forward(from: 0).whenComplete(() {
      if (mounted && widget.saliendo) widget.alTerminar();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _cerrar,
      builder: (context, hijo) {
        final t = _cerrar.value;
        if (t == 0) return hijo!;
        return ClipRect(
          child: Align(alignment: Alignment.topCenter, heightFactor: 1 - t, child: Opacity(opacity: 1 - t, child: hijo)),
        );
      },
      child: widget.child,
    );
  }
}

/// Lo que se eligió en el buscador: un producto de la tienda (o el del código), o uno ya contado.
class _Elegido {
  const _Elegido({required this.variationId, this.producto, this.porCodigo = false});

  final int variationId;
  final Map<String, dynamic>? producto;

  /// Llegó por su código (como escanearlo): si ya estaba, se le suma 1.
  final bool porCodigo;
}

/// Un producto contado en la lista (`filaHtml` de la web): su foto, el nombre, cuánto falta o sobra, −/+ y lo contado
/// (tocarlo lo escribe) y sus fotos. Tocar la fila abre su hoja. «Quitar» ya no va aquí (10 nov 2026, como la web): estaba
/// junto al «+» y se tocaba sin querer; va en la hoja, con su confirmación. La foto es la del conteo y, mientras no la
/// haya, la del producto ([imagen]), para reconocerlo antes de contarlo.
class _FilaLinea extends StatelessWidget {
  const _FilaLinea({
    required this.l,
    required this.api,
    this.imagen = '',
    required this.alAbrir,
    required this.alMenos,
    required this.alMas,
    required this.alEscribir,
    this.anillo = false,
  });

  final LineaConteo l;
  final Api api;
  final String imagen;
  final VoidCallback alAbrir;
  final VoidCallback alMenos;
  final VoidCallback alMas;
  final VoidCallback alEscribir;

  /// Se acaba de completar y sale de «Falta».
  final bool anillo;

  @override
  Widget build(BuildContext context) {
    final dif = _difDe(l);
    final meta = [l.sku, l.marca].where((s) => s.isNotEmpty).join(' · ');
    final foto = l.fotos.firstOrNull;
    final hueco = Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      color: pal.claro(const Color(0xFFF1F5F9)),
      child: const Text('📦', style: TextStyle(fontSize: 20)),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: anillo ? _verde : pal.borde, width: anillo ? 2.5 : 1),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            onTap: alAbrir,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
              child: Row(
                children: [
                  if (foto == null)
                    FotoProducto(imagen, lado: 48, nombre: l.nombre, cabeceras: api.cabeceras)
                  else
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ConteosOffline.esFotoLocal(foto.path)
                          ? Image.file(
                              ConteosOffline.archivoFotoLocal(foto.path),
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => hueco,
                            )
                          : FotoDeRed(urlFotoConteo(foto.path, miniatura: true), alto: 48, ancho: 48, cabeceras: api.cabeceras, respaldo: hueco),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                        if (meta.isNotEmpty) Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                        Text(dif.$1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(dif.$2))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
            child: Row(
              children: [
                _Paso(alMenos: alMenos, alMas: alMas, alEscribir: alEscribir, valor: cantidadParaEscribir(l.contado), nombre: l.nombre),
                const Spacer(),
                TextButton(
                  onPressed: alAbrir,
                  style: TextButton.styleFrom(foregroundColor: l.fotos.isEmpty ? pal.oscuro(_rojo) : pal.tinta2),
                  child: Text(l.fotos.isEmpty ? 'Sin foto' : '📷 ${l.fotos.length}'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cuánto falta o sobra frente al sistema (`difDe` de la web), con su color.
(String, Color) _difDe(LineaConteo l) {
  final d = l.diferencia;
  final s = 'Sistema ${cantConteo(l.sistema)} · ';
  if (l.contado == null) return ('${s}sin contar', _rojo);
  if (d < 0) return ('$s${faltanConteo(-d)}', _rojo);
  if (d > 0) return ('$s${sobranConteo(d)}', _verde);
  return ('${s}igual', const Color(0xFF475569));
}

/// − , lo contado (tocarlo lo escribe) y +.
class _Paso extends StatelessWidget {
  const _Paso({required this.alMenos, required this.alMas, required this.alEscribir, required this.valor, required this.nombre, this.grande = false});

  final VoidCallback alMenos;
  final VoidCallback alMas;
  final VoidCallback alEscribir;
  final String valor;
  final String nombre;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final lado = grande ? 52.0 : 40.0;
    Widget boton(String t, VoidCallback f, String etiqueta) => Semantics(
          button: true,
          label: etiqueta,
          child: SizedBox(
            width: lado,
            height: lado,
            child: OutlinedButton(
              onPressed: f,
              style: OutlinedButton.styleFrom(padding: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              child: ExcludeSemantics(child: Text(t, style: TextStyle(fontSize: grande ? 24 : 20, fontWeight: FontWeight.w700))),
            ),
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        boton('−', alMenos, 'Uno menos de $nombre'),
        const SizedBox(width: 6),
        Semantics(
          button: true,
          label: 'Contado de $nombre: $valor. Tocar para escribirlo',
          child: InkWell(
            onTap: alEscribir,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              constraints: BoxConstraints(minWidth: grande ? 96 : 64),
              height: lado,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
              child: ExcludeSemantics(
                child: Text(valor, style: TextStyle(fontSize: grande ? 22 : 16, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        boton('+', alMas, 'Uno más de $nombre'),
      ],
    );
  }
}

/// Un botón de la barra de abajo: el icono sobre su nombre. [principal], lleno de verde (terminar).
class _BotonBarra extends StatelessWidget {
  const _BotonBarra({super.key, required this.icono, required this.texto, required this.dicho, required this.alTocar, this.principal = false});

  final IconData icono;
  final String texto;

  /// Lo que dice el lector de pantalla: el nombre corto no basta («Terminar» ¿qué?).
  final String dicho;
  final VoidCallback? alTocar;
  final bool principal;

  @override
  Widget build(BuildContext context) {
    final hijo = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icono, size: 22),
        const SizedBox(height: 2),
        Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.15)),
      ],
    );
    final forma = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    const tam = Size(0, 56);
    const relleno = EdgeInsets.symmetric(horizontal: 4, vertical: 6);
    return Semantics(
      button: true,
      label: dicho,
      excludeSemantics: true,
      child: principal
          ? FilledButton(
              onPressed: alTocar,
              style: FilledButton.styleFrom(backgroundColor: _verde, foregroundColor: Colors.white, minimumSize: tam, padding: relleno, shape: forma),
              child: hijo,
            )
          : OutlinedButton(
              onPressed: alTocar,
              style: OutlinedButton.styleFrom(foregroundColor: pal.tinta, minimumSize: tam, padding: relleno, shape: forma, side: BorderSide(color: pal.borde)),
              child: hijo,
            ),
    );
  }
}

/// Unas filas de datos: la etiqueta, el valor y su color.
class _Datos extends StatelessWidget {
  const _Datos({required this.filas});

  final List<(String, String, Color?)> filas;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: Column(
        children: [
          for (var i = 0; i < filas.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: pal.borde))),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(filas[i].$1, style: TextStyle(fontSize: 13, color: pal.gris))),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(filas[i].$2,
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: filas[i].$3 == null ? pal.tinta : pal.oscuro(filas[i].$3!))),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ── Las hojas ────────────────────────────────────────────────────────

/// Buscar un producto (`pintarBuscar` de la web): lo ya contado que coincide, y la lista de la tienda (sin lo contado).
/// «Enter» busca el código exacto, como al escanear (un lector por Bluetooth escribe el código y «Enter»).
class _HojaBuscar extends StatefulWidget {
  const _HojaBuscar({required this.e});

  final ConteoContarEstado e;

  @override
  State<_HojaBuscar> createState() => _HojaBuscarState();
}

class _HojaBuscarState extends State<_HojaBuscar> {
  final _q = TextEditingController();
  Timer? _espera;
  List<Map<String, dynamic>> _items = const [];
  bool _cargando = false;
  String _error = '';
  String _codigo = '';
  int _vez = 0;

  /// Las presentaciones que comparten el código escrito (`opciones` de `searchProduct`): se elige cuál se cuenta.
  List<Map<String, dynamic>> _opciones = const [];

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final vez = ++_vez;
    setState(() {
      _cargando = true;
      _error = '';
    });
    try {
      final r = await widget.e.productos(_q.text);
      if (!mounted || vez != _vez) return;
      setState(() {
        _items = r;
        _cargando = false;
      });
      // Las fotos llegan después, aparte: la lista no las espera.
      await widget.e.traerImagenes(r.map((p) => aInt(p['variation_id'])));
      if (mounted && vez == _vez) setState(() {});
    } on ApiError catch (e) {
      if (!mounted || vez != _vez) return;
      setState(() {
        _cargando = false;
        _error = e.sinRed ? '${e.avisoCorto}: no se pudo buscar.' : e.mensaje;
      });
    }
  }

  Future<void> _porCodigo() async {
    final t = _q.text.trim();
    if (t.isEmpty) return;
    setState(() => _codigo = 'Buscando el código «$t»…');
    try {
      final p = await widget.e.buscarCodigo(t);
      if (!mounted) return;
      if (p == null) {
        setState(() => _codigo = widget.e.esEspecifico
            ? 'Ningún producto del catálogo tiene el código «$t».'
            : 'Ningún producto de esta tienda tiene el código «$t».');
        return;
      }
      // El mismo código en varias presentaciones (el 15W40 de litro y el de tambor): se elige, como en «Reconocer».
      final opciones = aListaDeMapas(p['opciones']);
      if (opciones.length > 1) {
        setState(() {
          _opciones = opciones;
          _codigo = 'El código «$t» lo tienen ${opciones.length} presentaciones: ¿cuál estás contando?';
        });
        return;
      }
      Navigator.of(context).pop(_Elegido(variationId: aInt(p['variation_id']), producto: p, porCodigo: true));
    } on ApiError catch (e) {
      if (mounted) setState(() => _codigo = e.sinRed ? '${e.avisoCorto}: no se pudo buscar el código.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _q.text.trim().toLowerCase();
    final locales = f.isEmpty
        ? const <LineaConteo>[]
        : widget.e.lineas.reversed.where((l) => '${l.nombre} ${l.sku} ${l.marca}'.toLowerCase().contains(f)).take(8).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _q,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) {
                    setState(() {
                      _codigo = '';
                      _opciones = const [];
                    });
                    _espera?.cancel();
                    _espera = Timer(const Duration(milliseconds: 300), _cargar);
                  },
                  onSubmitted: (_) => _porCodigo(),
                  decoration: const InputDecoration(
                    hintText: 'Nombre, SKU o código de barras',
                    helperText: 'Escribe el código y toca «Buscar» en el teclado para encontrarlo exacto.',
                    prefixIcon: Icon(Icons.search_rounded),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              if (_codigo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(_codigo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.tinta2)),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final o in _opciones)
                      ListTile(
                        key: ValueKey('cc_opcion_${aInt(o['variation_id'])}'),
                        dense: true,
                        title: Text(txt(o, 'name')),
                        subtitle: Text([txt(o, 'sku'), txt(o, 'unit'), txt(o, 'marca'), 'Sistema ${cantConteo(aNum(o['qty_available']))}'].where((s) => s.isNotEmpty).join(' · ')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).pop(_Elegido(variationId: aInt(o['variation_id']), producto: o, porCodigo: true)),
                      ),
                    if (locales.isNotEmpty) ...[
                      _Rotulo('Ya contados'),
                      for (final l in locales)
                        ListTile(
                          dense: true,
                          leading: FotoProducto(widget.e.imagenDe(l.variationId, l.imagen), lado: 44, nombre: l.nombre, cabeceras: widget.e.api.cabeceras),
                          title: Text(l.nombre),
                          subtitle: Text('${[l.sku, l.marca].where((s) => s.isNotEmpty).join(' · ')}${l.sku.isEmpty && l.marca.isEmpty ? '' : ' · '}${l.contado == null ? 'sin contar' : 'contado ${cantConteo(l.contado)}'}'),
                          trailing: const Icon(Icons.edit_rounded, size: 18),
                          onTap: () => Navigator.of(context).pop(_Elegido(variationId: l.variationId)),
                        ),
                    ],
                    _Rotulo(widget.e.esEspecifico ? (f.isNotEmpty ? 'Resultados en el catálogo' : 'Productos del catálogo') : 'De la tienda'),
                    if (_cargando && _items.isEmpty)
                      const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
                    else if (_error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Text(_error, textAlign: TextAlign.center, style: TextStyle(color: pal.oscuro(_rojo))),
                            TextButton(onPressed: _cargar, child: const Text('Reintentar')),
                          ],
                        ),
                      )
                    else if (_items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          f.isNotEmpty
                              ? (widget.e.esEspecifico
                                  ? 'Nada con «${_q.text.trim()}» en el catálogo. Prueba con otra palabra, o escribe su código de barras y toca «Buscar».'
                                  : 'Nada con «${_q.text.trim()}» que falte por contar aquí. Lo que el sistema tiene en 0 no sale en la lista: si lo tienes en la mano, escribe su código de barras y toca «Buscar».')
                              : (widget.e.esEspecifico
                                  ? 'Escribe el nombre, SKU o código de cualquier producto para agregarlo.'
                                  : 'Ya contaste todos los productos con stock de esta tienda. Lo que el sistema tiene en 0 no sale en la lista: si lo tienes en la mano, búscalo por su código.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: pal.gris),
                        ),
                      )
                    else
                      for (final p in _items)
                        ListTile(
                          dense: true,
                          leading: FotoProducto(widget.e.imagenDe(aInt(p['variation_id'])), lado: 44, nombre: txt(p, 'name'), cabeceras: widget.e.api.cabeceras),
                          title: Text(txt(p, 'name')),
                          subtitle: Text([txt(p, 'sku'), txt(p, 'marca'), 'Sistema ${cantConteo(aNum(p['qty_available']))}'].where((s) => s.isNotEmpty).join(' · ')),
                          onTap: () => Navigator.of(context).pop(_Elegido(variationId: aInt(p['variation_id']), producto: p)),
                        ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Rotulo extends StatelessWidget {
  const _Rotulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(texto.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.4, color: pal.gris)),
    );
  }
}

/// La hoja de un producto (`pintarProducto` de la web): ¿cuántos hay?, su foto (obligatoria), la observación y, si ya
/// estaba contado, «Quitar del conteo». Uno NUEVO no entra al conteo hasta «Guardar», con más de 0 y su foto; uno ya
/// contado se guarda con cada cambio. Devuelve true si se pidió buscar otro.
class _HojaProducto extends StatefulWidget {
  const _HojaProducto({required this.e, required this.l, required this.nuevo, required this.sumado});

  final ConteoContarEstado e;
  final LineaConteo l;
  final bool nuevo;
  final bool sumado;

  @override
  State<_HojaProducto> createState() => _HojaProductoState();
}

class _HojaProductoState extends State<_HojaProducto> {
  late final _obs = TextEditingController(text: widget.l.observacion);
  int _subiendo = 0;
  final List<File> _fallidas = [];
  bool _malFoto = false;
  bool _hecho = false;

  LineaConteo get l => widget.l;

  @override
  void initState() {
    super.initState();
    // Lo escaneado llega sin la foto del producto: se pide aquí y la hoja se repinta al llegar.
    if (widget.e.imagenDe(l.variationId, l.imagen).isEmpty) {
      widget.e.traerImagenes([l.variationId]).then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _obs.dispose();
    super.dispose();
  }

  /// null: en blanco, sin contar.
  void _poner(double? v) {
    if (widget.nuevo) {
      l.contado = v == null ? null : (v < 0 ? 0 : r4(v));
    } else {
      widget.e.poner(l, v);
    }
    setState(() {});
  }

  Future<void> _escribir() async {
    final r = await _pedirCantidad(context, l.contado, titulo: '¿Cuántos hay?', sufijo: l.unidad);
    if (r != null && mounted) _poner(r.cantidad);
  }

  /// La foto del producto: la cámara de la app (o la galería), achicada en el teléfono; el servidor le estampa la hora.
  Future<void> _foto({bool galeria = false}) async {
    try {
      final x = await pedirFoto(context, galeria ? ImageSource.gallery : ImageSource.camera, lado: 1600, calidad: 72);
      if (x == null || !mounted) return;
      await _subir(File(x.path));
    } on PlatformException {
      if (mounted) avisoCorto(context, galeria ? 'No se pudo abrir la galería.' : 'No se pudo abrir la cámara.', mal: true);
    }
  }

  Future<void> _subir(File f) async {
    setState(() {
      _subiendo++;
      _fallidas.remove(f);
    });
    try {
      final foto = await widget.e.subirFoto(f);
      widget.e.agregarFoto(l, foto);
      if (!mounted) return;
      setState(() {
        _subiendo--;
        _malFoto = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _subiendo--;
        if (e.status != 423) _fallidas.add(f);
      });
      if (e.status == 423) {
        Navigator.of(context).pop();
        return;
      }
      avisoCorto(context, e.sinRed ? 'No se subió la foto: no hay conexión. Toca «Reintentar».' : 'No se subió la foto: ${e.mensaje}', mal: true);
    }
  }

  void _quitarFoto(FotoConteo f) {
    final i = l.fotos.indexOf(f);
    widget.e.quitarFoto(l, f);
    setState(() {});
    final mensajero = ScaffoldMessenger.maybeOf(context);
    mensajero
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('Foto quitada'),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () {
            widget.e.devolverFoto(l, f, i);
            if (mounted) setState(() {});
          },
        ),
      ));
  }

  void _guardarNuevo({bool otro = false}) {
    if (_hecho) return;
    if (l.contado == null) {
      avisoCorto(context, 'Pon cuántos hay (0 si no hay ninguno).', mal: true);
      return;
    }
    if (l.fotos.isEmpty) {
      setState(() => _malFoto = true);
      avisoCorto(context, _subiendo > 0 ? 'Espera a que termine de subir la foto.' : 'Falta la foto del producto: tómala para agregarlo.', mal: true);
      return;
    }
    _hecho = true;
    l.observacion = _obs.text.trim();
    final r = widget.e.agregar(l);
    final mensajero = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop(otro);
    mensajero
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(r.yaEstaba ? 'Ya estaba: ahora van ${cantConteo(r.linea.contado)}.' : 'Agregado: ${l.nombre} · ${cantConteo(l.contado)}')));
  }

  Future<void> _quitarDelConteo() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Quitar este producto del conteo?'),
        content: Text(l.nombre),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('No')),
          FilledButton(
            onPressed: () => Navigator.of(c).pop(true),
            style: FilledButton.styleFrom(backgroundColor: _rojo, foregroundColor: Colors.white),
            child: const Text('Sí, quitarlo'),
          ),
        ],
      ),
    );
    if (si != true || !mounted) return;
    final no = widget.e.quitar(l);
    if (no != null) {
      avisoCorto(context, no, mal: true);
      return;
    }
    final mensajero = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    mensajero
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Quitado: ${l.nombre}')));
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final meta = [l.sku, l.marca, l.categoria].where((s) => s.isNotEmpty).join(' · ');
    // Donde el stock va en cajas, la unidad del buscador («Und») no es la del conteo: solo vale la de las líneas guardadas.
    final unidad = e.porEmpaque && !RegExp(r'^cajas', caseSensitive: false).hasMatch(l.unidad) ? '' : l.unidad;
    final d = l.diferencia;
    final (String difTxt, Color difColor) = l.contado == null
        ? ('Sin contar: pon cuántos hay (0 si no hay ninguno).', _rojo)
        : d < 0
            ? ('${_mayus(faltanConteo(-d))} frente al sistema.', _rojo)
            : d > 0
                ? ('${_mayus(sobranConteo(d))} frente al sistema.', _verde)
                : ('Igual que el sistema.', const Color(0xFF475569));
    final n = l.fotos.length;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.nuevo ? 'Agregar al conteo' : 'Producto contado', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris)),
                if (widget.sumado)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: pal.claro(const Color(0xFFDBEAFE)), borderRadius: BorderRadius.circular(10)),
                    child: Text('Ya estaba en el conteo: le sumé 1, ahora van ${cantConteo(l.contado)}. Si hay más, corrígelo abajo.',
                        style: TextStyle(fontSize: 13, color: pal.oscuro(_azul))),
                  ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FotoProducto(e.imagenDe(l.variationId, l.imagen), lado: 64, nombre: l.nombre, cabeceras: e.api.cabeceras),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.nombre, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                          if (meta.isNotEmpty) Text(meta, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Pastilla('Sistema: ${cantConteo(l.sistema)}${unidad.isEmpty ? '' : ' $unidad'}', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569), grande: true),
                    if (e.porEmpaque) Pastilla('Se cuenta en cajas', fondo: const Color(0xFFFEF3C7), letra: _ambar, grande: true),
                  ],
                ),
                const SizedBox(height: 14),
                Text('¿Cuántos hay?', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 6),
                Center(
                  child: _Paso(
                    grande: true,
                    nombre: l.nombre,
                    valor: cantidadParaEscribir(l.contado),
                    // Desde el blanco, «+» deja 1 y «−» deja 0.
                    alMenos: () => _poner((l.contado ?? 0) - 1),
                    alMas: () => _poner((l.contado ?? 0) + 1),
                    alEscribir: _escribir,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(difTxt, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(difColor))),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: Text('Foto del producto', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta))),
                    Text(n > 0 ? '$n ${n == 1 ? 'foto' : 'fotos'}' : (widget.nuevo ? 'Obligatoria' : 'Falta'),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: n > 0 ? pal.gris : pal.oscuro(_rojo))),
                  ],
                ),
                const SizedBox(height: 6),
                if (n == 0 && _subiendo == 0 && _fallidas.isEmpty)
                  OutlinedButton(
                    onPressed: _foto,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 64),
                      side: BorderSide(color: _malFoto ? _rojo : pal.borde, width: _malFoto ? 2 : 1),
                    ),
                    child: Column(
                      children: [
                        const Text('📷 Tomar la foto', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                        Text(widget.nuevo ? 'Sin foto no se puede agregar.' : 'Hace falta para terminar el conteo.', style: TextStyle(fontSize: 12, color: pal.gris)),
                      ],
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < l.fotos.length; i++)
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            GestureDetector(
                              onTap: () => verImagenes(
                                context,
                                [
                                  for (final f in l.fotos)
                                    ConteosOffline.esFotoLocal(f.path)
                                        ? FileImage(ConteosOffline.archivoFotoLocal(f.path)) as ImageProvider<Object>
                                        : NetworkImage(urlFotoConteo(f.path), headers: e.api.cabeceras),
                                ],
                                inicial: i,
                                titulo: l.nombre,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: ConteosOffline.esFotoLocal(l.fotos[i].path)
                                    ? Image.file(
                                        ConteosOffline.archivoFotoLocal(l.fotos[i].path),
                                        width: 72,
                                        height: 72,
                                        fit: BoxFit.cover,
                                      )
                                    : FotoDeRed(urlFotoConteo(l.fotos[i].path, miniatura: true), alto: 72, ancho: 72, cabeceras: e.api.cabeceras),
                              ),
                            ),
                            Positioned(
                              right: -6,
                              top: -6,
                              child: Semantics(
                                button: true,
                                label: 'Quitar la foto ${i + 1}',
                                child: GestureDetector(
                                  onTap: () => _quitarFoto(l.fotos[i]),
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    alignment: Alignment.center,
                                    decoration: const BoxDecoration(color: Color(0xFF0F172A), shape: BoxShape.circle),
                                    child: const Text('✕', style: TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w800)),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      for (var i = 0; i < _subiendo; i++)
                        Container(
                          width: 72,
                          height: 72,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: pal.claro(const Color(0xFFF1F5F9)), borderRadius: BorderRadius.circular(10)),
                          child: const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                        ),
                      for (final f in _fallidas)
                        SizedBox(
                          width: 72,
                          height: 72,
                          child: OutlinedButton(
                            onPressed: () => _subir(f),
                            style: OutlinedButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: pal.oscuro(_rojo)),
                            child: const Text('Reintentar', style: TextStyle(fontSize: 11)),
                          ),
                        ),
                      SizedBox(
                        width: 72,
                        height: 72,
                        child: OutlinedButton(
                          onPressed: _foto,
                          style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                          child: const Text('＋\nOtra foto', textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5)),
                        ),
                      ),
                    ],
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: () => _foto(galeria: true), child: const Text('Subir desde la galería')),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _obs,
                  minLines: 1,
                  maxLines: 3,
                  maxLength: 1000,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: widget.nuevo ? null : (t) => e.ponerObservacion(l, t),
                  decoration: const InputDecoration(
                    labelText: 'Observación · opcional',
                    hintText: 'Ej.: 2 cajas golpeadas, el resto en el depósito',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                if (widget.nuevo)
                  Row(
                    children: [
                      Expanded(child: OutlinedButton(onPressed: () => _guardarNuevo(), child: const Text('Guardar'))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => _guardarNuevo(otro: true),
                          style: FilledButton.styleFrom(backgroundColor: _verde, foregroundColor: Colors.white),
                          child: const Text('Guardar y buscar otro', textAlign: TextAlign.center),
                        ),
                      ),
                    ],
                  )
                else ...[
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: FilledButton.styleFrom(backgroundColor: _verde, foregroundColor: Colors.white, minimumSize: const Size(0, 46)),
                    child: const Text('Listo'),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: _quitarDelConteo,
                    style: TextButton.styleFrom(foregroundColor: pal.oscuro(_rojo)),
                    child: const Text('Quitar del conteo'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _mayus(String t) => t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';

/// Terminar el conteo (`pintarTerminar` de la web): lo que no deja terminar (sin cantidad, sin foto), lo que se entrega, la nota
/// del conteo y «Terminar». Primero se guarda TODO y después se termina con lo guardado.
class _HojaTerminar extends StatefulWidget {
  const _HojaTerminar({required this.e, required this.alArreglar});

  final ConteoContarEstado e;
  final Future<void> Function(LineaConteo l) alArreglar;

  @override
  State<_HojaTerminar> createState() => _HojaTerminarState();
}

class _HojaTerminarState extends State<_HojaTerminar> {
  late final _nota = TextEditingController(text: widget.e.notas);
  String _error = '';

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  Future<void> _terminar() async {
    widget.e.ponerNotas(_nota.text);
    setState(() => _error = '');
    final error = await widget.e.terminar();
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (widget.e.etapa != EtapaContar.contando) Navigator.of(context).pop();
  }

  Future<void> _arreglar(LineaConteo l) async {
    Navigator.of(context).pop();
    await widget.alArreglar(l);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.e,
      builder: (context, _) {
        final e = widget.e;
        final ceros = e.sinContar;
        final sinFoto = e.sinFoto;
        final r = e.resumen();
        final malos = ceros.length + sinFoto.length;
        Widget problema(LineaConteo l, String que) => ListTile(
              dense: true,
              title: Text(l.nombre, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: Text('$que ›', style: TextStyle(fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
              onTap: () => _arreglar(l),
            );
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Terminar el conteo', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                    Text('${e.id != null ? 'Conteo #${e.id} · ' : ''}${e.nombreTienda}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                    const SizedBox(height: 10),
                    if (malos > 0)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                        decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF2F2)), borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.claro(const Color(0xFFFECACA)))),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Text('Antes de terminar, arregla esto', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(_rojo))),
                            ),
                            if (ceros.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                                child: Text(
                                    ceros.length == 1
                                        ? 'Un producto no tiene cantidad: pon cuántos hay (0 si no hay ninguno) o quítalo del conteo.'
                                        : '${ceros.length} productos no tienen cantidad: pon cuántos hay (0 si no hay ninguno) o quítalos del conteo.',
                                    style: TextStyle(fontSize: 13, color: pal.tinta2)),
                              ),
                              for (final l in ceros) problema(l, 'Poner cantidad'),
                            ],
                            if (sinFoto.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                                child: Text(
                                    sinFoto.length == 1
                                        ? 'Un producto no tiene foto: tómasela.'
                                        : '${sinFoto.length} productos no tienen foto: tómale una a cada uno.',
                                    style: TextStyle(fontSize: 13, color: pal.tinta2)),
                              ),
                              for (final l in sinFoto) problema(l, 'Tomar foto'),
                            ],
                          ],
                        ),
                      ),
                    if ((e.deLaTienda ?? 0) > 0)
                      Container(
                        key: const ValueKey('cc_falta_tienda'),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        decoration: BoxDecoration(
                          color: pal.claro(const Color(0xFFFEF2F2)),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Falta lo de la tienda', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(_rojo))),
                            const SizedBox(height: 3),
                            Text(
                              e.deLaTienda == 1
                                  ? 'Queda 1 producto de la tienda sin agregar: agrégalo con «Buscar» y cuéntalo, con 0 si no hay ninguno. Sin eso, el sistema no deja terminar.'
                                  : 'Quedan ${cantConteo(e.deLaTienda)} productos de la tienda sin agregar: agrégalos con «Buscar» y cuéntalos, con 0 si no hay ninguno. Sin eso, el sistema no deja terminar.',
                              style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                    Text('Lo que entregas', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                    const SizedBox(height: 6),
                    _Datos(filas: [
                      ('Productos', '${r.productos}', null),
                      ('Unidades contadas', cantConteo(r.unidades), null),
                      ('Con faltante', r.faltantes > 0 ? '${r.faltantes} · ${faltanConteo(r.faltanU)}' : 'ninguno', r.faltantes > 0 ? _rojo : null),
                      ('Con sobrante', r.sobrantes > 0 ? '${r.sobrantes} · ${sobranConteo(r.sobranU)}' : 'ninguno', r.sobrantes > 0 ? _verde : null),
                      ('Igual que el sistema', '${r.exactos}', null),
                    ]),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _nota,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: 2000,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Nota del conteo · opcional',
                        hintText: 'Ej.: faltó contar el depósito de atrás',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    Text(
                      'Al terminarlo pasa a la tienda para que el líder de tienda lo revise y lo acepte (o directo a la revisión de Operaciones, si la tienda no tiene quien lo acepte). Desde ese momento ya no se cambia aquí.',
                      style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35),
                    ),
                    if (_error.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEE2E2)), borderRadius: BorderRadius.circular(10)),
                        child: Text(_error, style: TextStyle(fontSize: 13, color: pal.oscuro(_rojo))),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: e.terminando ? null : () => Navigator.of(context).pop(),
                            child: const Text('Seguir contando'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: malos > 0 || e.terminando ? null : _terminar,
                            style: FilledButton.styleFrom(backgroundColor: _verde, foregroundColor: Colors.white),
                            child: Text(e.terminando ? (e.guardando ? 'Guardando…' : 'Terminando…') : '🏁 Terminar el conteo', textAlign: TextAlign.center),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// «¿Cuántos hay?»: la cantidad escrita o, vacía, EN BLANCO («sin contar», 29 oct 2026: el 0 es «no hay ninguno»). Null
/// si se canceló. Lo usan la fila de la lista y la hoja del producto.
Future<({double? cantidad})?> _pedirCantidad(BuildContext context, double? inicial, {required String titulo, String etiqueta = '', String sufijo = ''}) async {
  final c = TextEditingController(text: cantidadParaEscribir(inicial));
  ({double? cantidad})? leer(String s) {
    final x = leerCantidadConteo(s);
    if (x == null) return (cantidad: null);
    return x.isNaN ? null : (cantidad: x);
  }

  final r = await showDialog<({double? cantidad})>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(titulo, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: TextField(
        controller: c,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: etiqueta.isEmpty ? null : etiqueta,
          suffixText: sufijo.isEmpty ? null : sufijo,
          helperText: 'Vacío: sin contar · 0: no hay ninguno',
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (s) {
          final x = leer(s);
          if (x != null) Navigator.of(d).pop(x);
        },
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            final x = leer(c.text);
            if (x != null) Navigator.of(d).pop(x);
          },
          child: const Text('Listo'),
        ),
      ],
    ),
  );
  c.dispose();
  return r;
}
