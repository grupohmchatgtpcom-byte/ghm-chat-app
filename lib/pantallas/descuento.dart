import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../estado/app_estado.dart';
import '../estado/cobro_estado.dart' show ClienteCobro;
import '../estado/descuento_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import 'cobro.dart';

/// La clave del borrador de una solicitud de descuento (29 oct 2026): uno por persona y por chat desde el que se abre.
String claveBorradorDescuento(int miId, int conv) => 'u${miId}_borrador_descuento_c$conv';

/// Abre «Solicitar descuento» desde un chat ([conv]: donde queda la ficha si es un grupo con la herramienta; si no, en
/// «Tú»). Devuelve el aviso para el chat si se envió alguna, o null. El borrador va en [local] y con el usuario de la
/// sesión, si no se da otro.
Future<String?> abrirDescuento(BuildContext context, {required Api api, required AlmacenLocal local, int conv = 0, int? miId}) {
  final yo = miId ?? context.read<AppEstado?>()?.arranque?.usuarioId ?? 0;
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => DescuentoPantalla(api: api, local: local, conv: conv, miId: yo)));
}

/// «Solicitar descuento» (27 oct 2026): el «Registrar Descuento» de CxC2 paso a paso, como la pantalla del chat web
/// (`cxc2/descuento_chat.blade.php`): el cliente de la cartera, la factura con su filtro (Todas / Vencidas / Valery), la
/// factura entera y el descuento (general en % o en $, o por producto), el motivo y revisar, y enviado. Cobranzas lo
/// verifica y lo procesa en CxC2; la factura baja solo al procesarlo. Los colores son los del cobro: las dos
/// herramientas de CxC se ven como una sola.
///
/// Lleva borrador (29 oct 2026), como el cobro: con el cliente elegido, la solicitud se guarda en el teléfono a cada
/// cambio y, si no se envió, al volver se ofrece seguir donde estaba, también sin red.
class DescuentoPantalla extends StatefulWidget {
  const DescuentoPantalla({super.key, required this.api, required this.local, this.conv = 0, this.miId = 0});

  final Api api;
  final AlmacenLocal local;
  final int conv;

  /// De quién es el borrador: sin usuario (0), sin borrador, como antes.
  final int miId;

  @override
  State<DescuentoPantalla> createState() => _DescuentoPantallaState();
}

class _DescuentoPantallaState extends State<DescuentoPantalla> {
  late final DescuentoEstado _e = DescuentoEstado(api: widget.api, local: widget.local, conv: widget.conv);

  /// El borrador de la solicitud en curso; tras enviar una, «Pedir otro» empieza otro.
  Borrador? _borrador;
  bool _vivo = false;
  bool _escrito = false;

  /// 1 cliente, 2 factura, 3 descuento, 4 revisar, 5 enviado. «Atrás» retrocede uno, como el «Volver» de la web.
  int _paso = 1;
  final _buscar = TextEditingController();
  final _pct = TextEditingController();
  final _monto = TextEditingController();
  final _pctTodas = TextEditingController();
  final _motivo = TextEditingController();
  final _pctLinea = <int, TextEditingController>{};
  Timer? _espera;

  /// Lo que se está abriendo (se ve más tenue y no se abre dos veces).
  int? _abriendoCliente;
  String? _abriendoFactura;

  @override
  void initState() {
    super.initState();
    _borrador = _nuevoBorrador();
    _e.addListener(_alCambiar);
    _e.iniciar();
    _e.cargarClientes();
    _abrir();
  }

