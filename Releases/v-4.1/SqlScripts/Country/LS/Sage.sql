-----------------------------------------------------------
-- Manual reference scripts for Lesotho
-- Sample values used, update to match your own  setup
-----------------------------------------------------------

----------------------------------------------------
--FiscalInfo table to track fiscalised invoices
----------------------------------------------------
CREATE TABLE FiscalInfo(
       Id INT IDENTITY (1, 1) NOT NULL,
       InvoiceNumber nvarchar(50),
       Message nvarchar(max),
       FiscalStatus varchar(20) DEFAULT 'PENDING',
       RetryCount INT DEFAULT 0,
       UpdatedAt DATETIME2 NULL,
       [CreateDate] DATETIME2 NULL DEFAULT (getdate()),
       PRIMARY KEY (Id)
);
CREATE INDEX idx_FiscalInfo_InvoiceNumber ON FiscalInfo (InvoiceNumber);
CREATE INDEX idx_FiscalInfo_FiscalStatus ON FiscalInfo (FiscalStatus);
GO

-----------------------------------------------------------
-- UpdateLesothoFiscalDetails Stored Proc to update fiscal details
-- Writes the fiscal response back into spare InvNum columns.
-- Confirm these columns are unused in your Evolution setup before running.
-----------------------------------------------------------
CREATE PROCEDURE dbo.UpdateLesothoFiscalDetails
    @InvNumber NVARCHAR(255),
    @TerminalDate NVARCHAR(255) = NULL,
    @ReceiptTypeNumber INT = NULL,
    @GlobalReceiptCounter INT = NULL,
    @FiscalInvoiceNo NVARCHAR(50) = NULL,
    @OriginalInvoiceNumber NVARCHAR(255) = NULL,
    @OriginalGlobalReceiptCounter INT = NULL,
    @ReceiptQrData NVARCHAR(MAX) = NULL,
    @QrCodeUrl NVARCHAR(MAX) = NULL,
    @FiscalDayNumber INT = NULL,
    @IsJobCard INT = 0
AS
BEGIN
    SET NOCOUNT ON;

    -- The two receipt counters are printed as one value, @FiscalInvoiceNo

    IF @IsJobCard = 0
    BEGIN
        UPDATE InvNum
        SET
            cDPOrdServiceTaskNo = @FiscalDayNumber,
            cDSOrdServiceTaskNo = @ReceiptQrData,
            cDSMExtOrderNum = @FiscalInvoiceNo,
            cHash = @QrCodeUrl,
            -- Credit notes only; any other document keeps whatever is already in Message3
            Message3 = COALESCE(CAST(NULLIF(@OriginalGlobalReceiptCounter, 0) AS NVARCHAR(255)), Message3)
        WHERE InvNumber = @InvNumber;
    END

    ELSE
    BEGIN
        UPDATE JobNum
        SET
            Message1 = CAST(@FiscalDayNumber AS NVARCHAR(255)),
            Message2 = @ReceiptQrData,
            Message3 = @FiscalInvoiceNo,
            cHash    = @QrCodeUrl
        WHERE InvNumber = @InvNumber;
    END
END;
GO

-----------------------------------------------------------
-- LesothoInvoice view to extract invoices for fiscalization
-----------------------------------------------------------
CREATE VIEW dbo.LesothoInvoice AS

SELECT TOP 5
    CAST(Inv.AutoIndex AS VARCHAR(20)) AS Id,
    -- Free text reason sent with credit notes; DocType 1,7 are the ones mapped to ReceiptTypeCode 'R'.
    -- A payout (credit note flagged by the ubIDCrnPayout UDF) refunds a pre e-invoicing invoice, so its
    -- reason is the legacy invoice number held in DeliveryNote.
    CASE
        WHEN Inv.DocType IN (1,7) AND COALESCE(OrigInv2.ubIDCrnPayout, 0) = 1 THEN NULLIF(RTRIM(Inv.DeliveryNote), '')
        WHEN Inv.DocType IN (1,7) THEN 'Invoice correction'
        ELSE NULL
    END AS RefundReasonText,
    COALESCE(NULLIF(RTRIM(Inv.cTaxNumber), ''), NULL) AS CustomerTin,
    COALESCE(NULLIF(RTRIM(OrigInv2.Address1), ''), NULL) AS CustomerAddress,
    Inv.InvNumber AS InvoiceNumber,
    CASE
        WHEN Inv.DocType IN (1,7) THEN COALESCE(Inv.DeliveryNote, '0')
        ELSE '0'
    END AS OriginalInvoiceNumber,
    COALESCE((SELECT Ag.cAgentName FROM _rtblAgents Ag WHERE Inv.iINVNUMAgentID = Ag.idAgents), 'Admin') AS IssuerName,
    Inv.cAccountName AS CustomerName,
    CASE
        WHEN Inv.DocType IN (0,4,6) THEN 'S'
        WHEN Inv.DocType IN (1,7) AND COALESCE(OrigInv2.ubIDCrnPayout, 0) = 1 THEN 'P'
        WHEN Inv.DocType IN (1,7) THEN 'R'
        ELSE 'S'
    END AS ReceiptTypeCode,
    CASE -- Check the SAGE currency mapping and update this script accordingly.
        WHEN Inv.ForeignCurrencyID = 1 THEN 'ZAR'
        ELSE 'LSL'
    END AS CurrencyType,
    CAST(Inv.fExchangeRate AS DECIMAL(8,4)) AS ConversionRate,
    COALESCE(CAST(Inv.OrdDiscAmnt AS DECIMAL(20,4)), 0.0) AS CashDiscountAmount
