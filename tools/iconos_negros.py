"""El icono y el logo de la app en negro (24 oct 2026): cada color del logo azul pasa a su tono de gris.

El azul marino del fondo se vuelve casi negro, el arco celeste gris medio y el blanco se queda blanco; los bordes
suavizados caen en medio solos, porque se mapea la LUMINANCIA con tres puntos de anclaje.

Uso: python tools/iconos_negros.py .  (parte de los PNG azules: correrlo sobre los del commit anterior al 24 oct 2026)
"""
import glob
import os
import sys

from PIL import Image

raiz = sys.argv[1]
res = os.path.join(raiz, 'android', 'app', 'src', 'main', 'res')

# Luminancia del azul marino (#00286A) ≈ 36, del arco celeste ≈ 122 y del blanco 255.
ANCLAS = [(36, None), (122, 148), (255, 244)]


def tono(l, fondo):
    puntos = [(0, fondo), (36, fondo), (122, 148), (255, 244)]
    for (x0, y0), (x1, y1) in zip(puntos, puntos[1:]):
        if l <= x1:
            return y0 + (y1 - y0) * (l - x0) / max(1, x1 - x0)
    return 244


def a_negro(origen, destino, fondo):
    im = Image.open(origen).convert('RGBA')
    px = im.load()
    for y in range(im.size[1]):
        for x in range(im.size[0]):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            l = 0.2126 * r + 0.7152 * g + 0.0722 * b
            v = int(round(tono(l, fondo)))
            # Un pelo frío: el negro puro se ve sucio en pantallas OLED.
            px[x, y] = (v, v, min(255, v + 2), a)
    im.save(destino, optimize=True)
    print('hecho', os.path.relpath(destino, raiz), im.size)


# El icono adaptativo: su relleno se funde con el fondo (#111113).
for f in glob.glob(os.path.join(res, 'mipmap-*', 'ic_launcher_foreground.png')):
    a_negro(f, f, 17)
# El icono de Android 7 (la burbuja sobre transparente): la burbuja, casi negra.
for f in glob.glob(os.path.join(res, 'mipmap-*', 'ic_launcher.png')):
    a_negro(f, f, 24)
# El logo del arranque nativo: la burbuja un tono más clara que el fondo, para que se adivine su forma.
for f in glob.glob(os.path.join(res, 'drawable-*', 'splash_logo.png')):
    a_negro(f, f, 30)
# El logo de la pantalla de entrada de Flutter.
a_negro(os.path.join(raiz, 'assets', 'logo.png'), os.path.join(raiz, 'assets', 'logo_negro.png'), 30)