  @override
  void dispose() {
    // Sin enviar, lo pendiente del borrador se guarda ya, sin esperar el medio segundo.
    final b = _borrador;
    if (b != null) {
      if (_debeGuardar()) unawaited(b.guardar(_datosDelBorrador()));
      b.cerrar();
    }
    _e.removeListener(_alCambiar);
    _e.dispose();
    _espera?.cancel();
    for (final c in [_buscar, _pct, _monto, _pctTodas, _motivo, ..._pctLinea.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
    _guardarPronto();
  }

  void _ir(int paso) {
    FocusScope.of(context).unfocus();
    setState(() => _paso = paso);
    _guardarPronto();
  }

  // ── El borrador (29 oct 2026) ──

  Borrador? _nuevoBorrador() => widget.miId > 0 ? Borrador(widget.local, clave: claveBorradorDescuento(widget.miId, widget.conv)) : null;

  /// Con una solicitud a medias en este chat, la pregunta de siempre. «Seguir» la deja donde estaba sin pedir nada al
  /// servidor (así va también sin red) y luego la pone al día por detrás.
  Future<void> _abrir() async {
    final b = _borrador;
    final d = b == null ? null : await b.leer();
    if (!mounted) return;
    if (b != null && d != null) {
      if (d['vale'] != true) {
        unawaited(b.descartar());
      } else {
        final seguir = await preguntarSiSeguirBorrador(context, titulo: 'una solicitud de descuento');
        if (!mounted) return;
        if (seguir) {
          _e.restaurarBorrador(d);
          _motivo.text = _e.motivo;
          _sincronizarCajas();
          _escrito = true;
          setState(() => _paso = _pasoDelBorrador(aInt(d['paso'])));
          unawaited(_e.completarDelServidor());
        } else {
          unawaited(b.descartar());
        }
      }
    }
    _vivo = true;
  }

  /// Donde se sigue: donde estaba, pero con la factura elegida al menos en el descuento (para cerrar hay que volver al
  /// paso 1, y ahí no se quiere seguir) y nunca más allá de lo que admite lo guardado.
  int _pasoDelBorrador(int guardado) {
    final hasta = _e.factura != null ? 4 : (_e.cliente != null ? 2 : 1);
    final desde = _e.factura != null ? 3 : hasta;
    return guardado < desde ? desde : (guardado > hasta ? hasta : guardado);
  }

  bool _debeGuardar() {
    if (!_vivo || _e.hecho != null) return false;
    if (_e.valeLaPena) _escrito = true;
    // Uno ya escrito se sigue guardando aunque se vacíe: si no, al volver saldría lo que se borró.
    return _escrito;
  }

  Map<String, dynamic> _datosDelBorrador() => {..._e.aBorrador(), 'paso': _paso};

  /// Guarda el borrador dentro de medio segundo (los cambios seguidos se juntan).
  void _guardarPronto() {
    final b = _borrador;
    if (b != null && _debeGuardar()) b.guardarPronto(_datosDelBorrador);
  }

  /// Enviada: fuera el borrador. Si el envío falla, se queda.
  void _alEnviarBien() {
    final b = _borrador;
    if (b == null) return;
    b.cerrar();
    unawaited(b.descartar());
  }

  /// La flecha de arriba y el «atrás» del teléfono: un paso atrás, o cerrar (con el aviso de lo enviado).
  void _atras() {
    if (_e.enviando) return;
    if (_paso >= 2 && _paso <= 4) {
      _ir(_paso - 1);
      return;
    }
    Navigator.of(context).pop(_e.avisoParaElChat);
  }

  void _aviso(String t, {bool mal = false}) => avisoCorto(context, t, mal: mal);

  TextEditingController _ctrlLinea(int id) => _pctLinea.putIfAbsent(id, () => TextEditingController(text: _e.pctLinea[id] ?? ''));

  /// Lo que el estado cambió por su cuenta (el descuento del día, «Aplicar», otra factura) a las cajas de texto.
  void _sincronizarCajas() {
    _pct.text = _e.pct;
    _monto.text = _e.monto;
    for (final l in _e.lineas) {
      _ctrlLinea(l.id).text = _e.pctLinea[l.id] ?? '';
    }
  }

  // ── Elegir ──

  Future<void> _elegirCliente(ClienteCobro c) async {
    if (_abriendoCliente != null) return;
    HapticFeedback.selectionClick();
    setState(() => _abriendoCliente = c.id);
    await _e.elegirCliente(c);
    if (!mounted) return;
    setState(() => _abriendoCliente = null);
    _ir(2);
  }

  Future<void> _elegirFactura(FacturaDescuento f) async {
    if (_abriendoFactura != null || f.ambigua) return;
    HapticFeedback.selectionClick();
    setState(() => _abriendoFactura = f.numero);
    final antes = _e.factura?.numero;
    final error = await _e.elegirFactura(f.numero);
    if (!mounted) return;
    setState(() => _abriendoFactura = null);
    if (error != null) {
      _aviso(error, mal: true);
      return;
    }
    if (antes != _e.factura?.numero) {
      for (final c in _pctLinea.values) {
        c.dispose();
      }
      _pctLinea.clear();
      _pctTodas.clear();
      _motivo.text = _e.motivo;
    }
    _sincronizarCajas();
    _ir(3);
  }

  Future<void> _enviar() async {
    FocusScope.of(context).unfocus();
    final enviada = await _e.enviar();
    if (enviada) _alEnviarBien();
    if (enviada && mounted) _ir(5);
  }

  void _otro() {
    // La anterior ya se envió (su borrador se cerró): esta lleva uno nuevo.
    _borrador = _nuevoBorrador();
    _escrito = false;
    _e.otro();
    _buscar.clear();
    _motivo.clear();
    _ir(1);
    _e.cargarClientes();
  }

  // ── Pintar ──

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _atras();
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(cobFondo),
        body: SafeArea(
          child: _paso == 5 && _e.hecho != null
              ? _hecho()
              : Column(
                  children: [
                    _cabecera(),
                    Expanded(child: _cuerpo()),
                    _pie(),
                  ],
                ),
        ),
      ),
    );
  }

  String get _subtitulo {
    final c = _e.cliente;
    if (_paso == 1) return 'Clientes de tu cartera';
    if (_paso == 2) return c == null ? '' : '${c.nombre}${c.deuda > 0 ? ' · debe ${cobUsd(c.deuda)}' : ''}';
    final f = _e.factura;
    return f == null ? '' : 'Factura ${f.numero} · ${c?.nombre ?? ''}';
  }

  Widget _cabecera() {
    return Container(
      color: pal.tarjeta,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 12),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: _paso == 1 ? 'Cerrar' : 'Paso anterior',
                onPressed: _atras,
                icon: Icon(_paso == 1 ? Icons.close_rounded : Icons.arrow_back_rounded, color: pal.oscuro(cobTinta)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulosDescuento[_paso] ?? '', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
                    Text(_subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 4),
            child: Row(
              children: [
                for (var n = 1; n <= 4; n++) ...[
                  if (n > 1) const SizedBox(width: 4),
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      height: 4,
                      decoration: BoxDecoration(color: n <= _paso ? cobAzul : pal.claro(cobLinea), borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cuerpo() {
    return switch (_paso) {
      1 => _paso1(),
      2 => _paso2(),
      3 => _paso3(),
      _ => _paso4(),
    };
  }

  Widget _pie() {
    if (_paso < 3) return const SizedBox.shrink();
    final k = _e.calculo;
    final Widget principal = _paso == 3
        ? _BotonDsc(texto: 'Continuar', extra: k.monto > 0 ? '−${cobUsd(k.monto)}' : null, alTocar: k.ok ? () => _ir(4) : null)
        : _BotonDsc(
            texto: _e.enviando ? 'Enviando…' : 'Enviar solicitud',
            icono: Icons.send_rounded,
            cargando: _e.enviando,
            alTocar: _e.puedeEnviar ? _enviar : null,
          );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.claro(cobLinea)))),
      child: Row(
        children: [
          _BotonDsc(icono: Icons.arrow_back_rounded, secundario: true, etiqueta: 'Paso anterior', alTocar: _e.enviando ? null : _atras),
          const SizedBox(width: 10),
          Expanded(child: principal),
        ],
      ),
    );
  }

  // ── Paso 1: el cliente ──

  Widget _paso1() {
    final e = _e;
    final lista = e.clientes;
    final q = e.q.trim();
    final List<Widget> contenido;
    if (lista == null || e.cargandoClientes) {
      contenido = [_Cargando(q.isNotEmpty ? 'Buscando…' : 'Cargando tus clientes…')];
    } else if (e.errClientes.isNotEmpty) {
      contenido = [
        _Vacio(
          icono: Icons.warning_amber_rounded,
          texto: e.errClientes,
          rojo: true,
          boton: _BotonDsc(texto: 'Reintentar', icono: Icons.refresh_rounded, secundario: true, chico: true, alTocar: e.cargarClientes),
        ),
      ];
    } else if (lista.isEmpty) {
      contenido = [
        _Vacio(
          icono: Icons.people_alt_rounded,
          texto: q.isNotEmpty ? 'Ningún cliente de tu cartera coincide con «$q».' : 'No tienes clientes con facturas por cobrar. Búscalo por su nombre o su RIF.',
        ),
      ];
    } else {
      contenido = [
        _Etiqueta(q.isNotEmpty ? 'Resultados' : 'Los que deben, primero'),
        _Lista(children: [
          for (final c in lista) _ClienteDsc(c: c, abriendo: _abriendoCliente == c.id, alTocar: () => _elegirCliente(c)),
        ]),
      ];
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: TextField(
            controller: _buscar,
            textInputAction: TextInputAction.search,
            onChanged: (t) {
              e.q = t;
              _espera?.cancel();
              setState(() {});
              _espera = Timer(const Duration(milliseconds: 300), e.cargarClientes);
            },
            style: TextStyle(fontSize: 16, color: pal.oscuro(cobTinta)),
            decoration: InputDecoration(
              hintText: 'Nombre, RIF o código del cliente',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _buscar.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Borrar la búsqueda',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _buscar.clear();
                        e.q = '';
                        _espera?.cancel();
                        e.cargarClientes();
                      },
                    ),
              filled: true,
              fillColor: pal.tarjeta,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
        Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 24), children: contenido)),
      ],
    );
  }

  // ── Paso 2: la factura, con su filtro ──

  Widget _paso2() {
    final e = _e;
    final c = e.cliente;
    final todas = e.facturas;
    if (c == null) return const SizedBox.shrink();
    if (todas == null) return const _Cargando('Cargando sus facturas…');
    if (e.errFacturas.isNotEmpty) {
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _Vacio(
            icono: Icons.warning_amber_rounded,
            texto: e.errFacturas,
            rojo: true,
            boton: _BotonDsc(texto: 'Reintentar', icono: Icons.refresh_rounded, secundario: true, chico: true, alTocar: e.cargarFacturas),
          ),
        ],
      );
    }
    if (todas.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _Vacio(
            icono: Icons.receipt_long_rounded,
            texto: '${c.nombre} no tiene facturas con saldo: no hay a qué hacerle descuento.',
            boton: _BotonDsc(texto: 'Elegir otro cliente', icono: Icons.arrow_back_rounded, secundario: true, chico: true, alTocar: _atras),
          ),
        ],
      );
    }
    final lista = e.filtradas;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        _Seg(
          actual: e.filtro,
          alElegir: e.elegirFiltro,
          opciones: [
            (clave: 'todas', texto: 'Todas', icono: null, numero: e.cuantas('todas'), tono: null, puede: true),
            (clave: 'vencidas', texto: 'Vencidas', icono: null, numero: e.cuantas('vencidas'), tono: cobRojo, puede: true),
            (clave: 'valery', texto: 'Valery', icono: null, numero: e.cuantas('valery'), tono: null, puede: true),
          ],
        ),
        const SizedBox(height: 12),
        if (lista.isEmpty)
          _Vacio(
            icono: e.filtro == 'vencidas' ? Icons.schedule_rounded : Icons.archive_rounded,
            texto: e.filtro == 'vencidas' ? 'Ninguna de sus facturas está vencida.' : 'Ninguna de sus facturas viene de Valery.',
            boton: _BotonDsc(texto: 'Ver todas', secundario: true, chico: true, alTocar: () => e.elegirFiltro('todas')),
          )
        else
          for (final f in lista) ...[
            _FacturaDsc(f: f, abriendo: _abriendoFactura == f.numero, alTocar: () => _elegirFactura(f)),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  // ── Paso 3: el descuento ──

  Widget _paso3() {
    final e = _e;
    final f = e.factura;
    if (f == null) return const SizedBox.shrink();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        _Resumen(filas: [
          ('Total de la factura', cobUsd(f.total), false),
          if (f.pagado > 0) ('Pagado', cobUsd(f.pagado), false),
          ('Saldo', cobUsd(f.saldo), true),
          if (f.negociacion.isNotEmpty) ('Negociación', f.negociacion, false),
          if (f.descuentoTotal > 0 && f.totalOriginal > 0)
            ('Ya lleva de descuento', '${cobUsd(f.descuentoTotal)} (${pctTexto(f.descuentoTotal / f.totalOriginal * 100)})', false),
        ]),
        if (f.descPendiente > 0)
          _Aviso(
            tono: 'ambar',
            icono: Icons.warning_amber_rounded,
            texto: 'Esta factura ya tiene ${cobUsd(f.descPendiente)} en descuentos por revisar. Lo que pidas ahora se sumaría.',
          ),
        if (e.contenido != null)
          _FacturaCompleta(
            c: e.contenido!,
            clienteNombre: e.cliente?.nombre ?? '',
            valery: f.valery,
            abierta: e.facturaAbierta,
            alPlegar: () => e.plegarFactura(!e.facturaAbierta),
          ),
        const _Etiqueta('Tipo de descuento', arriba: 22),
        _Seg(
          actual: e.tipo,
          alElegir: (t) {
            e.elegirTipo(t);
            _sincronizarCajas();
          },
          opciones: [
            (clave: 'general', texto: 'General', icono: Icons.percent_rounded, numero: null, tono: null, puede: true),
            (clave: 'producto', texto: 'Por producto', icono: Icons.inventory_2_rounded, numero: null, tono: null, puede: f.conLineas),
          ],
        ),
        if (!f.conLineas)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
            child: Text('${f.valery ? 'Vino de Valery sin sus productos' : 'No tiene productos cargados'}: solo admite el descuento general.',
                style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave), height: 1.4)),
          ),
        const SizedBox(height: 14),
        if (e.tipo == 'general') ..._zonaGeneral(f) else ..._zonaProducto(f),
        _cuentaViva(f),
      ],
    );
  }

  List<Widget> _zonaGeneral(FacturaDescuento f) {
    final e = _e;
    final k = e.calculo;
    final s = f.sugeridoPct;
    return [
      Row(
        children: [
          Expanded(
            flex: 100,
            child: _CajaNumero(
              controller: _pct,
              unidad: '%',
              unidadDetras: true,
              hint: '0',
              mal: k.pct > 100,
              formatos: [_HastaCincoDecimales()],
              alCambiar: (t) {
                e.escribirPct(t);
                _monto.text = e.monto;
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 125,
            child: _CajaNumero(
              controller: _monto,
              unidad: '\$',
              hint: '0,00',
              mal: k.err.isNotEmpty && k.monto > f.saldo + 0.005,
              alCambiar: (t) {
                e.escribirMonto(t);
                _pct.text = e.pct;
              },
            ),
          ),
        ],
      ),
      if (s != null)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _Sugerido(
              texto: 'Descuento del día: ${pctTexto(s)}',
              puesto: leerPctGeneral(e.pct) == s,
              alTocar: () {
                HapticFeedback.selectionClick();
                e.ponerPct(s);
                _sincronizarCajas();
              },
            ),
          ),
        ),
    ];
  }

  List<Widget> _zonaProducto(FacturaDescuento f) {
    final e = _e;
    final k = e.calculo;
    return [
      Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.claro(cobLinea), width: 1.5)),
        child: Row(
          children: [
            Expanded(child: Text('Mismo % a todos', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobTexto)))),
            SizedBox(width: 84, child: _CajaNumero(controller: _pctTodas, unidad: '%', unidadDetras: true, hint: '0', mini: true)),
            const SizedBox(width: 8),
            _BotonDsc(
              texto: 'Aplicar',
              secundario: true,
              chico: true,
              alTocar: () {
                HapticFeedback.selectionClick();
                e.aplicarATodas(_pctTodas.text);
                _sincronizarCajas();
              },
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _Lista(children: [
        for (final l in e.lineas) _lineaProducto(l),
      ]),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.claro(cobLinea), width: 1.5)),
        child: Row(
          children: [
            Expanded(child: _Total(titulo: 'Descuento', valor: '${k.monto > 0 ? '−' : ''}${cobUsd(k.monto)}')),
            _Total(titulo: 'Saldo al procesarlo', valor: cobUsd(e.saldoAlProcesar), derecha: true),
          ],
        ),
      ),
    ];
  }

  Widget _lineaProducto(LineaDescuento l) {
    final p = leerPct(_e.pctLinea[l.id]);
    final rb = rebajaDe(l, p);
    final ya = yaLleva(l);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.producto, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta), height: 1.3)),
                const SizedBox(height: 2),
                Text('${cantidad(l.cantidad)} × ${cobUsd(l.precio)} = ${cobUsd(l.subtotal)}',
                    style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave), fontFeatures: const [FontFeature.tabularFigures()])),
                if (ya >= 0.01) Padding(padding: const EdgeInsets.only(top: 4), child: _Chip('Ya lleva ${pctTexto(ya)}')),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 96,
                child: _CajaNumero(
                  controller: _ctrlLinea(l.id),
                  unidad: '%',
                  unidadDetras: true,
                  hint: '0',
                  mini: true,
                  mal: p > 100,
                  alCambiar: (t) => _e.escribirPctLinea(l.id, t),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 18,
                child: p > 0
                    ? Text(rb > 0 ? '−${cobUsd(rb)}' : 'No cambia',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: rb > 0 ? FontWeight.w700 : FontWeight.w500,
                          color: pal.oscuro(rb > 0 ? cobAmbar : cobSuave),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ))
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Lo que dice debajo mientras se teclea (`actualizar` de la web): el error, o con qué saldo queda y qué % del precio
  /// de LISTA es, sumando lo que ya lleva (como el modal de CxC2).
  Widget _cuentaViva(FacturaDescuento f) {
    final e = _e;
    final k = e.calculo;
    final base = TextStyle(fontSize: 13.5, color: pal.oscuro(cobSuave), height: 1.4);
    final negrita = TextStyle(fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()]);
    final lineas = <Widget>[];
    if (k.err.isNotEmpty) {
      lineas.add(Text(k.err, style: base.copyWith(color: pal.oscuro(cobRojo), fontWeight: FontWeight.w600)));
    } else if (k.monto > 0) {
      if (e.tipo == 'general') {
        lineas.add(Text.rich(TextSpan(style: base, children: [
          const TextSpan(text: 'La factura quedaría con un saldo de '),
          TextSpan(text: cobUsd(e.saldoAlProcesar), style: negrita),
          const TextSpan(text: ' al procesarlo.'),
        ])));
      }
      if (f.totalOriginal > 0 && ((f.totalOriginal - f.total).abs() > 0.009 || f.descuentoTotal > 0 || e.tipo == 'producto')) {
        lineas.add(Text.rich(TextSpan(style: base, children: [
          TextSpan(text: 'Sobre el precio de lista (${cobUsd(f.totalOriginal)}) es un '),
          TextSpan(text: pctTexto(k.monto / f.totalOriginal * 100), style: negrita),
          if (f.descuentoTotal > 0) ...[
            const TextSpan(text: '; con lo que ya lleva, quedaría con '),
            TextSpan(text: pctTexto((k.monto + f.descuentoTotal) / f.totalOriginal * 100), style: negrita),
            const TextSpan(text: ' de descuento'),
          ],
          const TextSpan(text: '.'),
        ])));
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final w in lineas) Padding(padding: const EdgeInsets.only(bottom: 4), child: w),
        ],
      ),
    );
  }

  // ── Paso 4: el motivo y revisar ──

  Widget _paso4() {
    final e = _e;
    final f = e.factura;
    final c = e.cliente;
    if (f == null || c == null) return const SizedBox.shrink();
    final k = e.calculo;
    final sub = e.tipo == 'general'
        ? 'Descuento general · ${pctTexto(k.pct, decimales: 4)} de la factura'
        : 'Por producto · ${k.lineas.length} ${k.lineas.length == 1 ? 'producto' : 'productos'}';
    final falta = e.faltanLetras;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), boxShadow: _sombra),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                child: Column(
                  children: [
                    const _Sello(),
                    const SizedBox(height: 6),
                    Text('−${cobUsd(k.monto)}',
                        style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, height: 1.15, color: pal.oscuro(cobAmbar), fontFeatures: const [FontFeature.tabularFigures()])),
                    Text(sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.oscuro(cobTexto))),
                    const SizedBox(height: 4),
                    Text(c.nombre, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobSuave))),
                  ],
                ),
              ),
              Divider(height: 1, color: pal.claro(cobLineaF)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Column(
                  children: [
                    _FilaDato('Factura', f.numero),
                    _FilaDato('Saldo hoy', cobUsd(f.saldo)),
                    _FilaDato('Al procesarlo', cobUsd(e.saldoAlProcesar), ultima: true),
                  ],
                ),
              ),
              if (k.lineas.isNotEmpty) ...[
                Divider(height: 1, color: pal.claro(cobLinea)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                  child: Column(
                    children: [
                      for (final l in k.lineas)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: Text(l.producto, style: TextStyle(fontSize: 14, color: pal.oscuro(cobTexto)))),
                              const SizedBox(width: 10),
                              Text(pctTexto(l.pct), style: TextStyle(fontSize: 14, color: pal.oscuro(cobSuave))),
                              const SizedBox(width: 10),
                              Text(l.rebaja > 0 ? '−${cobUsd(l.rebaja)}' : 'no cambia',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()])),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const _Etiqueta('¿Por qué el descuento?', arriba: 22),
        TextField(
          controller: _motivo,
          minLines: 3,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [LengthLimitingTextInputFormatter(500)],
          onChanged: e.escribirMotivo,
          style: TextStyle(fontSize: 16, color: pal.oscuro(cobTinta)),
          decoration: InputDecoration(
            hintText: 'Ej.: pagó de contado en divisas; lo acordó con el gerente',
            filled: true,
            fillColor: pal.tarjeta,
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.claro(cobLinea), width: 1.5)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: cobAzul, width: 2)),
          ),
        ),
        if (falta > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
            child: Text(
              'Quien lo verifica no estuvo con el cliente: cuéntale qué se acordó.'
              '${e.largoMotivo > 0 ? ' Faltan $falta ${falta == 1 ? 'letra' : 'letras'}.' : ''}',
              style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave), height: 1.4),
            ),
          ),
        const _Aviso(
          tono: 'azul',
          icono: Icons.info_outline_rounded,
          texto: 'Cobranzas lo verifica y lo procesa en CxC2. La factura baja solo al procesarlo, y su ficha te queda en el chat para seguirlo.',
        ),
        if (e.errEnvio.isNotEmpty) _Aviso(tono: 'rojo', icono: Icons.warning_amber_rounded, texto: e.errEnvio),
      ],
    );
  }

  // ── Enviado ──

  Widget _hecho() {
    final d = _e.hecho ?? const <String, dynamic>{};
    final f = _e.factura;
    final c = _e.cliente;
    final monto = aNum(d['monto']);
    final fichaEn = aTexto(d['ficha_en']).trim();
    final donde = fichaEn.isNotEmpty
        ? 'Su ficha quedó en $fichaEn: ahí verás cuándo la verifiquen y la procesen.'
        : 'No se pudo dejar su ficha en el chat, pero la solicitud quedó registrada en CxC2.';
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
            children: [
              Center(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.88, end: 1),
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutQuart,
                  builder: (context, v, hijo) => Transform.scale(scale: v, child: hijo),
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(color: pal.claro(cobVerdeT), shape: BoxShape.circle, border: Border.all(color: pal.oscuro(cobVerde), width: 2)),
                    child: Icon(Icons.check_rounded, size: 48, color: pal.oscuro(cobVerde)),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text('Solicitud #${aInt(d['id'])} enviada',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
              const SizedBox(height: 14),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), boxShadow: _sombra),
                  child: Column(
                    children: [
                      Text('−${cobUsd(monto)}',
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: pal.oscuro(cobAmbar), fontFeatures: const [FontFeature.tabularFigures()])),
                      Text('Factura ${f?.numero ?? ''} · ${c?.nombre ?? ''}', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(donde, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: pal.oscuro(cobTexto), height: 1.45)),
              const SizedBox(height: 6),
              Text('Cobranzas la verificará y, al procesarla, la factura bajará ${cobUsd(monto)}.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: pal.oscuro(cobTexto), height: 1.45)),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.claro(cobLinea)))),
          child: Row(
            children: [
              Expanded(child: _BotonDsc(texto: 'Pedir otro', secundario: true, alTocar: _otro)),
              const SizedBox(width: 10),
              Expanded(child: _BotonDsc(texto: 'Listo', icono: Icons.check_rounded, alTocar: _atras)),
            ],
          ),
        ),
      ],
    );
  }
}

