import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../api/archivos.dart';
import '../config.dart';
import '../estado/app_estado.dart';
import '../modelos/mensaje.dart';
import '../modelos/notificacion.dart' show AbreAviso, devolucionDelEnlace;
import '../pantallas/devolucion_factura.dart';
import '../pantallas/proceso_devoluciones.dart';
import 'apariencia.dart';

/// Baja un adjunto (una vez, con el token) y lo abre con la app del teléfono que lo sepa leer, con una barra mientras
/// baja. Para los archivos de «Info. del chat»; la burbuja lleva su propia barra.
Future<void> abrirArchivo(BuildContext context, Archivos archivos, Adjunto a) async {
  final mensajero = ScaffoldMessenger.of(context);
  final progreso = ValueNotifier<double>(0);
  final navegador = Navigator.of(context, rootNavigator: true);
  var abierto = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (d) => AlertDialog(
      content: ValueListenableBuilder<double>(
        valueListenable: progreso,
        builder: (context, p, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(a.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
            const SizedBox(height: 14),
            LinearProgressIndicator(value: p > 0 && p < 1 ? p : null, color: pal.azulPrimario, backgroundColor: pal.borde),
            const SizedBox(height: 8),
            Text(p > 0 && p < 1 ? 'Bajando… ${(p * 100).round()} %' : 'Abriendo…', style: TextStyle(fontSize: 12.5, color: pal.gris)),
          ],
        ),
      ),
    ),
  ).whenComplete(() => abierto = false);
  void cerrar() {
    if (abierto) navegador.pop();
  }

  try {
    final f = await archivos.obtener(a, alProgreso: (p) => progreso.value = p);
    cerrar();
    final r = await OpenFilex.open(f.path, type: a.mime.isEmpty ? null : a.mime);
    if (r.type == ResultType.noAppToOpen) {
      mensajero.showSnackBar(const SnackBar(content: Text('No hay en el teléfono una app que abra este tipo de archivo.')));
    } else if (r.type != ResultType.done) {
      mensajero.showSnackBar(SnackBar(content: Text(r.message.isEmpty ? 'No se pudo abrir el archivo.' : r.message)));
    }
  } on ApiError catch (e) {
    cerrar();
    mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: el archivo no se pudo bajar.' : e.mensaje)));
  } catch (_) {
    cerrar();
    mensajero.showSnackBar(const SnackBar(content: Text('No se pudo abrir el archivo.')));
  } finally {
    progreso.dispose();
  }
}

/// ¿Es una página del sistema web? Esas se abren DENTRO de la app ([abrirEnlace]).
bool esDelSistema(Uri uri) => (uri.scheme == 'https' || uri.scheme == 'http') && uri.host == Uri.parse(servidor).host;

/// Abre un enlace. Si apunta a una devolución del sistema (`/return-requests/...`) y hay sesión activa en la app
/// (salvo que se pida [forzarNavegador]), abre su pantalla nativa en lugar del navegador.
/// Una página del sistema sin pantalla nativa se abre DENTRO de la app, en su propio navegador (Chrome Custom Tabs,
/// 27 oct 2026): abierta fuera, Android se la pasaba al PWA instalado del sistema, que tarda en arrancar. La pestaña
/// comparte la sesión de Chrome y sabe subir fotos, usar la cámara y bajar archivos, como el navegador. Lo demás (otra
/// web, llamar, un correo) sale a su app. Dice si no se pudo.
Future<void> abrirEnlace(BuildContext context, String url, {bool forzarNavegador = false}) async {
  final mensajero = ScaffoldMessenger.of(context);
  var u = url.trim();
  if (u.startsWith('www.')) u = 'https://$u';
  final uri = Uri.tryParse(u);
  if (!forzarNavegador && uri != null && (!uri.hasAuthority || esDelSistema(uri))) {
    final dev = devolucionDelEnlace(u);
    if (dev != null) {
      Api? api;
      try {
        api = Provider.of<AppEstado?>(context, listen: false)?.api;
      } catch (_) {
        api = null;
      }
      if (api != null) {
        if (dev.abre == AbreAviso.devolucion && dev.id > 0) {
          await abrirProcesoDevolucion(context, api, id: dev.id);
          return;
        }
        if (dev.abre == AbreAviso.solicitarDevolucion) {
          await abrirDevolucionFactura(context, api: api, facturaInicialId: dev.id > 0 ? dev.id : null);
          return;
        }
      }
    }
  }
  var ok = false;
  if (uri != null) {
    final dentro = esDelSistema(uri);
    try {
      ok = await launchUrl(uri, mode: dentro ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    // Un teléfono sin navegador que abra pestañas dentro de la app: el de siempre.
    if (!ok && dentro) {
      try {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        ok = false;
      }
    }
  }
  if (!ok) mensajero.showSnackBar(const SnackBar(content: Text('No se pudo abrir el enlace.')));
}
