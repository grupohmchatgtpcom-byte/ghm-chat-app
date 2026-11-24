import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/egresos_estado.dart';
import '../modelos/egresos.dart';
import '../modelos/fichas.dart' show bolivares, urlDelSitio, usd;
import '../modelos/mensaje.dart' show formatoMonto;
import '../ui/abrir_archivo.dart' show abrirEnlace;
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart' show FotoDeRed, avisoCorto;
import '../ui/galeria_soportes.dart';
import '../ui/tareas_comun.dart';
import 'comentarios.dart';

// «Egresos por aprobar» de Mi panel (app 0.9.45, 20 nov 2026, `App\Gastos\AprobacionEgresos`). Es la página del teléfono de
// la web (`chat/egresos_aprobar.blade.php`) en nativo, con su orden y sus textos, y el mundo de Tareas y Observaciones:
//  - Tres pestañas: Por aprobar (los más viejos primero), Rechazados y Aprobados (lo último primero), agrupadas por día con
//    lo que suma cada uno en $.
//  - El color hace UN trabajo, el estado: ámbar lo que espera, verde lo aprobado, rojo lo rechazado.
//  - En la hoja de un egreso, arriba el monto (Bs y, debajo, el $) y luego el soporte en grande: se comparan sin desplazarse.
//    Rechazar pide su motivo ahí mismo; aprobar pasa solo al siguiente que espera.

({Color tono, Color velo}) tonoDeEgreso(String estado) => switch (estado) {
      'aprobado' => (tono: tVerde, velo: tVerdeVelo),
      'rechazado' => (tono: tRojo, velo: tRojoVelo),
      _ => (tono: tAmbar, velo: tAmbarVelo),
    };

IconData _iconoDe(String estado) => switch (estado) {
      'aprobado' => Icons.check_rounded,
      'rechazado' => Icons.block_rounded,
      _ => Icons.schedule_rounded,
    };

class EgresosPantalla extends StatefulWidget {
  const EgresosPantalla({super.key, required this.api, this.estado, this.hoy});

  final Api api;

  /// Solo para las pruebas: el estado ya armado.
  final EgresosEstado? estado;

  /// Solo para las pruebas: el día de «Hoy» y «Ayer».
  final DateTime? hoy;

  @override
  State<EgresosPantalla> createState() => _EgresosPantallaState();
}

class _EgresosPantallaState extends State<EgresosPantalla> {
  late final EgresosEstado _e = widget.estado ?? EgresosEstado(widget.api);
  final _buscar = TextEditingController();

  @override
  void initState() {
    super.initState();
    _buscar.text = _e.q;
    _e.addListener(_alCambiar);
    if (_e.datos == null) _e.cargar();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    if (widget.estado == null) _e.dispose();
    _buscar.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (!mounted) return;
    // Al cambiar de pestaña el buscador se vacía (`verVista`).
    if (_buscar.text != _e.q) _buscar.text = _e.q;
    setState(() {});
  }

  Future<void> _ver(Egreso eg) async {
    final msg = await abrirEgreso(context, _e, eg.id);
    if (msg != null && mounted) avisoCorto(context, msg);
  }

  DateTime get _hoy => widget.hoy ?? DateTime.now();

