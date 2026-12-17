# API — Flujo diario de pagos (Gen. Journal Line)

API personalizada de Business Central que expone la tabla **Gen. Journal Line (81)**
como entidad OData v4, para que un flujo de **Power Automate** cree líneas de
"Diarios de pagos" a partir de los valores de una **lista de SharePoint**.

> **Patrón:** 1 fila de SharePoint → 1 POST → 1 línea de diario (sin registrar).
> El registro/posting del diario se hace dentro de BC (queda fuera de esta API).

- **Objeto:** `page 50100 "BDT Gen. Journal Line API"` → [Pag50100.GenJournalLineAPI.al](pages/Pag50100.GenJournalLineAPI.al)
- **Tabla origen:** `Gen. Journal Line` (81)
- **Clave OData:** `SystemId` (estable; no requiere conocer el `N.º línea`)

> ### Nota sobre los nombres en español
> En una API **personalizada**, lo que Power Automate muestra como nombre de
> cada campo es el **nombre de la propiedad JSON** (= nombre del control en AL),
> **no** el `Caption`. La API estándar de BC se ve en español porque el conector
> de Microsoft está localizado. Por eso aquí los campos se llaman en español
> (camelCase, sin acentos), p. ej. `fechaRegistro`, `numeroCuenta`,
> `tipoMovimiento`; y el `Caption` además lleva el texto exacto de BC.

---

## 1. Endpoint

```
https://api.businesscentral.dynamics.com/v2.0/{tenantId}/{environment}/api/bodhitri/pagos/v1.0/companies({companyId})/genJournalLines
```

| Parte          | Valor              |
|----------------|--------------------|
| `apiPublisher` | `bodhitri`         |
| `apiGroup`     | `pagos`            |
| `apiVersion`   | `v1.0`             |
| EntitySet      | `genJournalLines`  |

Para obtener `{companyId}`:
`.../api/bodhitri/pagos/v1.0/companies` → toma el `id` (GUID) de tu empresa.

---

## 2. Mapeo de campos — propiedad API ⇄ Tabla 81 ⇄ columna SharePoint