FROM [InvNum] AS Inv WITH (NOLOCK)
LEFT JOIN (
    SELECT
        AutoIndex,
        Address1,
        ubIDCrnPayout
    FROM _bvInvNumARFull WITH (NOLOCK)
    WHERE DocType IN (0,1,4,6,7)
      AND DocState = 4
      AND InvNumber != ''
      AND InvNumber IS NOT NULL
      AND InvDate >= '2024-06-30 00:00:00'
) AS OrigInv2 ON Inv.AutoIndex = OrigInv2.AutoIndex
LEFT JOIN FiscalInfo Fisc ON Inv.InvNumber = Fisc.InvoiceNumber
WHERE Inv.DocType IN (0,1,4,6,7)
  AND Inv.DocState = 4
  AND Inv.InvDate >= '2024-06-30 00:00:00'
  AND Inv.InvNumber != ''
  AND Inv.InvNumber IS NOT NULL
  AND (Fisc.InvoiceNumber IS NULL OR Fisc.FiscalStatus = 'PENDING');
GO

-----------------------------------------------------------
-- GetLesothoInvoiceItems procedure to extract invoice line items
-- TaxLabel is a comma-separated list; the client splits it into taxCodes[]
-----------------------------------------------------------
CREATE PROCEDURE dbo.GetLesothoInvoiceItems
    @RefId VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        CAST(It.iLineID AS VARCHAR(50)) AS Id,
        CAST(It.iInvoiceID AS VARCHAR(50)) AS RefId,
        It.iLineID AS ItemSequenceNumber,
        It.cDescription AS ItemDesc,
        CAST(It.fQtyLastProcess AS DECIMAL(20,4)) AS Quantity,
        CASE
            WHEN It.fQtyLastProcess IS NULL OR It.fQtyLastProcess = 0 THEN 0
            ELSE CAST(
                CASE
                    WHEN It.fQtyLastProcessLineTotInclForeign IS NULL
                         OR It.fQtyLastProcessLineTotInclForeign = 0
                    THEN It.fQtyLastprocessLineTotIncl
                    ELSE It.fQtyLastProcessLineTotInclForeign
                END / It.fQtyLastProcess AS DECIMAL(20, 8)
            )
        END AS UnitPrice,
        CAST(1 AS BIT) AS IsTaxInclusive,
        CASE
            WHEN It.fQtyLastProcessLineTotInclForeign != 0
                THEN CAST(It.fQtyLastProcessLineTotInclForeign AS DECIMAL(20, 4))
            ELSE CAST(It.fQtyLastprocessLineTotIncl AS DECIMAL(20, 4))
        END AS TotalAmount,

        CAST(0.0 AS DECIMAL(20,4)) AS DiscountAmount,

        COALESCE(st.Code, 'URI') AS ItemCode,

        COALESCE(NULLIF(RTRIM(St.ucIIHsCode), ''), NULL) AS HsCode,
        Tr.cFiscalTaxLabel AS TaxLabel
    FROM [_btblInvoiceLines] It WITH (NOLOCK)
    LEFT JOIN _bvStockFull st ON st.StockID = It.iStockCodeID
    LEFT JOIN TaxRate Tr ON Tr.idTaxRate = It.iTaxTypeID
    WHERE It.iInvoiceID = @RefId
      AND It.iOrigLineID = 0
      AND It.fQtyLastProcess != 0;
END;
GO
