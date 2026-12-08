-----------------------------------------------------------
-- Manual reference scripts for Lesotho - Pastel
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

-----------------------------------------------------------
-- LesothoInvoice view to extract invoices for fiscalization
-----------------------------------------------------------

DROP VIEW IF EXISTS LesothoInvoice;

CREATE VIEW LesothoInvoice AS
SELECT TOP 1
    Header.DocumentNumber AS Id,
    -- Free text reason sent with credit notes; DocumentType 4 is the one mapped to ReceiptTypeCode 'R'
    CASE
        WHEN Header.DocumentType = 4 THEN 'Invoice correction'
        ELSE NULL
    END AS RefundReasonText,
    -- Lesotho TINs are alphanumeric
    COALESCE(NULLIF(RTRIM(Cust.ExemptRef), ''), NULL) AS CustomerTin,
    COALESCE(NULLIF(RTRIM(Cust.PostAddress01), ''), NULL) AS CustomerAddress,
    Header.DocumentNumber AS InvoiceNumber,
    CASE
        WHEN Header.DocumentType = 4 THEN COALESCE(NULLIF(RTRIM(Header.OrderNumber), '0'), '0')
        ELSE '0'
    END AS OriginalInvoiceNumber,
    COALESCE(Acc.Description, 'Admin') AS IssuerName,
    COALESCE(Cust.CustomerDesc, 'NONE') AS CustomerName,
    CASE
        WHEN Header.DocumentType = 3 THEN 'S'
        WHEN Header.DocumentType = 4 THEN 'R'
        ELSE 'S'
    END AS ReceiptTypeCode,
    CASE -- Check the Pastel currency setup and update this script accordingly.
        WHEN Header.CurrencyCode = 1 THEN 'ZAR'
        ELSE 'LSL'
    END AS CurrencyType,
    CAST(Header.Exchangerate AS DECIMAL(8,4)) AS ConversionRate,
    CAST(0.0 AS DECIMAL(20,4)) AS CashDiscountAmount
FROM HistoryHeader Header
LEFT JOIN CustomerMaster Cust ON Cust.CustomerCode = Header.CustomerCode
LEFT JOIN AccountUser Acc ON Acc.ID = Header.UserID
LEFT JOIN FiscalInfo FI ON Header.DocumentNumber = FI.InvoiceNumber
WHERE Header.DocumentType IN (3, 4)
AND Header.DocumentDate >= '2024-06-30 00:00:00'
AND (FI.InvoiceNumber IS NULL OR FI.FiscalStatus = 'PENDING');

-----------------------------------------------------------
-- LesothoInvoiceItem view to extract invoice line items
-----------------------------------------------------------

DROP VIEW IF EXISTS LesothoInvoiceItem;

CREATE VIEW LesothoInvoiceItem AS
SELECT
    CAST(Lines.LinkNum AS VARCHAR(50)) AS Id,
    Lines.DocumentNumber AS RefId,
    Lines.LinkNum AS ItemSequenceNumber,
    Lines.Description AS ItemDesc,
    Lines.Qty AS Quantity,
    CASE
        WHEN Lines.Qty IS NULL OR Lines.Qty = 0 THEN 0
        ELSE Lines.DiscountAmount / Lines.Qty
    END AS UnitPrice,
    0 AS IsTaxInclusive,
    Lines.DiscountAmount AS TotalAmount,
    CAST(0.0 AS DECIMAL(20,4)) AS DiscountAmount,
    Lines.ItemCode AS ItemCode,
    -- HS Code from INVENTORY  UserDefText01
    (SELECT Inv.UserDefText01 FROM INVENTORY AS Inv WHERE Inv.ItemCode = Lines.ItemCode)
    AS HsCode,
    CAST(Lines.TaxType AS VARCHAR(10)) AS TaxLabel
FROM HistoryLines Lines
INNER JOIN HistoryHeader Header ON Lines.DocumentNumber = Header.DocumentNumber
WHERE Lines.DocumentType IN (3, 4)
AND Lines.TaxType != 0;
