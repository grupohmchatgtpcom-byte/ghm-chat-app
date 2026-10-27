import 'package:chat_ghm/config.dart';
import 'package:chat_ghm/ui/abrir_archivo.dart';
import 'package:flutter_test/flutter_test.dart';

/// El sistema web dentro de la app (27 oct 2026): sus páginas van a la pestaña propia de la app (Chrome Custom Tabs),
/// no al PWA instalado; lo demás sigue saliendo a su app.
void main() {
  test('las páginas del sistema se abren dentro de la app', () {
    expect(esDelSistema(Uri.parse('$servidor/home')), isTrue);
    expect(esDelSistema(Uri.parse('$servidor/sells/create?so_id=5')), isTrue);
  });

  test('otra web, una llamada o un correo salen a su app', () {
    expect(esDelSistema(Uri.parse('https://wa.me/584141234567')), isFalse);
    expect(esDelSistema(Uri.parse('https://tiendas.grupohmvenezuela.com/home')), isFalse, reason: 'el otro sistema del grupo es otra web');
    expect(esDelSistema(Uri.parse('tel:04141234567')), isFalse);
    expect(esDelSistema(Uri.parse('mailto:ventas@example.com')), isFalse);
  });
}
