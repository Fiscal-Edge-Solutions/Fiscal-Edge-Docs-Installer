-----------------------------------------------------------
-- Manual reference scripts for Zambia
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
----PurchaseInfo table to track fiscalised purchases
-----------------------------------------------------------
CREATE TABLE [dbo].[PurchaseInfo](
		[Id] [int] IDENTITY(1,1) NOT NULL,
		[InvoiceNumber] [nvarchar](50) NULL,
		[Message] [varchar](max) NULL,
		[ CreateDate] DATETIME2 NULL DEFAULT (getdate()),
		PRIMARY KEY (Id)
		);
CREATE INDEX idx_PurchaseInfo_InvoiceNumber ON PurchaseInfo (InvoiceNumber);
GO

-----------------------------------------------------------
-- UpdateFiscalDetails Stored Proc to insert fiscal details
-----------------------------------------------------------
CREATE PROCEDURE dbo.UpdateFiscalDetails
    @Signature NVARCHAR(255),
    @InternalData NVARCHAR(255),
    @InvNumber NVARCHAR(255),
    @InvoiceType NVARCHAR(255),
    @InvoiceSequence NVARCHAR(255),
    @QrCode NVARCHAR(255),
    @VsdcDate NVARCHAR(255),
    @IsJobCard INT = 0
AS
BEGIN
    UPDATE InvNum
    SET
        cDPOrdServiceTaskNo = @Signature,
        cDSOrdServiceTaskNo = @InternalData,
        cDSMExtOrderNum = @InvoiceSequence,
        cHash = @QrCode
    WHERE InvNumber = @InvNumber;
END;
GO

-----------------------------------------------------------
-- ZraInvoice view to extract invoices for fiscalization
-----------------------------------------------------------
CREATE VIEW dbo.ZraInvoice AS

SELECT TOP 5
    CAST(Inv.AutoIndex AS VARCHAR(20)) AS Id,
    Inv.InvNumber AS InvoiceNumber,
    CASE
        WHEN Inv.DocType IN (1,7) THEN COALESCE(Inv.DeliveryNote, '0')
        ELSE '0'
    END AS OriginalInvoiceNumber,
    COALESCE(NULLIF(RTRIM(OrigInv2.ulIDSOrdDestinationCountryCode), ''), NULLIF(RTRIM(OrigInv2.ulIDInvDestinationCountryCode), ''), NULL) AS DestinationCountryCode,
    COALESCE(NULLIF(RTRIM(OrigInv2.ucIDSOrdZRALOCALPURCHASEORDER), ''), NULLIF(RTRIM(OrigInv2.ucIDInvZRALOCALPURCHASEORDER), ''), NULL) AS LocalPurchaseOrder,
    '000' AS BranchId,
    '01' AS PaymentTypeCode,
    COALESCE((SELECT Ag.cAgentName FROM _rtblAgents Ag WHERE Inv.iINVNUMAgentID = Ag.idAgents), 'Admin') AS IssuerName,
    CAST(Inv.iINVNUMAgentID AS VARCHAR(20)) AS IssuerId,

    CASE -- Check the SAGE currency mapping and update this script accordingly. 
		WHEN Curr.CurrencyLink IS NULL THEN 'ZMW'
		WHEN Curr.CurrencyLink = 1 THEN 'USD'
		WHEN Curr.CurrencyLink = 2 THEN 'EUR'
		WHEN Curr.CurrencyLink = 3 THEN 'ZAR'
		ELSE 'ZMW'
	END AS CurrencyType,

    CAST(Inv.fExchangeRate AS DECIMAL(8,4)) AS ConversionRate,
    Inv.cAccountName AS CustomerName,
    Inv.cAccountName AS BuyerTaxAccountName,
    CASE
        WHEN Inv.DocType IN (0,4,6) THEN 'S'
        WHEN Inv.DocType IN (1,7) THEN 'R'
        ELSE 'S'
    END AS ReceiptTypeCode,
    Inv.cTaxNumber AS CustomerTpin,
    Inv.InvDate AS SaleDate,
    CASE
        WHEN Inv.DocType = 1 THEN '06'
        ELSE NULL
    END AS RefundReasonCode
