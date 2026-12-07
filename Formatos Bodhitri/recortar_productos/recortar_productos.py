#!/usr/bin/env python3
"""
Prepara fotos de productos para cargarlas en Business Central mediante la
extensión AL "Importar Imágenes de Productos (ZIP)".

Por cada foto:
  * detecta el fondo (blanco o transparente) y recorta la caja mínima del producto,
  * opcionalmente cuadra el lienzo y reduce el lado mayor (--max-size),
  * convierte la salida SOLO a JPG o PNG (los únicos formatos que la extensión
    acepta de forma fiable, componiendo las transparencias sobre blanco en JPG),
  * usa el nombre del archivo (sin extensión) como N.º de producto, validándolo,
  * descarta duplicados (Business Central no distingue mayúsculas ni subcarpetas),
  * genera un ZIP plano (o varios con --dividir) y un reporte.csv.

Nunca modifica los archivos originales.

Ejemplos:
    python recortar_productos.py productos.zip salida.zip
    python recortar_productos.py fotos/ salida.zip --format png --square --padding 10
    python recortar_productos.py productos.zip salida.zip --tol 30 --max-size 1000 --dividir 250

Requisitos:
    pip install pillow numpy
"""
import argparse
import csv
import io
import re
import sys
import zipfile
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps

# Extensiones que sabemos LEER como entrada (la salida siempre será jpg o png).
EXTS_ENTRADA = {".png", ".jpg", ".jpeg", ".webp", ".bmp", ".tif", ".tiff", ".gif"}

# Formatos de SALIDA permitidos. Mapea la opción del usuario a (formato Pillow, extensión).
FORMATOS_SALIDA = {
    "jpg": ("JPEG", ".jpg"),
    "jpeg": ("JPEG", ".jpg"),
    "png": ("PNG", ".png"),
}

# Nombre válido por defecto: de 1 a 20 caracteres, sin los caracteres que Windows
# y Business Central no admiten en un N.º de producto.
PATRON_DEFECTO = r'^[^\\/:*?"<>|]{1,20}$'
MAX_NOMBRE_DEFECTO = 20
TAM_LOTE = 64  # imágenes que se leen a memoria y se procesan por tanda


# --------------------------------------------------------------------------- #
# Lógica de imagen
# --------------------------------------------------------------------------- #
def caja_producto(img, tol, min_pixeles):
    """Devuelve (izq, sup, der, inf) del producto, o None si la imagen es todo fondo."""
    rgba = np.asarray(img.convert("RGBA")).astype(np.int16)
    rgb, alfa = rgba[..., :3], rgba[..., 3]

    borde = np.concatenate([alfa[0], alfa[-1], alfa[:, 0], alfa[:, -1]])
    if (borde < 10).mean() > 0.5:
        # El fondo es transparente: el producto es todo lo que tenga opacidad.
        mascara = alfa > 10
    else:
        # Fondo de color sólido (normalmente blanco): se compara contra el color
        # que predomina en el borde, sobre un lienzo blanco si hay semitransparencias.
        a = (alfa[..., None] / 255.0)
        rgb = (rgb * a + 255 * (1 - a)).astype(np.int16)
        borde_rgb = np.concatenate([rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]])
        fondo = np.median(borde_rgb, axis=0)
        mascara = np.abs(rgb - fondo).max(axis=2) > tol

    filas = np.where(mascara.sum(axis=1) >= min_pixeles)[0]
    cols = np.where(mascara.sum(axis=0) >= min_pixeles)[0]
    if filas.size == 0 or cols.size == 0:
        return None
    return int(cols[0]), int(filas[0]), int(cols[-1]) + 1, int(filas[-1]) + 1


