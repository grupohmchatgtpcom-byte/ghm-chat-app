import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/ritmo.dart' show Ritmo;
import '../estado/bitacora_estado.dart' show TonoControl;
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../pantallas/control_diario.dart' show fechaCorta, fechaLarga;
import 'apariencia.dart';
import 'checkin_piezas.dart' show BotonObservacionCheckin;
import 'ficha_comun.dart' show FotoDeRed;

// Las piezas del «Control diario de vehículo» desde que es la bitácora del día (app 0.9.43, 18 nov 2026): la cabecera,
// el día con ‹ ›, los títulos, los chips, la línea de tiempo, las miniaturas y las hojas de abajo. Los colores son los de
// `checkin_panel.dart` y `control_diario.dart` (el mismo panel desde la 0.9.15) y los tonos, los `data-tono` de la web
// (`chat/checkin_diario_panel.blade.php`). Una sola pieza para la bitácora, «Chequeo del día», «Lavado», «Salidas» y
// «Averías»: la misma fila y la misma hoja se ven igual en las cinco.

/// Los colores del panel, con los nombres de `checkin_panel.dart`. De noche los pasa la paleta (`pal.claro`/`oscuro`).
class ColoresControl {
  const ColoresControl();

  Color get suelo => pal.pantalla(pal.superficie);
  Color get papel => pal.tarjeta;
  Color get tinta => pal.tinta;
  Color get gris => pal.oscuro(const Color(0xFF475569));
  Color get suave => pal.oscuro(const Color(0xFF334155));
  Color get tenue => pal.oscuro(const Color(0xFF94A3B8));
  Color get linea => pal.claro(const Color(0xFFE2E8F0));
  Color get raya => pal.claro(const Color(0xFFF1F5F9));
  Color get hueco => pal.claro(const Color(0xFFF1F5F9));
  Color get acento => pal.oscuro(const Color(0xFF1D4ED8));
  Color get verde => pal.oscuro(const Color(0xFF15803D));
  Color get rojo => pal.oscuro(const Color(0xFFB91C1C));
}

const cv = ColoresControl();

/// El fondo (`velo`), el color del texto o del icono (`tinta`) y, si lo lleva, el anillo (`borde`) de un tono.
({Color velo, Color tinta, Color? borde}) tonoDe(TonoControl t) => switch (t) {
      TonoControl.verde => (velo: pal.claro(const Color(0xFFDCFCE7)), tinta: pal.oscuro(const Color(0xFF15803D)), borde: null),
      TonoControl.ambar => (velo: pal.claro(const Color(0xFFFEF3C7)), tinta: pal.oscuro(const Color(0xFFB45309)), borde: _anillo(const Color(0xFFFCD34D), const Color(0xFFB45309))),
      TonoControl.rojo => (velo: pal.claro(const Color(0xFFFEE2E2)), tinta: pal.oscuro(const Color(0xFFB91C1C)), borde: _anillo(const Color(0xFFFCA5A5), const Color(0xFFB91C1C))),
      TonoControl.azul => (velo: pal.claro(const Color(0xFFDBEAFE)), tinta: pal.oscuro(const Color(0xFF1D4ED8)), borde: _anillo(const Color(0xFF93C5FD), const Color(0xFF1D4ED8))),
      TonoControl.cian => (velo: pal.claro(const Color(0xFFCFFAFE)), tinta: pal.oscuro(const Color(0xFF0E7490)), borde: null),
      TonoControl.gris => (velo: pal.claro(const Color(0xFFF1F5F9)), tinta: pal.oscuro(const Color(0xFF64748B)), borde: null),
      TonoControl.neutro => (velo: pal.claro(const Color(0xFFF1F5F9)), tinta: pal.oscuro(const Color(0xFF334155)), borde: null),
    };

/// El anillo de una tarjeta que llama la atención: de día, el claro de la web (`#fcd34d`, `#fca5a5`); de noche, el color
/// de su texto a media luz. `pal.claro` deja el ámbar encendido y apaga el rojo hasta no verse, y los dos dicen lo mismo.
Color _anillo(Color dia, Color texto) => pal.nocturno ? pal.oscuro(texto).withValues(alpha: 0.6) : dia;

