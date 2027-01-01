#!/usr/bin/env python3
"""Construye el paquete compacto de Wikipedia para la búsqueda sin conexión de Vantablack Hub.

Entrada: los .parquet del conjunto `wikimedia/wikipedia` de Hugging Face (texto ya limpio de marcas wiki).
Salida: una base SQLite (`wikipack_es.db`, formato 2) con:
  a(id, title, norm, block, idx) -- un artículo: título (y su forma sin acentos, con índice) y dónde está
  blocks(id, data)            -- 32 artículos juntos (separados por \\0) comprimidos con zlib: ~38 % del texto
  f                           -- índice FTS5 SIN contenido (título + inicio del artículo): solo sirve para buscar
  meta(key, value)

Comprimir por bloques ahorra ~20 % frente a comprimir cada artículo; la app solo descomprime el bloque del
resultado que va a usar (unos 60 KB).

Uso:  python3 build_wikipack.py <salida.db> <a.parquet> [b.parquet ...] [--limit N] [--source "..."]
Requiere: pyarrow (y SQLite con FTS5).
"""
import re
import sqlite3
import sys
import time
import zlib

import pyarrow.parquet as pq

# Secciones finales que no aportan información útil para responder preguntas.
TAIL_HEADERS = {
    "véase también", "referencias", "enlaces externos", "notas", "bibliografía", "fuentes", "notas y referencias",
    "referencias y notas", "lecturas adicionales", "otros proyectos", "galería", "galería de imágenes",
    "enlaces externos y referencias",
}
MIN_CHARS = 180          # descarta esbozos casi vacíos
INTRO_CHARS = 900        # inicio del artículo que se indexa para buscar
MAX_CHARS = 12000        # se conserva el principio de los artículos muy largos
BLOCK = 32               # artículos por bloque comprimido
_ws = re.compile(r"[ \t\u00a0]+")
_FOLD = str.maketrans("áéíóúüñ", "aeiouun")


def fold(s: str) -> str:
    """Minúsculas y sin acentos (mismo criterio que WikiSearch.fold en la app)."""
    return _ws.sub(" ", s.lower().translate(_FOLD)).strip()

_nl = re.compile(r"\n{3,}")


def clean(text: str) -> str:
    lines = text.replace("\r", "").split("\n")
    out = []
    for ln in lines:
        if ln.strip().lower() in TAIL_HEADERS:
            break
        out.append(_ws.sub(" ", ln).strip())
    return _nl.sub("\n\n", "\n".join(out)).strip()


def cap_text(text: str) -> str:
    if len(text) <= MAX_CHARS:
        return text
    cut = text[:MAX_CHARS]
    p = cut.rfind("\n\n")
    return cut[:p] if p > MAX_CHARS // 2 else cut


def make_intro(text: str) -> str:
    first = text.split("\n\n", 1)[0].strip()
    if len(first) < 120 and "\n\n" in text:           # primer bloque muy corto: se agrega el siguiente
        first = (first + " " + text.split("\n\n", 2)[1].strip()).strip()
    if len(first) <= INTRO_CHARS:
        return first
    cut = first[:INTRO_CHARS]
    p = max(cut.rfind(". "), cut.rfind("; "))
    return cut[: p + 1] if p > 300 else cut.rsplit(" ", 1)[0] + "…"


def main():
    args = sys.argv[1:]
    limit = None
    source = "Wikipedia en español (wikimedia/wikipedia 20231101.es)"
    if "--limit" in args:
        i = args.index("--limit"); limit = int(args[i + 1]); del args[i:i + 2]
    if "--source" in args:
        i = args.index("--source"); source = args[i + 1]; del args[i:i + 2]
    out, files = args[0], args[1:]
    db = sqlite3.connect(out)
    db.executescript("""
        PRAGMA page_size=4096; PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;
        DROP TABLE IF EXISTS a; DROP TABLE IF EXISTS blocks; DROP TABLE IF EXISTS f; DROP TABLE IF EXISTS meta;
        CREATE TABLE a(id INTEGER PRIMARY KEY, title TEXT NOT NULL, norm TEXT NOT NULL, block INTEGER NOT NULL, idx INTEGER NOT NULL);
        CREATE TABLE blocks(id INTEGER PRIMARY KEY, data BLOB NOT NULL);
        CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
        CREATE VIRTUAL TABLE f USING fts5(title, intro, content='', contentless_delete=0,
            tokenize='unicode61 remove_diacritics 2', prefix='2 3');
    """)
    n = skipped = raw = packed = 0
    block_id = 0
    cur = []          # (title, texto) del bloque en curso
    t0 = time.time()

    def flush():
        nonlocal block_id, packed
        if not cur:
            return
        block_id += 1
        data = zlib.compress("\x00".join(t for _, t in cur).encode("utf-8"), 9)
        packed += len(data)
        db.execute("INSERT INTO blocks VALUES(?,?)", (block_id, data))
        cur.clear()

    for path in files:
        pf = pq.ParquetFile(path)
        for rg in range(pf.num_row_groups):
            rows = pf.read_row_group(rg, columns=["title", "text"]).to_pylist()
            for r in rows:
                title, text = r["title"].strip(), clean(r["text"])
                if len(text) < MIN_CHARS:
                    skipped += 1
                    continue
                intro = make_intro(text)
                text = cap_text(text)
                n += 1
                raw += len(text.encode("utf-8"))
                db.execute("INSERT INTO a VALUES(?,?,?,?,?)", (n, title, fold(title), block_id + 1, len(cur)))
                db.execute("INSERT INTO f(rowid, title, intro) VALUES(?,?,?)", (n, title, intro))
                cur.append((title, text))
                if len(cur) == BLOCK:
                    flush()
                if limit and n >= limit:
                    break
            if limit and n >= limit:
                break
        print(f"{path}: {n} artículos ({time.time() - t0:.0f}s)", flush=True)
        if limit and n >= limit:
            break
    flush()
    db.commit()
    print("índice de títulos…", flush=True)
    db.execute("CREATE INDEX a_norm ON a(norm)")
    print("optimizando índice FTS5…", flush=True)
    db.execute("INSERT INTO f(f) VALUES('optimize')")
    db.executemany("INSERT INTO meta VALUES(?,?)", [
        ("source", source), ("articles", str(n)), ("format", "2"), ("block", str(BLOCK)), ("body", "zlib"),
        ("built", time.strftime("%Y-%m-%d")),
    ])
    db.commit()
    db.execute("VACUUM")
    db.close()
    print(f"listo: {n} artículos, {skipped} descartados; texto {raw/1e6:.0f} MB -> comprimido {packed/1e6:.0f} MB "
          f"({packed/raw:.0%}); {time.time() - t0:.0f}s")


if __name__ == "__main__":
    main()
