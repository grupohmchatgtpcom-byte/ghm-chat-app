import 'package:flutter/material.dart';

import '../estado/busqueda_chat.dart';
import 'apariencia.dart';
import 'avatar.dart';
import 'fechas.dart';

// El buscador de un chat como Telegram (14 nov 2026, el video del usuario): arriba la caja «Buscar»; las flechas ▲▼
// flotan a la derecha; abajo una pastilla con el calendario (ir a una fecha), «2 de 15» y «Mostrar como lista». En la
// lista, cada resultado con su cara, «Tú» o su nombre, la fecha a la derecha y el trozo con lo buscado; tocar uno vuelve
// al chat, en ese mensaje. Busca el servidor en TODO el chat (`BusquedaChat`, `ajax_buscar_mensajes`).

const _mesesCortos = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'];

/// La fecha de un resultado, como la lista de Telegram: hoy la hora («9:03 a. m.»), ayer «Ayer», este año «13 de may» y
/// antes «14.01.22».
String fechaDeResultado(DateTime? f, {DateTime? ahora}) {
  if (f == null) return '';
  final hoy = ahora ?? DateTime.now();
  final dia = DateTime(f.year, f.month, f.day);
  final dias = DateTime(hoy.year, hoy.month, hoy.day).difference(dia).inDays;
  if (dias <= 0) return horaCorta(f);
  if (dias == 1) return 'Ayer';
  if (f.year == hoy.year) return '${f.day} de ${_mesesCortos[f.month - 1]}';
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${dos(f.day)}.${dos(f.month)}.${dos(f.year % 100)}';
}

/// Sin tildes y en minúsculas, LETRA POR LETRA (el mismo largo): así lo que se encuentra se marca en el texto original.
String _plano(String t) {
  const con = 'áàäâãéèëêíìïîóòöôõúùüûñçÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇ';
  const sin = 'aaaaaeeeeiiiiooooouuuuncaaaaaeeeeiiiiooooouuuunc';
  final b = StringBuffer();
  for (final u in t.split('')) {
    final i = con.indexOf(u);
    b.write(i >= 0 ? sin[i] : u.toLowerCase());
  }
  return b.toString();
}

/// El trozo de [texto] que enseña la lista, como el del servidor (`$trozo` de `ajax_buscar_mensajes`): en una línea, y si
/// es largo, desde unas letras antes de [q], con «…».
String trozoAlrededor(String texto, String q) {
  final t = texto.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.length <= 130) return t;
  final base = _plano(t);
  final i = base.length == t.length ? base.indexOf(_plano(q.trim())) : -1;
  if (i < 0) return '${t.substring(0, 127)}…';
  final desde = i > 40 ? i - 40 : 0;
  final hasta = desde + 125 < t.length ? desde + 125 : t.length;
  return '${desde > 0 ? '…' : ''}${t.substring(desde, hasta)}${hasta < t.length ? '…' : ''}';
}

/// [texto] con cada vez que aparece [q] marcada con [marca] (sin distinguir mayúsculas ni tildes).
TextSpan trozoResaltado(String texto, String q, TextStyle marca) {
  final buscado = _plano(q.trim());
  if (buscado.isEmpty) return TextSpan(text: texto);
  final base = _plano(texto);
  // Un carácter que al pasarlo a minúscula cambia de largo descuadraría las posiciones: entonces, sin marcar.
  if (base.length != texto.length) return TextSpan(text: texto);
  final partes = <TextSpan>[];
  var desde = 0;
  for (var i = base.indexOf(buscado); i >= 0; i = base.indexOf(buscado, desde)) {
    if (i > desde) partes.add(TextSpan(text: texto.substring(desde, i)));
    partes.add(TextSpan(text: texto.substring(i, i + buscado.length), style: marca));
    desde = i + buscado.length;
  }
  if (desde < texto.length) partes.add(TextSpan(text: texto.substring(desde)));
  return TextSpan(children: partes);
}

/// La pastilla de abajo mientras se busca (en lugar de la caja de escribir): el calendario, el contador y el cambio entre
/// el chat y la lista.
class BarraBuscador extends StatelessWidget {
  const BarraBuscador({
    super.key,
    required this.contador,
    required this.enLista,
    required this.hayLista,
    required this.alCambiarVista,
    this.alIrAFecha,
  });

  /// «2 de 15», «15 resultados», «Buscando…», «Sin resultados» o nada.
  final String contador;
  final bool enLista;

