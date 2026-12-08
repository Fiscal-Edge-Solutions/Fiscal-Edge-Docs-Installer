-----------------------------------------------------------
-- Manual reference scripts for Malawi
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
--UpdateMalawiFiscalDetails Stored Proc to insert fiscal details
-----------------------------------------------------------
CREATE PROCEDURE dbo.UpdateMalawiFiscalDetails
    @FiscalInvoiceNumber NVARCHAR(255),
    @ReceiptCounter NVARCHAR(255),
    @InvNumber NVARCHAR(255),
    @ClientInvoiceNumber NVARCHAR(255),
    @Signature NVARCHAR(MAX),
    @VerificationUrl NVARCHAR(MAX),
    @TerminalDate DATETIME,
    @TerminalId NVARCHAR(255),
    @IsJobCard INT = 0
AS
BEGIN
    SET NOCOUNT ON;

    IF @IsJobCard = 0
    BEGIN
        UPDATE InvNum
        SET
            cDPOrdServiceTaskNo = @Signature,
            cDSOrdServiceTaskNo = @FiscalInvoiceNumber,
            cDSMExtOrderNum = @TerminalDate,
            cHash = @VerificationUrl
        WHERE InvNumber = @InvNumber;
    END

    ELSE
    BEGIN
        UPDATE JobNum
        SET
            Message1 = @ReceiptCounter,
            Message2 = @FiscalInvoiceNumber,
            Message3 = @TerminalDate,
            cHash    = @VerificationUrl
        WHERE InvNumber = @InvNumber;
    END
END;
GO

-----------------------------------------------------------
--MalawiInvoice view to extract invoices for fiscalization
-----------------------------------------------------------
CREATE VIEW [dbo].[MalawiInvoice]
AS

SELECT TOP 5
	CAST(Inv.AutoIndex AS VARCHAR(20)) AS Id,

	Inv.InvNumber AS InvoiceNumber,

	CASE
        WHEN Inv.DocType IN (1,7) THEN COALESCE(Inv.DeliveryNote, '0')
        ELSE '0'
    END AS OriginalInvoiceNumber,

	'123456' AS TerminalId,

	COALESCE(NULLIF(RTRIM(OrigInv2.Address1), ''), NULL) AS CustomerAddress,

	COALESCE((SELECT Ag.cAgentName FROM _rtblAgents Ag WHERE Inv.iINVNUMAgentID = Ag.idAgents), 'Admin') AS IssuerName,

	Inv.cAccountName AS CustomerName,

	CASE
		WHEN Inv.cTaxNumber IS NULL THEN NULL
		WHEN ISNUMERIC(Inv.cTaxNumber) = 1 THEN Inv.cTaxNumber
    	ELSE NULL
	END AS CustomerTin,

	--TODO: Use a UDF to get the BuyerAuthorizationCode (User will create BuyerAuthorizationCode in Inventory - Invoice object)
	-- Coalesce with Null otherwise
	COALESCE(
				NULLIF(RTRIM(OrigInv2.ucIDSOrdBuyerAuthorizationCode), ''),
				NULLIF(RTRIM(OrigInv2.ucIDInvBuyerAuthorizationCode), ''), NULL)

	AS BuyerAuthorizationCode,

	COALESCE(
				NULLIF(RTRIM(OrigInv2.ucIDSOrdCertificate), ''),
				NULLIF(RTRIM(OrigInv2.ucIDInvCertificate), ''), NULL)

	AS CertificateNumber,

	COALESCE(
				NULLIF(RTRIM(OrigInv2.ucIDSOrdProjectName), ''),
				NULLIF(RTRIM(OrigInv2.ucIDInvProjectName), ''), NULL)

	AS ProjectName,

    CASE -- Check the invoice type mapping and update accordingly
		 WHEN Inv.DocType IN (0,4,6) THEN 'S'
		 WHEN Inv.DocType IN (1,7) THEN 'R'
		 ELSE 'S'
	END AS ReceiptTypeCode,


	CAST(
	CASE
		WHEN COALESCE(
					NULLIF(RTRIM(OrigInv2.ulIDSOrdLocalOrForeign), ''),
					NULLIF(RTRIM(OrigInv2.ulIDInvLocalOrForeign), ''),
					NULL
				) = 'foreign' THEN 1
		ELSE 0
	END
	AS BIT) AS IsExport,

	CASE -- Check the SAGE currency mapping and update this script accordingly. 
		WHEN Curr.CurrencyLink IS NULL THEN 'MWK'
		WHEN Curr.CurrencyLink = 1 THEN 'USD'
		WHEN Curr.CurrencyLink = 2 THEN 'EUR'
		WHEN Curr.CurrencyLink = 3 THEN 'ZAR'
		ELSE 'MWK'
	END AS CurrencyType,

	CAST(Inv.fExchangeRate AS FLOAT) AS ConversionRate,

	Inv.InvDate AS SaleDate,

	-- Free text reason sent to MRA for credit notes
	CASE
		WHEN Inv.DocType IN (1,7) THEN 'Invoice correction'
		ELSE NULL
	END AS RefundReason


