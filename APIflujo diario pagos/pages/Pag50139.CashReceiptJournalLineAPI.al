// =============================================================================
// Page (API): BDT Cash Receipt Jnl. Line API (50139)
// -----------------------------------------------------------------------------
// Gemela de la API del diario de pagos (50131, paymentJournalLines), pero para el
// DIARIO DE RECEPCIÓN DE EFECTIVO de Tesorería, sección RC. La usa el flujo de
// Power Automate que envía a BC los recaudos del "Cuadro de recaudos BH" (app
// Caudal · Pagos y bancos, camino Recibos de caja).
//
// Ruta en BC: Tesorería > Diario de recepción de efectivo > sección RC
//
// Plantilla: NO está fija en el código. Se busca la plantilla de diario de tipo
//   "Recepción de efectivo" (Cash Receipts), no periódica, que tenga la sección RC.
//   Si no hay ninguna, o hay más de una, la API responde con un error que lo dice.
//   (Por eso no hay SourceTableView: el filtro se pone en OnOpenPage.)
//
// Campos: los mismos que la API de pagos (mismos nombres JSON), para que el flujo
//   de recaudos se arme copiando el de pagos. En recaudos:
//     tipoDeMovimiento = Customer; numeroDeCuenta = N.º del cliente;
//     importe NEGATIVO (abono al cliente); contrapartida = banco que recibe;
//     LiqTipoDocumento = Invoice y LiqNDocumento = N.º de la factura que se cobra.
//
// N.º de documento (un recibo por cliente y fecha), si el flujo no lo envía:
//   * Si el diario ya tiene líneas del MISMO cliente con la MISMA fecha de registro,
//     se reutiliza su N.º de documento y la línea nueva se coloca justo después de
//     las de ese documento (para que BC las registre juntas).
//   * Si no, se toma el siguiente número de la serie de la SECCIÓN RC y se CONSUME
//     (GetNextNo), igual que la serie EGRESO en la API de pagos: actualiza
//     "Últ. n.º utilizado" y "Últ. fecha utilizada" de la línea vigente de la serie
//     (No. Series Line, 309), así cada recibo continúa desde el último usado.
//   * REQUISITO: esa serie debe tener activado "Nos. manuales". Al registrar, BC
//     compara el N.º de documento con el siguiente de la serie de la sección
//     (Gen. Jnl.-Post Batch); como el número ya se consumió al crear la línea, no
//     coincide y BC exige que la serie admita números manuales (TestManual).
//
// Endpoint (entorno online):
//   .../api/bodhitri/pagos/v1.0/companies({id})/cashReceiptJournalLines
// =============================================================================
page 50139 "BDT Cash Receipt Jnl. Line API"
{
    PageType = API;
    Caption = 'Cash Receipt Journal Lines API';
    APIPublisher = 'bodhitri';
    APIGroup = 'pagos';
    APIVersion = 'v1.0';
    EntityName = 'cashReceiptJournalLine';
    EntitySetName = 'cashReceiptJournalLines';
    EntityCaption = 'Cash Receipt Journal Line';
    EntitySetCaption = 'Cash Receipt Journal Lines';
    SourceTable = "Gen. Journal Line";
    DelayedInsert = true;
    ODataKeyFields = SystemId;
    Extensible = false;

    layout
    {
        area(Content)
        {
            repeater(Lines)
            {
                // --- Clave estable para Power Automate (no editable) -----------
                field(id; Rec.SystemId)
                {
                    Caption = 'Id';
                    Editable = false;
                }

                // --- Mismos campos y orden que la API de pagos (50131) ---------
                // El orden es el orden de validación: tipoDeMovimiento va antes
                // que numeroDeCuenta, etc.
                field(fechaDeRegistro; Rec."Posting Date")
                {
                    Caption = 'Fecha de registro';
                }
                field(tipoDeMovimiento; Rec."Account Type")
                {
                    Caption = 'Tipo de movimiento';
                }
                field(numeroDeCuenta; Rec."Account No.")
                {
                    Caption = 'Número de cuenta';
                }
                field(codigoFormaDePago; Rec."Payment Method Code")
                {
                    Caption = 'Código de forma de pago';
                }
                field(codigoMoneda; Rec."Currency Code")
                {
                    Caption = 'Código de moneda';
                }
                field(importe; Rec.Amount)
                {
                    Caption = 'Importe';
                }
                field(tipoDeContrapartida; Rec."Bal. Account Type")
                {
                    Caption = 'Tipo de contrapartida';
                }
                field(cuentaDeContrapartida; Rec."Bal. Account No.")
                {
                    Caption = 'Cuenta de contrapartida';
                }
                // Campo de la localización Colombia (D365LATAM), campo 66837.
                field(numeroDeTercero; Rec."D365L CO Third No.")
                {
                    Caption = 'Número de tercero';
                }
                field(TipoRegistroGen; Rec."Gen. Posting Type")
                {
                    Caption = 'Tipo de Registro Gen';
                }
                field(NDocumento; Rec."Document No.")
                {
                    Caption = 'Número de Documento';
                }
                field(LiqTipoDocumento; Rec."Applies-to Doc. Type")
                {
                    Caption = 'Tipo de Documento de Liquidación';
                }
                field(LiqNDocumento; Rec."Applies-to Doc. No.")
                {
                    Caption = 'Número de Documento de Liquidación';
                }
                field(Description; Rec."Description")
                {
                    Caption = 'Descripción';
                }
                field(numeroDeLinea; Rec."Line No.")
                {
                    Caption = 'Número de línea';
                    Editable = false;
                }
                field(ultimaModificacion; Rec.SystemModifiedAt)
                {
                    Caption = 'Última modificación';
                    Editable = false;
                }
            }
        }
    }

    var
        // Sección (Journal Batch Name) del diario de recepción de efectivo.
        SeccionTok: Label 'RC', Locked = true;
        PlantillaResuelta: Code[10];
        SinPlantillaErr: Label 'No hay ninguna plantilla de diario de tipo "Recepción de efectivo" con la sección %1.', Comment = '%1 = sección';
        VariasPlantillasErr: Label 'Hay varias plantillas de diario de tipo "Recepción de efectivo" con la sección %1 (%2). Deja solo una o fija la plantilla en la página 50139.', Comment = '%1 = sección, %2 = plantillas';
        SinSerieErr: Label 'La sección %1 de la plantilla %2 no tiene serie de numeración (Nos. serie): no se puede asignar el N.º de documento del recibo.', Comment = '%1 = sección, %2 = plantilla';

    trigger OnOpenPage()
    begin
        // Solo se ven (y se leen) las líneas del diario de recepción de efectivo, sección RC.
        Rec.FilterGroup(2);
        Rec.SetRange("Journal Template Name", ResolverPlantilla());
        Rec.SetRange("Journal Batch Name", SeccionTok);
        Rec.FilterGroup(0);
    end;

    trigger OnInsertRecord(BelowxRec: Boolean): Boolean
    var
        GenJournalLine: Record "Gen. Journal Line";
        LineaDoc: Record "Gen. Journal Line";
        LineaSiguiente: Record "Gen. Journal Line";
        SiguienteLinea: Integer;
        LineaEnviada: Boolean;
    begin
        Rec."Journal Template Name" := ResolverPlantilla();
        Rec."Journal Batch Name" := SeccionTok;
        LineaEnviada := Rec."Line No." <> 0;

        // Siguiente N.º de línea (mismo bloqueo que la API de pagos: el "Aplicar a
        // cada uno" de Power Automate inserta varias líneas en paralelo).
        if (Rec."Line No." = 0) or (Rec."Document No." = '') then begin
            GenJournalLine.SetRange("Journal Template Name", Rec."Journal Template Name");
            GenJournalLine.SetRange("Journal Batch Name", Rec."Journal Batch Name");
            GenJournalLine.LockTable();
            if GenJournalLine.FindLast() then
                SiguienteLinea := GenJournalLine."Line No." + 10000
            else
                SiguienteLinea := 10000;
            if not LineaEnviada then
                Rec."Line No." := SiguienteLinea;
        end;

        // N.º de documento: un recibo por cliente y fecha de registro.
        // La búsqueda y el consumo de la serie usan el bloqueo tomado arriba: las
        // iteraciones en paralelo del flujo no crean dos recibos para el mismo cliente.
        if Rec."Document No." = '' then begin
            if Rec."Posting Date" = 0D then
                Rec."Posting Date" := WorkDate();

            // 1) Mismo cliente y misma fecha ya en el diario: se reutiliza su recibo y la
            //    línea se coloca justo después de la última línea de ese recibo.
            if (Rec."Account Type" = Rec."Account Type"::Customer) and (Rec."Account No." <> '') then begin
                LineaDoc.SetRange("Journal Template Name", Rec."Journal Template Name");
                LineaDoc.SetRange("Journal Batch Name", Rec."Journal Batch Name");
                LineaDoc.SetRange("Account Type", Rec."Account Type");
                LineaDoc.SetRange("Account No.", Rec."Account No.");
                LineaDoc.SetRange("Posting Date", Rec."Posting Date");
                LineaDoc.SetFilter("Document No.", '<>%1', '');
                if LineaDoc.FindFirst() then begin
                    Rec."Document No." := LineaDoc."Document No.";
                    if not LineaEnviada then
                        Rec."Line No." := LineaDespuesDeDocumento(Rec."Journal Template Name", Rec."Journal Batch Name", Rec."Document No.", SiguienteLinea);
                end;
            end;

            // 2) Recibo nuevo: se consume el siguiente número de la serie de la sección RC
            //    (continúa desde el último usado, como EGRESO en la API de pagos).
            if Rec."Document No." = '' then
                Rec."Document No." := SiguienteNumeroRecibo(Rec."Journal Template Name", Rec."Journal Batch Name", Rec."Posting Date");
        end;

        exit(true);
    end;

    // Plantilla de tipo "Recepción de efectivo" (no periódica) que tiene la sección RC.
    local procedure ResolverPlantilla(): Code[10]
    var
        GenJournalTemplate: Record "Gen. Journal Template";
        GenJournalBatch: Record "Gen. Journal Batch";
        Encontrada: Code[10];
        Lista: Text;
        Cuantas: Integer;
    begin
        if PlantillaResuelta <> '' then
            exit(PlantillaResuelta);

        GenJournalTemplate.SetRange(Type, GenJournalTemplate.Type::"Cash Receipts");
        GenJournalTemplate.SetRange(Recurring, false);
        if GenJournalTemplate.FindSet() then
            repeat
                if GenJournalBatch.Get(GenJournalTemplate.Name, SeccionTok) then begin
                    Cuantas += 1;
                    Encontrada := GenJournalTemplate.Name;
                    if Lista <> '' then
                        Lista += ', ';
                    Lista += GenJournalTemplate.Name;
                end;
            until GenJournalTemplate.Next() = 0;

        if Cuantas = 0 then
            Error(SinPlantillaErr, SeccionTok);
        if Cuantas > 1 then
            Error(VariasPlantillasErr, SeccionTok, Lista);

        PlantillaResuelta := Encontrada;
        exit(PlantillaResuelta);
    end;

    // N.º de línea justo después de la última línea del documento, si hay hueco antes de
    // la línea siguiente; si no hay hueco (o es la última), al final del diario.
    local procedure LineaDespuesDeDocumento(Plantilla: Code[10]; Seccion: Code[10]; Documento: Code[20]; AlFinal: Integer): Integer
    var
        UltimaDelDoc: Record "Gen. Journal Line";
        Siguiente: Record "Gen. Journal Line";
    begin
        UltimaDelDoc.SetRange("Journal Template Name", Plantilla);
        UltimaDelDoc.SetRange("Journal Batch Name", Seccion);
        UltimaDelDoc.SetRange("Document No.", Documento);
        if not UltimaDelDoc.FindLast() then
            exit(AlFinal);

        Siguiente.SetRange("Journal Template Name", Plantilla);
        Siguiente.SetRange("Journal Batch Name", Seccion);
        Siguiente.SetFilter("Line No.", '>%1', UltimaDelDoc."Line No.");
        if not Siguiente.FindFirst() then
            exit(AlFinal);

        if Siguiente."Line No." - UltimaDelDoc."Line No." > 1 then
            exit(UltimaDelDoc."Line No." + (Siguiente."Line No." - UltimaDelDoc."Line No.") div 2);
        exit(AlFinal);
    end;

    // Siguiente número de la serie de la sección, CONSUMIÉNDOLA: GetNextNo actualiza
    // "Últ. n.º utilizado" de la serie (igual que DocNoSeriesTok = 'EGRESO' en la API de pagos).
    local procedure SiguienteNumeroRecibo(Plantilla: Code[10]; Seccion: Code[10]; Fecha: Date): Code[20]
    var
        GenJournalBatch: Record "Gen. Journal Batch";
        NoSeries: Codeunit "No. Series";
    begin
        GenJournalBatch.Get(Plantilla, Seccion);
        if GenJournalBatch."No. Series" = '' then
            Error(SinSerieErr, Seccion, Plantilla);
        exit(NoSeries.GetNextNo(GenJournalBatch."No. Series", Fecha));
    end;
}
