-----------------------------------------------------------
-- Manual reference scripts for Lesotho - Job Card
-- Sample values used, update to match your own  setup
--
-- Deploy AFTER LS/Sage.sql: the write-back path reuses
-- UpdateLesothoFiscalDetails, and FiscalInfo must already exist.
-----------------------------------------------------------

-----------------------------------------------------------
-- LesothoJobCardInvoice view to extract job card invoices for fiscalization
-----------------------------------------------------------
IF OBJECT_ID('dbo.LesothoJobCardInvoice', 'V') IS NOT NULL
    DROP VIEW dbo.LesothoJobCardInvoice;
GO

CREATE VIEW [dbo].[LesothoJobCardInvoice]
AS
SELECT TOP 5
    CAST(Inv.AutoIndex AS VARCHAR(20))  AS Id,
    CAST(NULL AS VARCHAR(255))          AS RefundReasonText,
    -- Lesotho TINs are alphanumeric
    COALESCE(NULLIF(RTRIM(Inv.cTaxNumber), ''), NULL) AS CustomerTin,
    Inv.Address1                        AS CustomerAddress,
    Inv.InvNumber                       AS InvoiceNumber,
    '0'                                 AS OriginalInvoiceNumber,
    COALESCE(RepName, 'Admin')          AS IssuerName,
    Inv.CustomerName                    AS CustomerName,
    -- Job cards are always sales; DocType = 1 excludes credit notes
    'S'                                 AS ReceiptTypeCode,
    CASE -- Check the SAGE currency mapping and update this script accordingly.
        WHEN CurrencyCode IS NULL THEN 'LSL'
        ELSE CurrencyCode
    END                                 AS CurrencyType,
    COALESCE(CAST(
        (SELECT TOP 1 fExchangeRate FROM [_btblJCInvoiceLines] WHERE iJobNumID = Inv.AutoIndex)
    AS DECIMAL(8,4)), 1.0)              AS ConversionRate,
    -- _bvJobNumFull carries no order-level discount; discounts are per line
    CAST(0.0 AS DECIMAL(20,4))          AS CashDiscountAmount
FROM [_bvJobNumFull] AS Inv
LEFT JOIN FiscalInfo      Fisc ON Inv.InvNumber = Fisc.InvoiceNumber
WHERE Inv.DocType = 1
  AND (Fisc.InvoiceNumber IS NULL OR Fisc.FiscalStatus = 'PENDING')
  AND Inv.InvDate >= '2024-06-30 00:00:00';
GO

-----------------------------------------------------------
-- GetLesothoJobCardInvoiceItems procedure to extract job card line items
-----------------------------------------------------------
IF OBJECT_ID('dbo.GetLesothoJobCardInvoiceItems', 'P') IS NOT NULL
    DROP PROCEDURE dbo.GetLesothoJobCardInvoiceItems;
GO

CREATE PROCEDURE dbo.GetLesothoJobCardInvoiceItems(@RefId VARCHAR(50))
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        CAST(It.idJCInvoiceLines AS VARCHAR(50)) AS Id,
        CAST(It.iJobNumID        AS VARCHAR(50)) AS RefId,
        CAST(ROW_NUMBER() OVER (ORDER BY It.idJCInvoiceLines) AS INT) AS ItemSequenceNumber,
        It.cDescription                          AS ItemDesc,
        CAST(It.fQuantity AS DECIMAL(20,4))      AS Quantity,

        -- Tax-inclusive totals, matching IsTaxInclusive = 1 below.
        -- Foreign column preferred when an exchange rate is in play.
        CASE
            WHEN It.fQuantity IS NULL OR It.fQuantity = 0 THEN 0
            ELSE CAST(
                CASE
                    WHEN It.fExchangeRate IS NULL OR It.fExchangeRate = 1
                        THEN It.fLineTotIncl
                    ELSE It.fLineTotInclForeign
                END / It.fQuantity AS DECIMAL(20, 8)
            )
        END                                      AS UnitPrice,

        CAST(1 AS BIT)                           AS IsTaxInclusive,

        CASE
            WHEN It.fExchangeRate = 1
                THEN CAST(It.fLineTotIncl AS DECIMAL(20, 4))
            ELSE CAST(It.fLineTotInclForeign AS DECIMAL(20, 4))
        END                                      AS TotalAmount,

        CAST(0.0 AS DECIMAL(20,4))               AS DiscountAmount,

        COALESCE(NULLIF(st.Code, ''), 'URI')     AS ItemCode,
        COALESCE(NULLIF(RTRIM(st.ucIIHsCode), ''), NULL) AS HsCode,
        Tr.cFiscalTaxLabel                       AS TaxLabel
    FROM [_btblJCInvoiceLines] It WITH (NOLOCK)
    LEFT JOIN _bvStockFull st ON st.StockID   = It.iStockID
    LEFT JOIN TaxRate      Tr ON Tr.idTaxRate = It.iTaxTypeID
    WHERE It.iJobNumID = @RefId
      AND It.fLineTotExcl != 0;
END;
GO
