// ============================================================================
//  Extiende el reporte de Cotización de Venta de "Ezgo Fields" (LyL Consultores)
//  para incluir la imagen del producto (Item.Picture, MediaSet) en cada línea.
//
//  Report base : 50201 "LyL Rep.CotizacionVenta"   (dataitem de líneas: "Line")
//  Layout      : Opción A -> el RDL se versiona dentro de esta app (bloque rendering).
//
//  Nota: si VS Code marca los tipos con error de namespace, usa Ctrl+. (Quick Fix)
//        para agregar los "using" (System.Sales.Document, System.Inventory.Item, etc.).
// ============================================================================
reportextension 50100 "Cotizacion Venta Img" extends "LyL Rep.CotizacionVenta"
{
    dataset
    {
        // "Line" es el dataitem de líneas (tabla Sales Line) del reporte 50201.
        add(Line)
        {
            // Foto del producto como IMAGEN real (BLOB de Tenant Media) para el layout WORD.
            // (El Base64 de abajo es solo para los RDLC; Word no decodifica Base64.)
            column(ItemPhotoLoad; LoadItemPhoto(Line)) { }
            column(ItemPhoto; ItemPhotoMedia.Content) { }

            // Imagen del producto en Base64 (se decodifica en el RDL).
            column(ItemPicture_Line; GetItemPictureBase64(Line))
            {
            }
            // Tipo MIME real de la imagen (para el control <Image> del RDL).
            column(ItemPictureMime_Line; GetItemPictureMime(Line))
            {
            }
            // Proporción alto/ancho de la foto (0 si no hay). El RDL elige con ella (PDF, vista previa y
            // Excel) una fila lo bastante alta para que la foto ocupe todo el ancho de la columna Imagen.
            column(ItemPictureRatio_Line; GetItemPictureRatio(Line))
            {
            }
        }
    }

    rendering
    {
        // Layout propio versionado en la app. Tras publicar, selecciónalo como
        // diseño del informe 50201 en "Selección de informes / Report Layout Selection".
        layout("CotizacionVentaEzgoBDT")
        {
            Type = RDLC;
            // La ruta es relativa a la RAÍZ del proyecto (carpeta de app.json), NO al .al.
            LayoutFile = 'Reports/Cotización Venta Ezgo.rdl';
            Caption = 'Cotización Venta Ezgo (Bodhitrí)';
        }

        // Variante ECUADOR: mismo report 50201, distinto diseño. Ambos layouts viven aquí
        // porque las columnas de imagen solo se agregan una vez al dataset del report base.
        layout("CotizacionVentaEcuadorBDT")
        {
            Type = RDLC;
            LayoutFile = 'Reports/COTIZACION EZGO ECUADOR.rdl';
            Caption = 'Cotización Venta Ezgo (ECUADOR)';
        }

        // NUEVO diseño en Word. El compilador genera el .docx base con el esquema del
        // dataset (custom XML part); el diseño visual se termina en Word con el
        // Panel de asignación XML, enlazando los mismos campos que usan los RDLC.
        layout("CotizacionVentaWordBDT")
        {
            Type = Word;
            LayoutFile = 'Reports/CotizacionVentaEzgo.docx';
            Caption = 'Cotización Venta Ezgo (Word)';
        }
    }

    var
        ItemPhotoMedia: Record "Tenant Media";

    // Prepara (por línea) la IMAGEN que verá el layout Word en 'ItemPhoto':
    //  - Con foto: la redimensiona a una ALTURA uniforme (conservando proporción, con tope de ancho),
    //    para que todas salgan del mismo tamaño (BC dibuja la imagen del dataset a su tamaño nativo).
    //  - Sin foto: genera una imagen BLANCA del mismo marco, para que BC NO muestre su placeholder (recuadro).
    // Va en una columna ANTES de 'ItemPhoto' para que su Content ya esté listo.
    local procedure LoadItemPhoto(SalesLine: Record "Sales Line"): Text
    var
        Item: Record Item;
        SrcMedia: Record "Tenant Media";
        Img: Codeunit Image;
        InStr: InStream;
        OutStr: OutStream;
    begin
        Clear(ItemPhotoMedia);
        // IMPORTANTE: 'and' en AL NO hace cortocircuito -> if anidados para no llamar
        // Item.Picture.Item(1) cuando no hay foto (Count=0) y evitar "index fuera de rango".
        if SalesLine.Type = SalesLine.Type::Item then
            if Item.Get(SalesLine."No.") then
                if Item.Picture.Count > 0 then
                    if SrcMedia.Get(Item.Picture.Item(1)) then begin
                        SrcMedia.CalcFields(Content);
                        if SrcMedia.Content.HasValue() then begin
                            SrcMedia.Content.CreateInStream(InStr);
                            if TryResizeImage(Img, InStr) then begin
                                ItemPhotoMedia.Content.CreateOutStream(OutStr);
                                Img.Save(OutStr);
                                exit('');
                            end;
                        end;
                    end;
        // Sin foto (o imagen ilegible): imagen BLANCA del tamaño del marco.
        WriteWhiteImage(ItemPhotoMedia);
        exit('');
    end;

    [TryFunction]
    local procedure TryResizeImage(var Img: Codeunit Image; InStr: InStream)
    var
        ow: Integer;
        oh: Integer;
        nw: Integer;
        nh: Integer;
    begin
        Img.FromStream(InStr);
        ow := Img.GetWidth();
        oh := Img.GetHeight();
        if (ow <= 0) or (oh <= 0) then
            Error('imagen sin dimensiones');   // falla el TryFunction -> se usa imagen blanca
        nh := PhotoTargetHeight();
        nw := (ow * nh) div oh;                 // ancho que conserva la proporción a esa altura
        if nw > PhotoMaxWidth() then begin
            nw := PhotoMaxWidth();
            nh := (oh * nw) div ow;
        end;
        if nw < 1 then nw := 1;
        if nh < 1 then nh := 1;
        Img.Resize(nw, nh);
    end;

    local procedure WriteWhiteImage(var Media: Record "Tenant Media")
    var
        Img: Codeunit Image;
        OutStr: OutStream;
    begin
        Img.FromBase64(WhitePngBase64());
        Img.Resize(PhotoMaxWidth(), PhotoTargetHeight());
        Media.Content.CreateOutStream(OutStr);
        Img.Save(OutStr);
    end;

    // Tamaño objetivo de la foto en píxeles (BC dibuja ~96 ppp; la columna mide 2,4 cm ≈ 90 px).
    // Ajusta estos dos valores si en BC se ven grandes/pequeñas.
    local procedure PhotoTargetHeight(): Integer
    begin
        exit(90);
    end;

    local procedure PhotoMaxWidth(): Integer
    begin
        exit(78);
    end;

    // PNG blanco de 1x1 (se reescala al marco) para los ítems sin foto.
    local procedure WhitePngBase64(): Text
    begin
        exit('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAANSURBVBhXY/j///9/AAn7A/0FQ0XKAAAAAElFTkSuQmCC');
    end;

    local procedure GetItemPictureBase64(SalesLine: Record "Sales Line"): Text
    var
        Item: Record Item;
        TenantMedia: Record "Tenant Media";
        Base64Convert: Codeunit "Base64 Convert";
        InStr: InStream;
    begin
        if SalesLine.Type <> SalesLine.Type::Item then
            exit('');
        if not Item.Get(SalesLine."No.") then
            exit('');
        // MediaSet: se lee directo con .Count/.Item(); NO usar CalcFields (no es FlowField).
        if Item.Picture.Count = 0 then
            exit('');
        if not TenantMedia.Get(Item.Picture.Item(1)) then
            exit('');
        TenantMedia.CalcFields(Content);             // Content es Blob: hay que calcularlo
        if not TenantMedia.Content.HasValue() then
            exit('');
        TenantMedia.Content.CreateInStream(InStr);
        exit(Base64Convert.ToBase64(InStr));
    end;

    local procedure GetItemPictureMime(SalesLine: Record "Sales Line"): Text
    var
        Item: Record Item;
        TenantMedia: Record "Tenant Media";
    begin
        if SalesLine.Type <> SalesLine.Type::Item then
            exit('image/jpeg');
        if not Item.Get(SalesLine."No.") then
            exit('image/jpeg');
        if Item.Picture.Count = 0 then
            exit('image/jpeg');
        if TenantMedia.Get(Item.Picture.Item(1)) then
            if TenantMedia."Mime Type" <> '' then
                exit(TenantMedia."Mime Type");
        exit('image/jpeg');
    end;

    local procedure GetItemPictureRatio(SalesLine: Record "Sales Line"): Decimal
    var
        Item: Record Item;
        TenantMedia: Record "Tenant Media";
        InStr: InStream;
        PicWidth: Integer;
        PicHeight: Integer;
    begin
        if SalesLine.Type <> SalesLine.Type::Item then
            exit(0);
        if not Item.Get(SalesLine."No.") then
            exit(0);
        if Item.Picture.Count = 0 then
            exit(0);
        if not TenantMedia.Get(Item.Picture.Item(1)) then
            exit(0);
        PicWidth := TenantMedia.Width;
        PicHeight := TenantMedia.Height;
        if (PicWidth <= 0) or (PicHeight <= 0) then begin
            // Si Tenant Media no guarda las medidas, se leen de la propia imagen.
            TenantMedia.CalcFields(Content);
            if not TenantMedia.Content.HasValue() then
                exit(0);
            TenantMedia.Content.CreateInStream(InStr);
            if not TryGetImageSize(InStr, PicWidth, PicHeight) then
                exit(0);
            if (PicWidth <= 0) or (PicHeight <= 0) then
                exit(0);
        end;
        exit(Round(PicHeight / PicWidth, 0.001));
    end;

    [TryFunction]
    local procedure TryGetImageSize(InStr: InStream; var PicWidth: Integer; var PicHeight: Integer)
    var
        ImageHelper: Codeunit Image;
    begin
        ImageHelper.FromStream(InStr);
        PicWidth := ImageHelper.GetWidth();
        PicHeight := ImageHelper.GetHeight();
    end;
}