| Propiedad API (JSON)          | Caption / columna en BC        | Campo tabla "Gen. Journal Line" | Tipo      | Columna SharePoint | Notas |
|-------------------------------|--------------------------------|---------------------------------|-----------|--------------------|-------|
| `nombrePlantilla`             | Nombre plantilla               | Journal Template Name           | Code[10]  | Plantilla          | **Requerido**. Plantilla del diario. |
| `nombreSeccion`               | Nombre sección                 | Journal Batch Name              | Code[10]  | Seccion            | **Requerido**. P. ej. `TESORERIA`. |
| `numeroLinea`                 | N.º línea                      | Line No.                        | Integer   | — (no enviar)      | Solo lectura. Lo asigna el servidor. |
| `fechaRegistro`               | Fecha registro                 | Posting Date                    | Date      | FechaExtracto      | Si va vacío usa la fecha de trabajo. |
| `fechaDocumento`              | Fecha documento                | Document Date                   | Date      |                    | |
| `tipoDocumento`               | Tipo documento                 | Document Type                   | Enum      |                    | Pagos: `Payment`. Ver valores abajo. |
| `numeroDocumento`             | N.º documento                  | Document No.                    | Code[20]  |                    | |
| `numeroDocumentoExterno`      | N.º documento externo          | External Document No.           | Code[35]  |                    | |
| `tipoMovimiento`              | Tipo mov.                      | Account Type                    | Enum      | (constante)        | Pago a proveedor: `Vendor`. Ver valores. |
| `numeroCuenta`                | N.º cuenta                     | Account No.                     | Code[20]  | ReferenciaNit      | N.º del proveedor/cliente/cuenta. |
| `descripcion`                 | Descripción                    | Description                     | Text[100] | ReferenciaPago     | |
| `codigoDivisa`                | Cód. divisa                    | Currency Code                   | Code[10]  |                    | Vacío = moneda local. |
| `importe`                     | Importe                        | Amount                          | Decimal   | Monto              | Signo según contabilidad (ver §5). |
| `importeMonedaLocal`          | Importe ($)                    | Amount (LCY)                    | Decimal   | — (no enviar)      | Solo lectura (lo calcula BC). |
| `tipoContrapartida`           | Tipo contrapartida             | Bal. Account Type               | Enum      | (constante)        | Banco: `Bank Account`. |
| `cuentaContrapartida`         | Cta. contrapartida             | Bal. Account No.                | Code[20]  |                    | N.º de banco/cuenta (p. ej. `001`). |
| `liquidarPorTipoDocumento`    | Liq. por tipo documento        | Applies-to Doc. Type            | Enum      |                    | Saldar factura: `Invoice`. |
| `liquidarPorNumeroDocumento`  | Liq. por n.º documento         | Applies-to Doc. No.             | Code[20]  |                    | N.º de la factura a saldar. |
| `idLiquidacion`               | Liq. por Id.                   | Applies-to ID                   | Code[50]  |                    | Alternativa a Tipo/N.º. |
| `fechaVencimiento`            | Fecha vencimiento              | Due Date                        | Date      |                    | |
| `codigoFormaPago`             | Cód. forma pago                | Payment Method Code             | Code[10]  |                    | |
| `referenciaPago`              | Referencia pago                | Payment Reference               | Code[50]  |                    | |
| `numeroAcreedor`              | N.º acreedor                   | Creditor No.                    | Code[20]  |                    | |
| `tipoPagoPorBanco`            | Tipo pago por banco            | Bank Payment Type               | Enum      |                    | P. ej. `Manual Check`. Ver valores. |
| `cuentaBancariaDestinatario`  | Cta. bancaria destinatario     | Recipient Bank Account          | Code[20]  |                    | |
| `mensajeAlDestinatario`       | Mensaje al destinatario        | Message to Recipient            | Text[140] |                    | |
| `grupoContableIVANegocio`     | Grupo contable IVA negocio     | VAT Bus. Posting Group          | Code[20]  |                    | |
| `comentario`                  | Comentario                     | Comment                         | Text[80]  | Descripción        | |
| `codigoDimension1`            | Cód. dimensión 1               | Shortcut Dimension 1 Code       | Code[20]  |                    | Opcional. |
| `codigoDimension2`            | Cód. dimensión 2               | Shortcut Dimension 2 Code       | Code[20]  |                    | Opcional. |
| `id`                          | Id                             | SystemId                        | GUID      | — (no enviar)      | Clave. Devuelta al crear. |
| `lastModifiedDateTime`        | Última modificación            | SystemModifiedAt                | DateTime  | — (no enviar)      | Solo lectura. |

### Valores de los Enum (enviar el texto exacto)

- **`tipoDocumento` / `liquidarPorTipoDocumento`** (`Gen. Journal Document Type`):
  `" "` (vacío), `Payment`, `Invoice`, `Credit Memo`, `Finance Charge Memo`, `Reminder`, `Refund`
- **`tipoMovimiento` / `tipoContrapartida`** (`Gen. Journal Account Type`):
  `G/L Account`, `Customer`, `Vendor`, `Bank Account`, `Fixed Asset`, `IC Partner`, `Employee`, `Allocation Account`
- **`tipoPagoPorBanco`** (`Bank Payment Type`):
  `" "` (vacío), `Computer Check`, `Manual Check`, `Electronic Payment`, `Electronic Payment-IAT`

---

## 3. Ejemplo de cuerpo (POST) — pago a proveedor saldando una factura

```http
POST .../companies({companyId})/genJournalLines
Content-Type: application/json
```
```json
{
  "nombrePlantilla": "PAGOS",
  "nombreSeccion": "TESORERIA",
  "fechaRegistro": "2026-05-06",
  "tipoDocumento": "Payment",
  "numeroDocumento": "PAG-000123",
  "tipoMovimiento": "Vendor",
  "numeroCuenta": "901710024",
  "descripcion": "Pago NUEVA VANSOLIX S.A.",
  "importe": -207421.30,
  "tipoContrapartida": "Bank Account",
  "cuentaContrapartida": "001",
  "liquidarPorTipoDocumento": "Invoice",
  "liquidarPorNumeroDocumento": "FAC-0098",
  "tipoPagoPorBanco": "Manual Check"
}
```