const _sombra = [BoxShadow(color: Color(0x0D0F172A), blurRadius: 2, offset: Offset(0, 1)), BoxShadow(color: Color(0x0F0F172A), blurRadius: 14, offset: Offset(0, 4))];

// ── Piezas ──

/// El botón de la herramienta (`.dsc-btn`): el azul, el secundario con borde, el chico, y el de solo icono.
class _BotonDsc extends StatelessWidget {
  const _BotonDsc({this.texto, this.icono, required this.alTocar, this.secundario = false, this.extra, this.chico = false, this.cargando = false, this.etiqueta});

  final String? texto;
  final IconData? icono;
  final VoidCallback? alTocar;
  final bool secundario;
  final String? extra;
  final bool chico;
  final bool cargando;

  /// Lo que dice el lector de pantalla cuando el botón es solo un icono.
  final String? etiqueta;

  @override
  Widget build(BuildContext context) {
    final apagado = alTocar == null && !cargando;
    final fondo = apagado ? const Color(0xFFD9DFE8) : (secundario ? Colors.white : cobAzul);
    final letra = apagado ? const Color(0xFF76839A) : (secundario ? cobAzul : Colors.white);
    final t = texto;
    return Semantics(
      button: true,
      label: t == null ? etiqueta : null,
      child: Material(
        color: pal.claro(fondo),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(chico ? 12 : 14),
          side: secundario && !apagado ? BorderSide(color: pal.claro(cobLineaF), width: 1.5) : BorderSide.none,
        ),
        elevation: !apagado && !secundario ? 2 : 0,
        shadowColor: const Color(0x4D00286A),
        child: InkWell(
          borderRadius: BorderRadius.circular(chico ? 12 : 14),
          onTap: cargando ? null : alTocar,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: chico ? 44 : 50, minWidth: chico ? 44 : 50),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: t == null ? 12 : (chico ? 14 : 18)),
              // Suelto en una fila («Aplicar») no tiene ancho tope, y ahí un `Flexible` revienta: solo cuando lo hay.
              child: LayoutBuilder(builder: (context, caja) {
                final rotulo = t == null
                    ? null
                    : Text(t, textAlign: TextAlign.center, style: TextStyle(fontSize: chico ? 14.5 : 16, fontWeight: FontWeight.w700, color: pal.oscuro(letra)));
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (cargando)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5, color: pal.oscuro(letra))),
                      )
                    else if (icono != null) ...[
                      Icon(icono, color: pal.oscuro(letra), size: 20),
                      if (rotulo != null) const SizedBox(width: 8),
                    ],
                    if (rotulo != null) caja.hasBoundedWidth ? Flexible(child: rotulo) : rotulo,
                    if (extra != null) ...[
                      const SizedBox(width: 12),
                      Container(width: 1, height: 22, color: pal.claro(const Color(0x47FFFFFF))),
                      const SizedBox(width: 12),
                      Text(extra!, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.oscuro(letra), fontFeatures: const [FontFeature.tabularFigures()])),
                    ],
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// La tarjeta blanca con sus filas separadas (`.dsc-lista`).
class _Lista extends StatelessWidget {
  const _Lista({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), boxShadow: _sombra),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, color: pal.claro(cobLinea)),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto, {this.arriba = 6});

  final String texto;
  final double arriba;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(2, arriba, 2, 8),
      child: Text(texto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobTexto))),
    );
  }
}