  @override
  Widget build(BuildContext context) {
    final d = _e.datos;
    final ancho = MediaQuery.sizeOf(context).width;
    final lado = math.max(16.0, (ancho - 640) / 2 + 16);
    return Scaffold(
      backgroundColor: tSuelo,
      appBar: AppBar(
        backgroundColor: tSuelo,
        foregroundColor: tTinta,
        surfaceTintColor: Colors.transparent,
        title: const Text('Egresos por aprobar'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Column(
            children: [
              Padding(padding: EdgeInsets.fromLTRB(lado, 2, lado, 10), child: _Segmento(e: _e)),
              SizedBox(height: 2, child: _e.cargando && d != null ? const LinearProgressIndicator(minHeight: 2) : null),
            ],
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => _e.cargar(silencio: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(lado, 6, lado, 32 + MediaQuery.paddingOf(context).bottom),
          children: d == null
              ? [
                  if (_e.error != null)
                    VacioTareas(
                      key: const ValueKey('egr_error'),
                      icono: Icons.cloud_off_rounded,
                      azul: true,
                      titulo: 'No se pudo cargar',
                      texto: _e.error!,
                      accion: BotonTarea(texto: 'Reintentar', icono: Icons.refresh_rounded, estilo: EstiloBoton.claro, alTocar: _e.cargar),
                    )
                  else
                    const _Esqueleto(),
                ]
              : _lista(d),
        ),
      ),
    );
  }

  List<Widget> _lista(DatosEgresos d) {
    final vista = _e.vista;
    final todos = d.egresos;
    final lista = _e.filtrados;
    final arriba = <Widget>[
      if (vista == 'por_aprobar' && todos.isNotEmpty) ...[_Pulso(d: d), const SizedBox(height: 16)],
      if (vista == 'rechazado' && todos.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
          child: Text('Siguen en el flujo hasta que quien los registró los corrija o los elimine. Al corregirlos vuelven a «Por aprobar».',
              style: TextStyle(fontSize: 13.5, height: 1.4, color: tGris)),
        ),
      ],
      if (todos.length > 6 || _e.q.isNotEmpty) ...[_buscador(), const SizedBox(height: 16)],
    ];
    if (todos.isEmpty) return [...arriba, _vacio(d)];
    if (lista.isEmpty) {
      return [
        ...arriba,
        VacioTareas(
          key: const ValueKey('egr_sin_resultado'),
          icono: Icons.search_rounded,
          azul: true,
          titulo: 'Nada con esa búsqueda',
          texto: 'Prueba con otra palabra: la descripción, la referencia, el número o quién lo registró.',
          accion: BotonTarea(
            texto: 'Borrar la búsqueda',
            estilo: EstiloBoton.claro,
            alTocar: () {
              _buscar.clear();
              _e.buscar('');
            },
          ),
        ),
      ];
    }
    return [
      ...arriba,
      for (final g in porDiaEgresos(lista)) _Dia(titulo: diaLargoEgresos(g.dia, _hoy), iso: g.dia, egresos: g.egresos, suma: g.usd, vista: vista, alTocar: _ver),
      if (d.hayMas)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
          child: Text('Se ven los ${d.tope} primeros. Busca para encontrar otro.',
              key: const ValueKey('egr_tope'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: tGris2)),
        ),
    ];
  }

  Widget _vacio(DatosEgresos d) {
    final (icono, titulo, texto) = switch (_e.vista) {
      'rechazado' => (Icons.check_rounded, 'Ningún rechazado', 'Lo que se rechace queda aquí hasta que lo corrijan o lo eliminen.'),
      'aprobado' => (Icons.receipt_long_rounded, 'Todavía nada aprobado', 'Lo que se apruebe aparece aquí, lo más reciente primero.'),
      _ => (
          Icons.check_rounded,
          'Nada por aprobar',
          [
            'Cuando se registre un egreso a mano, aparece aquí.',
            if (d.aprobadosHoy > 0) 'Hoy se ${d.aprobadosHoy == 1 ? 'aprobó 1' : 'aprobaron ${d.aprobadosHoy}'}.',
          ].join('\n'),
        ),
    };
    return VacioTareas(key: const ValueKey('egr_vacio'), icono: icono, azul: _e.vista == 'aprobado', titulo: titulo, texto: texto);
  }

  Widget _buscador() {
    return TextField(
      key: const ValueKey('egr_buscar'),
      controller: _buscar,
      onChanged: _e.buscar,
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 16, color: tTinta),
      decoration: campoTarea(pista: 'Descripción, referencia o quién', prefijo: Icon(Icons.search_rounded, color: tGris2)).copyWith(
        suffixIcon: _e.q.isEmpty
            ? null
            : IconButton(
                tooltip: 'Borrar búsqueda',
                icon: Icon(Icons.close_rounded, color: tGris2),
                onPressed: () {
                  _buscar.clear();
                  _e.buscar('');
                },
              ),
      ),
    );
  }
}

