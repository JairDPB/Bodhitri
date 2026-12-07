"""Pruebas de recortar_productos.

Todas las imágenes se generan dentro del propio test; no hay archivos de apoyo.
Se usa workers=1 para no depender del multiproceso durante las pruebas.
"""
import io
import zipfile
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

import recortar_productos as rp


# --------------------------------------------------------------------------- #
# Generadores de imágenes de prueba
# --------------------------------------------------------------------------- #
def img_fondo_blanco(w=200, h=200, caja=(70, 60, 130, 140)):
    """Producto oscuro sobre fondo blanco (RGB)."""
    base = Image.new("RGB", (w, h), (255, 255, 255))
    izq, sup, der, inf = caja
    base.paste(Image.new("RGB", (der - izq, inf - sup), (200, 30, 30)), (izq, sup))
    return base


def img_transparente(w=200, h=200, caja=(70, 60, 130, 140)):
    """Producto opaco sobre fondo totalmente transparente (RGBA)."""
    base = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    izq, sup, der, inf = caja
    base.paste(Image.new("RGBA", (der - izq, inf - sup), (40, 160, 60, 255)), (izq, sup))
    return base


def img_con_ruido(w=200, h=200, caja=(70, 60, 130, 140)):
    """Fondo blanco con ruido leve (simula artefactos de JPG)."""
    rng = np.random.default_rng(0)
    arr = np.full((h, w, 3), 255, dtype=np.uint8)
    ruido = rng.integers(-6, 7, size=arr.shape)
    arr = np.clip(arr.astype(np.int16) + ruido, 0, 255).astype(np.uint8)
    izq, sup, der, inf = caja
    arr[sup:inf, izq:der] = (200, 30, 30)
    return Image.fromarray(arr, "RGB")


def img_sombra(w=200, h=200):
    """Producto arriba y una sombra gris tenue debajo (diff ~20 respecto al blanco)."""
    base = Image.new("RGB", (w, h), (255, 255, 255))
    base.paste(Image.new("RGB", (60, 80), (200, 30, 30)), (70, 40))   # producto: filas 40-120
    base.paste(Image.new("RGB", (70, 20), (235, 235, 235)), (65, 130))  # sombra: filas 130-150
    return base


def img_vacia(w=120, h=120):
    return Image.new("RGB", (w, h), (255, 255, 255))


def bytes_de(img, formato):
    b = io.BytesIO()
    img.save(b, format=formato)
    return b.getvalue()


def crear_zip(ruta, archivos):
    with zipfile.ZipFile(ruta, "w") as z:
        for nombre, datos in archivos.items():
            z.writestr(nombre, datos)


def nombres_zip(ruta):
    with zipfile.ZipFile(ruta) as z:
        return z.namelist()


def leer_zip(ruta, nombre):
    with zipfile.ZipFile(ruta) as z:
        return z.read(nombre)


def por_codigo(registros):
    return {r["codigo"]: r for r in registros}


def webp_soportado():
    try:
        Image.new("RGB", (8, 8)).save(io.BytesIO(), "WEBP")
        return True
    except Exception:
        return False


# --------------------------------------------------------------------------- #
# Pruebas
# --------------------------------------------------------------------------- #
def test_fondo_blanco_recorta_y_sale_jpg(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {"ART-001.png": bytes_de(img_fondo_blanco(), "PNG")})
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, formato="jpg", workers=1, silencioso=True)

    assert nombres_zip(salida) == ["ART-001.jpg"]
    r = por_codigo(regs)["ART-001"]
    assert r["estado"] == "ok"
    assert r["tamano_original"] == "200x200"
    # Recortado a la caja del producto (60x80 aprox.)
    w, h = map(int, r["tamano_final"].split("x"))
    assert w < 200 and h < 200
    # La salida es un JPEG válido
    img = Image.open(io.BytesIO(leer_zip(salida, "ART-001.jpg")))
    assert img.format == "JPEG"


def test_transparente_salida_png_conserva_alfa(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {"ART-002.png": bytes_de(img_transparente(), "PNG")})
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, formato="png", workers=1, silencioso=True)

    assert nombres_zip(salida) == ["ART-002.png"]
    assert por_codigo(regs)["ART-002"]["estado"] == "ok"
    img = Image.open(io.BytesIO(leer_zip(salida, "ART-002.png")))
    assert img.format == "PNG"
    assert img.mode == "RGBA"  # conserva transparencia