def procesar_imagen(datos, formato_pil, tol, padding, cuadrado, calidad,
                    min_pixeles, max_size):
    """Recorta, ajusta y codifica una imagen.

    Devuelve (bytes, (w0, h0), (w1, h1)) o None si la imagen está vacía
    (no se detectó producto).
    """
    img = ImageOps.exif_transpose(Image.open(io.BytesIO(datos)))
    if img.mode not in ("RGB", "RGBA"):
        tiene_alfa = "transparency" in img.info or img.mode in ("LA", "PA", "P", "RGBa")
        img = img.convert("RGBA" if tiene_alfa else "RGB")

    caja = caja_producto(img, tol, min_pixeles)
    if caja is None:
        return None

    izq, sup, der, inf = caja
    w, h = img.size
    recorte = img.crop((max(izq - padding, 0), max(sup - padding, 0),
                        min(der + padding, w), min(inf + padding, h)))

    # Solo PNG conserva transparencia; en JPG se compondrá sobre blanco.
    permite_alfa = formato_pil == "PNG"

    if cuadrado:
        lado = max(recorte.size)
        transparente = permite_alfa and recorte.mode == "RGBA"
        lienzo = Image.new("RGBA" if transparente else "RGB", (lado, lado),
                           (255, 255, 255, 0) if transparente else (255, 255, 255))
        pos = ((lado - recorte.width) // 2, (lado - recorte.height) // 2)
        lienzo.paste(recorte, pos, recorte if recorte.mode == "RGBA" else None)
        recorte = lienzo

    # Reduce el lado mayor a max_size (nunca amplía).
    if max_size and max(recorte.size) > max_size:
        escala = max_size / max(recorte.size)
        nuevo = (max(1, round(recorte.width * escala)), max(1, round(recorte.height * escala)))
        recorte = recorte.resize(nuevo, Image.LANCZOS)

    # Composición final sobre blanco para JPG si aún queda canal alfa.
    if formato_pil == "JPEG" and recorte.mode == "RGBA":
        fondo = Image.new("RGB", recorte.size, (255, 255, 255))
        fondo.paste(recorte, mask=recorte.getchannel("A"))
        recorte = fondo
    elif formato_pil == "PNG" and recorte.mode not in ("RGB", "RGBA"):
        recorte = recorte.convert("RGBA")

    salida = io.BytesIO()
    opciones = {"quality": calidad} if formato_pil == "JPEG" else {}
    recorte.save(salida, format=formato_pil, **opciones)
    return salida.getvalue(), (w, h), recorte.size


def tarea(args):
    """Procesa una imagen sin dejar que un fallo detenga el lote.

    Devuelve (nombre_original, bytes_o_None, estado, mensaje, tam0, tam1).
    """
    nombre, datos, opciones = args
    try:
        res = procesar_imagen(datos, **opciones)
        if res is None:
            return nombre, None, "vacia", "no se detectó producto (imagen vacía)", None, None
        salida, antes, despues = res
        return nombre, salida, "ok", "", antes, despues
    except Exception as e:  # una imagen mala no debe frenar el lote
        return nombre, None, "error", str(e), None, None


# --------------------------------------------------------------------------- #
# Entrada (zip o carpeta) con lectura perezosa de bytes
# --------------------------------------------------------------------------- #
class FuenteImagenes:
    """Lista primero los nombres y lee los bytes bajo demanda, para no cargar
    miles de imágenes a memoria a la vez."""

    def __init__(self, ruta):
        self.ruta = Path(ruta)
        self._zip = None
        self._mapa = {}  # nombre_relativo -> info/ruta
        if self.ruta.is_file() and self.ruta.suffix.lower() == ".zip":
            self._zip = zipfile.ZipFile(self.ruta)
            for info in self._zip.infolist():
                p = Path(info.filename)
                if info.is_dir() or "__MACOSX" in p.parts or p.name.startswith("."):
                    continue
                if p.suffix.lower() in EXTS_ENTRADA:
                    self._mapa[info.filename] = info
        elif self.ruta.is_dir():
            for p in self.ruta.rglob("*"):
                if p.is_file() and p.suffix.lower() in EXTS_ENTRADA and not p.name.startswith("."):
                    self._mapa[p.relative_to(self.ruta).as_posix()] = p
        else:
            sys.exit(f"La entrada debe ser un .zip o una carpeta: {self.ruta}")

    def nombres(self):
        return list(self._mapa.keys())

    def leer(self, nombre):
        objeto = self._mapa[nombre]
        if self._zip is not None:
            return self._zip.read(objeto)
        return Path(objeto).read_bytes()

    def cerrar(self):
        if self._zip is not None:
            self._zip.close()


# --------------------------------------------------------------------------- #
# Salida en ZIP, con división opcional en varios archivos
# --------------------------------------------------------------------------- #
class EscritorZip:
    """Escribe un ZIP plano o, si por_zip > 0, varios: base_01.zip, base_02.zip..."""

    def __init__(self, salida_base, por_zip):
        self.base = Path(salida_base)
        self.por_zip = max(0, por_zip)
        self.cuenta = 0        # imágenes escritas en el ZIP actual
        self.total = 0         # imágenes escritas en total
        self.indice = 0        # número del ZIP actual (1, 2, ...)
        self.zf = None
        self.rutas = []

    def _ruta_actual(self):
        if self.por_zip <= 0:
            return self.base
        return self.base.with_name(f"{self.base.stem}_{self.indice:02d}{self.base.suffix}")

    def agregar(self, nombre, datos):
        if self.zf is None or (self.por_zip > 0 and self.cuenta >= self.por_zip):
            self._abrir_nuevo()
        self.zf.writestr(nombre, datos)
        self.cuenta += 1
        self.total += 1

    def _abrir_nuevo(self):
        if self.zf is not None:
            self.zf.close()
        self.indice += 1
        self.cuenta = 0
        ruta = self._ruta_actual()
        self.zf = zipfile.ZipFile(ruta, "w", zipfile.ZIP_DEFLATED)
        self.rutas.append(ruta)

    def cerrar(self):
        if self.zf is not None:
            self.zf.close()
        elif self.por_zip <= 0:
            # Sin resultados: deja igualmente un ZIP vacío para que la salida exista.
            with zipfile.ZipFile(self.base, "w", zipfile.ZIP_DEFLATED):
                pass
            self.rutas.append(self.base)


# --------------------------------------------------------------------------- #
# Validación de nombres
# --------------------------------------------------------------------------- #
def validar_nombre(codigo, patron, max_nombre):
    """Devuelve (estado, mensaje). estado == 'ok' si el nombre sirve como N.º."""
    if len(codigo) == 0:
        return "nombre_invalido", "el nombre del archivo está vacío"
    if len(codigo) > max_nombre:
        return "nombre_largo", f"el código tiene {len(codigo)} caracteres (máximo {max_nombre})"
    if not patron.match(codigo):
        return "nombre_invalido", "el código contiene caracteres no válidos"
    return "ok", ""


# --------------------------------------------------------------------------- #
# Reporte
# --------------------------------------------------------------------------- #
COLUMNAS = ["archivo_original", "archivo_final", "codigo",
            "tamano_original", "tamano_final", "estado", "mensaje"]


def escribir_reporte(ruta_csv, registros):
    # utf-8-sig para que Excel en Windows muestre bien los acentos.
    with open(ruta_csv, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=COLUMNAS)
        w.writeheader()
        for r in registros:
            w.writerow(r)


# --------------------------------------------------------------------------- #
# Orquestación
# --------------------------------------------------------------------------- #
def recortar(entrada, salida, *, formato="jpg", tol=12, padding=0, square=False,
             quality=95, min_pixeles=2, max_size=1200, dividir=0, aplanar=True,
             patron_nombre=PATRON_DEFECTO, max_nombre=MAX_NOMBRE_DEFECTO,
             workers=0, silencioso=False):
    """Ejecuta todo el proceso y devuelve la lista de registros del reporte.

    `salida` es la ruta base del ZIP (se le añade .zip si falta). Junto a ella
    se escribe reporte.csv.
    """
    formato_pil, ext_salida = FORMATOS_SALIDA[formato.lower()]
    patron = re.compile(patron_nombre)

    salida = Path(salida)
    if salida.suffix.lower() != ".zip":
        salida = salida.with_suffix(".zip")
    salida.parent.mkdir(parents=True, exist_ok=True)

    def log(msg):
        if not silencioso:
            print(msg)

    fuente = FuenteImagenes(entrada)
    registros = []
    try:
        # Orden alfabético de ruta (ignorando mayúsculas) para que "el primero"
        # al deduplicar sea determinista.
        nombres = sorted(fuente.nombres(), key=lambda s: (s.lower(), s))

        vistos = {}  # codigo en minúsculas -> archivo original que se conservó
        validos = []  # (nombre_original, nombre_final)
        for nombre in nombres:
            p = Path(nombre)
            codigo = p.stem
            estado, mensaje = validar_nombre(codigo, patron, max_nombre)
            archivo_final = ""
            if estado == "ok":
                clave = codigo.lower()
                if clave in vistos:
                    estado = "duplicado"
                    mensaje = f"mismo código que «{vistos[clave]}» (ya incluido)"
                else:
                    vistos[clave] = nombre
                    if aplanar or str(p.parent) in ("", "."):
                        archivo_final = codigo + ext_salida
                    else:
                        archivo_final = (p.parent / (codigo + ext_salida)).as_posix()
                    validos.append((nombre, archivo_final))
            registros.append({
                "archivo_original": nombre, "archivo_final": archivo_final,
                "codigo": codigo, "tamano_original": "", "tamano_final": "",
                "estado": estado, "mensaje": mensaje,
            })
            if estado != "ok":
                log(f"[x] {nombre}: {estado} - {mensaje}")

        indice = {r["archivo_original"]: r for r in registros}
        opciones = dict(formato_pil=formato_pil, tol=tol, padding=padding,
                        cuadrado=square, calidad=quality, min_pixeles=min_pixeles,
                        max_size=max_size)

        escritor = EscritorZip(salida, dividir)
        conteo = {"ok": 0, "vacia": 0, "error": 0}

        def recibir(res):
            nombre, datos, estado, mensaje, antes, despues = res
            r = indice[nombre]
            r["estado"] = estado
            r["mensaje"] = mensaje
            if antes:
                r["tamano_original"] = f"{antes[0]}x{antes[1]}"
            if despues:
                r["tamano_final"] = f"{despues[0]}x{despues[1]}"
            conteo[estado] = conteo.get(estado, 0) + 1
            if datos is not None:
                escritor.agregar(r["archivo_final"], datos)
                log(f"[ok] {nombre} -> {r['archivo_final']}: {r['tamano_original']} -> {r['tamano_final']}")
            else:
                # No entró al ZIP (vacía/error): no dejar un archivo_final que confunda.
                r["archivo_final"] = ""
                log(f"[x] {nombre}: {estado} - {mensaje}")

        usar_procesos = workers != 1 and len(validos) > 1
        ex = ProcessPoolExecutor(max_workers=workers or None) if usar_procesos else None
        try:
            for i in range(0, len(validos), TAM_LOTE):
                sub = validos[i:i + TAM_LOTE]
                tareas = [(n, fuente.leer(n), opciones) for (n, _f) in sub]
                mapper = ex.map(tarea, tareas) if ex else map(tarea, tareas)
                for res in mapper:
                    recibir(res)
        finally:
            if ex is not None:
                ex.shutdown()

        escritor.cerrar()
    finally:
        fuente.cerrar()

    ruta_csv = salida.with_name("reporte.csv")
    escribir_reporte(ruta_csv, registros)

    # Resumen
    por_estado = {}
    for r in registros:
        por_estado[r["estado"]] = por_estado.get(r["estado"], 0) + 1
    log("\nResumen:")
    for estado in ("ok", "vacia", "nombre_invalido", "nombre_largo", "duplicado", "error"):
        if por_estado.get(estado):
            log(f"  {estado}: {por_estado[estado]}")
    zips = ", ".join(str(p.name) for p in escritor.rutas) or "(ninguno)"
    log(f"ZIP(s): {zips}")
    log(f"Reporte: {ruta_csv}")
    return registros


# --------------------------------------------------------------------------- #
# CLI
# --------------------------------------------------------------------------- #
def construir_parser():
    ap = argparse.ArgumentParser(
        description="Recorta fotos de productos y genera un ZIP listo para Business Central.")
    ap.add_argument("entrada", help=".zip o carpeta con las imágenes de origen")
    ap.add_argument("salida", help="ruta del .zip de destino (se le añade .zip si falta)")
    ap.add_argument("--format", dest="formato", choices=["jpg", "jpeg", "png"],
                    default="jpg", help="formato de salida (jpg o png). Def: jpg")
    ap.add_argument("--tol", type=int, default=12,
                    help="tolerancia al fondo (0-255). Súbela (25-40) para ignorar sombras suaves. Def: 12")
    ap.add_argument("--padding", type=int, default=0,
                    help="margen en píxeles alrededor del producto. Def: 0")
    ap.add_argument("--square", action="store_true",
                    help="deja el resultado en lienzo cuadrado centrado")
    ap.add_argument("--quality", type=int, default=95, help="calidad JPG (0-100). Def: 95")
    ap.add_argument("--min-pixeles", type=int, default=2, dest="min_pixeles",
                    help="píxeles mínimos por fila/columna para contar como producto. Def: 2")
    ap.add_argument("--max-size", type=int, default=1200, dest="max_size",
                    help="lado mayor máximo en píxeles; reduce, nunca amplía (0 = sin límite). Def: 1200")
    ap.add_argument("--dividir", type=int, default=0, metavar="N",
                    help="genera varios ZIP de N imágenes cada uno (0 = uno solo). Recomendado 200-300")
    ap.add_argument("--aplanar", action=argparse.BooleanOptionalAction, default=True,
                    help="deja el ZIP plano, sin subcarpetas (por defecto activado)")
    ap.add_argument("--patron-nombre", dest="patron_nombre", default=PATRON_DEFECTO,
                    help="expresión regular que debe cumplir el código (nombre sin extensión)")
    ap.add_argument("--max-nombre", type=int, default=MAX_NOMBRE_DEFECTO, dest="max_nombre",
                    help="longitud máxima del código. Def: 20")
    ap.add_argument("--workers", type=int, default=0,
                    help="procesos en paralelo (0 = automático, 1 = sin multiproceso)")
    return ap


def main(argv=None):
    a = construir_parser().parse_args(argv)
    recortar(a.entrada, a.salida, formato=a.formato, tol=a.tol, padding=a.padding,
             square=a.square, quality=a.quality, min_pixeles=a.min_pixeles,
             max_size=a.max_size, dividir=a.dividir, aplanar=a.aplanar,
             patron_nombre=a.patron_nombre, max_nombre=a.max_nombre, workers=a.workers)


if __name__ == "__main__":
    main()
