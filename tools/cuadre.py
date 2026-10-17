# Cuenta paréntesis, corchetes y llaves de un archivo Dart fuera de textos y
# comentarios. En esta PC no hay analizador de Dart: es un control rápido antes
# de subir.
import sys

BARRA = chr(92)

for ruta in sys.argv[1:]:
    s = open(ruta, encoding='utf-8').read()
    fuera = []
    dentro = False
    comilla = ''
    i = 0
    while i < len(s):
        c = s[i]
        if dentro:
            if c == BARRA:
                i += 2
                continue
            if c == comilla:
                dentro = False
        elif c in ('"', "'"):
            dentro, comilla = True, c
        elif s.startswith('//', i):
            j = s.find('\n', i)
            i = j if j > 0 else len(s)
            continue
        else:
            fuera.append(c)
        i += 1
    t = ''.join(fuera)
    res = {p: t.count(p[0]) - t.count(p[1]) for p in ('()', '[]', '{}')}
    print(('OK   ' if not any(res.values()) else 'MAL  ') + ruta.split('/')[-1], res)
