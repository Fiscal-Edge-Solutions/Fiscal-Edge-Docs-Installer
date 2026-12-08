-----------------------------------------------------------
-- Malawi JobCard SQL scripts (Sage Evolution)
-- Run these against your Sage company database after the
-- main Sage.sql scripts have already been applied.
--
-- Requires the following UDFs on _btblJCMaster:
--   ulJCLocalOrForeign          (Lookup)
--   ucJCBuyerAuthorizationCode  (Text 50)
--   ucJCCertificate       (Text 50)
--   ucJCProjectName             (Text 50)
--
-- Replace the sample cutoff date below before running.
-----------------------------------------------------------


-----------------------------------------------------------
-- 1. MalawiJobCardInvoice VIEW
-----------------------------------------------------------
IF OBJECT_ID('dbo.MalawiJobCardInvoice', 'V') IS NOT NULL
    DROP VIEW dbo.MalawiJobCardInvoice;
GO

CREATE VIEW [dbo].[MalawiJobCardInvoice]
AS
SELECT TOP 5
    CAST(Inv.AutoIndex AS VARCHAR(20))  AS Id,
    Inv.InvNumber                       AS InvoiceNumber,
    '0'                                 AS OriginalInvoiceNumber,
    '8427cc6b-53e6-4b70-b978-29e56ad46252' AS TerminalId,   -- replace with your MRA terminal ID from fiscaledge dashboard
    Inv.Address1                        AS CustomerAddress,

    COALESCE(RepName, 'Admin') AS IssuerName,
    Inv.CustomerName                    AS CustomerName,

    CASE
        WHEN Inv.cTaxNumber IS NULL          THEN NULL
        WHEN ISNUMERIC(Inv.cTaxNumber) = 1   THEN Inv.cTaxNumber
        ELSE NULL
    END                                 AS CustomerTin,
    COALESCE(NULLIF(RTRIM(MS.ucJCBuyerAuthorizationCode), ''), NULL)    AS BuyerAuthorizationCode,
    COALESCE(NULLIF(RTRIM(MS.ucJCCertificate),            ''), NULL)    AS CertificateNumber,
    COALESCE(NULLIF(RTRIM(MS.ucJCProjectName),            ''), NULL)    AS ProjectName,
    'S'                                 AS ReceiptTypeCode,
    CAST(
        CASE
            WHEN COALESCE(NULLIF(RTRIM(MS.ulJCLocalOrForeign), ''), NULL) = 'foreign' THEN 1
            ELSE 0
        END
    AS BIT)                             AS IsExport,
    CASE
        WHEN CurrencyCode IS NULL THEN 'MWK'
        ELSE CurrencyCode
    END                                 AS CurrencyType,
    COALESCE(CAST(
        (SELECT TOP 1 fExchangeRate FROM [_btblJCInvoiceLines] WHERE iJobNumID = Inv.AutoIndex)
    AS FLOAT), 1.0)                     AS ConversionRate,
    Inv.InvDate                         AS SaleDate,
    NULL                                AS RefundReason
FROM [_bvJobNumFull] AS Inv
LEFT JOIN [_btblJCMaster] MS   ON Inv.InvNumber = MS.cFinalInvoiceNo
LEFT JOIN FiscalInfo      Fisc ON Inv.InvNumber = Fisc.InvoiceNumber
WHERE Inv.DocType = 1
  AND (Fisc.InvoiceNumber IS NULL OR Fisc.FiscalStatus = 'PENDING')
  AND Inv.InvDate >= '2024-06-30 00:00:00';   -- replace with your fiscalization start date
GO

-- Quick test
SELECT * FROM dbo.MalawiJobCardInvoice;
GO


-----------------------------------------------------------
-- 2. GetMalawiJobCardInvoiceItems PROCEDURE
-----------------------------------------------------------
IF OBJECT_ID('dbo.GetMalawiJobCardInvoiceItems', 'P') IS NOT NULL
    DROP PROCEDURE dbo.GetMalawiJobCardInvoiceItems;
GO

CREATE PROCEDURE dbo.GetMalawiJobCardInvoiceItems(@RefId VARCHAR(50))
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        CAST(It.idJCInvoiceLines AS VARCHAR(50))        AS Id,
        CAST(It.iJobNumID        AS VARCHAR(50))         AS RefId,
        CAST(ROW_NUMBER() OVER (ORDER BY It.idJCInvoiceLines) AS INT) AS ItemSequenceNumber,
        It.cDescription                                  AS ItemDesc,
        CAST(It.fQuantity AS DECIMAL(20,4))              AS Quantity,

        -- Unit price derived from pre-discount excl total / quantity
        COALESCE(
            CASE
                WHEN COALESCE(It.fQuantity, 0) = 0 THEN 0.0
                ELSE CAST(
                    COALESCE(
                        CASE
                            WHEN COALESCE(It.fLineTotExclNoDiscForeign, 0) = 0
                                THEN It.fLineTotExclNoDisc
                            ELSE It.fLineTotExclNoDiscForeign
                        END,
                        0.0
                    ) / COALESCE(It.fQuantity, 1.0)
                AS DECIMAL(18, 4))
            END,
        0.0)                                             AS UnitPrice,

        CAST(0 AS BIT)                                   AS IsTaxInclusive,   -- Malawi is tax-exclusive

        -- TotalAmount: pre-discount excl (foreign preferred when non-zero)
        CASE
            WHEN COALESCE(It.fLineTotExclNoDiscForeign, 0) != 0
                THEN CAST(It.fLineTotExclNoDiscForeign AS DECIMAL(20, 4))
            ELSE CAST(It.fLineTotExclNoDisc AS DECIMAL(20, 4))
        END                                              AS TotalAmount,

        -- Discount: difference between pre-discount and actual excl totals
        CASE
            WHEN COALESCE(It.fLineTotExclNoDiscForeign, 0) = 0
                THEN COALESCE(CAST((It.fLineTotExclNoDisc    - It.fLineTotExcl)         AS DECIMAL(18,4)), 0.0)
            ELSE
                COALESCE(CAST((It.fLineTotExclNoDiscForeign  - It.fLineTotExclForeign)  AS DECIMAL(18,4)), 0.0)
        END                                              AS Discount,

        COALESCE(st.Code, 'URI')                         AS ItemCode,
        COALESCE(NULLIF(st.ucIIProductCode, ''), NULL)   AS ProductCode,
        COALESCE(CAST(st.ServiceItem AS BIT), 1)         AS IsService,
        Tr.cFiscalTaxLabel                               AS TaxLabel

    FROM [_btblJCInvoiceLines] It WITH (NOLOCK)
    LEFT JOIN _bvStockFull st ON st.StockID    = It.iStockID
    LEFT JOIN TaxRate      Tr ON Tr.idTaxRate  = It.iTaxTypeID
    WHERE It.iJobNumID = @RefId
      AND It.fLineTotExcl != 0;
END;
GO

-- Quick test 
EXEC dbo.GetMalawiJobCardInvoiceItems 'replace-with-autoindex';