La respuesta incluye `id` (SystemId) y `numeroLinea` ya asignados.

---

## 4. Flujo en Power Automate (paso a paso)

1. **Disparador:** *When an item is created/modified* (SharePoint) o *Recurrence* + *Get items*.
2. **(Recomendado) Filtra** las filas pendientes con una columna de estado, p. ej. `Estado eq 'Pendiente'`.
3. **Apply to each** sobre los `value` de *Get items*.
4. Dentro del bucle, acción del conector **Business Central** → **"Create record (V3)"**:
   - API category `bodhitri`, tabla `genJournalLines`.
   - Mapea cada columna de SharePoint a su propiedad según §2
     (los campos ahora aparecen en español: `nombreSeccion`, `numeroCuenta`,
     `fechaRegistro`, `importe`, `descripcion`…).
   - Para `tipoMovimiento` y `tipoContrapartida` usa valores constantes
     (`Vendor`, `Bank Account`).
   - **Alternativa:** acción **HTTP** (POST al endpoint del §1) con OAuth 2.0.
5. **(Recomendado)** Tras crear, **Update item** en SharePoint marcando `Estado = 'Creado'`
   y guardando el `id`/`numeroLinea` devueltos (idempotencia y trazabilidad).
6. **Control de errores:** configura *Run after* (has failed) para marcar `Estado = 'Error'`
   y registrar el mensaje, así una fila mala no detiene el lote.

> **Idempotencia:** procesa solo filas en estado `Pendiente`, o usa
> `numeroDocumento` como referencia única antes de crear, para evitar duplicados.

---

## 5. Notas importantes

- **Signo del importe (`importe`):** en un pago a proveedor con contrapartida banco,
  la línea del proveedor suele ir **negativa** (como en tu captura: `-207.421,30`).
  El signo depende de tu configuración contable; valida con un caso real antes de
  operar en producción.
- **Validaciones:** la API ejecuta las mismas validaciones de campo que la ficha del
  diario (resuelve proveedor/banco, fechas, liquidación a documentos…). Envía los
  campos en el orden de §2 (de arriba a abajo) para que las dependencias se resuelvan
  bien (p. ej. `tipoMovimiento` **antes** que `numeroCuenta`).
- **Permisos:** la credencial que usa Power Automate necesita el conjunto de permisos
  **"BDT Pagos API"** ([Per50100.PagosAPI.al](permissions/Per50100.PagosAPI.al)) o uno
  que otorgue `tabledata 81 = RIMD` y ejecución de la página 50100.
- **Registro (posting):** esta API **no registra** el diario. El registro se hace en BC.
- **Nombres de la API** (`bodhitri` / `pagos` / `v1.0`) y de la entidad se pueden cambiar
  en las propiedades de [Pag50100.GenJournalLineAPI.al](pages/Pag50100.GenJournalLineAPI.al);
  si los cambias, actualiza la URL del §1.

---

## 6. Publicar / actualizar la extensión

- **Compilar:** `Ctrl+Shift+B` en VS Code (o `AL: Package`).
- **Publicar:** `F5` (publish + debug) o `Ctrl+F5` (publish sin debug) contra el sandbox
  de [.vscode/launch.json](.vscode/launch.json).
- Rango de IDs del proyecto: **50100–50149** (`app.json`). Objetos: página `50100`
  (diario, escritura), página `50101` (Item), página `50102` (diario de pagos
  PAGOS/TESORERIA), permission set `50100`.
- Tras publicar, **refresca la conexión de Business Central en Power Automate** para que
  aparezcan las APIs `bodhitri/pagos` (`genJournalLines`, `paymentJournalLines`) y
  `bodhitri/maestros` (`items`).