/// Los iconos de la web (sus `<symbol>`), en los de Material: un solo trazo en todo el panel.
IconData iconoControl(String clave) => switch (clave) {
      'check' => Icons.check_rounded,
      'alerta' => Icons.warning_amber_rounded,
      'reloj' => Icons.schedule_rounded,
      'luna' => Icons.dark_mode_outlined,
      'gota' => Icons.water_drop_outlined,
      'llave' => Icons.build_outlined,
      'escudo' => Icons.shield_outlined,
      'salir' => Icons.arrow_forward_rounded,
      'pin' => Icons.place_outlined,
      'copa' => Icons.emoji_events_outlined,
      'historial' => Icons.history_rounded,
      'lista' => Icons.format_list_bulleted_rounded,
      'carro' => Icons.directions_car_outlined,
      _ => Icons.circle_outlined,
    };

// ── Textos ───────────────────────────────────────────────────

/// «Toyota Hilux · AB123CD».
String nombreYPlaca(Map<String, dynamic> v) {
  final n = aTexto(v['nombre']).trim(), p = aTexto(v['placa']).trim();
  return '${n.isEmpty ? 'Vehículo' : n}${p.isEmpty ? '' : ' · $p'}';
}

/// «8:10 am» → («8:10», «am»): la hora grande y su am/pm debajo, como `horaPartes` de la web.
(String, String) horaPartes(String hora) {
  final m = RegExp(r'^(.*?)\s*([ap]\.?\s*m\.?)$', caseSensitive: false).firstMatch(hora.trim());
  return m == null ? (hora.trim(), '') : (m.group(1)!, m.group(2)!);
}

/// Cuánto tardó un lavado: «45 min», «1 h 20 min».
String tardo(int minutos) {
  final m = minutos < 0 ? 0 : minutos;
  return m < 60 ? '$m min' : '${m ~/ 60} h${m % 60 > 0 ? ' ${m % 60} min' : ''}';
}

/// «hoy», «ayer», «hace 5 días» (`haceDias` de la web).
String haceDias(int n) => n <= 0 ? 'hoy' : (n == 1 ? 'ayer' : 'hace $n días');

/// Los días entre dos fechas AAAA-MM-DD (en UTC: sin horas de por medio).
int diasEntre(String desde, String hasta) {
  final a = DateTime.tryParse(desde), b = DateTime.tryParse(hasta);
  if (a == null || b == null) return 0;
  return DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
}

/// «Hoy», «Ayer», «Mañana» o «miércoles 12 nov», contando desde el hoy del servidor.
String diaRelativo(String fecha, String hoy) {
  if (hoy.isNotEmpty) {
    final d = diasEntre(fecha, hoy);
    if (d == 0) return 'Hoy';
    if (d == 1) return 'Ayer';
    if (d == -1) return 'Mañana';
  }
  return fechaLarga(fecha);
}

/// Lo que dice el navegador de días, arriba y abajo: «Hoy» y «martes 18 nov», «Ayer» y «lunes 17 nov», o
/// «miércoles 12 nov» y «hace 6 días».
(String, String) textoDelDia(String fecha, String hoy) {
  if (fecha.isEmpty || fecha == hoy) return ('Hoy', fecha.isEmpty ? '' : fechaLarga(fecha));
  final n = hoy.isEmpty ? 0 : diasEntre(fecha, hoy);
  if (n == 1) return ('Ayer', fechaLarga(fecha));
  return (fechaLarga(fecha), n > 1 ? 'hace $n días' : '');
}

/// La fecha corta con el día de la semana («mié 12 nov», o «hoy»), como `lvFecha` de la web.
String diaCortoConSemana(String fecha, String hoy) {
  if (fecha.isNotEmpty && fecha == hoy) return 'hoy';
  final d = DateTime.tryParse(fecha);
  if (d == null) return fecha;
  const dias = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
  return '${dias[d.weekday - 1]} ${fechaCorta(fecha)}';
}

