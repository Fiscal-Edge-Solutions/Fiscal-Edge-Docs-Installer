-----------------------------------------------------------
-- Manual reference scripts for Zimbabwe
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
-- ZimbabweInvoice view to extract invoices for fiscalization
-----------------------------------------------------------
--TODO: Is this compatible with pervasive db older versions?
DROP VIEW IF EXISTS ZimbabweInvoice;
GO

CREATE VIEW ZimbabweInvoice AS
SELECT TOP 1
    Header.DocumentNumber AS Id,
    '123456' AS DeviceId,
    NULL AS RefundReasonText,
    CASE
        WHEN Cust.ExemptRef IS NULL THEN NULL
        WHEN ISNUMERIC(Cust.ExemptRef) = 1 THEN Cust.ExemptRef
        ELSE NULL
    END AS CustomerTin,
    COALESCE(NULLIF(RTRIM(Header.TELEPHONE), ''), NULL) AS CustomerPhone,
    COALESCE(NULLIF(RTRIM(Cust.PostAddress01), ''), NULL) AS CustomerAddresss,
    Header.DocumentNumber AS InvoiceNumber,
    CASE
        WHEN Header.DocumentType = 4 THEN COALESCE(NULLIF(RTRIM(Header.OrderNumber), '0'), '0')
        ELSE '0'
    END AS OriginalInvoiceNumber,
    COALESCE(Acc.Description, 'Admin') AS IssuerName,
    NULL AS CustomerMobileNumber,
    COALESCE(Cust.CustomerDesc, 'NONE') AS CustomerName,
    CASE
        WHEN Header.DocumentType = 3 THEN 'S'
        WHEN Header.DocumentType = 4 THEN 'R'
        ELSE 'S'
    END AS ReceiptTypeCode,
    CASE --Zimbabwe only accepts USD or ZWG. Make sure CurrencyCode 1 is USD in the user's system
        WHEN Header.CurrencyCode = 1 THEN 'USD'
        ELSE 'ZWG'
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
GO

-----------------------------------------------------------
-- ZimbabweInvoiceItem view to extract invoice line items
-----------------------------------------------------------
--TODO: Is this compatible with pervasive db older versions?
DROP VIEW IF EXISTS ZimbabweInvoiceItem;
GO

CREATE VIEW ZimbabweInvoiceItem AS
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
    Lines.ItemCode AS ItemCode,
    -- HS Code from INVENTORY table UserDefText01
    (SELECT Inv.UserDefText01 FROM INVENTORY AS Inv WHERE Inv.ItemCode = Lines.ItemCode)
    AS HsCode,
    -- TaxType is numeric and will be mapped to A/D/E codes via PastelTaxMapping
    CAST(Lines.TaxType AS VARCHAR(10)) AS TaxLabel
FROM HistoryLines Lines
INNER JOIN HistoryHeader Header ON Lines.DocumentNumber = Header.DocumentNumber
WHERE Lines.DocumentType IN (3, 4)
AND Lines.TaxType != 0;
GO
