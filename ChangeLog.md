# Changelog

## [4.1.2] - 2026-12-01

### Fixed

- **Several Terminals on One Database**
  The setup wizard no longer blocks you from pointing a second POS configuration at a database or DSN that is already in use. One database can now serve several terminals, each routed by its own Branch ID.

---

## [4.1.1] - 2026-11-05

### Added

- **Lesotho — Credit Notes for Pre-Lekuka Invoices**
  Credit notes against invoices issued before Lekuka e-invoicing went live can now be fiscalised as payouts. To mark these credit notes, add the optional Sage UDF `ubIDCrnPayout` ("Is Before Lekuka E-Invoicing Original").

### Enhancements

- **Network Outages No Longer Fail Invoices**

- **Zambia Pastel Invoice Items Read Through a View**
  Zambia Pastel invoice lines are now read through a database view that **Full Setup** creates, instead of a query built into the service. This makes the line logic easier to adjust for each site.

- **Lesotho Template Alignment**
  Lesotho fiscal fields written back to the invoice now match the invoice template specification more closely. The Lesotho tax codes have also been updated.

### Fixed

- **Invoices Sent Together Failing**

- **Invoices on the Start Date Skipped**

- **Pastel View Creation**
  Fixed an error that stopped some Pastel views from being created during **Full Setup**.

---

## [4.1.0] - 2026-09-18

### Added

- **Lesotho Fiscal Integration**
  FiscalEdge now supports Lesotho. Invoices and credit notes from Sage Evolution and Pastel can be fiscalised directly from the ERP. Lesotho is available as a country in the setup wizard.

---

## [4.0.2] - 2026-08-19

### Added

- **Malawi — Job Card Support**
  Sage Evolution job card invoices can now be fiscalised for Malawi, and job card support can be turned on for Malawi in the setup wizard.

### Enhancements

- **Pastel Currency Mapping**
  Currency mapping for Pastel has been reworked in the setup wizard, and more currencies are available to map to.

### Fixed

- **Zambia Purchase Sync**
  Fixed an error that stopped purchase information from being saved. The purchase record still expected the old layout of the `FiscalInfo` table, which changed in 4.0.

---

## [4.0.1] - 2026-08-19

### Added

- **Zimbabwe Fiscal Integration**
  FiscalEdge now supports Zimbabwe fiscal invoice processing through ZIMRA. Businesses operating in Zimbabwe can fiscalize invoices directly from their ERP, using the same familiar workflow already in place for Zambia. Supports Sage, Pastel, and Palladium ERP systems with Pervasive, Access, and SQL Server database backends.

- **Malawi Fiscal Integration**
  FiscalEdge now supports Malawi fiscal invoice processing through the MRA. Businesses in Malawi can fiscalize invoices directly from their ERP, with support for Sage, Pastel, and Palladium across Pervasive, Access, and SQL Server databases.

- **Malawi — VAT 5% Relief Supply Support**
  Malawian users can now process VAT 5% (relief supply) transactions. Relief invoices can be tagged with a **Project Name** or **Certificate Number** to satisfy MRA compliance requirements for relief supply documentation.

- **Setup Wizard**
  A new graphical setup application guides you through the full configuration of FiscalEdge step-by-step. The wizard covers country selection, ERP/POS type, database connection testing, currency mapping, tax code mapping, and UDF field configuration (Sage). Multiple POS profiles can be created and managed from a single interface, replacing the need for manual configuration file editing.

- **Automatic Retry for Failed Submissions**
  Invoice submissions that fail due to temporary network or server issues (e.g. timeouts, server overload) are now automatically retried with exponential backoff — up to 5 attempts over a configurable time window. This significantly reduces the need for manual intervention during periods of fiscal authority server instability.

- **Expanded Invoice Processing Status**
  Every invoice now carries one of four explicit statuses, replacing the previous binary success/failure model:

  | Status | Meaning |
  |---|---|
  | **Pending** | Awaiting submission to the fiscal authority |
  | **Success** | Successfully accepted by the fiscal authority |
  | **Transient** | Temporarily failed — will be retried automatically |
  | **Failed** | Permanently rejected — requires manual review |

- **Application Configuration Step in the Setup Wizard**
  Sync frequencies and retry behaviour are now configured directly in the wizard rather than by hand-editing the configuration file. You can set how often invoices are polled, how many retry attempts are made, and the delay between them. Stock and purchase sync frequencies (Zambia only) can be set and enabled from the same screen.

- **Partial Setup Mode**
  The wizard now offers a choice between **Full Setup**, which runs the required database scripts and saves your configuration, and **Partial Setup**, which skips the database scripts and only saves the configuration. Partial Setup is intended for re-running the wizard against a database that has already been prepared — for example when adding a POS profile, correcting a connection string, or reconfiguring after an upgrade — so existing database objects are left untouched.