class _Cargando extends StatelessWidget {
  const _Cargando(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5)),
          const SizedBox(width: 10),
          Expanded(child: Text(texto, style: TextStyle(fontSize: 14, color: pal.oscuro(cobSuave)))),
        ],
      ),
    );
  }
}

/// Vacío o error, con su dibujo y un botón (`.dsc-vacio`).
class _Vacio extends StatelessWidget {
  const _Vacio({required this.icono, required this.texto, this.boton, this.rojo = false});

  final IconData icono;
  final String texto;
  final Widget? boton;
  final bool rojo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 34, 10, 10),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: pal.claro(rojo ? cobRojoT : cobAzulT), borderRadius: BorderRadius.circular(22)),
            child: Icon(icono, size: 34, color: pal.oscuro(rojo ? cobRojo : cobAzul)),
          ),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: pal.oscuro(cobTexto), height: 1.45)),
          ),
          if (boton != null) ...[const SizedBox(height: 14), boton!],
        ],
      ),
    );
  }
}

/// Una pastilla de la factura (`.dsc-chip`): `gris`, `rojo`, `ambar`, `verde` o `azul`.
class _Chip extends StatelessWidget {
  const _Chip(this.texto, {this.icono, this.tono = 'gris'});

  final String texto;
  final IconData? icono;
  final String tono;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = switch (tono) {
      'rojo' => (cobRojoT, cobRojo),
      'ambar' => (cobAmbarT, cobAmbar),
      'verde' => (cobVerdeT, cobVerde),
      'azul' => (cobAzulT, cobAzul),
      _ => (const Color(0xFFEEF1F5), cobSuave),
    };
    final t = Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: pal.oscuro(letra)));
    // Sin icono, el texto solo: así vale también suelto en una fila («Al día»), donde un `Flexible` no tiene tope.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(999)),
      child: icono == null
          ? t
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icono, size: 13, color: pal.oscuro(letra)),
                const SizedBox(width: 4),
                Flexible(child: t),
              ],
            ),
    );
  }
}