// ── La cabecera ──

/// Por aprobar | Rechazados | Aprobados, con sus números: el de por aprobar en ámbar y el de rechazados en rojo.
class _Segmento extends StatelessWidget {
  const _Segmento({required this.e});

  final EgresosEstado e;

  @override
  Widget build(BuildContext context) {
    final c = e.cuantos;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: tLinea, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          for (final v in vistasEgresos) ...[
            if (v != vistasEgresos.first) const SizedBox(width: 2),
            // Cada una del ancho de lo que lleva: «Aprobados» no tiene número y le sobra; a 360 dp, a partes iguales,
            // «Por aprobar» y «Rechazados» se cortaban.
            Expanded(
              flex: switch (v) {
                'por_aprobar' || 'rechazado' => 12,
                _ => 9,
              },
              child: _BotonSegmento(
                llave: ValueKey('egr_seg_$v'),
                texto: nombreVistaEgresos[v]!,
                n: switch (v) {
                  'por_aprobar' => c?.porAprobar ?? 0,
                  'rechazado' => c?.rechazados ?? 0,
                  _ => 0,
                },
                tono: v == 'rechazado' ? tRojo : tAmbar,
                elegido: e.vista == v,
                alTocar: () => e.verVista(v),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BotonSegmento extends StatelessWidget {
  const _BotonSegmento({required this.llave, required this.texto, required this.n, required this.tono, required this.elegido, required this.alTocar});

  final Key llave;
  final String texto;
  final int n;
  final Color tono;
  final bool elegido;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: elegido,
      button: true,
      label: n > 0 ? '$texto, $n' : texto,
      excludeSemantics: true,
      child: Material(
        color: elegido ? tPapel : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        elevation: elegido && !pal.nocturno ? 0.6 : 0,
        shadowColor: const Color(0x330F172A),
        child: InkWell(
          key: llave,
          borderRadius: BorderRadius.circular(12),
          onTap: alTocar,
          child: SizedBox(
            height: 42,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(texto,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: elegido ? tTinta : tGris)),
                  ),
                  if (n > 0) ...[
                    const SizedBox(width: 5),
                    Container(
                      constraints: const BoxConstraints(minWidth: 20),
                      height: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: tono, borderRadius: BorderRadius.circular(999)),
                      child: Text('$n',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.nocturno ? pal.fondo : Colors.white, fontFeatures: tTabular)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Lo que espera ──

/// Cuántos esperan, lo que suman en $ y la regla del cierre; los aprobados hoy y, a quien solo mira, quién aprueba.
class _Pulso extends StatelessWidget {
  const _Pulso({required this.d});

  final DatosEgresos d;

  @override
  Widget build(BuildContext context) {
    final n = d.porAprobar;
    final suma = sumaUsdEgresos(d.egresos);
    return Container(
      key: const ValueKey('egr_pulso'),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(24), boxShadow: tSombra, border: tBordeDeNoche),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: '$n ${n == 1 ? 'egreso espera' : 'egresos esperan'} aprobación',
            excludeSemantics: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('$n', style: TextStyle(fontSize: 46, fontWeight: FontWeight.w800, height: 1.05, letterSpacing: -1.5, color: tTinta, fontFeatures: tTabular)),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(n == 1 ? 'egreso espera aprobación' : 'egresos esperan aprobación',
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, height: 1.25, color: tTinta2)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Suman '),
              TextSpan(text: usd(suma), style: TextStyle(fontWeight: FontWeight.w800, color: tTinta, fontFeatures: tTabular)),
              const TextSpan(text: '. El día no se cierra mientras quede alguno.'),
            ]),
            style: TextStyle(fontSize: 14, height: 1.45, color: tGris),
          ),
          if (d.aprobadosHoy > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.check_rounded, size: 17, color: tVerde),
                const SizedBox(width: 7),
                Expanded(
                  child: Text('Hoy se ${d.aprobadosHoy == 1 ? 'aprobó 1' : 'aprobaron ${d.aprobadosHoy}'}.',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.35, color: tVerde)),
                ),
              ],
            ),
          ],
          if (!d.puedeAprobar) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.visibility_outlined, size: 17, color: tGris2),
                const SizedBox(width: 7),
                Expanded(child: Text('Tú los ves; aprueban María, Fabiola o Henry.', style: TextStyle(fontSize: 13.5, height: 1.35, color: tGris2))),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ── Los días y las filas ──

/// Un día: su título («Hoy · Viernes 20 de noviembre»), cuántos y lo que suman, y su lista.
class _Dia extends StatelessWidget {
  const _Dia({required this.titulo, required this.iso, required this.egresos, required this.suma, required this.vista, required this.alTocar});

  final String titulo;
  final String iso;
  final List<Egreso> egresos;

  /// Lo que suman en $.
  final double suma;
  final String vista;
  final void Function(Egreso eg) alTocar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: ValueKey('egr_dia_$iso'),
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Semantics(
              header: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(child: Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: tTinta2, letterSpacing: 0.1))),
                  const SizedBox(width: 8),
                  Text('${egresos.length} · ${usd(suma)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tGris2, fontFeatures: tTabular)),
                ],
              ),
            ),
          ),
          CajaLista(sangria: 72, filas: [for (final eg in egresos) _Fila(eg: eg, vista: vista, alTocar: () => alTocar(eg))]),
        ],
      ),
    );
  }
}

