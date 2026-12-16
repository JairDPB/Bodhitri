// =============================================================================
// Page (API): BDT Cust. Ledger Entry API (50138)
// -----------------------------------------------------------------------------
// Expone los movimientos de cliente, tabla estándar "Cust. Ledger Entry" (21),
// como entidad OData v4 de SOLO LECTURA para consumirlos desde Power Automate
// (p. ej. cuadro de cobros / cartera por cliente).
//
// Origen en BC:
//   Movs. clientes (Customer Ledger Entries, 25, List) -> Cust. Ledger Entry (21)
//
// Campos solicitados:
//   numeroDeCliente    <- Customer No.      (campo 3)
//   numeroDeDocumento  <- Document No.       (campo 6)
//   importePendiente   <- Remaining Amount   (campo 14, FlowField)
//   fechaVencimiento   <- Due Date           (campo 37)
//
// alias <- "Search Name" del CLIENTE.
//   La columna "Alias" de "Movs. clientes" NO es un campo de la tabla 21 (en la
//   localización es una expresión de página), por eso no aparece en Inspección
//   de la página. Aquí se resuelve buscando el cliente y tomando su "Search Name"
//   (nombre de búsqueda, normalmente en mayúsculas), igual que la API de
//   movimientos de proveedor (50136). Al ser calculado en OnAfterGetRecord, NO
//   se puede filtrar ni ordenar por 'alias' en la consulta OData.
//
// numeroMovimiento <- Entry No. (campo 1): único y creciente; sirve para traer
//   "solo lo nuevo" (numeroMovimiento gt N) o localizar un movimiento concreto.
//
// Endpoint (entorno online):
//   .../api/bodhitri/contabilidad/v1.0/companies({id})/customerLedgerEntries
//
// Solo lectura: un movimiento de cliente no se crea, modifica ni borra por API.
// =============================================================================
page 50138 "BDT Cust. Ledger Entry API"
{
    PageType = API;
    Caption = 'Customer Ledger Entries API';
    APIPublisher = 'bodhitri';
    APIGroup = 'contabilidad';
    APIVersion = 'v1.0';
    EntityName = 'customerLedgerEntry';
    EntitySetName = 'customerLedgerEntries';
    EntityCaption = 'Customer Ledger Entry';
    EntitySetCaption = 'Customer Ledger Entries';
    SourceTable = "Cust. Ledger Entry";
    ODataKeyFields = SystemId;
    Extensible = false;
    Editable = false;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;

    layout
    {
        area(Content)
        {
            repeater(Entries)
            {
                // Clave OData (SystemId): la que usa el conector de BC para leer
                // un registro concreto.
                field(id; Rec.SystemId)
                {
                    Caption = 'Id';
                }
                // Único y creciente: para buscar el registro o traer solo lo nuevo.
                field(numeroMovimiento; Rec."Entry No.")
                {
                    Caption = 'N.º mov.';
                }

                // --- Campos solicitados ----------------------------------------
                field(numeroDeCliente; Rec."Customer No.")
                {
                    Caption = 'N.º cliente';
                }
                field(numeroDeDocumento; Rec."Document No.")
                {
                    Caption = 'N.º documento';
                }
                // FlowField: se calcula en OnAfterGetRecord. No se puede filtrar
                // ni ordenar por él en la consulta OData.
                field(importePendiente; Rec."Remaining Amount")
                {
                    Caption = 'Importe pendiente';
                }
                field(fechaVencimiento; Rec."Due Date")
                {
                    Caption = 'Fecha vencimiento';
                }
                // Nombre de búsqueda del cliente (ver cabecera). Calculado:
                // no filtrable/ordenable en OData.
                field(alias; AliasCliente)
                {
                    Caption = 'Alias';
                }
                field(TipoDocumento; Rec."Document Type")
                {
                    Caption = 'Tipo documento';
                }
            }
        }
    }

    var
        // Muchos movimientos son del mismo cliente: se cachea el alias ya resuelto
        // para no repetir la búsqueda en cada fila.
        AliasPorCliente: Dictionary of [Code[20], Text[100]];
        AliasCliente: Text[100];

    trigger OnAfterGetRecord()
    begin
        Rec.CalcFields("Remaining Amount");

        CargarAliasCliente(Rec."Customer No.");
        AliasCliente := AliasPorCliente.Get(Rec."Customer No.");
    end;

    /// <summary>
    /// Guarda en caché el alias ("Search Name") del cliente.
    /// Vacío si el cliente no existe.
    /// </summary>
    local procedure CargarAliasCliente(NumeroCliente: Code[20])
    var
        Customer: Record Customer;
        Alias: Text[100];
    begin
        if AliasPorCliente.ContainsKey(NumeroCliente) then
            exit;

        Customer.SetLoadFields("Search Name");
        if Customer.Get(NumeroCliente) then
            Alias := Customer."Search Name";

        AliasPorCliente.Add(NumeroCliente, Alias);
    end;
}
