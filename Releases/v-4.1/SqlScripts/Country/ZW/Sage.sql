-----------------------------------------------------------
-- Manual reference scripts for Zimbabwe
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
-- UpdateZimbabweFiscalDetails Stored Proc to update fiscal details
-----------------------------------------------------------
CREATE PROCEDURE dbo.UpdateZimbabweFiscalDetails
    @InvNumber NVARCHAR(255),
    @TerminalDate NVARCHAR(255) = NULL,
    @GlobalReceiptCounter INT = NULL,
    @OriginalInvoiceNumber NVARCHAR(255) = NULL,
    @ClientInvoiceNumber NVARCHAR(255) = NULL,
    @Hash NVARCHAR(MAX) = NULL,
    @Signature NVARCHAR(MAX) = NULL,
    @QrCodeUrl NVARCHAR(MAX) = NULL,
    @ReceiptTypeNumber INT = NULL,
    @TerminalId NVARCHAR(255) = NULL,
    @FiscalDayNumber INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE InvNum
    SET
        cDPOrdServiceTaskNo = @FiscalDayNumber,
        cDSOrdServiceTaskNo = @ReceiptTypeNumber,
        cDSMExtOrderNum = CAST(@GlobalReceiptCounter AS NVARCHAR(255)),
        cHash = @QrCodeUrl
    WHERE InvNumber = @InvNumber;
END;
GO

-----------------------------------------------------------
-- ZimbabweInvoice view to extract invoices for fiscalization
-----------------------------------------------------------
CREATE VIEW dbo.ZimbabweInvoice AS

SELECT TOP 5
    CAST(Inv.AutoIndex AS VARCHAR(20)) AS Id,
    '123456' AS DeviceId,
    NULL AS RefundReasonText,
    CASE
        WHEN Inv.cTaxNumber IS NULL THEN NULL
        WHEN ISNUMERIC(Inv.cTaxNumber) = 1 THEN Inv.cTaxNumber
        ELSE NULL
    END AS CustomerTin,
    COALESCE(NULLIF(RTRIM(Inv.cTelephone), ''), NULLIF(RTRIM(Inv.cCellular), ''), NULL) AS CustomerPhone,
    COALESCE(NULLIF(RTRIM(OrigInv2.Address1), ''), NULL) AS CustomerAddresss,
    Inv.InvNumber AS InvoiceNumber,
    CASE
        WHEN Inv.DocType IN (1,7) THEN COALESCE(Inv.DeliveryNote, '0')
        ELSE '0'
    END AS OriginalInvoiceNumber,
    COALESCE((SELECT Ag.cAgentName FROM _rtblAgents Ag WHERE Inv.iINVNUMAgentID = Ag.idAgents), 'Admin') AS IssuerName,
    COALESCE(NULLIF(RTRIM(Inv.cCellular), ''), NULL) AS CustomerMobileNumber,
    Inv.cAccountName AS CustomerName,
    CASE
        WHEN Inv.DocType IN (0,4,6) THEN 'S'
        WHEN Inv.DocType IN (1,7) THEN 'R'
        ELSE 'S'
    END AS ReceiptTypeCode,
    CASE -- Check the SAGE currency mapping and update this script accordingly. 
        WHEN Inv.ForeignCurrencyID = 1 THEN 'USD'
        ELSE 'ZWG'
    END AS CurrencyType,
    CAST(Inv.fExchangeRate AS DECIMAL(8,4)) AS ConversionRate,
    COALESCE(CAST(Inv.OrdDiscAmnt AS DECIMAL(20,4)), 0.0) AS CashDiscountAmount
FROM [InvNum] AS Inv WITH (NOLOCK)
LEFT JOIN (
    SELECT
        AutoIndex,
        Address1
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
-- GetZimbabweInvoiceItems procedure to extract invoice line items
-----------------------------------------------------------
CREATE PROCEDURE dbo.GetZimbabweInvoiceItems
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