/// Un egreso en la lista: su soporte en miniatura, qué fue y cuánto, la categoría y cómo se pagó, quién y cuándo lo
/// registró y, si ya se decidió, cómo quedó.
class _Fila extends StatelessWidget {
  const _Fila({required this.eg, required this.vista, required this.alTocar});

  final Egreso eg;
  final String vista;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final m = eg.monto;
    final a = eg.aprobacion;
    final t = tonoDeEgreso(eg.estado);
    return Semantics(
      button: true,
      label: '${eg.descripcion}, ${m.uno}${m.dos.isEmpty ? '' : ', ${m.dos}'}, ${eg.texto.isEmpty ? 'por aprobar' : eg.texto}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('egr_fila_${eg.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Miniatura(eg: eg),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // El título a lo ancho y el monto debajo: a la derecha, un monto en Bs dejaba al título en dos palabras.
                    Text(eg.descripcion,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, height: 1.3, color: tTinta)),
                    const SizedBox(height: 3),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '− ${m.uno}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: tTinta)),
                        if (m.dos.isNotEmpty) TextSpan(text: '   ${m.dos}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: tGris2)),
                      ]),
                      style: const TextStyle(height: 1.3, fontFeatures: tTabular),
                    ),
                    if (eg.meta.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(eg.meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.35, color: tGris)),
                    ],
                    const SizedBox(height: 5),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: ['#${eg.id}', eg.registro.isEmpty ? 'Sin usuario' : eg.registro, if (eg.hora.isNotEmpty) eg.hora].join(' · ')),
                        if (eg.esMio)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                              decoration: BoxDecoration(color: tAzulVelo, borderRadius: BorderRadius.circular(999)),
                              child: Text('Tuyo', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: tAzul)),
                            ),
                          ),
                      ]),
                      style: TextStyle(fontSize: 12.5, height: 1.4, color: tGris2, fontFeatures: tTabular),
                    ),
                    if (vista != 'por_aprobar' && a != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(_iconoDe(a.estado), size: 15, color: t.tono)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${eg.texto.isEmpty ? a.label : eg.texto}${a.rechazado && a.nota.isNotEmpty ? ': «${a.nota}»' : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w700, color: t.tono),
                            ),
                          ),
                        ],
                      ),
                    ],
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