---

## 7. API de Item (maestro de artículos)

Expone la tabla **Item (27)** con campos que la API estándar `items` **no** trae, para
leerlos/actualizarlos desde Power Automate.

- **Objeto:** `page 50101 "BDT Item API"` → [Pag50101.ItemAPI.al](pages/Pag50101.ItemAPI.al)
- **Endpoint:** `.../api/bodhitri/maestros/v1.0/companies({companyId})/items`
- **Clave OData:** `SystemId` (`id`). Localiza artículos por `numero` (= `No.`), p. ej.
  `.../items?$filter=numero eq '1000'`.

| Propiedad API (JSON)     | Campo tabla Item              | Tipo      | Origen | Notas |
|--------------------------|-------------------------------|-----------|--------|-------|
| `id`                     | SystemId                      | GUID      | —      | Clave (solo lectura). |
| `numero`                 | No.                           | Code[20]  | std    | Localizar/filtrar. |
| `descripcion`            | Description                   | Text[100] | std    | |
| `tipo`                   | Type                          | Enum      | std    | `Inventory` / `Service` / `Non-Inventory`. |
| `unidadMedidaBase`       | Base Unit of Measure          | Code[10]  | std    | |
| `codCategoria`           | Item Category Code            | Code[20]  | std    | |
| `origen`                 | LyL OrigenLP                  | Text[100] | LyL    | Requiere dependencia `LyLVariantsExt`. |
| `codGrupoImpuestoCompra` | Tax Group Code                | Code[20]  | std    | |
| `grupoContableProdGen`   | Gen. Prod. Posting Group      | Code[20]  | std    | |
| `grupoRegistroInventario`| Inventory Posting Group       | Code[20]  | std    | |
| `politicaEnsamblado`     | Assembly Policy               | Enum      | std    | `Assemble-to-Stock` / `Assemble-to-Order`. |
| `codGrupoImpuestoVenta` ⚠️| D365L CO Sales Tax Group Code | Code[20]  | D365L  | Activo; requiere descargar el símbolo (ver abajo). |

### ⚠️ `D365L CO Sales Tax Group Code` — descargar símbolo

La **dependencia ya está declarada** en `app.json` (D365LATAM - Colombia Localization,
`badb1d5c-…`) y el campo ya está **activo** en la página. Solo falta el archivo de símbolos:

1. En VS Code: `Ctrl+Shift+P` → **"AL: Download Symbols"** (con el sandbox de
   [.vscode/launch.json](.vscode/launch.json)). Como la dependencia está en `app.json`,
   esto baja el símbolo de **D365LATAM** (y de LyL/Microsoft) a `.alpackages`.
2. Compila (`Ctrl+Shift+B`). Hasta ese momento verás `error AL1022` (símbolo no encontrado);
   es esperado y desaparece al descargar.

> Si el nombre real del campo difiere de `"D365L CO Sales Tax Group Code"`, el compilador
> lo indicará tras descargar; ajusta el nombre en [Pag50101.ItemAPI.al](pages/Pag50101.ItemAPI.al).

> **Dependencias añadidas:** este proyecto ahora depende de `LyLVariantsExt` (L&L Consultores,
> por `LyL OrigenLP`) y de `D365LATAM - Colombia Localization` (por `codGrupoImpuestoVenta`). La
> extensión no se podrá instalar en un entorno que no tenga ambas instaladas.

---

## 8. API del Diario de pagos (PAGOS / TESORERIA)

Expone la tabla **Gen. Journal Line (81)** **filtrada al diario de pagos** (plantilla
`PAGOS`, sección `TESORERIA`) con un conjunto reducido de campos, para **leer y
escribir** sus líneas desde Power Automate. A diferencia de `genJournalLines` (§1),
esta entidad **solo** ve ese diario y **no** el resto de diarios.