def test_transparente_a_jpg_se_compone_sobre_blanco(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {"ART-002.png": bytes_de(img_transparente(), "PNG")})
    salida = tmp_path / "out.zip"

    rp.recortar(entrada, salida, formato="jpg", workers=1, silencioso=True)

    img = Image.open(io.BytesIO(leer_zip(salida, "ART-002.jpg")))
    assert img.format == "JPEG"
    assert img.mode == "RGB"  # sin canal alfa


def test_ruido_jpg_se_recorta(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {"ART-003.jpg": bytes_de(img_con_ruido(), "JPEG")})
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, formato="jpg", tol=30, workers=1, silencioso=True)

    r = por_codigo(regs)["ART-003"]
    assert r["estado"] == "ok"
    w, h = map(int, r["tamano_final"].split("x"))
    assert w < 200 and h < 200


def test_sombra_suave_se_ignora_con_tol_alto(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {"ART-004.png": bytes_de(img_sombra(), "PNG")})

    out_bajo = tmp_path / "bajo.zip"
    regs_bajo = rp.recortar(entrada, out_bajo, tol=5, workers=1, silencioso=True)
    out_alto = tmp_path / "alto.zip"
    regs_alto = rp.recortar(entrada, out_alto, tol=40, workers=1, silencioso=True)

    h_bajo = int(por_codigo(regs_bajo)["ART-004"]["tamano_final"].split("x")[1])
    h_alto = int(por_codigo(regs_alto)["ART-004"]["tamano_final"].split("x")[1])
    # Con tolerancia alta la sombra no cuenta, así que el recorte es más bajo.
    assert h_alto < h_bajo


def test_imagen_vacia(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {"VACIA.png": bytes_de(img_vacia(), "PNG")})
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, workers=1, silencioso=True)

    r = por_codigo(regs)["VACIA"]
    assert r["estado"] == "vacia"
    assert r["archivo_final"] == ""   # no entró al ZIP: sin archivo_final
    assert nombres_zip(salida) == []  # no se incluye


@pytest.mark.skipif(not webp_soportado(), reason="Pillow sin soporte WEBP")
def test_entrada_webp_sale_jpg(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {"ART-007.webp": bytes_de(img_fondo_blanco(), "WEBP")})
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, formato="jpg", workers=1, silencioso=True)

    assert nombres_zip(salida) == ["ART-007.jpg"]
    assert por_codigo(regs)["ART-007"]["estado"] == "ok"


def test_nombre_largo_se_descarta(tmp_path):
    codigo = "ESTE-CODIGO-TIENE-MAS-DE-20"  # 27 caracteres
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {f"{codigo}.png": bytes_de(img_fondo_blanco(), "PNG")})
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, workers=1, silencioso=True)

    assert por_codigo(regs)[codigo]["estado"] == "nombre_largo"
    assert nombres_zip(salida) == []


def test_nombre_invalido_se_descarta(tmp_path):
    entrada = tmp_path / "in.zip"
    # El '?' no es válido en Windows ni como N.º de producto.
    crear_zip(entrada, {"MAL?CODE.png": bytes_de(img_fondo_blanco(), "PNG")})
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, workers=1, silencioso=True)

    assert por_codigo(regs)["MAL?CODE"]["estado"] == "nombre_invalido"
    assert nombres_zip(salida) == []


def test_duplicado_en_subcarpetas(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {
        "a/ART-005.jpg": bytes_de(img_fondo_blanco(), "JPEG"),
        "b/ART-005.png": bytes_de(img_fondo_blanco(), "PNG"),
    })
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, formato="jpg", workers=1, silencioso=True)

    # Solo un archivo en el ZIP, y plano.
    assert nombres_zip(salida) == ["ART-005.jpg"]
    estados = sorted(r["estado"] for r in regs)
    assert estados == ["duplicado", "ok"]
    # El conservado es el primero por orden de ruta: a/ART-005.jpg
    ok = [r for r in regs if r["estado"] == "ok"][0]
    assert ok["archivo_original"] == "a/ART-005.jpg"


