
page 50131 "BDT Payment Journal Line API"
{
    PageType = API;
    Caption = 'Payment Journal Lines API';
    APIPublisher = 'bodhitri';
    APIGroup = 'pagos';
    APIVersion = 'v1.0';
    EntityName = 'paymentJournalLine';
    EntitySetName = 'paymentJournalLines';
    EntityCaption = 'Payment Journal Line';
    EntitySetCaption = 'Payment Journal Lines';
    SourceTable = "Gen. Journal Line";
    DelayedInsert = true;
    ODataKeyFields = SystemId;
    Extensible = false;

    // Filtro fijo: SOLO el diario de pagos (plantilla PAGOS, sección TESORERIA).
    // Estos literales deben coincidir con PaymentTemplateTok/PaymentBatchTok de
    // abajo (SourceTableView exige constantes en tiempo de compilación).
    SourceTableView = where("Journal Template Name" = const('PAGOS'),
                            "Journal Batch Name" = const('TESORERIA'));

    layout
    {
        area(Content)
        {
            repeater(Lines)
            {
                // --- Clave estable para Power Automate (no editable) -----------
                // 'id' se deja como 'id': es la clave OData (SystemId) que el
                // conector de Business Central usa para leer/editar/borrar la línea.
                field(id; Rec.SystemId)
                {
                    Caption = 'Id';
                    Editable = false;
                }

                // --- Campos solicitados (orden = orden de validación) ----------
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
                // Campo de la localización Colombia (D365LATAM), tabla ext.
                // "D365L CO GenJournalLineExt" (campo 66837, Code[35]).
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
        // Serie numérica del N.º de documento (página "Nos. serie" de BC).
        DocNoSeriesTok: Label 'EGRESO', Locked = true;

    // --- NUEVO BLOQUE: Lógica de autoincremento ---
    trigger OnInsertRecord(BelowxRec: Boolean): Boolean
    var
        GenJournalLine: Record "Gen. Journal Line";
        NoSeries: Codeunit "No. Series";
        SiguienteLinea: Integer;
    begin
        Rec."Journal Template Name" := 'PAGOS';
        Rec."Journal Batch Name" := 'TESORERIA';

        // Siguiente N.º de línea del diario.
        //
        // Solo se calcula si la línea llega sin número: así, si el flujo decide
        // enviarlo explícitamente, se respeta en vez de pisarlo.
        //
        // LockTable() va JUSTO ANTES de la lectura, que es donde surte efecto:
        // marca el rango para que quede bloqueado al leerlo. Puesto antes de los
        // filtros no protege lo que hace falta. Sin ese bloqueo, dos inserciones
        // simultáneas leen el mismo "último" y calculan el mismo N.º de línea: el
        // "Aplicar a cada uno" de Power Automate corre hasta 20 iteraciones en
        // paralelo, así que el choque de clave primaria no es hipotético.
        //
        // No hace falta SetCurrentKey: (Plantilla, Sección, N.º línea) ya es la
        // clave primaria de la tabla, así que FindLast() devuelve por sí solo la
        // línea de mayor N.º dentro del diario filtrado.
        // El bloqueo se toma si hace falta el N.º de línea O el N.º de documento:
        // para reutilizar el documento de un proveedor hay que leer el diario sin que
        // otra inserción en paralelo lo cambie. Las demás inserciones esperan aquí
        // hasta que esta termine y, al leer, ya ven la línea recién creada.
        if (Rec."Line No." = 0) or (Rec."Document No." = '') then begin
            GenJournalLine.SetRange("Journal Template Name", Rec."Journal Template Name");
            GenJournalLine.SetRange("Journal Batch Name", Rec."Journal Batch Name");
            GenJournalLine.LockTable();
            if GenJournalLine.FindLast() then
                SiguienteLinea := GenJournalLine."Line No." + 10000
            else
                SiguienteLinea := 10000;
            if Rec."Line No." = 0 then
                Rec."Line No." := SiguienteLinea;
        end;

        // N.º de documento (un egreso por proveedor).
        //
        // Si el flujo no lo envía:
        //  * Si el diario ya tiene líneas del MISMO proveedor con la MISMA fecha de
        //    registro, se reutiliza su N.º de documento: varias facturas de un
        //    proveedor se pagan en un solo egreso.
        //  * Si no, se toma el siguiente de la serie EGRESO (DocNoSeriesTok).
        //    GetNextNo actualiza "Últ. n.º utilizado" y "Últ. fecha utilizada" de la
        //    línea vigente de la serie (No. Series Line, 309).
        // Si el flujo sí envía el N.º, se respeta y no se consume la serie.
        //
        // La búsqueda usa el bloqueo tomado arriba (misma variable): así las
        // iteraciones en paralelo del "Aplicar a cada uno" de Power Automate no pueden
        // crear dos egresos distintos para el mismo proveedor.
        //
        // OJO: la serie NO debe coincidir con la de la sección TESORERIA
        // (Gen. Journal Batch."No. Series"): BC la usa al registrar el diario.
        if Rec."Document No." = '' then begin
            if Rec."Posting Date" = 0D then
                Rec."Posting Date" := WorkDate();

            if (Rec."Account Type" = Rec."Account Type"::Vendor) and (Rec."Account No." <> '') then begin
                GenJournalLine.SetRange("Account Type", Rec."Account Type");
                GenJournalLine.SetRange("Account No.", Rec."Account No.");
                GenJournalLine.SetRange("Posting Date", Rec."Posting Date");
                GenJournalLine.SetFilter("Document No.", '<>%1', '');
                if GenJournalLine.FindFirst() then
                    Rec."Document No." := GenJournalLine."Document No.";
            end;

            if Rec."Document No." = '' then
                Rec."Document No." := NoSeries.GetNextNo(DocNoSeriesTok, Rec."Posting Date");
        end;

        // true = "insertar el registro". Es el valor por defecto del trigger, así
        // que se deja explícito solo por claridad.
        exit(true);
    end;
}