- **Objeto:** `page 50131 "BDT Payment Journal Line API"` → [Pag50102.PaymentJournalLineAPI.al](pages/Pag50102.PaymentJournalLineAPI.al)
- **Tabla origen:** `Gen. Journal Line` (81), filtrada por `SourceTableView`.
- **Clave OData:** `SystemId` (`id`). El `numeroLinea` (N.º línea) lo asigna el servidor.
- **Endpoint:**

```
https://api.businesscentral.dynamics.com/v2.0/{tenantId}/{environment}/api/bodhitri/pagos/v1.0/companies({companyId})/paymentJournalLines
```

### Campos expuestos

| Propiedad API (JSON)    | Caption BC              | Campo tabla 81 (id)          | Tipo      | Notas |
|-------------------------|-------------------------|------------------------------|-----------|-------|
| `id`                    | Id                      | SystemId                     | GUID      | Clave (solo lectura). No renombrar: la usa el conector de BC. |
| `fechaDeRegistro`       | Fecha de registro       | Posting Date (5)             | Date      | Si va vacío usa la fecha de trabajo. |
| `tipoDeMovimiento`      | Tipo de movimiento      | Account Type (3)             | Enum      | `G/L Account`, `Vendor`, `Bank Account`… |
| `numeroDeCuenta`        | Número de cuenta        | Account No. (4)              | Code[20]  | N.º del proveedor/cliente/cuenta. |
| `codigoFormaDePago`     | Código de forma de pago | Payment Method Code (172)    | Code[10]  | P. ej. `TRANSF`. |
| `importe`               | Importe                 | Amount (13)                  | Decimal   | Signo según contabilidad. |
| `tipoDeContrapartida`   | Tipo de contrapartida   | Bal. Account Type (63)       | Enum      | Banco: `Bank Account`. |
| `cuentaDeContrapartida` | Cuenta de contrapartida | Bal. Account No. (11)        | Code[20]  | N.º de banco/cuenta. |
| `numeroDeTercero`       | Número de tercero       | D365L CO Third No. (66837)   | Code[35]  | Localización Colombia (D365LATAM). |
| `TipoRegistroGen`       | Tipo de Registro Gen    | Gen. Posting Type (10)       | Enum      | ` `, `Purchase`, `Sale`. |
| `NDocumento`            | N.º de documento        | Document No. (7)             | Code[20]  | **Autonumerado** desde la serie `EGRESO` si va vacío (ver abajo). |
| `numeroDeLinea`         | Número de línea         | Line No. (2)                 | Integer   | Solo lectura. Lo asigna el servidor. |
| `ultimaModificacion`    | Última modificación     | SystemModifiedAt             | DateTime  | Solo lectura. |

### Numeración automática del N.º de documento

`NDocumento` (**Document No.**, campo 7) se **autonumera en el
servidor** cuando el POST no lo trae (o lo trae vacío), con **un egreso por
proveedor**:

- **Mismo proveedor y misma fecha de registro → mismo N.º de documento.** Si el
  diario (`PAGOS`/`TESORERIA`) ya tiene una línea de ese proveedor (tipo de
  movimiento `Vendor`) con la misma `fechaDeRegistro`, la línea nueva reutiliza su
  `Document No.`: varias facturas de un proveedor se pagan con un solo egreso. La
  búsqueda se hace con el mismo bloqueo del N.º de línea, así que las iteraciones
  en paralelo del "Aplicar a cada uno" no pueden crear dos egresos para el mismo
  proveedor.
- **Proveedor sin líneas en el diario (o con otra fecha) → número nuevo.**
  `OnInsertRecord` llama a
  `codeunit 310 "No. Series".GetNextNo('EGRESO', "Posting Date")` — la misma API
  estándar que usa BC para numerar cualquier documento.
- Eso **consume** la serie: actualiza `Últ. nº utilizado` / `Últ. fecha utilizada`
  de la línea de la serie (tabla **No. Series Line** 309). Si el último usado es
  `EGR7449`, la línea creada recibe **`EGR7450`**.
- La fecha usada para elegir la línea de la serie es la `fechaDeRegistro` de la
  línea (ya resuelta a `WorkDate()` si el flujo no la envía).
