#!/usr/bin/env python3
"""Ajustes mínimos al motor Z antes de compilarlo para Android (el CI lo ejecuta sobre la copia
temporal del repo privado; no modifica el repo del motor ni se sube nada).

1. El búfer del prompt (2048 caracteres) es menor que los prompts que envía la app: se amplía.
2. La ruta ARM NEON no define los núcleos Q5_0, Q5_K y Q2_K (solo las rutas AVX2, SSE2 y escalar):
   en arm64 no compila. Se reutilizan las versiones escalares, que son portables.

Uso: parchar_motor_z.py <ruta/a/z_engine.c>. Es idempotente y falla si el código cambió de forma
que no puede parchar con seguridad.
"""
import re
import sys

path = sys.argv[1]
src = open(path, encoding="utf-8").read()

# 1. Búfer de prompt
if "chat_formatted[2048]" in src:
    src = src.replace("chat_formatted[2048]", "chat_formatted[16384]")
elif "chat_formatted[16384]" not in src:
    sys.exit("z_engine.c cambió: no se encontró el búfer del prompt")

# 2. Núcleos que faltan en NEON
NEON_END = "#define VEC_DOT_TRITS vec_dot_trits_neon"
SCALAR_END = "#define VEC_DOT_TRITS vec_dot_trits_scalar"
NAMES = ["vec_dot_q5_0", "vec_dot_q5_k", "vec_dot_q2_k"]

if NEON_END in src:
    neon_start = src.index("#elif defined(Z_SIMD_ARM_NEON)")
    neon_end = src.index(NEON_END)
    neon_part = src[neon_start:neon_end]
    missing = [n for n in NAMES if not re.search(r"\b%s\(const" % n, neon_part)]
    if missing:
        scalar_end = src.index(SCALAR_END)
        scalar_part = src[neon_end:scalar_end]
        first = min(scalar_part.index("static inline float %s(" % n) for n in missing)
        # Solo los que faltan, en el mismo orden en que aparecen en la sección escalar.
        funcs = []
        for n in missing:
            m = re.search(r"static inline float %s\(.*?\n}\n" % n, scalar_part, re.S)
            if not m:
                sys.exit("no se pudo extraer %s de la sección escalar" % n)
            funcs.append(m.group(0))
        block = (
            "// Núcleos sin versión NEON propia: se usan los escalares (portables).\n"
            + "\n".join(funcs)
            + "\n"
        )
        src = src[:neon_end] + block + src[neon_end:]
        print("NEON: añadidos núcleos escalares para", ", ".join(missing))
    else:
        print("NEON: no falta ningún núcleo")

open(path, "w", encoding="utf-8").write(src)
