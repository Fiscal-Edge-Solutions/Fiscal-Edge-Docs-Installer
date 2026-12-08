-----------------------------------------------------------
-- Manual reference scripts for Malawi
-- Sample values used, update to match your own  setup
-----------------------------------------------------------

----------------------------------------------------
--FiscalInfo table to track fiscalised invoices
----------------------------------------------------
CREATE TABLE FiscalInfo(
       Id identity,
       InvoiceNumber varchar(50),
       Message varchar(255),
       FiscalStatus varchar(20) DEFAULT 'PENDING',
       RetryCount int DEFAULT 0,
       UpdatedAt datetime,
       PRIMARY KEY (Id)
);
CREATE INDEX idxInvoiceNumber ON FiscalInfo (InvoiceNumber);
CREATE INDEX idxFiscalStatus ON FiscalInfo (FiscalStatus);
GO

-----------------------------------------------------------
----PurchaseInfo table to track fiscalised purchases
-----------------------------------------------------------
CREATE TABLE PurchaseInfo(
       Id identity,
       InvoiceNumber varchar(50),
       Message varchar(255),
       PRIMARY KEY (Id)
);
CREATE INDEX idxInvoiceNumber ON PurchaseInfo (InvoiceNumber);
GO

-----------------------------------------------------------
--MalawiInvoice view to extract invoices for fiscalization
-----------------------------------------------------------
--TODO: Is this compatible with pervasive db older versions?
DROP VIEW IF EXISTS MalawiInvoice;
GO

CREATE VIEW MalawiInvoice AS
SELECT TOP 1
    Header.DocumentNumber AS Id,
    Header.DocumentNumber AS InvoiceNumber,
    CASE
        WHEN Header.DocumentType = 4 THEN COALESCE(NULLIF(RTRIM(Header.OrderNumber), '0'), '0')
        ELSE '0'
    END AS OriginalInvoiceNumber,
    '123456' AS TerminalId,

    -- TO BE CONFIRMED: Verify Address field mapping in CustomerMaster
    COALESCE(NULLIF(RTRIM(Cust.PostAddress01), ''), NULL) AS CustomerAddress,
    COALESCE(Acc.Description, 'ADMIN') AS IssuerName,
    COALESCE(Cust.CustomerDesc, 'NONE') AS CustomerName,
    Cust.ExemptRef AS CustomerTin,
    COALESCE(NULLIF(RTRIM(Cust.UserDefined01), ''), NULL) AS BuyerAuthorizationCode,
    COALESCE(NULLIF(RTRIM(Cust.UserDefined03), ''), NULL) AS CertificateNumber,
    COALESCE(NULLIF(RTRIM(Cust.UserDefined04), ''), NULL) AS ProjectName,
    CASE
       WHEN Header.DocumentType = 3 THEN 'S'
       WHEN Header.DocumentType = 4 THEN 'R'
    END AS ReceiptTypeCode,

    CASE --Please make sure these foreign currencies align with those configured in the user's system
        WHEN Header.CurrencyCode = 1 THEN 'USD'
        WHEN Header.CurrencyCode = 2 THEN 'ZAR'
        WHEN Header.CurrencyCode = 3 THEN 'GBP'
        WHEN Header.CurrencyCode = 4 THEN 'EUR'
        ELSE 'MWK'
    END AS CurrencyType,
    Header.Exchangerate AS ConversionRate,
    -- Check if invoice is for foreign country
    CASE
        WHEN COALESCE(NULLIF(RTRIM(Cust.UserDefined02), ''), NULL) IN ('foreign') THEN 1
        ELSE 0
    END AS IsExport,
    Header.DocumentDate AS SaleDate,
    -- Free text reason sent to MRA for credit notes
    CASE
        WHEN Header.DocumentType = 4 THEN 'Invoice correction'
        ELSE NULL
    END AS RefundReason
FROM HistoryHeader Header
LEFT JOIN CustomerMaster Cust ON Cust.CustomerCode = Header.CustomerCode
LEFT JOIN AccountUser Acc ON Acc.ID = Header.UserID
LEFT JOIN FiscalInfo FI ON Header.DocumentNumber = FI.InvoiceNumber
WHERE Header.DocumentType IN (3,4)
AND Header.DocumentDate >= '2024-06-30 00:00:00'
AND (FI.InvoiceNumber IS NULL OR FI.FiscalStatus = 'PENDING');
GO

-----------------------------------------------------------
-- MalawiInvoiceItem view to extract invoice line items
-----------------------------------------------------------
--TODO: Is this compatible with pervasive db older versions?
DROP VIEW IF EXISTS MalawiInvoiceItem;
GO

CREATE VIEW MalawiInvoiceItem AS
SELECT
    CAST(Lines.LinkNum AS VARCHAR(50)) AS Id,
    Lines.DocumentNumber AS RefId,
    Lines.LinkNum AS ItemSequenceNumber,
    Lines.Description AS ItemDesc,
    Lines.Qty AS Quantity,


    Lines.FCurrUnitPrice AS UnitPrice,

    0 AS IsTaxInclusive,

    CASE
        WHEN COALESCE(Lines.Qty,0) = 0 THEN 0
        ELSE Lines.FCurrUnitPrice * Lines.Qty
    END AS TotalAmount,
    Lines.ItemCode AS ItemCode,
    -- ProductCode from inventory master
    (SELECT Inv.UserDefText01
       FROM INVENTORY AS Inv
      WHERE Inv.ItemCode = Lines.ItemCode) AS ProductCode,

    -- Service vs stock classification
    CASE
        WHEN mst.InvGroup = '001' THEN 1
        WHEN mst.InvGroup = '002' THEN 0
        ELSE 0
    END AS IsService,
    -- Discount
    CASE
        WHEN COALESCE(Lines.DiscountPercentage,0) = 0 THEN 0
        ELSE (Lines.FCurrUnitPrice * Lines.Qty)*(Lines.DiscountPercentage/10000)
    END AS Discount,

    CAST(Lines.TaxType AS VARCHAR(10)) AS TaxCodesJson
FROM HistoryLines Lines
INNER JOIN HistoryHeader Header
        ON Lines.DocumentNumber = Header.DocumentNumber
LEFT JOIN MultiStoreTrn mst
       ON mst.ItemCode = Lines.ItemCode
      AND mst.STORECODE IS NOT NULL
      AND mst.STORECODE != ''
WHERE Lines.DocumentType IN (3, 4)
  AND Lines.TaxType != 0;
GO