- Si el flujo **sí** manda `NDocumento`, se respeta ese valor y **no** se
  consume la serie.
- El número asignado vuelve en la respuesta del POST, así que Power Automate
  puede guardarlo (p. ej. escribirlo de vuelta en SharePoint).

**Requisitos de configuración en BC** (página *Nos. serie*):

| Requisito | Dónde |
|---|---|
| Existe la serie `EGRESO` | `No. Series` (308) |
| `Numeración predet.` = Sí | `No. Series`.`Default Nos.` |
| Tiene una línea con `N.º inicial` y `Fecha inicial` ≤ fecha de registro | `No. Series Line` (309) |
| El usuario de integración tiene el permission set **BDT Pagos API** | incluye `tabledata "No. Series" = R` y `"No. Series Line" = RIMD` |

Si la serie no existe, no es automática o no tiene línea vigente para esa fecha,
BC lanza su error estándar y **el POST falla** (400) — a propósito: es preferible
a insertar la línea con el N.º de documento en blanco.

Para cambiar de serie edita `DocNoSeriesTok` en
[Pag50102.PaymentJournalLineAPI.al](pages/Pag50102.PaymentJournalLineAPI.al).

> ⚠️ **Antes de publicar, verifica la serie de la sección `TESORERIA`**
> (`Gen. Journal Batch`.`No. Series`, en *Secciones diario general*). BC también
> usa esa serie al **registrar**, para el `Document No.` (ver
> `GenJnlPostBatch.CheckDocumentNo`). Si fuese `EGRESO`, el número se consumiría
> dos veces o el registro podría fallar. Debe ser otra serie, o estar vacía.

> **Plantilla/Sección fijas:** no se envían desde el flujo. La API los fija a
> `PAGOS`/`TESORERIA` (filtro en `SourceTableView` para leer, y en `OnInsertRecord`
> al crear). Para apuntar a otro diario, cambia esos dos literales en
> [Pag50102.PaymentJournalLineAPI.al](pages/Pag50102.PaymentJournalLineAPI.al)
> (deben coincidir en ambos sitios).

### Ejemplo (POST) — crear una línea de pago

```json
{
  "fechaDeRegistro": "2026-07-29",
  "tipoDeMovimiento": "Vendor",
  "numeroDeCuenta": "901710024",
  "codigoFormaDePago": "TRANSF",
  "importe": -207421.30,
  "tipoDeContrapartida": "Bank Account",
  "cuentaDeContrapartida": "001"
}
```

La respuesta incluye `id` y `numeroDeLinea` asignados. Para **leer** el diario:
`GET .../paymentJournalLines` (opcionalmente `?$filter=numeroDeCuenta eq '901710024'`).

> **Permisos:** usa el conjunto **"BDT Pagos API"** ([Per50100.PagosAPI.al](permissions/Per50100.PagosAPI.al)),
> que ya incluye `page "BDT Payment Journal Line API" = X`, `tabledata 81 = RIMD`
> y, para la autonumeración, `tabledata "No. Series" = R` + `tabledata "No. Series Line" = RIMD`.

> **Símbolo D365LATAM:** el campo `numeroTercero` usa `"D365L CO Third No."` de la
> localización Colombia. El símbolo **ya está** en `.alpackages` y el proyecto **compila**
> (verificado). Solo requiere que la app D365LATAM esté instalada en el entorno destino.

---

## 9. API de Tipos de cambio (divisas)

Expone la tabla **Currency Exchange Rate (330)** —los tipos de cambio de cada divisa— para
leer/crear/actualizar desde Power Automate el valor en moneda extranjera y su conversión a
la moneda local.

- **Objeto:** `page 50137 "BDT Currency Exch. Rate API"` → [Pag50137.CurrencyExchRateAPI.al](pages/Pag50137.CurrencyExchRateAPI.al)
- **Endpoint:** `.../api/bodhitri/maestros/v1.0/companies({companyId})/currencyExchangeRates`
- **Clave OData:** `SystemId` (`id`). Clave real de la fila: `codDivisa` + `fechaInicial`.