/// Un aviso de color con su icono (`.dsc-aviso`): `ambar`, `rojo` o `azul`.
class _Aviso extends StatelessWidget {
  const _Aviso({required this.texto, required this.tono, required this.icono});

  final String texto;
  final String tono;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = switch (tono) {
      'rojo' => (cobRojoT, cobRojo),
      'azul' => (cobAzulT, cobAzul),
      _ => (cobAmbarT, cobAmbar),
    };
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icono, size: 18, color: pal.oscuro(letra))),
          const SizedBox(width: 10),
          Expanded(child: Text(texto, style: TextStyle(fontSize: 14, height: 1.4, color: pal.oscuro(letra)))),
        ],
      ),
    );
  }
}

/// El control de pestañas (`.dsc-seg`): el filtro de las facturas y el tipo de descuento.
class _Seg extends StatelessWidget {
  const _Seg({required this.opciones, required this.actual, required this.alElegir});

  /// [tono]: el color del número de la elegida (el rojo de «Vencidas»; si no, el azul).
  final List<({String clave, String texto, IconData? icono, int? numero, Color? tono, bool puede})> opciones;
  final String actual;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: pal.claro(const Color(0xFFE7EBF2)), borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          for (final o in opciones)
            Expanded(
              child: Semantics(
                button: true,
                selected: o.clave == actual,
                enabled: o.puede,
                child: Opacity(
                  opacity: o.puede ? 1 : 0.45,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: o.puede && o.clave != actual ? () => alElegir(o.clave) : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: o.clave == actual ? pal.tarjeta : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: o.clave == actual ? const [BoxShadow(color: Color(0x140F172A), blurRadius: 8, offset: Offset(0, 2))] : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (o.icono != null) ...[Icon(o.icono, size: 16, color: pal.oscuro(o.clave == actual ? cobAzul : cobTexto)), const SizedBox(width: 6)],
                          Flexible(
                            child: Text(o.texto,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(o.clave == actual ? cobAzul : cobTexto))),
                          ),
                          if (o.numero != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              constraints: const BoxConstraints(minWidth: 20),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: o.clave == actual ? (o.tono ?? cobAzul) : const Color(0x140F172A),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text('${o.numero}',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: o.clave == actual ? Colors.white : pal.oscuro(cobTexto),
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  )),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Un cliente de la cartera (`.dsc-cliente`): sus iniciales, el nombre, la empresa y el vendedor, y lo que debe.
class _ClienteDsc extends StatelessWidget {
  const _ClienteDsc({required this.c, required this.abriendo, required this.alTocar});

  final ClienteCobro c;
  final bool abriendo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final sub = [c.empresa, if (c.vendedor.isNotEmpty) 'Vend. ${c.vendedor}'].where((x) => x.isNotEmpty).join(' · ');
    return Opacity(
      opacity: abriendo ? 0.6 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  margin: const EdgeInsets.only(top: 1),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: pal.claro(cobAzulT), shape: BoxShape.circle),
                  child: Text(inicialesDe(c.nombre), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(cobAzul))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: pal.oscuro(cobTinta))),
                      if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                c.deuda > 0.009
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(cobUsd(c.deuda), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()])),
                          Text('debe', style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave))),
                        ],
                      )
                    : const _Chip('Al día', tono: 'verde'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Una factura con saldo (`.dsc-fac`): el número, de cuándo y cuándo vence, el saldo, y sus marcas.
class _FacturaDsc extends StatelessWidget {
  const _FacturaDsc({required this.f, required this.abriendo, required this.alTocar});

  final FacturaDescuento f;
  final bool abriendo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final emitida = fechaDescuento(f.fecha);
    final vence = fechaDescuento(f.vence);
    final sub = [if (emitida.isNotEmpty) 'Del $emitida', if (vence.isNotEmpty) 'vence $vence'].join(' · ');
    final chips = <Widget>[
      if (f.vencida) _Chip('Vencida · ${f.diasVencida} ${f.diasVencida == 1 ? 'día' : 'días'}', icono: Icons.schedule_rounded, tono: 'rojo'),
      if (f.valery) const _Chip('Valery', icono: Icons.archive_rounded, tono: 'azul'),
      if (!f.conLineas) const _Chip('Sin productos'),
      if (f.descPendiente > 0) _Chip('${cobUsd(f.descPendiente)} en descuento por revisar', icono: Icons.sell_rounded, tono: 'ambar'),
      if (f.yaReportado > 0) _Chip('${cobUsd(f.yaReportado)} en cobros por revisar'),
      if (f.ambigua) const _Chip('Número repetido: pídelo desde CxC2', tono: 'rojo'),
    ];
    return Opacity(
      opacity: f.ambigua || abriendo ? 0.6 : 1,
      child: Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.claro(cobLinea), width: 1.5)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: f.ambigua ? null : alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(f.numero, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta))),
                          if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(cobUsd(f.saldo), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()])),
                        Text('de ${cobUsd(f.total)}', style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave), fontFeatures: const [FontFeature.tabularFigures()])),
                      ],
                    ),
                  ],
                ),
                if (chips.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: chips)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lo de arriba de la factura elegida (`.dsc-resumen`): título, valor y si es la fila grande (el saldo).