- **Invoice Remarks**
  Invoices can now carry a free-text remark, which is transmitted to the fiscal authority alongside the invoice. Supported for Zambia, Malawi, and Zimbabwe.

- **Malawi — Credit Note Support**
  Credit notes raised in Malawi are now fully supported and submitted to the MRA in line with its credit note requirements.

- **Changed the log file directory**
  The `fiscalize` log file has moved from "C:\Home\RawLogs\..." to "C:\ProgramData\FiscalEdge\RawLogs\..."
  This is to safeguard against silent write/read permission errors that depend on platform setup 

### Enhancements

- **Unified Invoice Processing Engine**
  Invoice processing for all supported countries now flows through a single consolidated engine, improving reliability and ensuring consistent behaviour across Zambia, Malawi, and Zimbabwe. Purchase and stock sync remain available for Zambia only.

- **Resilient Service Startup**
  The service no longer fails to start when its configuration file is temporarily locked at boot — a common occurrence when an installer or anti-virus scanner is holding the file. Instead of stopping dead, the service now waits and retries for up to 10 minutes, starting normally as soon as the file becomes readable. Previously this left the service stopped until someone noticed and restarted it manually.

- **Service Auto-Start and Automatic Recovery**
  The Fiscal Edge Client service is now installed with delayed automatic start, so it comes up on its own after a server reboot once dependent services are ready. Windows is also configured to restart the service automatically if it stops unexpectedly — three attempts, one minute apart — with the failure count resetting daily. The service recovery command, which previously did not apply correctly on installation, has been fixed.

- **Service Restart After Setup**
  Completing the setup wizard now restarts the Fiscal Edge Client service automatically so your new configuration takes effect immediately, with no manual restart step. The wizard reports the outcome, telling you whether the service restarted successfully, whether it is not yet installed, or whether it needs attention — rather than finishing silently and leaving you to check the Services console.

---

## [3.0.0] - 2025-03-09

### Added
- **Pastel POS Integerated Support**
  The application now includes seamless integration with Sage Pastel for both Access and SQL Server databases. This enhancement allows invoices raised in Pastel POS to be fiscalized directly from the POS without waiting for synchronization with the backend. Additionally, Pastel POS templates can now be updated to include fiscal details without requiring invoices to be reprinted from the server.


### Enhancements
- **SQL Script Performance Optimization**
  General performance optimizations.


## [2.1.2] - 2025-02-01

### Added
- **Mixed Mode Support**
  The application now supports mixed-mode usage, which is particularly useful in scenarios where both Pastel and Sage 200 are running on the same server.

- **Support for the new ZRA Invoice Number Format**
  The application and scripts have been updated to comply with the latest ZRA invoice number format recommendations.

### Enhancements
- **SQL Script Performance Optimization**
  The SQL scripts have been optimized to improve overall query performance, especially for databases with large datasets.

### Fixed
- **Missing Customer TPIN**
   This release addresses an issue that occasionally caused missing customer TPINs on transmitted invoices.

## [2.0.0] - 2024-10-29

### Added
- **Job Card Support**
  The application can support Job Card invoice fiscalization. This feature can be enabled by setting the `HasJobCard` parameter in the configuration file to `true`.

## [1.6.0] - 2024-10-05

### Added
- **Base64 QR Code Image Support**
  The application can now convert the QR Code URL to a base64 image, simplifying the process of rendering QR codes on invoices without the need for additional conversions. This feature can be enabled by setting the `Base64Image` parameter in the configuration file to `true`.

- **Line Item Retrieval Delay**
  Added a configurable delay between the retrieval of invoice headers and line items. This addresses an issue specific to Palladium users, where a timing mismatch can cause a "No Items Found for this Invoice" error. Use the `PalladiumDelay` parameter in the configuration file to configure this delay in seconds. For non-Palladium ERP systems, set this field to `0` to avoid unnecessary delays in invoice processing times.

### Enhancements
- **Enhanced Handling of Connection Errors**
  Improved error handling for invoices that fail to fiscalize due to network connectivity issues. Instead of entering an error state and requiring manual intervention, these invoices will now remain in a "non-processed" state, allowing the application to automatically retry fiscalization during subsequent attempts.

## [1.5.2] - 2024-10-03
### Enhancements
- **Increased Decimal Precision for Unit Prices**
  Updated the unit price precision from 4 to 8 decimal places to comply with the latest ZRA specifications. This update addresses issues that previously caused invoices to fail with an 'Invalid Total Amount' error.

- **Improved Sage Evolution SQL Script**
  Enhanced the SQL script to handle multiple partial invoices generated from a single sales order, ensuring accurate invoicing and improved compatibility with Sage Evolution.

## [1.5.0] - 2024-09-05
### Added
- Added support for managing multiple inventory branches.
This feature allows different branches, sharing the same database, to be registered as separate branches with the ZRA (Zambia Revenue Authority).
Each branch must have its own distinct warehouse to support this functionality.

### Changed


### Fixed