/// Con la primera letra en mayúscula («Miércoles 12 nov»), para los títulos de día de una lista.
String conMayuscula(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

// ── Piezas ───────────────────────────────────────────────────

/// La cabecera de las pantallas del panel: «atrás», el título y lo que dice debajo (la de `CheckinPanelPantalla`).
class CabeceraControl extends StatelessWidget {
  const CabeceraControl({
    super.key,
    required this.titulo,
    this.sub = '',
    this.alVolver,
    this.api,
    this.mostrarObservacion = true,
  });

  final String titulo;
  final String sub;
  final VoidCallback? alVolver;
  final Api? api;
  final bool mostrarObservacion;

  @override
  Widget build(BuildContext context) => Container(
        color: cv.papel,
        padding: const EdgeInsets.fromLTRB(4, 4, 14, 8),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Volver',
              onPressed: alVolver ?? () => Navigator.of(context).maybePop(),
              icon: Icon(Icons.arrow_back_rounded, color: cv.tinta),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: cv.tinta)),
                  if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: cv.gris)),
                ],
              ),
            ),
            if (mostrarObservacion) ...[const SizedBox(width: 6), BotonObservacionCheckin(api: api)],
          ],
        ),
      );
}

/// El título de una parte de la pantalla, con su cuenta al lado («Lo que pasó  7»). Más aire arriba que abajo.
class TituloControl extends StatelessWidget {
  const TituloControl(this.texto, {super.key, this.cuenta = '', this.arriba = 22});

  final String texto;
  final String cuenta;
  final double arriba;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(2, arriba, 2, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(child: Text(texto, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: cv.tinta, height: 1.25))),
            if (cuenta.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(cuenta, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cv.gris, fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ],
        ),
      );
}

/// Una pastilla de estado (`pf-chip` de la web): el texto en el color de su tono, sobre su velo.
class PastillaControl extends StatelessWidget {
  const PastillaControl(this.texto, this.tono, {super.key});

  final String texto;
  final TonoControl tono;

  @override
  Widget build(BuildContext context) {
    final t = tonoDe(tono == TonoControl.neutro ? TonoControl.gris : tono);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: t.velo, borderRadius: BorderRadius.circular(20)),
      child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta, height: 1.3)),
    );
  }
}

/// Un icono en su caja redondeada, del color de su tono (`.cv-f-ico`, `.cv-fila-ico`, `.dv-ico` de la web).
class IconoEnCaja extends StatelessWidget {
  const IconoEnCaja(this.icono, this.tono, {super.key, this.lado = 38, this.radio = 12, this.tamanio = 20});

  final IconData icono;
  final TonoControl tono;
  final double lado;
  final double radio;
  final double tamanio;

  @override
  Widget build(BuildContext context) {
    final t = tonoDe(tono);
    return Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: t.velo, borderRadius: BorderRadius.circular(radio)),
      child: Icon(icono, size: tamanio, color: t.tinta),
    );
  }
}

/// Lo que se toca encoge un poco al apretarlo (`:active { transform: scale(.97) }` de la web): confirma el toque antes de
/// que se abra lo suyo, en 140 ms y sin rebote. Con las animaciones del sistema apagadas, no se mueve.
class Apretable extends StatefulWidget {
  const Apretable({
    super.key,
    required this.alTocar,
    required this.child,
    this.escala = 0.97,
    this.radio = 16,
    this.color,
    this.borde,
    this.grosor = 1,
    this.etiqueta,
  });

  final VoidCallback? alTocar;
  final Widget child;
  final double escala;
  final double radio;
  final Color? color;
  final Color? borde;
  final double grosor;

  /// Lo que dice el lector de pantalla en vez de leer todo lo de dentro.
  final String? etiqueta;

  @override
  State<Apretable> createState() => _ApretableState();
}

class _ApretableState extends State<Apretable> {
  bool _abajo = false;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.disableAnimationsOf(context);
    final w = AnimatedScale(
      scale: _abajo && !quieto ? widget.escala : 1,
      duration: quieto ? Duration.zero : const Duration(milliseconds: 140),
      curve: const Cubic(0.23, 1, 0.32, 1),
      child: Material(
        color: widget.color ?? cv.papel,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(widget.radio),
          side: BorderSide(color: widget.borde ?? cv.linea, width: widget.grosor),
        ),
        child: InkWell(
          onTap: widget.alTocar,
          onHighlightChanged: widget.alTocar == null ? null : (v) => setState(() => _abajo = v),
          child: widget.child,
        ),
      ),
    );
    // Todo él es un botón. Con [etiqueta], el lector dice esa en vez de leer lo de dentro.
    final etiqueta = widget.etiqueta;
    return etiqueta == null
        ? Semantics(button: true, child: w)
        : Semantics(button: true, label: etiqueta, onTap: widget.alTocar, excludeSemantics: true, child: w);
  }
}

