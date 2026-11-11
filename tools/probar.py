"""Las pruebas de la app en ESTA PC, como el trabajo `revisar` del CI (.github/workflows/apk.yml), sin esperar a GitHub.

    python tools/probar.py                          pub get + analyze + todas las pruebas (lo mismo que el CI)
    python tools/probar.py test/codigos_barras_test.dart [más archivos]   analyze + solo esas pruebas
    python tools/probar.py --sin-analisis test/x.dart                     solo esas pruebas
    python tools/probar.py --solo-analisis                                solo flutter analyze

Flutter 3.35.7 vive en F:\\herramientas\\flutter (el disco con espacio; la caché de paquetes en F:\\herramientas\\pub-cache).
La versión es la que resuelve el CI con `flutter-version: 3.35.x`: si el CI sube de versión, se cambia también aquí.
Compilar el APK sigue siendo cosa del CI: aquí no hay Java ni el kit de Android.
"""
import os
import shutil
import subprocess
import sys
import time

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAIZ = r'F:\herramientas'
FLUTTER = shutil.which('flutter') or os.path.join(RAIZ, 'flutter', 'bin', 'flutter.bat')
ENTORNO = {**os.environ, 'PUB_CACHE': os.environ.get('PUB_CACHE') or os.path.join(RAIZ, 'pub-cache')}


def correr(nombre, *args):
    t = time.time()
    print(f'\n== {nombre}: flutter {" ".join(args)}', flush=True)
    r = subprocess.run([FLUTTER, *args], cwd=APP, env=ENTORNO, shell=FLUTTER.lower().endswith('.bat'))
    print(f'== {nombre}: {"bien" if r.returncode == 0 else "FALLÓ"} en {time.time() - t:.0f} s', flush=True)
    return r.returncode == 0


def main():
    args = sys.argv[1:]
    sin_analisis = '--sin-analisis' in args
    solo_analisis = '--solo-analisis' in args
    archivos = [a for a in args if not a.startswith('--')]
    if not os.path.exists(FLUTTER):
        sys.exit(f'No encuentro Flutter en {FLUTTER}.')

    # `pub get` solo si el pubspec cambió desde el último (ahorra unos 17 s por corrida).
    config = os.path.join(APP, '.dart_tool', 'package_config.json')
    al_dia = os.path.exists(config) and os.path.getmtime(config) >= os.path.getmtime(os.path.join(APP, 'pubspec.yaml'))
    ok = True if al_dia else correr('paquetes', 'pub', 'get')
    # Como el CI: los avisos de estilo (infos) se enseñan pero no frenan; los errores y las advertencias, sí.
    if ok and not sin_analisis:
        ok = correr('análisis', 'analyze', '--no-fatal-infos')
    if ok and not solo_analisis:
        ok = correr('pruebas', 'test', *archivos)
    print('\nTODO EN VERDE' if ok else '\nHAY FALLAS', flush=True)
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