  /// Hay resultados para enseñar en lista.
  final bool hayLista;
  final VoidCallback alCambiarVista;

  /// Ir a una fecha del chat. Null si el servidor todavía no lo sabe hacer: entonces no sale.
  final VoidCallback? alIrAFecha;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Container(
          key: const ValueKey('barra_buscador'),
          constraints: const BoxConstraints(minHeight: 52),
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(26),
            boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 10, offset: Offset(0, 2))],
          ),
          // El contador manda («12 de 150» entero): el botón de la derecha se queda con lo que sobra. Si ahí no cabe
          // «Mostrar como lista» (la letra del teléfono muy grande), dice «Lista»; y si ni así, se achica.
          child: LayoutBuilder(builder: (context, caja) {
            final base = DefaultTextStyle.of(context).style;
            final escala = MediaQuery.textScalerOf(context);
            double ancho(String t, TextStyle s) =>
                (TextPainter(text: TextSpan(text: t, style: base.merge(s)), textDirection: TextDirection.ltr, textScaler: escala, maxLines: 1)
                      ..layout())
                    .width;
            const estiloContador = TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]);
            const estiloBoton = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
            final largo = enLista ? 'Mostrar como chat' : 'Mostrar como lista';
            final corto = enLista ? 'Chat' : 'Lista';
            final queda = caja.maxWidth - (alIrAFecha != null ? 48 : 18) - ancho(contador, estiloContador) - 8;
            final etiqueta = ancho(largo, estiloBoton) + 28 <= queda ? largo : corto;
            return Row(
              children: [
                if (alIrAFecha != null)
                  IconButton(
                    key: const ValueKey('buscador_fecha'),
                    tooltip: 'Ir a una fecha',
                    onPressed: alIrAFecha,
                    icon: Icon(Icons.calendar_month_rounded, color: pal.tgIconoGris),
                  )
                else
                  const SizedBox(width: 18),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      contador,
                      key: const ValueKey('buscador_contador'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: estiloContador.copyWith(color: pal.tinta),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: queda < 48 ? 48 : queda),
                  child: TextButton(
                    key: const ValueKey('buscador_vista'),
                    onPressed: hayLista || enLista ? alCambiarVista : null,
                    style: TextButton.styleFrom(
                      foregroundColor: pal.tgAzulTexto,
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: const StadiumBorder(),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(etiqueta, semanticsLabel: largo, maxLines: 1, style: estiloBoton),
                    ),
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}

/// La lista de resultados, a toda la altura del chat (la cabecera de cristal flota encima). Trae los siguientes al llegar
/// al final; mientras busca la primera vez, filas esqueleto.
class ListaResultados extends StatelessWidget {
  const ListaResultados({
    super.key,
    required this.busqueda,
    required this.alElegir,
    required this.idDeAutor,
    required this.miNombre,
    this.actual,
    this.arriba = 0,
    this.esperando = false,
    this.respaldo = const [],
  });

  final BusquedaChat busqueda;

  /// Lo encontrado en lo cargado, del más nuevo al más viejo: lo que se enseña si el servidor no contestó.
  final List<ResultadoBusqueda> respaldo;
  final void Function(ResultadoBusqueda r) alElegir;

  /// El id de alguien por su nombre (para su color y su foto) cuando el servidor no lo manda.
  final int Function(String autor) idDeAutor;

  /// Mi nombre: «Tú» si el servidor no dice de quién es.
  final String miNombre;

  /// El mensaje que se está mirando en el chat: va marcado.
  final int? actual;

  /// Lo que tapa la cabecera de arriba.
  final double arriba;

  /// Se escribió algo y la búsqueda en el servidor está por salir (los 350 ms de espera): filas esqueleto, no «vacío».
  final bool esperando;

  @override
  Widget build(BuildContext context) {
    final b = busqueda;
    final items = b.items;
    Widget fila(ResultadoBusqueda r) => _FilaResultado(
          r: r,
          q: b.q,
          mio: r.esMio ?? (miNombre.isNotEmpty && r.autor == miNombre),
          id: r.usuarioId > 0 ? r.usuarioId : idDeAutor(r.autor),
          actual: r.id == actual,
          alTocar: () => alElegir(r),
        );
    Widget cuerpo;
    if (items.isEmpty && b.error != null && respaldo.isNotEmpty && !b.buscando && !esperando) {
      // El servidor no contestó: lo de lo cargado, con el porqué arriba.
      cuerpo = ListView.builder(
        key: const ValueKey('resultados_respaldo'),
        padding: EdgeInsets.only(top: arriba + 4, bottom: 12),
        itemCount: respaldo.length + 1,
        itemBuilder: (context, i) => i == 0
            ? Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: Text(b.error!, style: TextStyle(fontSize: 13.5, height: 1.35, color: pal.gris)),
              )
            : fila(respaldo[i - 1]),
      );
    } else if (items.isEmpty && (b.buscando || esperando)) {
      cuerpo = ListView(
        key: const ValueKey('resultados_cargando'),
        padding: EdgeInsets.only(top: arriba + 6),
        physics: const NeverScrollableScrollPhysics(),
        children: [for (var i = 0; i < 6; i++) const _FilaEsqueleto()],
      );
    } else if (items.isEmpty) {
      cuerpo = Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(32, arriba, 32, 0),
          child: Text(
            b.error ?? (b.q.isEmpty ? 'Escribe para buscar en todo el chat.' : 'No hay mensajes con «${b.q}».'),
            key: const ValueKey('resultados_vacio'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, height: 1.4, color: pal.gris),
          ),
        ),
      );
    } else {
      cuerpo = ListView.builder(
        key: const ValueKey('resultados_lista'),
        padding: EdgeInsets.only(top: arriba + 4, bottom: 12),
        itemCount: items.length + (b.hayMasItems ? 1 : 0),
        itemBuilder: (context, i) {
          if (i >= items.length) {
            if (b.errorMas) {
              // La página no llegó: se pide otra vez solo al tocar (sola, sin red, se pedía en bucle).
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Column(
                  children: [
                    Text('No se pudieron traer más resultados.',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.35, color: pal.gris)),
                    TextButton.icon(
                      key: const ValueKey('resultados_reintentar'),
                      onPressed: () => b.masResultados(reintentar: true),
                      style: TextButton.styleFrom(foregroundColor: pal.tgAzulTexto, minimumSize: const Size(48, 48)),
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      label: const Text('Reintentar', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              );
            }
            // Al asomar el final, los siguientes 40.
            WidgetsBinding.instance.addPostFrameCallback((_) => b.masResultados());
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))),
            );
          }
          return fila(items[i]);
        },
      );
    }
    return Material(color: pal.tarjeta, child: cuerpo);
  }
}