/// El día que se mira: ‹ el anterior, la fecha (tocarla abre el calendario) y › el siguiente, que no pasa de hoy
/// ([alDespues] null). Con [cargando], una raya fina debajo de la fecha mientras llega lo nuevo.
class NavegadorDeDias extends StatelessWidget {
  const NavegadorDeDias({
    super.key,
    required this.titulo,
    required this.sub,
    required this.alAntes,
    required this.alDespues,
    this.alElegir,
    this.cargando = false,
    this.prefijo = 'dia',
  });

  final String titulo;
  final String sub;
  final VoidCallback? alAntes;
  final VoidCallback? alDespues;
  final VoidCallback? alElegir;
  final bool cargando;

  /// El comienzo de las claves (`<prefijo>_antes`, `_fecha`, `_despues`), para las pruebas.
  final String prefijo;

  Widget _flecha(IconData icono, String nombre, VoidCallback? accion, String clave) => IconButton.outlined(
        key: ValueKey(clave),
        tooltip: nombre,
        onPressed: accion,
        icon: Icon(icono),
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          backgroundColor: cv.papel,
          foregroundColor: cv.tinta,
          disabledBackgroundColor: cv.papel,
          side: BorderSide(color: cv.linea),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );

  @override
  Widget build(BuildContext context) => Row(
        children: [
          _flecha(Icons.chevron_left_rounded, 'Día anterior', alAntes, '${prefijo}_antes'),
          const SizedBox(width: 8),
          Expanded(
            child: Material(
              color: cv.papel,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: cv.linea)),
              child: InkWell(
                key: ValueKey('${prefijo}_fecha'),
                onTap: alElegir,
                child: SizedBox(
                  height: 52,
                  child: Stack(
                    children: [
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: cv.tinta, height: 1.2)),
                              if (sub.isNotEmpty)
                                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cv.gris)),
                            ],
                          ),
                        ),
                      ),
                      if (cargando) const Positioned(left: 14, right: 14, bottom: 0, child: LinearProgressIndicator(minHeight: 2)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _flecha(Icons.chevron_right_rounded, 'Día siguiente', alDespues, '${prefijo}_despues'),
        ],
      );
}

/// Lo que vigila el cambio de día en una pantalla del panel que mira «hoy» (18 nov 2026, como la web): al volver la app
/// al frente después de haber estado oculta (el `visibilitychange` de la web; bajar la cortina de avisos no cuenta) llama a
/// [alVolver], y una vez por minuto a [cadaMinuto], que mira si el reloj del teléfono ya pasó de día. Las dos, solo con la
/// pantalla a la vista —sin otra pantalla ni una hoja encima, [aLaVista]— y la app al frente (`Ritmo`). Se crea en
/// `initState` y se cierra en `dispose` ([cerrar]).
class VigiaDelDia with WidgetsBindingObserver {
  VigiaDelDia({required this.aLaVista, required this.alVolver, required this.cadaMinuto}) {
    WidgetsBinding.instance.addObserver(this);
    _minuto = Timer.periodic(const Duration(minutes: 1), (_) {
      if (Ritmo.instancia.puedePedir && aLaVista()) cadaMinuto();
    });
  }

  final bool Function() aLaVista;
  final VoidCallback alVolver;
  final VoidCallback cadaMinuto;
  late final Timer _minuto;
  bool _oculta = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) _oculta = true;
    if (state != AppLifecycleState.resumed || !_oculta) return;
    _oculta = false;
    if (aLaVista()) alVolver();
  }

  void cerrar() {
    _minuto.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}

