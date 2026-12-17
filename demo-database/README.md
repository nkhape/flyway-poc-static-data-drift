# Demo Insurance: a small Oracle schema for trying out static data drift detection

This repository contains a deliberately small Oracle schema that looks a bit like the database behind a policy administration system: customers, policies, claims, and a handful of reference (static data) tables that configure how the application behaves.

It exists so you can try out version controlling static data and detecting drift in it (for example with Flyway Enterprise and Redgate's Data Compare for Oracle) without touching a real system. Everything in it is fictional. Names, emails, policy numbers and amounts are made up, and the email domain is `example.com`.

## What is in the schema

There are eight tables, each with 6 to 12 sample rows.

### Static (reference) data

These tables hold data that configures the application. This is the data you would want in version control and checked for drift between environments.

| Table | Rows | Primary key | What it demonstrates |
|---|---|---|---|
| `REF_COUNTRY` | 12 | Yes | A simple reference table. Track every column and every row. |
| `REF_CLAIM_STATUS` | 6 | Yes | A small lookup table that other tables point at. |
| `REF_COVERAGE_TYPE` | 8 | Yes | A **vertical filter** (column filter). The audit columns `LAST_MODIFIED_BY`, `LAST_MODIFIED_DATE` and the free text `INTERNAL_NOTES` change often and do not matter for drift, so track only the business columns. |
| `CFG_SETTING` | 12 | Yes | A table that mixes `GLOBAL` settings (identical everywhere) with `ENVIRONMENT` settings (hostnames, URLs, paths that differ by design). In principle a **row filter** (`SETTING_SCOPE = 'GLOBAL'`) would exclude the environment rows, but **Flyway's row filter is SQL Server only**, so on Oracle all rows are compared. This table shows that limitation. |
| `REF_PREMIUM_BAND` | 12 | **No** | A table with no primary key and no unique constraint. Flyway's static data comparison needs a primary key, so this table is **not tracked**. Data Compare for Oracle can use a custom comparison key, for example `(COVERAGE_CODE, MIN_AGE)`. |

### Transactional data

These tables hold business data created by day-to-day use. They are **not** static data, so they would normally not be version controlled or compared.

| Table | Rows | Notes |
|---|---|---|
| `CUSTOMER` | 12 | People who hold policies. Points at `REF_COUNTRY`. |
| `POLICY` | 12 | Points at `CUSTOMER` and `REF_COVERAGE_TYPE`. |
| `CLAIM` | 8 | Points at `POLICY` and `REF_CLAIM_STATUS`. |

### Other objects

| Object | Type | Purpose |
|---|---|---|
| `V_ACTIVE_POLICY` | View | Active policies with customer and coverage names. |
| `V_OPEN_CLAIM` | View | Claims that are not yet in a final state. |
| `SEQ_CLAIM_REFERENCE` | Sequence | Generates claim references. |
| `FN_CALC_PREMIUM` | Function | Premium for a coverage type and age, using `REF_PREMIUM_BAND`. |
| `PR_REGISTER_CLAIM` | Procedure | Registers a new claim, using a prefix from `CFG_SETTING`. |
| `PKG_CUSTOMER_UTIL` | Package | Helpers: `FULL_NAME` and `AGE_IN_YEARS`. |
| `TRG_POLICY_UPDATED_AT` | Trigger | Keeps `POLICY.UPDATED_AT` current. |
| Indexes | Index | On the foreign keys of `POLICY` and `CLAIM`. |

Note how the code objects depend on static data: `FN_CALC_PREMIUM` reads two reference tables and `PR_REGISTER_CLAIM` reads a setting. If the static data drifts between environments, the same code behaves differently. That is the problem this demo is built to illustrate.

## Setting it up

### What you need

- An Oracle 19c (or later) database with a **pluggable database (PDB)** to put the schema in. Oracle Database Free in a container works well.
- SQL*Plus (`sqlplus`), which is installed with Oracle Database and the Oracle client. Check by running `sqlplus -V` in a terminal.
- The name and password of an admin user for that PDB, for example `SYSTEM`.

### Build the database

There is one script, `create-demo-database.sql`. It creates the `DEMO_INSURANCE` user and then creates everything inside that schema. You run it as the admin user, and you do not log in as `DEMO_INSURANCE` at all.

1. Open a terminal in this folder (the one containing `create-demo-database.sql`).
2. Run this, replacing the four `<placeholders>`:

   ```
   sqlplus -L <admin_user>/<admin_password>@//<host>:<port>/<pdb_service_name> @create-demo-database.sql
   ```

   | Placeholder | What to put |
   |---|---|
   | `<admin_user>` | An admin user in the PDB, for example `system` |
   | `<admin_password>` | That user's password |
   | `<host>` | The database server, for example `localhost` |
   | `<port>` | The listener port, normally `1521` |
   | `<pdb_service_name>` | The **PDB's** service name, for example `FREEPDB1` on Oracle Database Free. Not the container database's name or SID. |

3. Wait a few seconds. The script prints who you are and which container you are in, builds everything, and finishes with a list of tables and row counts. You should see **8 tables**, and the "invalid objects" query should return **no rows**.
4. Type `exit` to leave SQL*Plus.

If you want it to exit by itself when it finishes, use this form instead (Windows):

```
echo exit | sqlplus -L <admin_user>/<admin_password>@//<host>:<port>/<pdb_service_name> @create-demo-database.sql
```

If you run the command from a different folder, give the full path to the script, for example `@C:\path\to\demo-database\create-demo-database.sql`. A bare file name only works from the folder the script is in.

### Starting again, or removing it

The script is safe to re-run. It drops the `DEMO_INSURANCE` user and everything in it first, and it stops at the first error rather than leaving a half-built schema. To remove everything, run `drop-demo-database.sql` the same way. Disconnect any sessions logged in as `DEMO_INSURANCE` first.

### If something goes wrong

| What you see | What it means |
|---|---|
| `ORA-65096: invalid common user or role name`, or "You are connected to the container root" | You connected to the container database instead of a PDB. Connect to a PDB's service name. To list the PDBs, connect as an admin user and run `SELECT name FROM v$pdbs;` |
| `ORA-12514` (listener does not know of the service) | The service name is wrong or the listener is not running. Check the service name against `lsnrctl services`. |
| `ORA-01017` (invalid username/password) | Wrong admin user or password, or you used a user that does not exist in that PDB. |
| `ORA-01031` (insufficient privileges) | The admin user is not a DBA. Use `SYSTEM` or another DBA user. |
| `ORA-01940` (cannot drop a user that is currently connected) | Someone is logged in as `DEMO_INSURANCE`. Disconnect them and re-run. |
| `SP2-0310: unable to open file` | The script path is wrong. Run from this folder, or use the full path. |

Other tools that can run a SQL*Plus style script work too, as long as you connect to the PDB as an admin user. The demo user's password is set in the script. Change it if you use this anywhere other than a throwaway database.

## The drift demo schemas

`create-demo-database.sql` also creates four target schemas that stand in for databases at different released versions. Each has a planted problem, so you can check the drift detection finds it:

| Schema | Version | Planted drift | Expected result |
|---|---|---|---|
| `TARGET_V3_9_0` | 3.9.0 | extra row `XX, Testland` in `REF_COUNTRY` | drift |
| `TARGET_V4_0_0` | 4.0.0 | row `ENVIRONMENT_BANNER` missing from `CFG_SETTING` | drift |
| `TARGET_V4_1_0` | 4.1.0 | `HOME_BLDG` premium is 360 instead of 350 | drift |
| `TARGET_V4_2_0` | 4.2.0 | none | no drift |

How to run the checks is described in the README in the repository root.

## Trying out your own changes

Make changes in one of the target schemas (log in as that schema) and run `Check-StaticDataDrift.ps1` against it. Some ideas.

Things that **should** be reported as drift:

```sql
-- An extra row
INSERT INTO ref_country VALUES ('ZZ', 'Zedland', 'Other', 'Y');

-- A changed value
UPDATE ref_coverage_type SET base_annual_premium = base_annual_premium + 10 WHERE coverage_code = 'HOME_BLDG';

-- A missing row
DELETE FROM ref_claim_status WHERE status_code = 'CLOSED';
```

Things that are **not** reported:

```sql
-- A column excluded by the column filter (works on Oracle)
UPDATE ref_coverage_type SET internal_notes = 'Changed in this environment' WHERE coverage_code = 'MOTOR_TPL';

-- Transactional data (not tracked)
UPDATE customer SET last_name = 'Changed' WHERE customer_id = 1;

-- A table without a primary key (not tracked by Flyway)
UPDATE ref_premium_band SET rate_factor = 2.00 WHERE coverage_code = 'LIFE_TERM' AND min_age = 18;
```

Things you might expect to be ignored but **are** reported (known Oracle limitation):

```sql
-- An ENVIRONMENT row. Flyway cannot filter rows on Oracle, so this counts as drift.
UPDATE cfg_setting SET setting_value = 'mail-test.example.com' WHERE setting_key = 'SMTP_HOST';
```

## Notes

- The column filter only works cleanly if the excluded columns can be left out of inserts. That is why `LAST_MODIFIED_BY`, `LAST_MODIFIED_DATE` and `INTERNAL_NOTES` are nullable.
- `REF_PREMIUM_BAND` is deliberately missing a primary key, to show why one matters. If a duplicate band is ever inserted, `FN_CALC_PREMIUM` will fail with `TOO_MANY_ROWS`.
- Flyway's row filter (`whereClause`) is SQL Server only, so it cannot be used on Oracle. Data Compare for Oracle, which comes with Flyway Enterprise, supports a `WHERE` clause and custom comparison keys.
- The user created by `create-demo-database.sql` has only the privileges needed to create and own the objects. The user Flyway connects as may need more, for example privileges to read the data dictionary and to create the schema history table. Check the Flyway documentation for your version.

## Files

| File | Run as | Purpose |
|---|---|---|
| `create-demo-database.sql` | Privileged user, connected to a PDB | Creates the `DEMO_INSURANCE` user, then the tables, sample data, views and code objects. Safe to re-run. |
| `drop-demo-database.sql` | Privileged user, connected to a PDB | Removes the `DEMO_INSURANCE` user and everything in it. |