| Propiedad API (JSON)            | Campo tabla 330              | Tipo     | Significado |
|---------------------------------|-----------------------------|----------|-------------|
| `codDivisa`                     | Currency Code               | Code[10] | Divisa del tipo de cambio (p. ej. `USD`). |
| `fechaInicial`                  | Starting Date               | Date     | Desde cuándo rige este tipo de cambio. |
| `importeTipoCambio`             | Exchange Rate Amount        | Decimal  | **Valor en moneda extranjera** (base, p. ej. 1). |
| `importeTipoCambioRelacional`   | Relational Exch. Rate Amount| Decimal  | **Conversión a moneda local** (p. ej. 4000). |
| `codDivisaRelacional`           | Relational Currency Code    | Code[10] | Divisa relacional (normalmente vacío = local). |
| `id` / `lastModifiedDateTime`   | SystemId / SystemModifiedAt | —        | Clave / auditoría (solo lectura). |

**Conversión:** `ImporteLocal = ImporteExtranjero × (importeTipoCambioRelacional / importeTipoCambio)`.
Ejemplo: `importeTipoCambio = 1`, `importeTipoCambioRelacional = 4000` → 1 USD = 4000 (local).

**Leer el último tipo de cambio de una divisa:**
```
GET .../currencyExchangeRates?$filter=codDivisa eq 'USD'&$orderby=fechaInicial desc&$top=1
```

**Crear/actualizar un tipo de cambio (POST):**
```json
{
  "codDivisa": "USD",
  "fechaInicial": "2026-12-09",
  "importeTipoCambio": 1,
  "importeTipoCambioRelacional": 4000
}
```

> **Permisos:** incluido en **"BDT Pagos API"** ([Per50100.PagosAPI.al](permissions/Per50100.PagosAPI.al))
> con `tabledata "Currency Exchange Rate" = RIMD` y `page "BDT Currency Exch. Rate API" = X`.

---

## 10. API de Movimientos de cliente (cartera)

Expone la tabla **Cust. Ledger Entry (21)** —"Movs. clientes"— como entidad OData v4 de
**solo lectura**, para consumir la cartera por cliente desde Power Automate.

- **Objeto:** `page 50138 "BDT Cust. Ledger Entry API"` → [Pag50138.CustLedgerEntryAPI.al](pages/Pag50138.CustLedgerEntryAPI.al)
- **Endpoint:** `.../api/bodhitri/contabilidad/v1.0/companies({companyId})/customerLedgerEntries`
- **Clave OData:** `SystemId` (`id`). Hermana de la API de proveedores (50136).

| Propiedad API (JSON) | Campo tabla 21 | Tipo | Notas |
|----------------------|----------------|------|-------|
| `id`                 | SystemId       | GUID | Clave (solo lectura). |
| `numeroMovimiento`   | Entry No. (1)  | Integer | Único/creciente: traer solo lo nuevo (`numeroMovimiento gt N`). |
| `numeroDeCliente`    | Customer No. (3) | Code[20] | |
| `numeroDeDocumento`  | Document No. (6) | Code[20] | |
| `importePendiente`   | Remaining Amount (14) | Decimal | FlowField (se calcula). No filtrable/ordenable. |
| `fechaVencimiento`   | Due Date (37)  | Date | |
| `alias`              | *(calculado)*  | Text | `Search Name` del cliente. **No filtrable/ordenable.** |

### Sobre el `alias`

La columna **"Alias"** de "Movs. clientes" **no es un campo de la tabla 21** (en la
localización D365LATAM es una expresión de página), por eso **no aparece en Inspección
de la página → Campos de tabla**. Esta API lo resuelve buscando el cliente y tomando su
**`Search Name`** (nombre de búsqueda, normalmente en mayúsculas) en `OnAfterGetRecord`
con caché — exactamente igual que la API de movimientos de proveedor (50136). Por ser
calculado, no se puede usar en `$filter` ni `$orderby`.