class _Resumen extends StatelessWidget {
  const _Resumen({required this.filas});

  final List<(String, String, bool)> filas;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), boxShadow: _sombra),
      child: Column(
        children: [
          for (var i = 0; i < filas.length; i++) ...[
            if (i > 0) Divider(height: 1, color: pal.claro(cobLinea)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(filas[i].$1, style: TextStyle(fontSize: 14.5, color: pal.oscuro(cobSuave))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      filas[i].$2,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: filas[i].$3 ? 18 : 14.5,
                        fontWeight: filas[i].$3 ? FontWeight.w700 : FontWeight.w600,
                        color: pal.oscuro(cobTinta),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// La factura entera, como «Movimientos de la factura» del modal de CxC2 (`facturaCompleta` de la web): sus datos y
/// sus notas, lo que compró y sus movimientos. Se pliega, y este teléfono lo recuerda.
class _FacturaCompleta extends StatelessWidget {
  const _FacturaCompleta({required this.c, required this.clienteNombre, required this.valery, required this.abierta, required this.alPlegar});

  final Map<String, dynamic> c;
  final String clienteNombre;
  final bool valery;
  final bool abierta;
  final VoidCallback alPlegar;

  @override
  Widget build(BuildContext context) {
    final d = aMapa(c['factura']);
    final lineas = aListaDeMapas(c['lineas']);
    final movs = aListaDeMapas(c['movimientos']);
    final resumen = '${lineas.isEmpty ? 'sin productos' : '${lineas.length} ${lineas.length == 1 ? 'producto' : 'productos'}'}'
        ' · ${movs.length} ${movs.length == 1 ? 'movimiento' : 'movimientos'}';
    final cliente = aTexto(d['cliente']).trim().isNotEmpty ? aTexto(d['cliente']).trim() : clienteNombre;
    final datos = <(String, String, bool)>[
      ('Cliente', cliente, true),
      ('Fecha', fechaDescuento(aTexto(d['fecha'])), false),
      ('Vendedor', aTexto(d['vendedor']).trim(), false),
      ('Ubicación', aTexto(d['ubicacion']).trim(), false),
      ('Crédito', aTexto(d['credito']).trim(), false),
      ('Registró', aTexto(d['creador']).trim(), false),
    ].where((x) => x.$2.isNotEmpty).toList();
    final notas = aTexto(d['notas']).trim();
    final interna = aTexto(d['nota_interna']).trim();
    // El desglose que no está en la tarjeta de arriba. Sin descuento, impuesto, envío ni devolución, el subtotal es el
    // total: no se repite.
    final extras = <(String, double)>[
      ('Descuento', -aNum(d['descuento'])),
      ('Impuesto', aNum(d['impuesto'])),
      ('Envío', aNum(d['envio'])),
      ('Devuelto', aNum(d['devuelto'])),
    ].where((x) => x.$2.abs() > 0.004).toList();
    final desglose = extras.isEmpty ? const <(String, double)>[] : [('Subtotal', aNum(d['subtotal'])), ...extras];
    final suave = TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave));
    final linea = Divider(height: 1, color: pal.claro(cobLinea));

    return Container(
      margin: const EdgeInsets.only(top: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), boxShadow: _sombra),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: alPlegar,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Icon(Icons.receipt_long_rounded, size: 20, color: pal.oscuro(cobAzul)),
                      const SizedBox(width: 10),
                      Text('La factura', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta))),
                      const SizedBox(width: 10),
                      Expanded(child: Text(resumen, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave)))),
                      AnimatedRotation(
                        turns: abierta ? 0.5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(Icons.expand_more_rounded, color: pal.oscuro(cobSuave)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (abierta) ...[
            linea,
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(builder: (context, caja) {
                    final media = (caja.maxWidth - 14) / 2;
                    return Wrap(
                      spacing: 14,
                      runSpacing: 10,
                      children: [
                        for (final x in datos)
                          SizedBox(
                            width: x.$3 ? caja.maxWidth : media,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(x.$1, style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave))),
                                Text(x.$2, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta))),
                              ],
                            ),
                          ),
                      ],
                    );
                  }),
                  if (notas.isNotEmpty) _NotaFactura(icono: Icons.notes_rounded, texto: notas),
                  if (interna.isNotEmpty) _NotaFactura(icono: Icons.lock_rounded, texto: interna, interna: true),
                ],
              ),
            ),
            linea,
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _TituloSeccion(icono: Icons.inventory_2_rounded, texto: 'Lo que compró', numero: lineas.isEmpty ? null : lineas.length),
                  if (lineas.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 4),
                      child: Text(
                        valery ? 'Esta factura no tiene detalle de productos: viene de la migración de Valery.' : 'Esta factura no tiene productos cargados.',
                        style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave)),
                      ),
                    )
                  else
                    for (var i = 0; i < lineas.length; i++) ...[
                      if (i > 0) linea,
                      _ProductoFactura(l: lineas[i], suave: suave),
                    ],
                ],
              ),
            ),
            linea,
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _TituloSeccion(icono: Icons.schedule_rounded, texto: 'Movimientos'),
                  if (movs.isEmpty)
                    Padding(padding: const EdgeInsets.only(top: 8, bottom: 2), child: Text('Sin movimientos.', style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))))
                  else
                    for (var i = 0; i < movs.length; i++) ...[
                      if (i > 0) linea,
                      _MovimientoFactura(m: movs[i], suave: suave),
                    ],
                  if (desglose.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Divider(height: 1, color: pal.claro(cobLineaF)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 14,
                      runSpacing: 4,
                      children: [
                        for (final x in desglose)
                          Text.rich(TextSpan(style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave)), children: [
                            TextSpan(text: '${x.$1} '),
                            TextSpan(
                              text: '${x.$2 < 0 ? '−' : ''}${cobUsd(x.$2.abs())}',
                              style: TextStyle(color: pal.oscuro(cobTinta), fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                          ])),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TituloSeccion extends StatelessWidget {
  const _TituloSeccion({required this.icono, required this.texto, this.numero});

  final IconData icono;
  final String texto;
  final int? numero;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Icon(icono, size: 16, color: pal.oscuro(cobSuave)),
          const SizedBox(width: 6),
          Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(cobTexto))),
          if (numero != null) Text(' ($numero)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: pal.oscuro(cobSuave))),
        ],
      ),
    );
  }
}