/// La primera foto del soporte, o el icono de su PDF o del recibo si no trae; con «+N» si son varios.
class _Miniatura extends StatelessWidget {
  const _Miniatura({required this.eg});

  final Egreso eg;

  @override
  Widget build(BuildContext context) {
    final foto = eg.soportes.where((u) => !esPdf(u)).firstOrNull;
    final icono = Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      color: tHueco,
      child: Icon(
        foto != null ? Icons.image_outlined : (eg.soportes.isEmpty ? Icons.receipt_long_outlined : Icons.picture_as_pdf_outlined),
        size: 22,
        color: tGris2,
      ),
    );
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 48,
            height: 48,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), border: Border.all(color: tLinea)),
            child: foto == null ? icono : FotoDeRed(urlDelSitio(foto), ancho: 48, alto: 48, respaldo: icono),
          ),
          if (eg.soportes.length > 1)
            Positioned(
              right: -5,
              bottom: -5,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: tBoton, borderRadius: BorderRadius.circular(999), border: Border.all(color: tPapel, width: 1.5)),
                child: Text('+${eg.soportes.length - 1}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: tSobreBoton, fontFeatures: tTabular)),
              ),
            ),
        ],
      ),
    );
  }
}

class _Esqueleto extends StatelessWidget {
  const _Esqueleto();

  @override
  Widget build(BuildContext context) {
    Widget hueso(double alto, double radio) => Container(height: alto, decoration: BoxDecoration(color: tLinea, borderRadius: BorderRadius.circular(radio)));
    return ExcludeSemantics(
      child: Column(
        key: const ValueKey('egr_cargando'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [hueso(132, 24), const SizedBox(height: 16), hueso(46, 14), const SizedBox(height: 16), hueso(260, 22)],
      ),
    );
  }
}

// ── La hoja de un egreso ──

/// Abre la hoja del egreso [id]: el monto y el soporte en grande, lo que dice y, a quien aprueba, «Rechazar» y «Aprobar».
/// Aprobar pasa al siguiente que espera; sin otro, se cierra. Devuelve el aviso de lo que se hizo (para la pantalla de
/// debajo), o null.
Future<String?> abrirEgreso(BuildContext context, EgresosEstado e, int id) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    backgroundColor: tPapel,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.94),
    builder: (_) => _HojaEgreso(e: e, id: id),
  );
}

class _HojaEgreso extends StatefulWidget {
  const _HojaEgreso({required this.e, required this.id});

  final EgresosEstado e;
  final int id;

  @override
  State<_HojaEgreso> createState() => _HojaEgresoState();
}

class _HojaEgresoState extends State<_HojaEgreso> {
  late int _id = widget.id;
  final _motivo = TextEditingController();
  final _notaAprobar = TextEditingController();
  final _scroll = ScrollController();
  bool _rechazando = false;
  bool _enviando = false;
  String? _error;

  /// Lo que se acaba de aprobar, encima del siguiente: así se sabe que pasó y que este es otro.
  String? _hecho;

  @override
  void initState() {
    super.initState();
    _motivo.addListener(_alCambiar);
    widget.e.addListener(_alCambiar);
  }

  @override
  void dispose() {
    widget.e.removeListener(_alCambiar);
    _motivo.dispose();
    _notaAprobar.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  String _errorDe(ApiError err, String sinRed) => err.sinRed ? sinRed : err.mensaje;

  Future<void> _aprobar(Egreso eg) async {
    setState(() {
      _enviando = true;
      _error = null;
      _hecho = null;
    });
    try {
      final r = await widget.e.aprobar(eg.id, nota: _notaAprobar.text);
      _notaAprobar.clear();
      if (!mounted) return;
      final sig = r.siguiente;
      if (sig == null || widget.e.porId(sig.id) == null) {
        Navigator.of(context).pop(r.msg);
        return;
      }
      setState(() {
        _id = sig.id;
        _enviando = false;
        _hecho = 'Aprobado el #${eg.id}. Este es el siguiente.';
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } on ApiError catch (err) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _errorDe(err, 'Sin conexión: no se aprobó. Inténtalo otra vez.');
      });
    }
  }

