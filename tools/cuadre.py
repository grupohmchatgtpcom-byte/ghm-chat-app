# Cuenta paréntesis, corchetes y llaves de un archivo Dart fuera de textos y
# comentarios. En esta PC no hay analizador de Dart: es un control rápido antes
# de subir. Entiende los textos de una y de tres comillas, los crudos (r'…', donde
# la barra no escapa) y los comentarios // y /* */.
import sys

BARRA = chr(92)


def contar(s):
    fuera = []
    i = 0
    n = len(s)
    while i < n:
        c = s[i]
        if s.startswith('//', i):
            j = s.find('\n', i)
            i = j if j > 0 else n
            continue
        if s.startswith('/*', i):
            j = s.find('*/', i + 2)
            i = j + 2 if j > 0 else n
            continue
        crudo = c == 'r' and i + 1 < n and s[i + 1] in ('"', "'") and (i == 0 or not (s[i - 1].isalnum() or s[i - 1] == '_'))
        if crudo:
            i += 1
            c = s[i]
        if c in ('"', "'"):
            triple = s.startswith(c * 3, i)
            cierre = c * 3 if triple else c
            i += len(cierre)
            while i < n:
                if not crudo and s[i] == BARRA:
                    i += 2
                    continue
                if s.startswith(cierre, i):
                    i += len(cierre)
                    break
                if not triple and s[i] == '\n':
                    break
                i += 1
            continue
        fuera.append(c)
        i += 1
    t = ''.join(fuera)
    return {p: t.count(p[0]) - t.count(p[1]) for p in ('()', '[]', '{}')}


for ruta in sys.argv[1:]:
    res = contar(open(ruta, encoding='utf-8').read())
    print(('OK   ' if not any(res.values()) else 'MAL  ') + ruta.replace('\\', '/').split('/')[-1], res)