class _NotaFactura extends StatelessWidget {
  const _NotaFactura({required this.icono, required this.texto, this.interna = false});

  final IconData icono;
  final String texto;
  final bool interna;

  @override
  Widget build(BuildContext context) {
    final estilo = TextStyle(fontSize: 13.5, height: 1.4, color: pal.oscuro(cobTexto));
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: pal.claro(cobFondo), borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icono, size: 16, color: pal.oscuro(cobSuave))),
          const SizedBox(width: 8),
          Expanded(
            child: interna
                ? Text.rich(TextSpan(style: estilo, children: [
                    const TextSpan(text: 'Interna: ', style: TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: texto),
                  ]))
                : Text(texto, style: estilo),
          ),
        ],
      ),
    );
  }
}

/// Un producto de «Lo que compró»: código, cantidad × precio y el descuento que ya trae.
class _ProductoFactura extends StatelessWidget {
  const _ProductoFactura({required this.l, required this.suave});

  final Map<String, dynamic> l;
  final TextStyle suave;

  @override
  Widget build(BuildContext context) {
    final codigo = aTexto(l['codigo']).trim();
    final unidad = aTexto(l['unidad']).trim();
    final descuento = aNum(l['descuento']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(aTexto(l['producto']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: pal.oscuro(cobTinta))),
                Text.rich(TextSpan(style: suave, children: [
                  TextSpan(text: '${codigo.isNotEmpty ? '$codigo · ' : ''}${cantidad(l['cantidad'])}${unidad.isNotEmpty ? ' $unidad' : ''} × ${cobUsd(aNum(l['precio']))}'),
                  if (descuento > 0) TextSpan(text: ' · dto −${cobUsd(descuento)}', style: TextStyle(color: pal.oscuro(cobAmbar))),
                ])),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(cobUsd(aNum(l['subtotal'])), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }
}

/// Un movimiento de la factura: lo que baja la deuda en verde con «−», lo que la sube en rojo con «+».
class _MovimientoFactura extends StatelessWidget {
  const _MovimientoFactura({required this.m, required this.suave});

  final Map<String, dynamic> m;
  final TextStyle suave;

  @override
  Widget build(BuildContext context) {
    final signo = aInt(m['signo']);
    final monto = aNum(m['monto']).abs();
    final detalle = aTexto(m['detalle']).trim();
    final color = signo < 0 ? cobVerde : (signo > 0 ? cobRojo : cobTinta);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 80, child: Text(fechaDescuento(aTexto(m['fecha'])), style: suave.copyWith(fontFeatures: const [FontFeature.tabularFigures()]))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(aTexto(m['titulo']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: pal.oscuro(cobTinta))),
                if (detalle.isNotEmpty) Text(detalle, style: suave),
              ],
            ),
          ),
          if (monto > 0) ...[
            const SizedBox(width: 10),
            Text('${signo < 0 ? '−' : (signo > 0 ? '+' : '')}${cobUsd(monto)}',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(color), fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ],
      ),
    );
  }
}