  Future<void> _rechazar(Egreso eg) async {
    final motivo = _motivo.text.trim();
    if (motivo.length < motivoMinEgreso) {
      setState(() => _error = 'Escribe el motivo (al menos $motivoMinEgreso letras).');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final msg = await widget.e.rechazar(eg.id, motivo);
      if (mounted) Navigator.of(context).pop(msg);
    } on ApiError catch (err) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = _errorDe(err, 'Sin conexión: no se guardó. Inténtalo otra vez.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final eg = widget.e.porId(_id);
    if (eg == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        child: Text('Este egreso ya no está en la lista: lo decidió otra persona o lo eliminaron.',
            key: const ValueKey('egr_hoja_ya_no'), style: TextStyle(fontSize: 15, height: 1.4, color: tTinta2)),
      );
    }
    final abajo = MediaQuery.paddingOf(context).bottom;
    final decide = eg.puedeDecidir;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(20, 0, 20, decide ? 16 : 24 + abajo),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                child: KeyedSubtree(
                  key: ValueKey('$_id-$_rechazando'),
                  child: _rechazando && decide ? _formRechazo(eg) : _ver(eg),
                ),
              ),
            ),
          ),
          if (decide)
            Container(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + abajo),
              decoration: BoxDecoration(color: tPapel, border: Border(top: BorderSide(color: tLinea))),
              child: _rechazando
                  ? Row(
                      children: [
                        Expanded(
                          child: BotonTarea(
                            key: const ValueKey('egr_hoja_volver'),
                            texto: 'Volver',
                            estilo: EstiloBoton.claro,
                            alTocar: _enviando
                                ? null
                                : () => setState(() {
                                      _rechazando = false;
                                      _error = null;
                                    }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _BotonLleno(
                            llave: const ValueKey('egr_hoja_confirmar'),
                            texto: 'Rechazar',
                            icono: Icons.block_rounded,
                            color: const Color(0xFFB91C1C),
                            cargando: _enviando,
                            alTocar: () => _rechazar(eg),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(
                          flex: 10,
                          child: BotonTarea(
                            key: const ValueKey('egr_hoja_rechazar'),
                            texto: 'Rechazar',
                            icono: Icons.block_rounded,
                            estilo: EstiloBoton.claro,
                            alTocar: _enviando
                                ? null
                                : () => setState(() {
                                      _rechazando = true;
                                      _error = null;
                                      _hecho = null;
                                    }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 14,
                          child: _BotonLleno(
                            llave: const ValueKey('egr_hoja_aprobar'),
                            texto: 'Aprobar',
                            icono: Icons.check_rounded,
                            color: const Color(0xFF15803D),
                            cargando: _enviando,
                            alTocar: () => _aprobar(eg),
                          ),
                        ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }

  Widget _ver(Egreso eg) {
    final m = eg.monto;
    final a = eg.aprobacion;
    final t = tonoDeEgreso(eg.estado);
    final soportes = [
      for (final u in eg.soportes)
        Soporte(
          imagen: esPdf(u) ? null : NetworkImage(urlDelSitio(u)),
          pdf: esPdf(u),
          alAbrirAparte: () => abrirEnlace(context, urlDelSitio(u)),
        ),
    ];
    final datos = <(String, String)>[
      ('Fecha', [eg.fecha, if (eg.hora.isNotEmpty) 'registrado ${eg.hora}'].where((x) => x.isNotEmpty).join(' · ')),
      ('Categoría', eg.categoria),
      ('Forma de pago', eg.formaPago),
      ('Cuenta', eg.cuenta),
      ('Referencia', eg.referencia),
      ('Beneficiario', eg.beneficiario),
      if (eg.comision > 0) ('Comisión', bolivares(eg.comision)),
      if (eg.tasa > 0) ('Tasa', formatoMonto(eg.tasa)),
      ('Registró', eg.registro),
    ].where((d) => d.$2.isNotEmpty).toList();
    return Column(
      key: ValueKey('egr_hoja_${eg.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hecho != null)
          Container(
            key: const ValueKey('egr_hecho'),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: BoxDecoration(color: tVerdeVelo, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Icon(Icons.check_circle_rounded, size: 18, color: tVerde),
                const SizedBox(width: 8),
                Expanded(child: Text(_hecho!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tVerde))),
              ],
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Sello(texto: a?.label.isNotEmpty == true ? a!.label : 'Por aprobar', tono: t.tono, velo: t.velo),
            _Sello(texto: '${eg.tipo} #${eg.id}', tono: tGris, velo: tSuelo),
            if (eg.esMio) _Sello(texto: 'Lo registraste tú', tono: tAzul, velo: tAzulVelo),
          ],
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(eg.descripcion, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, height: 1.25, color: tTinta)),
        ),
        const SizedBox(height: 10),
        // Primero cuánto, y debajo el soporte en grande: lo que se compara.
        Text('− ${m.uno}',
            key: const ValueKey('egr_hoja_monto'),
            style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, height: 1.1, letterSpacing: -0.6, color: tTinta, fontFeatures: tTabular)),
        if (m.dos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(m.dos, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: tGris, fontFeatures: tTabular)),
          ),
        const SizedBox(height: 14),
        if (soportes.isEmpty)
          Container(
            key: const ValueKey('egr_sin_soporte'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(14), border: Border.all(color: tLinea)),
            child: Row(
              children: [
                Icon(Icons.receipt_long_outlined, size: 20, color: tGris2),
                const SizedBox(width: 10),
                Expanded(child: Text('Este egreso no trae soporte.', style: TextStyle(fontSize: 14.5, color: tGris))),
              ],
            ),
          )
        else
          GaleriaSoportes(soportes: soportes, titulo: 'Soporte'),
        const SizedBox(height: 6),
        if (datos.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(16), border: Border.all(color: tLinea)),
            child: Column(children: [for (final d in datos) _Dato(rotulo: d.$1, valor: d.$2)]),
          ),
        if (eg.observacion.isNotEmpty) ...[
          const SizedBox(height: 14),
          const RotuloTarea('Observación'),
          SelectableText(eg.observacion, style: TextStyle(fontSize: 15, height: 1.45, color: tTinta)),
        ],
        if (eg.puedeDecidir) ...[
          const SizedBox(height: 14),
          const RotuloTarea('Observación al aprobar (opcional)'),
          TextField(
            key: const ValueKey('egr_hoja_nota_aprobar'),
            controller: _notaAprobar,
            minLines: 2,
            maxLines: 4,
            maxLength: motivoMaxEgreso,
            enabled: !_enviando,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(fontSize: 15, height: 1.4, color: tTinta),
            decoration: campoTarea(pista: 'Opcional: nota para quien registró el egreso').copyWith(counterText: ''),
          ),
        ],
        const SizedBox(height: 14),
        BotonTarea(
          key: const ValueKey('egr_hoja_comentar'),
          texto: 'Comentar',
          icono: Icons.chat_bubble_outline_rounded,
          estilo: EstiloBoton.claro,
          alTocar: () => abrirComentarios(
            context,
            widget.e.api,
            tipo: 'gasto',
            id: eg.id,
            titulo: '${eg.tipo} #${eg.id}${eg.descripcion.isEmpty ? '' : ' · ${eg.descripcion}'}',
          ),
        ),
        if (a != null && !a.porAprobar) ...[
          const SizedBox(height: 14),
          Container(
            key: const ValueKey('egr_decision'),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(color: t.velo, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(_iconoDe(a.estado), size: 18, color: t.tono),
                    const SizedBox(width: 6),
                    Flexible(child: Text(eg.texto.isEmpty ? a.label : eg.texto, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: t.tono))),
                  ],
                ),
                if (a.nota.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(a.nota, style: TextStyle(fontSize: 15, height: 1.4, color: tTinta)),
                ],
                if (a.cuando.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(a.cuando, style: TextStyle(fontSize: 12.5, color: tGris, fontFeatures: tTabular)),
                ],
              ],
            ),
          ),
        ],
        if (_error != null) ...[const SizedBox(height: 14), ErrorTarea(_error!)],
      ],
    );
  }

  Widget _formRechazo(Egreso eg) {
    final n = _motivo.text.length;
    return Column(
      key: const ValueKey('egr_form_rechazo'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text('Rechazar el egreso #${eg.id}', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.2, color: tTinta)),
        ),
        const SizedBox(height: 12),
        // Lo que se rechaza, en una línea: no se pierde de vista mientras se escribe.
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(14), border: Border.all(color: tLinea)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(eg.descripcion, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, height: 1.4, color: tTinta2))),
              const SizedBox(width: 10),
              Text('− ${eg.monto.uno}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, height: 1.4, color: tTinta, fontFeatures: tTabular)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const RotuloTarea('Por qué no se aprueba'),
        TextField(
          key: const ValueKey('egr_hoja_motivo'),
          controller: _motivo,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          maxLength: motivoMaxEgreso,
          enabled: !_enviando,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: 16, height: 1.45, color: tTinta),
          decoration: campoTarea(pista: 'Por ejemplo: el soporte no coincide con el monto').copyWith(counterText: ''),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                'Le avisamos a ${eg.registro.isEmpty ? 'quien lo registró' : eg.registro}. El egreso sigue en el flujo: hay que corregirlo o eliminarlo.',
                style: TextStyle(fontSize: 13, height: 1.35, color: tGris),
              ),
            ),
            const SizedBox(width: 12),
            Text('$n / $motivoMaxEgreso', style: TextStyle(fontSize: 12.5, color: tGris2, fontFeatures: tTabular)),
          ],
        ),
        if (_error != null) ...[const SizedBox(height: 12), ErrorTarea(_error!)],
      ],
    );
  }
}

