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
| `CFG_SETTING` | 12 | Yes | A **horizontal filter** (row filter). `GLOBAL` settings should be identical everywhere. `ENVIRONMENT` settings (hostnames, URLs, paths) differ by design, so filter them out, for example with `SETTING_SCOPE = 'GLOBAL'`. |
| `REF_PREMIUM_BAND` | 12 | **No** | A table with no primary key and no unique constraint. Comparison tools need a custom comparison key, for example `(COVERAGE_CODE, MIN_AGE)`. |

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

You need an Oracle 19c (or later) database and SQL Developer (or any tool that can run SQL scripts). Oracle Database Free in a container works well.

1. Connect as a privileged user such as `SYSTEM`, **to a pluggable database** (not the container root).
2. Open `00_create_user.sql` and run it as a script (F5 in SQL Developer). This creates the `DEMO_INSURANCE` user. Change the password if you are using anything other than a throwaway database. If your database has no `USERS` tablespace, edit the script to use one that exists.
3. Connect as `DEMO_INSURANCE`, open `01_create_schema.sql` and run it as a script (F5). It should finish in a few seconds and end with some check queries. The invalid objects query should return no rows.
4. To start again, run `99_drop_user.sql` as the privileged user and repeat.

## Trying out drift detection

Build a Flyway project from this schema, with the static data tables set up as described above. Then make changes in a second copy of the database (or the same one) and check that they are detected. Some ideas, using the scripts below on the copy you are checking:

Things that **should** be reported as drift:

```sql
-- An extra row
INSERT INTO ref_country VALUES ('XX', 'Testland', 'Other', 'Y');

-- A changed value
UPDATE ref_coverage_type SET base_annual_premium = base_annual_premium + 10 WHERE coverage_code = 'HOME_BLDG';

-- A missing row
DELETE FROM ref_claim_status WHERE status_code = 'CLOSED';

-- A changed row in the table with no primary key
UPDATE ref_premium_band SET rate_factor = 2.00 WHERE coverage_code = 'LIFE_TERM' AND min_age = 18;

-- A schema change on a tracked table
ALTER TABLE ref_country ADD (iso_numeric NUMBER(3));
```

Things that should **not** be reported, if the filters are set up as intended:

```sql
-- A column excluded by the vertical filter
UPDATE ref_coverage_type SET internal_notes = 'Changed in this environment' WHERE coverage_code = 'MOTOR_TPL';

-- A row excluded by the horizontal filter
UPDATE cfg_setting SET setting_value = 'mail-test.example.com' WHERE setting_key = 'SMTP_HOST';

-- Transactional data (not tracked)
UPDATE customer SET last_name = 'Changed' WHERE customer_id = 1;
```

## Notes

- The column filter only works cleanly if the excluded columns can be left out of inserts. That is why `LAST_MODIFIED_BY`, `LAST_MODIFIED_DATE` and `INTERNAL_NOTES` are nullable.
- `REF_PREMIUM_BAND` is deliberately missing a primary key, to show why one matters. If a duplicate band is ever inserted, `FN_CALC_PREMIUM` will fail with `TOO_MANY_ROWS`.
- Depending on your Flyway version and Oracle support, a row filter may not be available for static data. If not, Data Compare for Oracle supports a `WHERE` clause on its table mappings.
- The user created by `00_create_user.sql` has only the privileges needed to create and own the objects. The user Flyway connects as may need more, for example privileges to read the data dictionary and to create the schema history table. Check the Flyway documentation for your version.

## Files

| File | Run as | Purpose |
|---|---|---|
| `00_create_user.sql` | Privileged user | Creates the `DEMO_INSURANCE` user. |
| `01_create_schema.sql` | `DEMO_INSURANCE` | Creates the tables, sample data, views and code objects. |
| `99_drop_user.sql` | Privileged user | Removes everything so you can start again. |