/// Los chips de un filtro con la cuenta de cada uno, de varias líneas si no caben, como los períodos del panel: en una
/// fila que se desliza, los últimos quedaban fuera de la pantalla y no se sabía que estaban.
class ChipsDeControl extends StatelessWidget {
  const ChipsDeControl({super.key, required this.opciones, required this.elegida, required this.alElegir, this.prefijo = 'chip'});

  final List<({String clave, String nombre, int n})> opciones;
  final String elegida;
  final void Function(String clave) alElegir;
  final String prefijo;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final o in opciones)
            ChoiceChip(
              key: ValueKey('${prefijo}_${o.clave}'),
              label: Text.rich(TextSpan(children: [
                TextSpan(text: o.nombre),
                if (o.n > 0) TextSpan(text: '  ${o.n}', style: const TextStyle(fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()])),
              ])),
              selected: elegida == o.clave,
              onSelected: (_) => alElegir(o.clave),
              showCheckmark: false,
              labelStyle: TextStyle(fontWeight: FontWeight.w700, color: elegida == o.clave ? Colors.white : cv.tinta),
              selectedColor: cv.acento,
              backgroundColor: cv.papel,
              side: BorderSide(color: elegida == o.clave ? cv.acento : cv.linea),
            ),
        ],
      );
}

/// «Todos los vehículos» o uno, como el filtro de carro de la web.
class SelectorDeCarro extends StatelessWidget {
  const SelectorDeCarro({super.key, required this.vehiculos, required this.valor, required this.alElegir});

  final List<Map<String, dynamic>> vehiculos;
  final int valor;
  final void Function(int vehiculo) alElegir;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: cv.papel, borderRadius: BorderRadius.circular(14), border: Border.all(color: cv.linea)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<int>(
            isExpanded: true,
            value: vehiculos.any((v) => aInt(v['id']) == valor) ? valor : 0,
            items: [
              const DropdownMenuItem(value: 0, child: Text('Todos los vehículos')),
              for (final v in vehiculos)
                DropdownMenuItem(value: aInt(v['id']), child: Text(nombreYPlaca(v), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => alElegir(v ?? 0),
          ),
        ),
      );
}

/// La barra de lo hecho sobre lo que falta, que se llena al llegar los datos.
class BarraDeAvance extends StatelessWidget {
  const BarraDeAvance(this.valor, {super.key});

  final double valor;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: valor.isNaN ? 0 : valor.clamp(0.0, 1.0)),
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300),
          curve: const Cubic(0.23, 1, 0.32, 1),
          builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 8, color: cv.verde, backgroundColor: cv.linea),
        ),
      );
}

/// Una tarjeta blanca con su raya (`.cv-avance`, `.dv-faltan` de la web).
class CajaControl extends StatelessWidget {
  const CajaControl({super.key, required this.child, this.margen = const EdgeInsets.only(bottom: 12)});

  final Widget child;
  final EdgeInsets margen;

  @override
  Widget build(BuildContext context) => Container(
        margin: margen,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: cv.papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: cv.linea)),
        child: child,
      );
}

/// Lo que no hay, explicado: qué saldría aquí y de dónde sale (`.cv-vacio` de la web).
class CajaVacia extends StatelessWidget {
  const CajaVacia({super.key, required this.titulo, this.texto = ''});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
        decoration: BoxDecoration(color: cv.papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: cv.linea)),
        child: Column(
          children: [
            Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: cv.tinta)),
            if (texto.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: cv.gris, height: 1.45)),
            ],
          ],
        ),
      );
}

/// El error de una carga; tocarlo reintenta, y lo dice. Con [conDatos], lo de debajo es de la vez anterior: también lo
/// dice, para que nadie tome por de ahora una lista que no se pudo poner al día.
class ErrorTocable extends StatelessWidget {
  const ErrorTocable(this.texto, {super.key, required this.alTocar, this.conDatos = false});

  final String texto;
  final VoidCallback alTocar;
  final bool conDatos;