class _Sello extends StatelessWidget {
  const _Sello({required this.texto, required this.tono, required this.velo});

  final String texto;
  final Color tono;
  final Color velo;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(color: velo, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: tono, shape: BoxShape.circle)),
          const SizedBox(width: 7),
          Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: tono)),
        ],
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({required this.rotulo, required this.valor});

  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 108, child: Text(rotulo, style: TextStyle(fontSize: 13.5, height: 1.35, color: tGris))),
          Expanded(child: SelectableText(valor, style: TextStyle(fontSize: 14.5, height: 1.35, fontWeight: FontWeight.w600, color: tTinta))),
        ],
      ),
    );
  }
}

/// Verde para aprobar y rojo para confirmar un rechazo, rellenos: lo que decide se distingue de lo que solo vuelve.
class _BotonLleno extends StatelessWidget {
  const _BotonLleno({required this.llave, required this.texto, required this.icono, required this.color, required this.alTocar, this.cargando = false});

  final Key llave;
  final String texto;
  final IconData icono;
  final Color color;
  final VoidCallback alTocar;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final fondo = pal.nocturno ? pal.oscuro(color) : color;
    final letra = pal.nocturno ? pal.fondo : Colors.white;
    return FilledButton.icon(
      key: llave,
      onPressed: cargando ? null : alTocar,
      style: FilledButton.styleFrom(
        backgroundColor: fondo,
        foregroundColor: letra,
        disabledBackgroundColor: fondo.withValues(alpha: 0.55),
        disabledForegroundColor: letra,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w700),
      ),
      icon: cargando ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: letra)) : Icon(icono, size: 20),
      label: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}