FROM [InvNum] AS Inv WITH (NOLOCK)
LEFT JOIN Currency Curr ON Curr.CurrencyLink = Inv.ForeignCurrencyID
LEFT JOIN (
    SELECT
        AutoIndex,
        ulIDSOrdDestinationCountryCode,
        ulIDInvDestinationCountryCode,
        ucIDInvZRALOCALPURCHASEORDER,
        ucIDSOrdZRALOCALPURCHASEORDER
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
-- GetZraInvoiceItem procedure to extract invoice line items
-----------------------------------------------------------
CREATE PROCEDURE dbo.GetZraInvoiceItem
    @RefId VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        CAST(iInvoiceID AS VARCHAR(50)) AS RefId,
        iLineID AS ItemSequenceNumber,
        cDescription AS ItemDesc,
        COALESCE(NULLIF(St.ucIIUNSPSC, ''), '10101504') AS ItemClassificationCode,

        COALESCE(st.Code, 'URI') AS ItemCode,

        Tr.cFiscalTaxLabel AS TaxLabel,
        COALESCE(st.uliiPackagingUnitCode, 'NT') AS PackagingUnitCode,
        COALESCE(st.ulIIQuantityUnitCode, 'NO') AS QuantityUnitCode,

        0.0 AS DiscountAmount,
        CAST(fQtyLastProcess AS DECIMAL(20,4)) AS Quantity,

        CASE
            WHEN fQtyLastProcess IS NULL OR fQtyLastProcess = 0 THEN 0
            ELSE CAST(
                CASE
                    WHEN fQtyLastProcessLineTotInclForeign IS NULL
                         OR fQtyLastProcessLineTotInclForeign = 0
                    THEN fQtyLastprocessLineTotIncl
                    ELSE fQtyLastProcessLineTotInclForeign
                END / fQtyLastProcess AS DECIMAL(20, 8)
            )
        END AS UnitPrice,

        CASE
            WHEN fQtyLastProcessLineTotInclForeign != 0
                THEN CAST(fQtyLastProcessLineTotInclForeign AS DECIMAL(20, 4))
            ELSE CAST(fQtyLastprocessLineTotIncl AS DECIMAL(20, 4))
        END AS TotalAmount,

        1 AS isTaxInclusive,
        COALESCE(CAST(fRecommendedRetailPrice AS DECIMAL(20,4)), 0.0) AS RRP

    FROM [_btblInvoiceLines] It WITH (NOLOCK)
    LEFT JOIN _bvStockFull st ON st.StockID = It.iStockCodeID
    LEFT JOIN TaxRate Tr ON Tr.idTaxRate = It.iTaxTypeID
    WHERE iInvoiceID = @RefId
      AND It.iOrigLineID = 0
      AND fQtyLastProcess != 0;
END;
GO

-----------------------------------------------------------
-- ZraStockMaster view to extract inventory items
-----------------------------------------------------------
CREATE VIEW dbo.ZraStockMaster AS
SELECT
    St.Code AS ITEMCODE,
    COALESCE(NULLIF(St.ucIIUNSPSC, ''), '10101504') AS ItemClassificationCode,
    COALESCE(st.uliiPackagingUnitCode, 'NT') AS PackagingUnitCode,
    COALESCE(st.ulIIQuantityUnitCode, 'NO') AS QuantityUnitCode,
    CASE
        WHEN St.ServiceItem = 1 THEN '3'
        ELSE '2'
    END AS ItemTypeCode,
    COALESCE(St.ulIIOriginCountryCode, 'CN') AS OriginNationCode,
    St.Description_1 AS Description,
    CASE
        WHEN QtyInStock IS NULL THEN 0
        ELSE CAST(QtyInStock AS DECIMAL(18,4))
    END AS Quantity,
    Tr.cFiscalTaxLabel AS TaxLabel,
    '000' AS BranchId
FROM _bvStockFull St WITH (NOLOCK)
LEFT JOIN TaxRate Tr ON Tr.idTaxRate = St.TTInvID;
GO

-----------------------------------------------------------
-- ZraPurchase view to extract purchases
-----------------------------------------------------------
CREATE VIEW dbo.ZraPurchase AS
SELECT TOP 5
    COALESCE(AP.ulidpordOrigin, AP.ulIDGrvOrigin, NULL) AS Origin,
    CAST(Inv.AutoIndex AS VARCHAR(20)) AS Id,
    COALESCE(NULLIF(Inv.InvNumber, ''), Inv.GrvNumber) AS InvoiceNumber,
    COALESCE(NULLIF(Inv.InvNumber, ''), Inv.GrvNumber) AS SupplierInvoiceNumber,
    '0' AS OriginalInvoiceNumber,
    '000' AS BranchId,
    '01' AS PaymentTypeCode,
    (SELECT Ag.cAgentName FROM _rtblAgents Ag WHERE Inv.iINVNUMAgentID = Ag.idAgents) AS IssuerName,
    CAST(Inv.iINVNUMAgentID AS VARCHAR(20)) AS IssuerId,

    CASE -- Check the SAGE currency mapping and update this script accordingly. 
		WHEN Curr.CurrencyLink IS NULL THEN 'ZMW'
		WHEN Curr.CurrencyLink = 1 THEN 'USD'
		WHEN Curr.CurrencyLink = 2 THEN 'EUR'
		WHEN Curr.CurrencyLink = 3 THEN 'ZAR'
		ELSE 'ZMW'
	END AS CurrencyType,

    CAST(Inv.fExchangeRate AS DECIMAL(8,4)) AS ConversionRate,
    Inv.cAccountName AS CustomerName,
    Inv.cAccountName AS BuyerTaxAccountName,
    CASE
            WHEN Inv.DocType IN (2,5) THEN 'S'
            ELSE 'R'
    END AS ReceiptTypeCode,
    Inv.cTaxNumber AS CustomerTpin,
    Inv.InvDate AS SaleDate,
    CASE
        WHEN Inv.DocType = 1 THEN '06'
        ELSE NULL
    END AS RefundedReasonCode
FROM [InvNum] AS Inv WITH (NOLOCK)
LEFT JOIN _bvInvNumAPFull AS AP ON Inv.AutoIndex = AP.AutoIndex
LEFT JOIN Currency Curr ON Curr.CurrencyLink = Inv.ForeignCurrencyID
LEFT JOIN PurchaseInfo Pur ON COALESCE(NULLIF(Inv.InvNumber, ''), Inv.GrvNumber) = Pur.InvoiceNumber
WHERE Inv.DocType IN (2,5)
    AND Inv.OrigDocID != 0
    AND Pur.InvoiceNumber IS NULL
    AND Inv.InvDate >= '2024-06-30 00:00:00';
GO

-----------------------------------------------------------
-- GetZraPurchaseItem procedure to extract purchase line items
-----------------------------------------------------------
CREATE PROCEDURE dbo.GetZraPurchaseItem
    @RefId VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        CAST(iInvoiceID AS VARCHAR(50)) AS RefId,
        iLineID AS ItemSequenceNumber,
        cDescription AS ItemDesc,

        COALESCE(NULLIF(St.ucIIUNSPSC, ''), '10101504') AS ItemClassificationCode,

        CASE
            WHEN (SELECT st.Code FROM _bvStockFull AS st WHERE st.StockID = It.iStockCodeID) IS NULL
                THEN 'URI'
            ELSE (SELECT st.Code FROM _bvStockFull AS st WHERE st.StockID = It.iStockCodeID)
        END AS ItemCode,

        CAST(fQtyLastProcess AS DECIMAL(20,4)) AS Quantity,
        Tr.cFiscalTaxLabel AS TaxLabel,

        COALESCE(st.uliiPackagingUnitCode, 'NT') AS PackagingUnitCode,
        COALESCE(st.ulIIQuantityUnitCode, 'NO') AS QuantityUnitCode,

        0.0 AS DiscountAmount,

        CASE
            WHEN fQtyLastProcess IS NULL OR fQtyLastProcess = 0 THEN 0
            ELSE CAST(
                CASE
                    WHEN fQtyLastProcessLineTotInclForeign IS NULL
                         OR fQtyLastProcessLineTotInclForeign = 0
                    THEN fQtyLastprocessLineTotIncl
                    ELSE fQtyLastProcessLineTotInclForeign
                END / fQtyLastProcess AS DECIMAL(20, 8)
            )
        END AS UnitPrice,

        CASE
            WHEN fQtyLastProcessLineTotInclForeign != 0
                THEN CAST(fQtyLastProcessLineTotInclForeign AS DECIMAL(20, 4))
            ELSE CAST(fQtyLastprocessLineTotIncl AS DECIMAL(20, 4))
        END AS TotalAmount,

        1 AS isTaxInclusive,
        CAST(fRecommendedRetailPrice AS DECIMAL(20,4)) AS RRP

    FROM [_btblInvoiceLines] It WITH (NOLOCK)
    LEFT JOIN _bvStockFull st ON st.StockID = It.iStockCodeID
    LEFT JOIN TaxRate Tr ON Tr.idTaxRate = It.iTaxTypeID
    WHERE
        iInvoiceID = @RefId
        AND It.iGrvLineID != 0
        AND fQtyLastProcess != 0;
END;
GO

-----------------------------------------------------------
-- ZraJobCardInvoice view and ZraJobCardInvoiceItem procedure for JobCard invoices.
-- Only required if your setup uses Job Cards. Run this section AFTER the
-- UpdateFiscalDetails procedure above - it ALTERs that procedure to add
-- IsJobCard-aware branching (UPDATE InvNum vs UPDATE JobNum).
-----------------------------------------------------------
CREATE VIEW [dbo].[ZraJobCardInvoice]
AS
SELECT TOP 5
	CAST(Inv.AutoIndex AS VARCHAR(20)) AS Id,
	Inv.InvNumber AS InvoiceNumber,
	'0' AS OriginalInvoiceNumber,
	COALESCE(NULLIF(MS.ulJCDestinationCountryCode, ''), 'ZM') AS DestinationCountryCode,
	COALESCE(NULLIF(MS.ucJCZRALOCALPURCHASEORDER, ''), NULL) AS LocalPurchaseOrder,
	'000' AS BranchId,
    '01' AS PaymentTypeCode,
	RepName AS IssuerName,
	CAST(iRepID AS VARCHAR(20)) AS IssuerId,
	CASE -- Check the SAGE currency mapping and update this script accordingly.
		WHEN CurrencyCode IS NULL THEN 'ZMW'
		ELSE CurrencyCode
	END AS CurrencyType,
	COALESCE(CAST((SELECT TOP 1 fExchangeRate FROM [_btblJCInvoiceLines] WHERE iJobNumID = Inv.AutoIndex) AS DECIMAL(20,4)), 1.0) AS "ConversionRate",
    Inv.CustomerName AS CustomerName,
    Inv.CustomerName AS "BuyerTaxAccountName",
    'S' AS ReceiptTypeCode,
    Inv.cTaxNumber AS CustomerTpin,
	Inv.InvDate AS SaleDate,
    NULL AS RefundReasonCode
FROM [_bvJobNumFull] as Inv
LEFT JOIN [_btblJCMaster] MS ON Inv.InvNumber = MS.cFinalInvoiceNo
LEFT JOIN FiscalInfo Fisc ON Inv.InvNumber = Fisc.InvoiceNumber
WHERE inv.DocType = 1 AND (Fisc.InvoiceNumber IS NULL OR Fisc.FiscalStatus = 'PENDING') AND Inv.InvDate >= '2024-06-30 00:00:00';
GO

CREATE PROCEDURE ZraJobCardInvoiceItem(@RefId VARCHAR(50))
AS
BEGIN
SET NOCOUNT ON
SELECT
	CAST(iJobNumID AS VARCHAR(50)) AS RefId,
	CAST(ROW_NUMBER() OVER (ORDER BY [idJCInvoiceLines]) AS INT) AS ItemSequenceNumber,
	cDescription AS ItemDesc,
	COALESCE(st.ucIIUNSPSC, '10101504') AS ItemClassificationCode,
	COALESCE(NULLIF(st.Code, ''), 'URI') AS ItemCode,
	Tr.cFiscalTaxLabel AS TaxLabel,
	COALESCE(st.uliiPackagingUnitCode, 'NT') AS PackagingUnitCode,
	COALESCE(st.ulIIQuantityUnitCode, 'NO') AS QuantityUnitCode,
	0.0 AS DiscountAmount,
	CAST(fQuantity AS DECIMAL(20,4)) AS Quantity,
	CASE
		WHEN fQuantity IS NULL OR fQuantity = 0 THEN 0
		ELSE CAST(
			CASE
				WHEN fExchangeRate IS NULL OR fExchangeRate = 1 THEN fLineTotIncl
				ELSE fLineTotInclForeign
			END / fQuantity AS DECIMAL(20, 8)
		)
	END AS "UnitPrice",
	CASE
		WHEN fExchangeRate = 1 THEN  CAST(fLineTotIncl AS DECIMAL(20, 4))
		ELSE CAST(fLineTotInclForeign AS DECIMAL(20, 4))
	END as "TotalAmount",
	1 as isTaxInclusive,
	0.0 AS RRP
from [_btblJCInvoiceLines] It
WITH (NOLOCK)
LEFT JOIN _bvStockFull st ON st.StockID = It.iStockID
LEFT JOIN TaxRate Tr ON Tr.idTaxRate = It.iTaxTypeID
WHERE iJobNumID = @RefId AND fLineTotExcl != 0
END;
GO

-- JobCard-specific extension of UpdateFiscalDetails (only needed if Job Cards are used)
ALTER PROCEDURE [dbo].[UpdateFiscalDetails]
    @Signature NVARCHAR(255),
    @InternalData NVARCHAR(255),
	@InvNumber NVARCHAR(255),
	@InvoiceType NVARCHAR(255),
	@InvoiceSequence NVARCHAR(255),
	@QrCode NVARCHAR(255),
	@VsdcDate NVARCHAR(255),
	@IsJobCard INT = 0
AS
BEGIN
	IF @IsJobCard = 0
		BEGIN
			UPDATE InvNum
			SET cDPOrdServiceTaskNo = @Signature, cDSOrdServiceTaskNo = @InternalData,
			cDSMExtOrderNum = @InvoiceSequence, cHash = @QrCode
			WHERE InvNumber = @InvNumber;
		END
	ELSE
		BEGIN
			UPDATE JobNum
			SET Message1 = @Signature, Message2 = @InternalData,
			Message3 = @InvoiceSequence, cHash = @QrCode
			WHERE InvNumber = @InvNumber;
		END
END;
GO
