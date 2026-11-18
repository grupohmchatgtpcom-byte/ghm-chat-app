import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

// «Averías» del control diario de vehículo (app 0.9.43, 18 nov 2026), como la pantalla de la web
// (`chat/checkin_diario_panel.blade.php`, `App\Vehiculos\Diario\Averia`): las que el mecánico reporta al final del
// chequeo diario, con sus fotos y qué tan urgentes son, y su seguimiento —reportada → en revisión → reparada, o
// descartada con su motivo—. Las lee y las sigue el MISMO `CheckinDiarioController` de la web, con el token
// (`mi-panel/checkin-diario/averias*`). El paso de una avería se cambia SOLO por `averias/{id}/seguir`
// (`Averia::cambiar`, que deja su fila en el historial).

/// Los filtros de la lista, como los de la web. OJO: el servidor filtra por el estado en SINGULAR (`reparada`,
/// `descartada`, las claves de `Averia::ESTADOS`): un `reparadas` no casa con ninguno y devuelve todas.
const filtrosDeAverias = [('abiertas', 'Abiertas'), ('reparada', 'Reparadas'), ('descartada', 'Descartadas'), ('todas', 'Todas')];

/// Lo que falta escribir para seguir una avería, como `Averia::cambiar`: descartarla pide el motivo (4 letras o más), una
/// nota suelta su texto (2 o más) y nada pasa de 1.000. Las letras se cuentan como `mb_strlen` (por carácter). Null si
/// se puede mandar.
String? faltaParaSeguir(String estado, String nota) {
  final n = nota.trim().runes.length;
  if (n > 1000) return 'La nota es demasiado larga (hasta 1.000 letras).';
  if (estado.isEmpty && n < 2) return 'Escribe la nota.';
  if (estado == 'descartada' && n < 4) return 'Escribe por qué se descarta.';
  return null;
}

/// Pasa la avería [id] a [estado] (uno de su `sigue`) o, con [estado] vacío, le deja solo la nota. Devuelve el `msg` del
/// servidor; lo que falte o lo que el servidor no acepte llega como [ApiError] con su texto.
Future<String> seguirAveria(Api api, int id, {required String estado, required String nota}) async {
  final falta = faltaParaSeguir(estado, nota);
  if (falta != null) throw ApiError(422, falta);
  final r = exigirExito(await api.post('/mi-panel/checkin-diario/averias/$id/seguir', {'estado': estado, 'nota': nota.trim()}));
  return aTexto(r['msg']).isEmpty ? 'Listo.' : aTexto(r['msg']);
}

/// Una avería con su historial (`pasos`) y los estados a los que puede pasar (`sigue`).
Future<Map<String, dynamic>> detalleDeAveria(Api api, int id) async =>
    aMapa(exigirExito(await api.get('/mi-panel/checkin-diario/averias/$id'))['averia']);

/// ¿Sigue abierta (reportada o en revisión)? Las cerradas no se marcan por urgencia.
bool averiaAbierta(Map<String, dynamic> a) => const ['reportada', 'en_revision'].contains(aTexto(a['estado']));

class AveriasPanelEstado extends ChangeNotifier {
  AveriasPanelEstado(this.api, {this.ver = 'abiertas', this.vehiculo = 0});

  final Api api;

  /// El filtro (`abiertas`, `reparada`, `descartada` o `todas`) y el carro (0 = todos).
  String ver;
  int vehiculo;

  /// Null mientras no ha llegado la lista de este filtro.
  List<Map<String, dynamic>>? averias;

  /// {total, parado, urgente, leve} de las abiertas, sea cual sea el filtro.
  Map<String, dynamic> abiertas = const {};
  bool cargando = false;
  String? error;
  int _vez = 0;
  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  Future<void> cargar() async {
    final mia = ++_vez;
    cargando = true;
    error = null;
    _avisar();
    try {
      final r = exigirExito(await api.get('/mi-panel/checkin-diario/averias', query: {'ver': ver, 'vehiculo': '$vehiculo'}));
      if (mia != _vez) return;
      averias = aListaDeMapas(r['averias']);
      abiertas = aMapa(r['abiertas']);
    } on ApiError catch (e) {
      if (mia != _vez) return;
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  /// Otro filtro: la lista de antes no se enseña debajo del chip nuevo.
  void elegir(String v) {
    if (v == ver) return;
    ver = v;
    averias = null;
    cargar();
  }

  void elegirVehiculo(int v) {
    if (v == vehiculo) return;
    vehiculo = v;
    averias = null;
    cargar();
  }

  void cerrar() => _cerrado = true;
}