**Leer movimientos abiertos de un cliente** (ejemplo):
```
GET .../customerLedgerEntries?$filter=numeroDeCliente eq '901946512'
```

> **Permisos:** incluido en **"BDT Pagos API"** con `tabledata "Cust. Ledger Entry" = R`
> (+ `Customer = R` para el alias) y `page "BDT Cust. Ledger Entry API" = X`.
> Para traer solo movimientos **abiertos** o con **saldo**, se pueden exponer también
> `abierto` (Open) e importes como en la API de proveedores — pídelo si lo necesitas.

---

## 11. API del Diario de recepción de efectivo (sección RC)

Gemela de la API del diario de pagos (§8) para los **recaudos**. La usa el flujo que envía a
BC las líneas del **Cuadro de recaudos BH** (app *Caudal · Pagos y bancos*, camino
*Recibos de caja*). Ruta en BC: **Tesorería > Diario de recepción de efectivo > RC**.

- **Objeto:** `page 50139 "BDT Cash Receipt Jnl. Line API"` → [Pag50139.CashReceiptJournalLineAPI.al](pages/Pag50139.CashReceiptJournalLineAPI.al)
- **Endpoint:**

```
https://api.businesscentral.dynamics.com/v2.0/{tenantId}/{environment}/api/bodhitri/pagos/v1.0/companies({companyId})/cashReceiptJournalLines
```

- **Plantilla:** no está fija. La API usa la plantilla de tipo **Recepción de efectivo**
  (no periódica) que tenga la sección **RC**. Si no hay ninguna o hay varias, responde con
  un error que lo explica.
- **Campos:** **los mismos nombres JSON que `paymentJournalLines`** (§8), para armar el
  flujo copiando el de pagos: `fechaDeRegistro`, `tipoDeMovimiento`, `numeroDeCuenta`,
  `codigoFormaDePago`, `codigoMoneda`, `importe`, `tipoDeContrapartida`,
  `cuentaDeContrapartida`, `numeroDeTercero`, `TipoRegistroGen`, `NDocumento`,
  `LiqTipoDocumento`, `LiqNDocumento`, `Description` (+ `id`, `numeroDeLinea`, `ultimaModificacion`).
- **N.º de documento (un recibo por cliente y fecha)**, si el flujo no lo envía:
  - mismo cliente y misma `fechaDeRegistro` ya en el diario → reutiliza su N.º y la línea
    se coloca justo después de las de ese recibo;
  - si no → siguiente número **de la serie de la sección RC**, y **se consume**
    (`GetNextNo`), igual que la serie `EGRESO` en pagos: actualiza *Últ. n.º utilizado*
    y cada recibo continúa desde el último usado.
- **Requisitos:** la sección RC debe tener **serie de numeración** (*Secciones diario
  general* → `Nos. serie`) y esa serie debe tener **Nos. manuales** activado. Al registrar,
  BC compara el N.º de documento con el siguiente de la serie de la sección; como ya se
  consumió al crear la línea, no coincide y BC exige números manuales.

### Ejemplo (POST) — recaudo de un cliente saldando su factura

```json
{
  "fechaDeRegistro": "2026-12-16",
  "tipoDeMovimiento": "Customer",
  "numeroDeCuenta": "C00010",
  "importe": -1500000,
  "tipoDeContrapartida": "Bank Account",
  "cuentaDeContrapartida": "001",
  "numeroDeTercero": "900123456",
  "LiqTipoDocumento": "Invoice",
  "LiqNDocumento": "FV-000123"
}
```

> El importe del cliente va **negativo** (abono a su cuenta) con contrapartida banco;
> valida el signo con un caso real antes de operar en producción.

> **Permisos:** incluido en **"BDT Pagos API"** con `page "BDT Cash Receipt Jnl. Line API" = X`,
> `tabledata "Gen. Journal Template" = R` y `tabledata "Gen. Journal Batch" = R`.
> Tras publicar, refresca la conexión de Business Central en Power Automate para que
> aparezca `cashReceiptJournalLines`.