FROM [InvNum] as Inv
WITH (NOLOCK)
LEFT JOIN Currency Curr ON Curr.CurrencyLink = Inv.ForeignCurrencyID
LEFT JOIN (
    SELECT
        AutoIndex,
		ucIDInvBuyerAuthorizationCode,
        ulIDSOrdLocalOrForeign,
        ulIDInvLocalOrForeign,
        Address1,
		ucIDSOrdBuyerAuthorizationCode,
		ucIDInvCertificate,
		ucIDSOrdCertificate,
		ucIDInvProjectName,
		ucIDSOrdProjectName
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
-- GetMalawiInvoiceItem procedure to extract invoice line items
-----------------------------------------------------------
CREATE PROCEDURE dbo.GetMalawiInvoiceItems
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
        COALESCE(
            CASE
                WHEN COALESCE(It.fQtyLastProcess,0) = 0 THEN 0.0
                ELSE CAST(
                    COALESCE(
                        CASE
                            WHEN COALESCE(It.fQtyLastprocessLineTotExclNoDiscForeign,0) = 0
                                THEN It.fQtyLastprocessLineTotExclNoDisc
                            ELSE It.fQtyLastprocessLineTotExclNoDiscForeign
                        END,
                    0.0) / COALESCE(It.fQtyLastProcess,1.0) AS DECIMAL(18, 8)
                )
            END,
        0.0) AS UnitPrice,

        CAST(0 AS BIT) AS IsTaxInclusive,
        CASE
            WHEN It.fQtyLastprocessLineTotExclNoDiscForeign != 0
                THEN CAST(It.fQtyLastprocessLineTotExclNoDiscForeign AS DECIMAL(20, 4))
            ELSE CAST(It.fQtyLastprocessLineTotExclNoDisc AS DECIMAL(20, 4))
        END AS TotalAmount,

        -- Discount
        CASE
            WHEN  It.fQtyLastprocessLineTotExclNoDiscForeign = 0
                THEN COALESCE(CAST((It.fQtyLastProcessLineTotExclNoDisc - It.fQtyLastProcessLineTotExcl) AS DECIMAL(18,4)), 0.0)
            ELSE
                COALESCE(CAST((It.fQtyLastProcessLineTotExclNoDiscForeign - It.fQtyLastProcessLineTotExclForeign) AS DECIMAL(18,4)), 0.0)
        END  AS Discount,

        COALESCE(st.Code, 'URI') AS ItemCode,

        COALESCE(NULLIF(St.ucIIProductCode, ''), NULL) AS  ProductCode,
        --TODO: Untested change below to use the serviceItem field from the stock view and remember to find something for pastel as well
        CAST(st.ServiceItem AS BIT) AS IsService,
        Tr.cFiscalTaxLabel AS TaxLabel
    FROM [_btblInvoiceLines] It WITH (NOLOCK)
    LEFT JOIN _bvStockFull st ON st.StockID = It.iStockCodeID
    LEFT JOIN TaxRate Tr ON Tr.idTaxRate = It.iTaxTypeID
    WHERE It.iInvoiceID = @RefId
        AND It.iOrigLineID = 0
        AND It.fQtyLastProcess != 0;
END;
GO