  @override
  Widget build(BuildContext context) {
    final reintentar = texto.toLowerCase().contains('reintentar') ? '' : ' Toca para reintentar.';
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: alTocar,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: tonoDe(TonoControl.rojo).velo, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$texto$reintentar', style: TextStyle(color: cv.rojo, fontWeight: FontWeight.w700, height: 1.35)),
              if (conDatos)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text('Lo de abajo es de la última vez que se cargó.', style: TextStyle(fontSize: 12.5, color: cv.rojo, fontWeight: FontWeight.w600, height: 1.35)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// El hueco de algo que está por llegar (`pf-hueso`): la forma de lo que viene, sin girar nada.
class Hueso extends StatelessWidget {
  const Hueso({super.key, this.alto = 72, this.radio = 16});

  final double alto;
  final double radio;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(height: alto, decoration: BoxDecoration(color: cv.linea.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(radio))),
      );
}

/// Unos huecos seguidos, para una lista que está por llegar.
class HuesosDeLista extends StatelessWidget {
  const HuesosDeLista({super.key, this.cuantos = 3, this.alto = 72});

  final int cuantos;
  final double alto;

  @override
  Widget build(BuildContext context) => Column(
        children: [for (var i = 0; i < cuantos; i++) Padding(padding: const EdgeInsets.only(bottom: 10), child: Hueso(alto: alto))],
      );
}

/// Una foto chica (la de una entrada de la bitácora, de una avería). Con [rotulo], abajo dice «Antes» o «Después»
/// (azul). Sin [ancho] ni [alto], llena lo que le den.
class Miniatura extends StatelessWidget {
  const Miniatura(this.url, {super.key, this.ancho, this.alto, this.rotulo = '', this.despues = false, this.radio = 11});

  final String url;
  final double? ancho;
  final double? alto;
  final String rotulo;
  final bool despues;
  final double radio;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radio),
        child: SizedBox(
          width: ancho,
          height: alto,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: cv.linea),
              if (url.isNotEmpty) FotoDeRed(urlDelSitio(url)),
              if (rotulo.isNotEmpty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    color: despues ? const Color(0xFF0369A1) : const Color(0xA80F172A),
                    padding: const EdgeInsets.symmetric(vertical: 1),
                    child: Text(rotulo, textAlign: TextAlign.center, maxLines: 1, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white, height: 1.4)),
                  ),
                ),
            ],
          ),
        ),
      );
}

/// Una entrada de la línea de tiempo (`.cv-ev` de la web): la hora a la izquierda, el nodo de su color sobre la raya que
/// une el día y, a la derecha, la tarjeta con lo que pasó. La última no lleva raya debajo.
class FilaDeLinea extends StatelessWidget {
  const FilaDeLinea({super.key, required this.hora, required this.tono, required this.icono, required this.tarjeta, this.ultima = false});

  final String hora;
  final TonoControl tono;
  final IconData icono;
  final Widget tarjeta;
  final bool ultima;

  @override
  Widget build(BuildContext context) {
    final (h, ap) = horaPartes(hora);
    final t = tonoDe(tono);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 46,
            child: Padding(
              padding: const EdgeInsets.only(top: 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(h, maxLines: 1, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, height: 1.05, color: cv.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                  if (ap.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(ap, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: cv.gris))),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 26,
            child: Column(
              children: [
                const SizedBox(height: 11),
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: t.velo, shape: BoxShape.circle),
                  child: Icon(icono, size: 14, color: t.tinta),
                ),
                if (!ultima) Expanded(child: Container(width: 2, margin: const EdgeInsets.only(top: 4), decoration: BoxDecoration(color: cv.linea, borderRadius: BorderRadius.circular(1)))),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 10), child: tarjeta)),
        ],
      ),
    );
  }
}

/// La tarjeta de una entrada de la línea de tiempo (`.cv-ev-c` de la web): qué pasó en el color de su tono, el carro con
/// su placa, el destino si es una salida, la línea de debajo (quién, cuánto tardó…) y sus fotos a la derecha. Toda ella
/// se toca: abre lo suyo.
class TarjetaDeEvento extends StatelessWidget {
  const TarjetaDeEvento({
    super.key,
    required this.que,
    required this.tono,
    required this.vehiculo,
    required this.alTocar,
    this.destino = '',
    this.linea,
    this.fotos = const [],
  });

  final String que;
  final TonoControl tono;
  final Map<String, dynamic> vehiculo;
  final VoidCallback alTocar;
  final String destino;
  final InlineSpan? linea;
  final List<Widget> fotos;

