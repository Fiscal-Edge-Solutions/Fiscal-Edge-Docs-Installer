# FiscalEdge 4.1

FiscalEdge reads invoices from your ERP or POS, sends them to the Revenue authority, and writes the fiscal signature back to the invoice. It has two parts:

- **Fiscal Edge Client**: a Windows service that fiscalises invoices in the background.
- **Fiscal Edge Manager**: the desktop app you use to set up the service and deal with invoices that failed.

The latest build is **4.1.2** (`FiscalEdge-v-4.1.2.zip`). For what changed in this version, see the [ChangeLog](../../ChangeLog.md).

## Before you start

You need:

- Windows, and an account with administrator rights.
- Your **API Key**, **Terminal ID** and, for Zambia, your **Branch ID**. FiscalEdge dashboard (EdgeComply) provides these.
- The server name and login for the ERP database.

Each POS type also has its own requirements. They are listed in [Setting up with the Manager](#setting-up-with-the-manager).

## Install or upgrade

The install folder is `C:\Program Files (x86)\Fiscal Edge Solutions\Fiscal Edge Client\` by default.

**New install**

Unzip `FiscalEdge-v-4.1.2.zip`, run the `.msi`, and leave **Launch Configuration Wizard** ticked on the last screen.

**Upgrading from 4.0 or later**

1. Back up `appsettings.json` from the install folder.
2. Run the new `.msi` over the existing install. You don't need to uninstall first.
3. Open **⚙ Setup** in the Manager and check that your POS configurations are still listed. If they aren't, copy the backup into the install folder and restart the service.

**Upgrading from a version older than 4.0**

1. Copy `appsettings.json` from the install folder to somewhere safe.
2. Uninstall the old version from **Settings > Apps**.
3. Install 4.*.*
4. Copy your saved `appsettings.json` into the install folder, replacing the new one.
5. Open **⚙ Setup** in the Manager. For each POS listed, click **Edit Selected**, go through the wizard, choose **Partial Setup**, and click **Finish**. The Manager rewrites the file in the new format. The service won't work properly until every POS has been saved this way.

After installing, the service appears as **Fiscal Edge Client** in Windows Services. It starts on its own after a reboot and restarts itself if it stops. You can open the Manager from the **Fiscal Edge Manager** shortcut on the desktop.

## Setting up with the Manager

Open the Manager and click **⚙ Setup** in the left sidebar. Each POS or terminal gets its own configuration.

### Steps for every POS type

1. **POS Configuration**: click **Add New POS**, or select an existing one and click **Edit Selected**.
2. **Country**: Zambia, Malawi, Zimbabwe or Lesotho.
3. **POS type**: Sage, Pastel or Other. Then follow the section below for your POS type.
4. **Database**: enter the connection details, then click **Test Connection**.
5. **Fiscal Edge Configuration**: enter the API Key, Terminal ID and Branch ID, and choose **Test** or **Production**.
6. **Application Configuration**: set how often the service checks for invoices and how it retries. The defaults are fine for most sites.
7. **Setup Mode** (Sage and Pastel only):
   - **Full Setup** creates the database objects FiscalEdge needs and saves your settings. Use it for a first install.
   - **Partial Setup** only saves your settings and leaves the database as it is. Use it to change a key, fix a connection, add a terminal to a database that's already set up, or bring an old `appsettings.json` up to date.

At the end, click **Finish**. The Manager saves the settings and restarts the service. To set up another POS, click **Add More**.

### Sage 200 / Sage Evolution

- **Database**: enter the SQL Server name and company database. Use Windows authentication or a SQL login.
- **SQL Script Configuration**: set the **Start Date**. Only invoices dated after it are fiscalised, so use your registration date. Turn on **Job Card** support here if the site uses Sage job cards.
- **User-Defined Fields**: the Manager checks that the UDFs it needs exist in Sage. Create any it lists as missing, using **📋 Setup Guide** for the names and types, then click **Re-check UDFs**.
- **Currency Mapping**: check that each Sage currency maps to the right ISO code. Fix any rows the Manager marks as auto-detected or newly added.

The UDF and currency screens appear only with **Full Setup**.

### Pastel Partner

- **Before you start**: create a **32-bit** ODBC data source (DSN) that points to the Pastel company.
- **Database**: pick that DSN from the list, using **Refresh List** if it doesn't appear.
- **Tax Code Mapping** (optional): map each Pastel tax code (1, 2, 3, …) to the fiscal tax code it stands for.
- **SQL Script Configuration**: set the **Start Date** (your registration date).
- **Currency Mapping**: check that each Pastel currency maps to the right ISO code. This screen appears only with **Full Setup**.

### Other (SQL Server)

The Manager doesn't create anything in the database for this POS type. You or the integrator provide the invoice views that FiscalEdge reads, so the Setup Mode, scripts, UDF and currency screens don't appear.

## If you maintain your own invoice views

This applies to the **Other** POS type, and to any site whose views were set up before 4.0 and haven't been recreated with **Full Setup**.

In the view that lists invoices waiting to be sent, the condition on `FiscalInfo` must also include pending invoices:

```sql
AND (Fisc.InvoiceNumber IS NULL OR Fisc.FiscalStatus = 'PENDING')
```

Without it, invoices that failed because of a network or server problem are never resent automatically. Write `'PENDING'` in capitals, and keep the brackets. The scripts in `SqlScripts\Country\<country>\` show the full views for reference.

## Handling failed invoices

Click **● Monitor** in the Manager and choose a terminal. The list shows invoices that failed and invoices that are still being retried. You can search by invoice number, and selecting an invoice shows the reason it failed.

- **Resend**: use this after fixing the cause, such as a missing tax code or a wrong customer TPIN. The service picks the invoice up again on its next check.
- **Ignore**: marks the invoice so it is never sent. Use it for invoices that shouldn't be fiscalised.

Failures caused by a dropped connection or a slow server are retried automatically, so you only need to act on invoices that stay in the list.

## Where things are

| What | Where |
|---|---|
| Settings | `appsettings.json` in the install folder |
| Logs | `C:\ProgramData\FiscalEdge\RawLogs\` |
| Service | **Fiscal Edge Client** in Windows Services |
| SQL scripts | `SqlScripts\Country\<country>\` in this folder: reference copies of what **Full Setup** creates, for a DBA who wants to review them or run them by hand |

On the last wizard screen, **Open Config Folder** and **Open Logs Folder** take you straight to these folders.

## Need help?

Contact FiscalEdge support. Include the invoice number, the error from the Monitor, and the latest log file from `C:\ProgramData\FiscalEdge\RawLogs\`.
