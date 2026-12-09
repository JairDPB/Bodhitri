// =============================================================================
// Page (API): BDT Currency Exch. Rate API (50137)
// -----------------------------------------------------------------------------
// Expone la tabla estándar "Currency Exchange Rate" (330) —los tipos de cambio de
// cada divisa— como entidad OData v4 para leer/crear/actualizar desde Power
// Automate el valor en moneda extranjera y su conversión a la moneda local.
//
// Significado de los importes (clave del tipo de cambio):
//   * importeTipoCambio           (Exchange Rate Amount)          = valor en la
//     moneda EXTRANJERA que sirve de base (p. ej. 1 o 100).
//   * importeTipoCambioRelacional (Relational Exch. Rate Amount)  = su equivalencia
//     en la moneda LOCAL/relacional (p. ej. 4000).
//   Ejemplo: importeTipoCambio = 1 y importeTipoCambioRelacional = 4000  ->
//            1 USD = 4000 (moneda local).
//   Conversión:  ImporteLocal = ImporteExtranjero * (relacional / tipoCambio).
//
// Identificación de la fila (clave primaria de la tabla): codDivisa + fechaInicial.
//   Para leer el último tipo de cambio de una divisa, filtra por codDivisa y toma
//   la mayor fechaInicial:
//     .../currencyExchangeRates?$filter=codDivisa eq 'USD'&$orderby=fechaInicial desc&$top=1
//
// Clave OData estable: SystemId ('id').
//
// Endpoint (entorno online):
//   .../api/bodhitri/maestros/v1.0/companies({id})/currencyExchangeRates
// =============================================================================
page 50137 "BDT Currency Exch. Rate API"
{
    PageType = API;
    Caption = 'Currency Exchange Rates API';
    APIPublisher = 'bodhitri';
    APIGroup = 'maestros';
    APIVersion = 'v1.0';
    EntityName = 'currencyExchangeRate';
    EntitySetName = 'currencyExchangeRates';
    EntityCaption = 'Tipo de cambio';
    EntitySetCaption = 'Tipos de cambio';
    SourceTable = "Currency Exchange Rate";
    DelayedInsert = true;
    ODataKeyFields = SystemId;
    Extensible = false;

    layout
    {
        area(Content)
        {
            repeater(Rates)
            {
                field(id; Rec.SystemId)
                {
                    Caption = 'Id';
                    Editable = false;
                }

                // --- Clave: divisa + fecha de vigencia -------------------------
                field(codDivisa; Rec."Currency Code")
                {
                    Caption = 'Cód. divisa';
                }
                field(fechaInicial; Rec."Starting Date")
                {
                    Caption = 'Fecha inicial';
                }

                // --- Valor extranjero y conversión a local ---------------------
                field(importeTipoCambio; Rec."Exchange Rate Amount")
                {
                    Caption = 'Importe tipo de cambio';
                }
                field(importeTipoCambioRelacional; Rec."Relational Exch. Rate Amount")
                {
                    Caption = 'Importe tipo cambio relacional';
                }
                field(codDivisaRelacional; Rec."Relational Currency Code")
                {
                    Caption = 'Cód. divisa relacional';
                }

                // --- Auditoría (solo lectura) ----------------------------------
                field(lastModifiedDateTime; Rec.SystemModifiedAt)
                {
                    Caption = 'Última modificación';
                    Editable = false;
                }
            }
        }
    }
}