class _FilaResultado extends StatelessWidget {
  const _FilaResultado({required this.r, required this.q, required this.mio, required this.id, required this.actual, required this.alTocar});

  final ResultadoBusqueda r;
  final String q;
  final bool mio;
  final int id;
  final bool actual;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final nombre = mio ? 'Tú' : (r.autor.isEmpty ? 'Sistema' : r.autor);
    final fecha = fechaDeResultado(r.fecha);
    final texto = r.texto.isEmpty ? 'Mensaje' : r.texto;
    return Material(
      color: actual ? pal.tgSeleccion : Colors.transparent,
      child: InkWell(
        key: ValueKey('resultado_${r.id}'),
        onTap: alTocar,
        child: Semantics(
          button: true,
          label: '$nombre, $fecha: $texto',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Avatar(id: id, titulo: r.autor.isEmpty ? 'Sistema' : r.autor, radio: 26, usuarioId: id > 0 ? id : null),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(nombre,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: pal.tinta)),
                          ),
                          const SizedBox(width: 8),
                          Text(fecha, style: TextStyle(fontSize: 13, color: pal.tgHora, fontFeatures: const [FontFeature.tabularFigures()])),
                        ],
                      ),
                      const SizedBox(height: 3),
                      // Como la lista de Telegram: el trozo en el gris de las vistas previas y lo buscado en azul.
                      Text.rich(
                        trozoResaltado(texto, q, TextStyle(fontWeight: FontWeight.w700, color: pal.tgAzulTexto)),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, height: 1.3, color: pal.tgMensaje),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Una fila gris mientras llegan los resultados: la cara, el nombre y el trozo.
class _FilaEsqueleto extends StatelessWidget {
  const _FilaEsqueleto();

  @override
  Widget build(BuildContext context) {
    final gris = pal.claro(const Color(0xFFE2E8F0));
    Widget barra(double ancho, double alto) =>
        Container(width: ancho, height: alto, decoration: BoxDecoration(color: gris, borderRadius: BorderRadius.circular(6)));
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        children: [
          Container(width: 52, height: 52, decoration: BoxDecoration(color: gris, shape: BoxShape.circle)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [barra(110, 13), const Spacer(), barra(44, 11)]),
                const SizedBox(height: 9),
                barra(double.infinity, 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