def test_duplicado_por_mayusculas(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {
        "ART-006.jpg": bytes_de(img_fondo_blanco(), "JPEG"),
        "art-006.png": bytes_de(img_fondo_blanco(), "PNG"),
    })
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, formato="jpg", workers=1, silencioso=True)

    # Business Central no distingue mayúsculas: queda uno solo.
    assert len(nombres_zip(salida)) == 1
    estados = sorted(r["estado"] for r in regs)
    assert estados == ["duplicado", "ok"]


def test_zip_es_plano(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {
        "cat1/sub/ART-010.png": bytes_de(img_fondo_blanco(), "PNG"),
        "cat2/ART-011.jpg": bytes_de(img_fondo_blanco(), "JPEG"),
    })
    salida = tmp_path / "out.zip"

    rp.recortar(entrada, salida, formato="jpg", workers=1, silencioso=True)

    for n in nombres_zip(salida):
        assert "/" not in n and "\\" not in n
    assert set(nombres_zip(salida)) == {"ART-010.jpg", "ART-011.jpg"}


def test_nombres_no_cambian(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {"AbC-012_xy.png": bytes_de(img_fondo_blanco(), "PNG")})
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, formato="png", workers=1, silencioso=True)

    # Se respeta el nombre exacto (mayúsculas incluidas), solo cambia la extensión.
    assert nombres_zip(salida) == ["AbC-012_xy.png"]
    assert por_codigo(regs)["AbC-012_xy"]["codigo"] == "AbC-012_xy"


def test_max_size_reduce(tmp_path):
    entrada = tmp_path / "in.zip"
    # Producto grande: caja de 300x400 dentro de 500x600.
    crear_zip(entrada, {"ART-013.png": bytes_de(
        img_fondo_blanco(500, 600, caja=(50, 50, 350, 450)), "PNG")})
    salida = tmp_path / "out.zip"

    regs = rp.recortar(entrada, salida, formato="jpg", max_size=100, workers=1, silencioso=True)

    w, h = map(int, por_codigo(regs)["ART-013"]["tamano_final"].split("x"))
    assert max(w, h) <= 100


def test_dividir_genera_varios_zips(tmp_path):
    entrada = tmp_path / "in.zip"
    archivos = {f"ART-{i:03d}.png": bytes_de(img_fondo_blanco(), "PNG") for i in range(5)}
    crear_zip(entrada, archivos)
    salida = tmp_path / "out.zip"

    rp.recortar(entrada, salida, formato="jpg", dividir=2, workers=1, silencioso=True)

    partes = sorted(p.name for p in tmp_path.glob("out_*.zip"))
    assert partes == ["out_01.zip", "out_02.zip", "out_03.zip"]
    total = sum(len(nombres_zip(tmp_path / p)) for p in partes)
    assert total == 5
    # Ninguna parte supera el tamaño pedido.
    assert all(len(nombres_zip(tmp_path / p)) <= 2 for p in partes)


def test_reporte_csv_se_genera(tmp_path):
    entrada = tmp_path / "in.zip"
    crear_zip(entrada, {
        "ART-001.png": bytes_de(img_fondo_blanco(), "PNG"),
        "VACIA.png": bytes_de(img_vacia(), "PNG"),
    })
    salida = tmp_path / "out.zip"

    rp.recortar(entrada, salida, workers=1, silencioso=True)

    csv_path = tmp_path / "reporte.csv"
    assert csv_path.exists()
    texto = csv_path.read_text(encoding="utf-8-sig")
    assert "archivo_original" in texto.splitlines()[0]
    assert "ART-001" in texto
    assert "vacia" in texto


def test_entrada_carpeta(tmp_path):
    carpeta = tmp_path / "fotos"
    (carpeta / "sub").mkdir(parents=True)
    img_fondo_blanco().save(carpeta / "ART-020.png")
    img_fondo_blanco().save(carpeta / "sub" / "ART-021.jpg")
    salida = tmp_path / "out.zip"

    rp.recortar(carpeta, salida, formato="jpg", workers=1, silencioso=True)

    assert set(nombres_zip(salida)) == {"ART-020.jpg", "ART-021.jpg"}


def test_no_modifica_originales(tmp_path):
    entrada = tmp_path / "in.zip"
    datos = bytes_de(img_fondo_blanco(), "PNG")
    crear_zip(entrada, {"ART-030.png": datos})
    antes = entrada.read_bytes()
    salida = tmp_path / "out.zip"

    rp.recortar(entrada, salida, workers=1, silencioso=True)

    assert entrada.read_bytes() == antes