  @override
  Widget build(BuildContext context) {
    final color = tono == TonoControl.neutro || tono == TonoControl.gris ? cv.gris : tonoDe(tono).tinta;
    final nombre = aTexto(vehiculo['nombre']).trim(), placa = aTexto(vehiculo['placa']).trim();
    return Apretable(
      escala: 0.985,
      alTocar: alTocar,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(que, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color)),
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: nombre.isEmpty ? 'Vehículo' : nombre),
                      if (placa.isNotEmpty) TextSpan(text: '  $placa', style: TextStyle(fontSize: 12, letterSpacing: 0.6, color: cv.suave)),
                    ]),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: cv.tinta, height: 1.25),
                  ),
                  if (destino.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.place_outlined, size: 16, color: cv.acento)),
                          const SizedBox(width: 3),
                          Expanded(child: Text(destino, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: cv.tinta, height: 1.25))),
                        ],
                      ),
                    ),
                  if (linea != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text.rich(linea!, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: cv.gris, height: 1.35)),
                    ),
                ],
              ),
            ),
            if (fotos.isNotEmpty) ...[
              const SizedBox(width: 10),
              for (final (i, f) in fotos.indexed) Padding(padding: EdgeInsets.only(left: i == 0 ? 0 : 4), child: f),
            ],
          ],
        ),
      ),
    );
  }
}

/// Abre una hoja del panel desde abajo, como el detalle de un chequeo (`_verDetalle` de `checkin_panel.dart`): las de
/// fotos ocupan casi toda la pantalla ([alta]); las cortas miden lo que lleven.
Future<T?> abrirHojaControl<T>(BuildContext context, {required WidgetBuilder builder, bool alta = true}) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: cv.papel,
      builder: (c) => alta
          ? FractionallySizedBox(heightFactor: 0.9, child: builder(c))
          : ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.88), child: builder(c)),
    );

/// El cuerpo de una hoja: el título (el carro y su placa) con lo que dice debajo, lo que se desliza y, abajo y fijos,
/// sus botones. [ajustada] para las hojas cortas, que miden lo que lleven.
class HojaControl extends StatelessWidget {
  const HojaControl({super.key, required this.titulo, this.sub = '', required this.hijos, this.pie, this.ajustada = false});

  final String titulo;
  final String sub;
  final List<Widget> hijos;
  final Widget? pie;
  final bool ajustada;

  @override
  Widget build(BuildContext context) {
    final lista = ListView(
      shrinkWrap: ajustada,
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      children: [
        Text(titulo, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: cv.tinta, height: 1.25)),
        if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, style: TextStyle(fontSize: 13, color: cv.gris, height: 1.35))),
        const SizedBox(height: 14),
        ...hijos,
      ],
    );
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: ajustada ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ajustada) Flexible(child: lista) else Expanded(child: lista),
          if (pie != null)
            Container(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: cv.linea))),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: pie,
            ),
        ],
      ),
    );
  }
}

/// Una parte de una hoja con su título («Antes y después», «El seguimiento»).
class BloqueHoja extends StatelessWidget {
  const BloqueHoja({super.key, required this.titulo, required this.child});

  final String titulo;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: cv.tinta))),
            child,
          ],
        ),
      );
}

/// Los datos de abajo de una hoja, uno por fila: lo que es a la izquierda y su valor (`.lv-datos` de la web).
class DatosControl extends StatelessWidget {
  const DatosControl(this.filas, {super.key});

  final List<(String, String)> filas;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: cv.hueco, borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            for (final (i, (que, valor)) in filas.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 100, child: Text(que, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: cv.gris))),
                    Expanded(child: Text(valor, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: cv.tinta, height: 1.35))),
                  ],
                ),
              ),
          ],
        ),
      );
}

/// Un texto escrito por alguien (la observación, la nota), en su caja gris.
class TextoEnCaja extends StatelessWidget {
  const TextoEnCaja(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: cv.hueco, borderRadius: BorderRadius.circular(12)),
        child: Text(texto, style: TextStyle(fontSize: 14, color: cv.tinta, height: 1.4)),
      );
}