/// Un sexto decimal no entra en el % general: se queda lo tecleado hasta el quinto, sin redondear (como la web).
class _HastaCincoDecimales extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue antes, TextEditingValue ahora) {
    final dec = RegExp(r'[.,](\d*)').firstMatch(ahora.text);
    return dec != null && dec.group(1)!.length > pctDecimales ? antes : ahora;
  }
}

/// La caja de un % o de un monto (`.dsc-caja`): el número a la derecha y su unidad; en rojo si no vale.
class _CajaNumero extends StatelessWidget {
  const _CajaNumero({
    required this.controller,
    required this.unidad,
    required this.hint,
    this.unidadDetras = false,
    this.mal = false,
    this.mini = false,
    this.alCambiar,
    this.formatos,
  });

  final TextEditingController controller;
  final String unidad;
  final String hint;
  final bool unidadDetras;
  final bool mal;
  final bool mini;
  final ValueChanged<String>? alCambiar;
  final List<TextInputFormatter>? formatos;

  @override
  Widget build(BuildContext context) {
    final u = Text(unidad, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.oscuro(cobSuave)));
    return Container(
      height: mini ? 46 : 64,
      padding: EdgeInsets.symmetric(horizontal: mini ? 10 : 14),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(mini ? 12 : 16),
        border: Border.all(color: mal ? pal.oscuro(cobRojo) : pal.claro(cobLinea), width: mal ? 2 : 1.5),
      ),
      child: Row(
        children: [
          if (!unidadDetras) ...[u, const SizedBox(width: 8)],
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: formatos,
              textAlign: TextAlign.right,
              onChanged: alCambiar,
              style: TextStyle(fontSize: mini ? 18 : 26, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()]),
              decoration: InputDecoration(border: InputBorder.none, isDense: true, hintText: hint, hintStyle: TextStyle(color: pal.oscuro(const Color(0xFFA6B0BF)))),
            ),
          ),
          if (unidadDetras) ...[const SizedBox(width: 8), u],
        ],
      ),
    );
  }
}

/// «Descuento del día: N %» (`.dsc-sugerido`): lo vuelve a poner; marcado si es el que está.
class _Sugerido extends StatelessWidget {
  const _Sugerido({required this.texto, required this.puesto, required this.alTocar});

  final String texto;
  final bool puesto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.claro(cobVerdeT),
      shape: StadiumBorder(side: puesto ? BorderSide(color: pal.oscuro(cobVerde), width: 1.5) : BorderSide.none),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.percent_rounded, size: 17, color: pal.oscuro(cobVerde)),
                const SizedBox(width: 8),
                // Flexible: con la letra grande del teléfono, el texto se parte en vez de salirse de la pastilla.
                Flexible(child: Text(texto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobVerde)))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// El total de la tabla por producto: «Descuento» y «Saldo al procesarlo».
class _Total extends StatelessWidget {
  const _Total({required this.titulo, required this.valor, this.derecha = false});

  final String titulo;
  final String valor;
  final bool derecha;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: derecha ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(titulo, style: TextStyle(fontSize: 14, color: pal.oscuro(cobSuave))),
        Text(valor, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()])),
      ],
    );
  }
}

/// El sello de la solicitud (`.dsc-sello`): un descuento no es un pago.
class _Sello extends StatelessWidget {
  const _Sello();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
      decoration: BoxDecoration(color: pal.claro(cobAmbarT), borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.sell_rounded, size: 15, color: pal.oscuro(cobAmbar)),
          const SizedBox(width: 6),
          // Flexible, como la pastilla del día: con la letra grande se parte en vez de salirse.
          Flexible(child: Text('Descuento · no es un pago', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(cobAmbar)))),
        ],
      ),
    );
  }
}

/// Una fila de «Factura / Saldo hoy / Al procesarlo» del recibo.
class _FilaDato extends StatelessWidget {
  const _FilaDato(this.titulo, this.valor, {this.ultima = false});

  final String titulo;
  final String valor;
  final bool ultima;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(border: ultima ? null : Border(bottom: BorderSide(color: pal.claro(cobLinea)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 128, child: Text(titulo, style: TextStyle(fontSize: 14.5, color: pal.oscuro(cobSuave)))),
          Expanded(
            child: Text(valor,
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta), fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ],
      ),
    );
  }
}
