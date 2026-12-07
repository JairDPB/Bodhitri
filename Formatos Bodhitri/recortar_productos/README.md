# Recortar productos → ZIP para Business Central

Herramienta de línea de comandos que prepara fotos de productos y genera un ZIP
listo para cargar con la extensión AL **"Importar Imágenes de Productos (ZIP)"**.

Por cada foto:

1. detecta el fondo (blanco o transparente) y recorta la caja mínima del producto;
2. opcionalmente cuadra el lienzo (`--square`) y añade margen (`--padding`);
3. reduce el lado mayor a `--max-size` (nunca amplía);
4. convierte la salida **solo a JPG o PNG** (los formatos que la extensión acepta
   de forma fiable), componiendo las transparencias sobre fondo blanco al guardar JPG;
5. usa el **nombre del archivo sin extensión** como **N.º de producto**, lo valida
   y **nunca lo cambia ni lo trunca**;
6. descarta duplicados (Business Central no distingue mayúsculas ni subcarpetas);
7. genera un **ZIP plano** (o varios con `--dividir`) y un **`reporte.csv`**.

**Nunca modifica los archivos originales.**

## Requisitos

- Windows con Python 3.10 o superior.
- Dependencias:

```powershell
pip install -r requirements.txt
```

## Uso básico

```powershell
python recortar_productos.py productos.zip salida.zip
```

- **entrada**: un `.zip` o una carpeta con las imágenes (se leen `.jpg .jpeg .png
  .bmp .gif .webp .tif .tiff`; las subcarpetas se recorren).
- **salida**: ruta del `.zip` de destino. Junto a él se escribe `reporte.csv`.

> **Recomendado (recorte ajustado a los 4 lados):** usa el modo por defecto, es
> decir **sin `--square`**. Así cada imagen queda pegada al producto por los
> cuatro lados, sin blanco lateral. Usa `--square` solo si prefieres que todas
> las imágenes salgan con el mismo marco cuadrado: eso rellena con blanco el lado
> más corto (no recorta el producto).

## Ejemplos

```powershell
# Recomendado: recorte ajustado a los 4 lados (sin blanco lateral)
python recortar_productos.py fotos\ salida.zip --format jpg

# Opcional: lienzo cuadrado uniforme (rellena con blanco; no recorta el producto)
python recortar_productos.py fotos\ salida.zip --format jpg --square

# Ignorar sombras suaves y limitar el lado mayor a 1000 px
python recortar_productos.py productos.zip salida.zip --tol 30 --max-size 1000

# Dividir en varios ZIP de 250 imágenes: salida_01.zip, salida_02.zip, ...
python recortar_productos.py productos.zip salida.zip --dividir 250
```

## Opciones

| Opción | Por defecto | Descripción |
|---|---|---|
| `--format {jpg,png}` | `jpg` | Formato de salida. La entrada puede ser webp/tif/bmp/gif: siempre se convierte. |
| `--tol N` | `12` | Tolerancia al fondo (0-255). Súbela (25-40) para ignorar sombras suaves. |
| `--padding N` | `0` | Margen en píxeles alrededor del producto. |
| `--square` | off | Lienzo cuadrado centrado (rellena con blanco; no recorta el producto). Por defecto `off` = **ajustado a los 4 lados (recomendado)**. |
| `--quality N` | `95` | Calidad JPG (0-100). |
| `--min-pixeles N` | `2` | Píxeles mínimos por fila/columna para contar como producto (ignora motas). |
| `--max-size N` | `1200` | Lado mayor máximo; reduce, nunca amplía (`0` = sin límite). |
| `--dividir N` | `0` | Genera varios ZIP de N imágenes (`0` = uno solo). **Recomendado 200-300.** |
| `--aplanar` / `--no-aplanar` | `--aplanar` | ZIP plano sin subcarpetas (recomendado; la extensión ignora las subcarpetas). |
| `--patron-nombre REGEX` | `^[^\/:*?"<>\|]{1,20}$` | Expresión regular que debe cumplir el código. |
| `--max-nombre N` | `20` | Longitud máxima del código. |
| `--workers N` | `0` | Procesos en paralelo (`0` = automático, `1` = sin multiproceso). |

## Reglas que impone la extensión AL (y cómo las cumple la herramienta)

- **Formatos**: la extensión solo acepta `jpg/jpeg/png/bmp/gif`. Para no depender
  de bmp/gif, la salida se fuerza a **jpg o png**.
- **Nombre = N.º de producto**, máximo 20 caracteres. Se respeta **tal cual**
  (incluidas mayúsculas/minúsculas). No se trunca nunca.
- **Un solo archivo por producto**: no se usa el sufijo `_2`. Si un mismo código
  aparece más de una vez (otra subcarpeta, otra extensión u otras mayúsculas,
  porque Business Central no distingue mayúsculas), se conserva **solo el primero
  por orden alfabético de ruta** y el resto se marca como `duplicado`.
- **Subcarpetas**: el ZIP se genera plano.

## reporte.csv

Se genera junto al ZIP, codificado en UTF-8 con BOM (se abre directamente en
Excel). Columnas:

`archivo_original`, `archivo_final`, `codigo`, `tamano_original`,
`tamano_final`, `estado`, `mensaje`.

Estados posibles:

| Estado | Significado |
|---|---|
| `ok` | Recortada e incluida en el ZIP. |
| `vacia` | No se detectó producto (imagen en blanco). No se incluye. |
| `nombre_invalido` | Nombre vacío o con caracteres no válidos. No se incluye. |
| `nombre_largo` | El código supera `--max-nombre` (20). No se incluye. |
| `duplicado` | Mismo código que otro archivo ya incluido. No se incluye. |
| `error` | Fallo al procesar esa imagen. No se incluye (no detiene el lote). |

## Supuestos adoptados (ante puntos ambiguos)

- **La salida es siempre un ZIP** (no una carpeta), por ser lo que carga la
  extensión. Si la ruta de salida no termina en `.zip`, se le añade.
- **Orden de duplicados**: "el primero" se decide por orden alfabético de ruta
  **sin distinguir mayúsculas**, para que el resultado sea estable.
- **`reporte.csv`** se escribe en la misma carpeta que el ZIP de salida.
- Con `--dividir`, cada parte lleva sufijo de dos dígitos: `salida_01.zip`,
  `salida_02.zip`, … Solo cuentan las imágenes `ok`.
- **`--max-nombre`** y `--patron-nombre` son independientes: un nombre que supera
  el máximo se marca como `nombre_largo` aunque el patrón también lo rechazaría.

## Pruebas

```powershell
pip install pytest
pytest -q
```

Las pruebas generan sus propias imágenes (fondo blanco, transparente, ruido JPG,
sombra suave, imagen vacía, entrada webp, nombre de más de 20 caracteres y el
mismo código en dos carpetas o con distintas mayúsculas) y verifican que el ZIP
es plano, que los nombres no cambian y que no hay duplicados.
