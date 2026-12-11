-- ============================================================================
-- create-demo-database.sql
-- One script that does everything:
--   1. creates (or re-creates) the DEMO_INSURANCE user
--   2. creates all the tables, sample data, views and code objects in that schema
--
-- HOW TO RUN (SQL Developer)
--   1. Connect as SYSTEM (or another DBA user) to the PLUGGABLE DATABASE you want,
--      using its service name. Do NOT use the container root (CDB$ROOT).
--   2. Open this file and press F5 (Run Script).
--   3. Read the output at the bottom. It lists everything that was created.
--
-- You do NOT need to log in as DEMO_INSURANCE. The script creates the objects in
-- that schema for you. Log in as DEMO_INSURANCE afterwards only if you want to.
--
-- It is safe to re-run: any existing DEMO_INSURANCE user is dropped first.
-- The script stops at the first error, so you never end up half-created.
--
-- All data is fictional. See README.md for a description of the schema.
-- ============================================================================

WHENEVER SQLERROR EXIT FAILURE
SET DEFINE OFF
SET SERVEROUTPUT ON

PROMPT === Connected as ===
SHOW USER
SHOW CON_NAME

-- Stop early if we are in the wrong place, and clear out any previous run.
DECLARE
  v_count NUMBER;
BEGIN
  IF SYS_CONTEXT('USERENV', 'CON_NAME') = 'CDB$ROOT' THEN
    RAISE_APPLICATION_ERROR(-20001,
      'You are connected to the container root (CDB$ROOT). Connect to a pluggable database using its service name.');
  END IF;
  IF SYS_CONTEXT('USERENV', 'SESSION_USER') = 'DEMO_INSURANCE' THEN
    RAISE_APPLICATION_ERROR(-20002,
      'Connect as SYSTEM (or another DBA user), not as DEMO_INSURANCE. This script creates that user.');
  END IF;
  SELECT COUNT(*) INTO v_count FROM dba_users WHERE username = 'DEMO_INSURANCE';
  IF v_count > 0 THEN
    -- A user cannot be dropped while it has open sessions (for example a
    -- SQL Developer connection left open), so disconnect them first.
    FOR s IN (SELECT sid, serial# FROM v$session WHERE username = 'DEMO_INSURANCE') LOOP
      BEGIN
        EXECUTE IMMEDIATE 'ALTER SYSTEM KILL SESSION ''' || s.sid || ',' || s.serial# || ''' IMMEDIATE';
        DBMS_OUTPUT.PUT_LINE('Disconnected a DEMO_INSURANCE session.');
      EXCEPTION
        WHEN OTHERS THEN NULL;  -- the session may already have gone
      END;
    END LOOP;
    -- Killed sessions can take a moment to clear, so retry the drop briefly.
    FOR i IN 1 .. 5 LOOP
      BEGIN
        EXECUTE IMMEDIATE 'DROP USER demo_insurance CASCADE';
        EXIT;
      EXCEPTION
        WHEN OTHERS THEN
          IF SQLCODE = -1940 AND i < 5 THEN
            DBMS_SESSION.SLEEP(2);
          ELSE
            RAISE;
          END IF;
      END;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('Dropped the existing DEMO_INSURANCE user.');
  END IF;
END;
/

PROMPT === Creating the DEMO_INSURANCE user ===

-- Change the password if you use this anywhere other than a throwaway database.
-- No tablespace is named, so the user gets the PDB's default permanent tablespace.
CREATE USER demo_insurance IDENTIFIED BY "ChangeMe_Demo_123";

GRANT UNLIMITED TABLESPACE TO demo_insurance;
GRANT CREATE SESSION       TO demo_insurance;
GRANT CREATE TABLE         TO demo_insurance;
GRANT CREATE VIEW          TO demo_insurance;
GRANT CREATE SEQUENCE      TO demo_insurance;
GRANT CREATE PROCEDURE     TO demo_insurance;
GRANT CREATE TRIGGER       TO demo_insurance;

-- From here on, everything we create is created inside the DEMO_INSURANCE schema.
ALTER SESSION SET CURRENT_SCHEMA = demo_insurance;

PROMPT === Reference (static) data tables ===

-- ----------------------------------------------------------------------------
-- REF_COUNTRY: simple reference table with a primary key.
-- ----------------------------------------------------------------------------
CREATE TABLE ref_country (
  country_code  VARCHAR2(2)   NOT NULL,
  country_name  VARCHAR2(60)  NOT NULL,
  region        VARCHAR2(30)  NOT NULL,
  is_active     CHAR(1)       DEFAULT 'Y' NOT NULL,
  CONSTRAINT pk_ref_country PRIMARY KEY (country_code),
  CONSTRAINT ck_ref_country_active CHECK (is_active IN ('Y','N'))
);
COMMENT ON TABLE ref_country IS 'Static data. Countries where policies can be sold.';

INSERT ALL
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('DE', 'Germany',        'Central Europe',  'Y')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('AT', 'Austria',        'Central Europe',  'Y')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('CH', 'Switzerland',    'Central Europe',  'Y')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('PL', 'Poland',         'Central Europe',  'Y')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('NL', 'Netherlands',    'Western Europe',  'Y')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('BE', 'Belgium',        'Western Europe',  'Y')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('FR', 'France',         'Western Europe',  'Y')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('GB', 'United Kingdom', 'Western Europe',  'N')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('IE', 'Ireland',        'Western Europe',  'Y')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('IT', 'Italy',          'Southern Europe', 'Y')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('ES', 'Spain',          'Southern Europe', 'Y')
  INTO ref_country (country_code, country_name, region, is_active) VALUES ('GR', 'Greece',         'Southern Europe', 'Y')
SELECT 1 FROM dual;

-- ----------------------------------------------------------------------------
-- REF_CLAIM_STATUS: small reference table with a primary key.
-- ----------------------------------------------------------------------------
CREATE TABLE ref_claim_status (
  status_code  VARCHAR2(10)  NOT NULL,
  status_name  VARCHAR2(40)  NOT NULL,
  is_final     CHAR(1)       DEFAULT 'N' NOT NULL,
  CONSTRAINT pk_ref_claim_status PRIMARY KEY (status_code),
  CONSTRAINT ck_ref_claim_status_final CHECK (is_final IN ('Y','N'))
);
COMMENT ON TABLE ref_claim_status IS 'Static data. The lifecycle states of a claim.';

INSERT ALL
  INTO ref_claim_status (status_code, status_name, is_final) VALUES ('OPEN',      'Open',      'N')
  INTO ref_claim_status (status_code, status_name, is_final) VALUES ('IN_REVIEW', 'In review', 'N')
  INTO ref_claim_status (status_code, status_name, is_final) VALUES ('APPROVED',  'Approved',  'N')
  INTO ref_claim_status (status_code, status_name, is_final) VALUES ('PAID',      'Paid',      'Y')
  INTO ref_claim_status (status_code, status_name, is_final) VALUES ('REJECTED',  'Rejected',  'Y')
  INTO ref_claim_status (status_code, status_name, is_final) VALUES ('CLOSED',    'Closed',    'Y')
SELECT 1 FROM dual;

-- ----------------------------------------------------------------------------
-- REF_COVERAGE_TYPE: reference table with a primary key and some columns that
-- you may not want in version control (audit columns and internal notes).
-- Good candidate for a VERTICAL filter: track only the business columns.
-- LAST_MODIFIED_BY, LAST_MODIFIED_DATE and INTERNAL_NOTES are nullable so that
-- they can be left out of the tracked data.
-- ----------------------------------------------------------------------------
CREATE TABLE ref_coverage_type (
  coverage_code         VARCHAR2(20)   NOT NULL,
  coverage_name         VARCHAR2(60)   NOT NULL,
  description           VARCHAR2(200),
  base_annual_premium   NUMBER(10,2)   NOT NULL,
  is_active             CHAR(1)        DEFAULT 'Y' NOT NULL,
  last_modified_by      VARCHAR2(30),
  last_modified_date    DATE,
  internal_notes        VARCHAR2(200),
  CONSTRAINT pk_ref_coverage_type PRIMARY KEY (coverage_code),
  CONSTRAINT ck_ref_coverage_active CHECK (is_active IN ('Y','N'))
);
COMMENT ON TABLE ref_coverage_type IS 'Static data. Products on offer. Audit columns and internal notes are candidates for a vertical (column) filter.';

INSERT ALL
  INTO ref_coverage_type VALUES ('MOTOR_TPL',    'Motor third party',   'Liability cover for damage to others',         420.00, 'Y', 'jsmith', DATE '2026-01-10', 'Review rate after Q3')
  INTO ref_coverage_type VALUES ('MOTOR_COMP',   'Motor comprehensive', 'Third party plus damage to your own vehicle',  780.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('HOME_BLDG',    'Home buildings',      'Structure of the property',                    350.00, 'Y', 'mlopez', DATE '2026-02-02', 'Flood surcharge under review')
  INTO ref_coverage_type VALUES ('HOME_CONT',    'Home contents',       'Belongings inside the property',               180.00, 'Y', 'mlopez', DATE '2026-02-02', NULL)
  INTO ref_coverage_type VALUES ('TRAVEL',       'Travel single trip',  'Medical and cancellation cover for one trip',   95.00, 'Y', 'akhan',  DATE '2026-03-15', NULL)
  INTO ref_coverage_type VALUES ('LIFE_TERM',    'Term life',           'Fixed sum paid on death within the term',      240.00, 'Y', 'akhan',  DATE '2026-03-15', 'Actuarial table v3')
  INTO ref_coverage_type VALUES ('HEALTH_BASIC', 'Basic health',        'Supplementary private health cover',          1200.00, 'Y', 'jsmith', DATE '2026-04-01', NULL)
  INTO ref_coverage_type VALUES ('PET_BASIC',    'Pet basic',           'Vet fees for dogs and cats',                   160.00, 'N', 'mlopez', DATE '2026-04-20', 'Withdrawn from sale')
SELECT 1 FROM dual;

-- ----------------------------------------------------------------------------
-- REF_PREMIUM_BAND: reference table with NO primary key and no unique
-- constraint. Tools that compare data need a custom comparison key here,
-- for example (COVERAGE_CODE, MIN_AGE).
-- ----------------------------------------------------------------------------
CREATE TABLE ref_premium_band (
  coverage_code  VARCHAR2(20)  NOT NULL,
  min_age        NUMBER(3)     NOT NULL,
  max_age        NUMBER(3)     NOT NULL,
  rate_factor    NUMBER(4,2)   NOT NULL,
  CONSTRAINT fk_premium_band_coverage FOREIGN KEY (coverage_code)
    REFERENCES ref_coverage_type (coverage_code)
);
COMMENT ON TABLE ref_premium_band IS 'Static data with NO primary key. Age bands that scale the base premium.';

INSERT ALL
  INTO ref_premium_band VALUES ('MOTOR_TPL',  18, 24, 1.60)
  INTO ref_premium_band VALUES ('MOTOR_TPL',  25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_TPL',  40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_TPL',  65, 99, 1.10)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 18, 24, 1.80)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 65, 99, 1.20)
  INTO ref_premium_band VALUES ('LIFE_TERM',  18, 24, 0.60)
  INTO ref_premium_band VALUES ('LIFE_TERM',  25, 39, 1.00)
  INTO ref_premium_band VALUES ('LIFE_TERM',  40, 64, 2.20)
  INTO ref_premium_band VALUES ('LIFE_TERM',  65, 99, 5.50)
SELECT 1 FROM dual;

-- ----------------------------------------------------------------------------
-- CFG_SETTING: application settings with a primary key. Some settings are the
-- same everywhere (GLOBAL). Others legitimately differ per environment
-- (ENVIRONMENT), such as hostnames. Good candidate for a HORIZONTAL (row)
-- filter, for example: SETTING_SCOPE = 'GLOBAL'.
-- ----------------------------------------------------------------------------
CREATE TABLE cfg_setting (
  setting_key    VARCHAR2(60)   NOT NULL,
  setting_value  VARCHAR2(200),
  setting_scope  VARCHAR2(12)   NOT NULL,
  description    VARCHAR2(200),
  CONSTRAINT pk_cfg_setting PRIMARY KEY (setting_key),
  CONSTRAINT ck_cfg_setting_scope CHECK (setting_scope IN ('GLOBAL','ENVIRONMENT'))
);
COMMENT ON TABLE cfg_setting IS 'Static data. GLOBAL rows should match everywhere. ENVIRONMENT rows differ by design, so filter them out (row filter).';

INSERT ALL
  INTO cfg_setting VALUES ('CLAIM_REFERENCE_PREFIX',       'CLM',                              'GLOBAL',      'Prefix for generated claim references')
  INTO cfg_setting VALUES ('CLAIM_AUTO_APPROVE_LIMIT',     '500',                              'GLOBAL',      'Claims up to this amount can be approved automatically')
  INTO cfg_setting VALUES ('DEFAULT_CURRENCY',             'EUR',                              'GLOBAL',      'Currency for premiums and claims')
  INTO cfg_setting VALUES ('MIN_CUSTOMER_AGE',             '18',                               'GLOBAL',      'Youngest age at which a policy can be sold')
  INTO cfg_setting VALUES ('POLICY_GRACE_PERIOD_DAYS',     '30',                               'GLOBAL',      'Days after a missed payment before a policy lapses')
  INTO cfg_setting VALUES ('RENEWAL_NOTICE_DAYS',          '45',                               'GLOBAL',      'Days before expiry that a renewal notice is sent')
  INTO cfg_setting VALUES ('SMTP_HOST',                    'mail-dev.example.com',             'ENVIRONMENT', 'Outgoing mail server')
  INTO cfg_setting VALUES ('PAYMENT_GATEWAY_URL',          'https://payments.dev.example.com', 'ENVIRONMENT', 'Payment provider endpoint')
  INTO cfg_setting VALUES ('DOCUMENT_STORE_PATH',          '/data/dev/documents',              'ENVIRONMENT', 'Where generated documents are stored')
  INTO cfg_setting VALUES ('BATCH_SCHEDULE_CRON',          '0 2 * * *',                        'ENVIRONMENT', 'When nightly batch jobs run')
  INTO cfg_setting VALUES ('ENVIRONMENT_BANNER',           'DEV ENVIRONMENT',                  'ENVIRONMENT', 'Text shown in the application header')
  INTO cfg_setting VALUES ('EXTERNAL_RATING_API_KEY_NAME', 'rating-dev-key',                   'ENVIRONMENT', 'Name of the secret used for the rating service')
SELECT 1 FROM dual;

PROMPT === Customer (transactional) tables ===

-- ----------------------------------------------------------------------------
-- CUSTOMER, POLICY and CLAIM hold transactional data. These are NOT static
-- data: they would normally not be tracked in version control.
-- Identity columns start at 1000 so that new rows never collide with the
-- sample rows below.
-- ----------------------------------------------------------------------------
CREATE TABLE customer (
  customer_id    NUMBER         GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000),
  first_name     VARCHAR2(40)   NOT NULL,
  last_name      VARCHAR2(40)   NOT NULL,
  email          VARCHAR2(100)  NOT NULL,
  date_of_birth  DATE           NOT NULL,
  country_code   VARCHAR2(2)    NOT NULL,
  created_at     TIMESTAMP      DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT pk_customer PRIMARY KEY (customer_id),
  CONSTRAINT uq_customer_email UNIQUE (email),
  CONSTRAINT fk_customer_country FOREIGN KEY (country_code) REFERENCES ref_country (country_code)
);
COMMENT ON TABLE customer IS 'Transactional data. People who hold policies. All sample people are fictional.';

CREATE TABLE policy (
  policy_id       NUMBER         GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000),
  policy_number   VARCHAR2(20)   NOT NULL,
  customer_id     NUMBER         NOT NULL,
  coverage_code   VARCHAR2(20)   NOT NULL,
  start_date      DATE           NOT NULL,
  end_date        DATE           NOT NULL,
  annual_premium  NUMBER(10,2)   NOT NULL,
  status          VARCHAR2(10)   DEFAULT 'ACTIVE' NOT NULL,
  updated_at      TIMESTAMP      DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT pk_policy PRIMARY KEY (policy_id),
  CONSTRAINT uq_policy_number UNIQUE (policy_number),
  CONSTRAINT ck_policy_status CHECK (status IN ('ACTIVE','LAPSED','CANCELLED')),
  CONSTRAINT fk_policy_customer FOREIGN KEY (customer_id)   REFERENCES customer (customer_id),
  CONSTRAINT fk_policy_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code)
);
COMMENT ON TABLE policy IS 'Transactional data. One row per policy sold.';

CREATE TABLE claim (
  claim_id         NUMBER         GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000),
  claim_reference  VARCHAR2(20)   NOT NULL,
  policy_id        NUMBER         NOT NULL,
  status_code      VARCHAR2(10)   DEFAULT 'OPEN' NOT NULL,
  incident_date    DATE           NOT NULL,
  claimed_amount   NUMBER(10,2)   NOT NULL,
  description      VARCHAR2(200),
  CONSTRAINT pk_claim PRIMARY KEY (claim_id),
  CONSTRAINT uq_claim_reference UNIQUE (claim_reference),
  CONSTRAINT fk_claim_policy FOREIGN KEY (policy_id)   REFERENCES policy (policy_id),
  CONSTRAINT fk_claim_status FOREIGN KEY (status_code) REFERENCES ref_claim_status (status_code)
);
COMMENT ON TABLE claim IS 'Transactional data. Claims made against policies.';

CREATE INDEX ix_policy_customer ON policy (customer_id);
CREATE INDEX ix_claim_policy    ON claim (policy_id);

INSERT ALL
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (1,  'Anna',   'Keller',    'anna.keller@example.com',     DATE '1985-03-14', 'DE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (2,  'Ben',    'Okafor',    'ben.okafor@example.com',      DATE '1992-07-02', 'GB')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (3,  'Clara',  'Dimitriou', 'clara.dimitriou@example.com', DATE '1978-11-23', 'GR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (4,  'Daniel', 'Meyer',     'daniel.meyer@example.com',    DATE '1969-01-30', 'AT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (5,  'Elena',  'Rossi',     'elena.rossi@example.com',     DATE '1990-05-17', 'IT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (6,  'Felix',  'Novak',     'felix.novak@example.com',     DATE '2001-09-08', 'PL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (7,  'Greta',  'Janssen',   'greta.janssen@example.com',   DATE '1983-12-05', 'NL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (8,  'Hugo',   'Martin',    'hugo.martin@example.com',     DATE '1975-04-21', 'FR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (9,  'Isabel', 'Torres',    'isabel.torres@example.com',   DATE '1996-02-11', 'ES')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (10, 'Jonas',  'Weber',     'jonas.weber@example.com',     DATE '1958-08-19', 'CH')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (11, 'Katrin', 'Peeters',   'katrin.peeters@example.com',  DATE '1988-06-27', 'BE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (12, 'Liam',   'Doyle',     'liam.doyle@example.com',      DATE '1994-10-03', 'IE')
SELECT 1 FROM dual;

INSERT ALL
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (1,  'POL-2026-0001', 1,  'MOTOR_COMP',   DATE '2026-01-01', DATE '2026-12-31',  702.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (2,  'POL-2026-0002', 2,  'MOTOR_TPL',    DATE '2026-02-01', DATE '2027-01-31',  420.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (3,  'POL-2026-0003', 3,  'HOME_BLDG',    DATE '2026-02-15', DATE '2027-02-14',  350.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (4,  'POL-2026-0004', 4,  'LIFE_TERM',    DATE '2026-03-01', DATE '2036-02-29',  528.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (5,  'POL-2026-0005', 5,  'HOME_CONT',    DATE '2026-03-20', DATE '2027-03-19',  180.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (6,  'POL-2026-0006', 6,  'MOTOR_COMP',   DATE '2026-04-05', DATE '2027-04-04',  780.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (7,  'POL-2026-0007', 7,  'TRAVEL',       DATE '2026-05-10', DATE '2026-05-24',   95.00, 'LAPSED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (8,  'POL-2026-0008', 8,  'HEALTH_BASIC', DATE '2026-06-01', DATE '2027-05-31', 1200.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (9,  'POL-2026-0009', 9,  'PET_BASIC',    DATE '2026-06-15', DATE '2027-06-14',  160.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (10, 'POL-2026-0010', 10, 'LIFE_TERM',    DATE '2026-07-01', DATE '2036-06-30', 1320.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (11, 'POL-2026-0011', 11, 'HOME_BLDG',    DATE '2026-07-20', DATE '2027-07-19',  350.00, 'CANCELLED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (12, 'POL-2026-0012', 12, 'MOTOR_TPL',    DATE '2026-08-01', DATE '2027-07-31',  420.00, 'ACTIVE')
SELECT 1 FROM dual;

INSERT ALL
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (1, 'CLM-000001', 1,  'PAID',      DATE '2026-02-14', 1250.00, 'Rear bumper damage after parking collision')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (2, 'CLM-000002', 2,  'PAID',      DATE '2026-03-03', 3400.00, 'Damage to a third party fence')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (3, 'CLM-000003', 3,  'APPROVED',  DATE '2026-05-19', 8200.00, 'Storm damage to roof tiles')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (4, 'CLM-000004', 5,  'REJECTED',  DATE '2026-06-02',  450.00, 'Laptop theft with no sign of forced entry')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (5, 'CLM-000005', 6,  'IN_REVIEW', DATE '2026-09-21', 2150.00, 'Windscreen and bonnet damage')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (6, 'CLM-000006', 8,  'OPEN',      DATE '2026-10-30',  320.00, 'Specialist consultation fees')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (7, 'CLM-000007', 9,  'OPEN',      DATE '2026-11-12',  780.00, 'Emergency veterinary treatment')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (8, 'CLM-000008', 12, 'OPEN',      DATE '2026-11-28', 1900.00, 'Collision with a stationary vehicle')
SELECT 1 FROM dual;

COMMIT;

PROMPT === Views, sequence and code objects ===

-- ----------------------------------------------------------------------------
-- Views
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_active_policy AS
SELECT p.policy_number,
       c.first_name || ' ' || c.last_name AS customer_name,
       ct.coverage_name,
       p.annual_premium,
       p.end_date
FROM   policy p
JOIN   customer c           ON c.customer_id    = p.customer_id
JOIN   ref_coverage_type ct ON ct.coverage_code = p.coverage_code
WHERE  p.status = 'ACTIVE';

CREATE OR REPLACE VIEW v_open_claim AS
SELECT cl.claim_reference,
       p.policy_number,
       s.status_name,
       cl.incident_date,
       cl.claimed_amount
FROM   claim cl
JOIN   policy p           ON p.policy_id   = cl.policy_id
JOIN   ref_claim_status s ON s.status_code = cl.status_code
WHERE  s.is_final = 'N';

-- ----------------------------------------------------------------------------
-- Sequence used to generate new claim references such as CLM-001000
-- ----------------------------------------------------------------------------
CREATE SEQUENCE seq_claim_reference START WITH 1000 INCREMENT BY 1 NOCACHE;

-- ----------------------------------------------------------------------------
-- Function: premium for a coverage type and customer age, using the age bands
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_calc_premium (
  p_coverage_code IN VARCHAR2,
  p_age           IN NUMBER
) RETURN NUMBER
IS
  v_base    ref_coverage_type.base_annual_premium%TYPE;
  v_factor  ref_premium_band.rate_factor%TYPE;
BEGIN
  SELECT base_annual_premium
  INTO   v_base
  FROM   ref_coverage_type
  WHERE  coverage_code = p_coverage_code;

  BEGIN
    SELECT rate_factor
    INTO   v_factor
    FROM   ref_premium_band
    WHERE  coverage_code = p_coverage_code
    AND    p_age BETWEEN min_age AND max_age;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      v_factor := 1;
  END;

  RETURN ROUND(v_base * v_factor, 2);
END fn_calc_premium;
/

-- ----------------------------------------------------------------------------
-- Procedure: register a new claim in the OPEN state
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE pr_register_claim (
  p_policy_id      IN  NUMBER,
  p_incident_date  IN  DATE,
  p_claimed_amount IN  NUMBER,
  p_description    IN  VARCHAR2,
  p_claim_id       OUT NUMBER
)
IS
  v_prefix  cfg_setting.setting_value%TYPE;
BEGIN
  SELECT setting_value
  INTO   v_prefix
  FROM   cfg_setting
  WHERE  setting_key = 'CLAIM_REFERENCE_PREFIX';

  INSERT INTO claim (claim_reference, policy_id, status_code, incident_date, claimed_amount, description)
  VALUES (v_prefix || '-' || TO_CHAR(seq_claim_reference.NEXTVAL, 'FM000000'),
          p_policy_id, 'OPEN', p_incident_date, p_claimed_amount, p_description)
  RETURNING claim_id INTO p_claim_id;
END pr_register_claim;
/

-- ----------------------------------------------------------------------------
-- Package: small helpers about customers
-- ----------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE pkg_customer_util AS
  FUNCTION full_name (p_customer_id IN NUMBER) RETURN VARCHAR2;
  FUNCTION age_in_years (p_customer_id IN NUMBER) RETURN NUMBER;
END pkg_customer_util;
/

CREATE OR REPLACE PACKAGE BODY pkg_customer_util AS

  FUNCTION full_name (p_customer_id IN NUMBER) RETURN VARCHAR2 IS
    v_name VARCHAR2(100);
  BEGIN
    SELECT first_name || ' ' || last_name
    INTO   v_name
    FROM   customer
    WHERE  customer_id = p_customer_id;
    RETURN v_name;
  END full_name;

  FUNCTION age_in_years (p_customer_id IN NUMBER) RETURN NUMBER IS
    v_dob DATE;
  BEGIN
    SELECT date_of_birth
    INTO   v_dob
    FROM   customer
    WHERE  customer_id = p_customer_id;
    RETURN TRUNC(MONTHS_BETWEEN(SYSDATE, v_dob) / 12);
  END age_in_years;

END pkg_customer_util;
/

-- ----------------------------------------------------------------------------
-- Trigger: keep POLICY.UPDATED_AT current
-- ----------------------------------------------------------------------------
CREATE OR REPLACE TRIGGER trg_policy_updated_at
BEFORE UPDATE ON policy
FOR EACH ROW
BEGIN
  :NEW.updated_at := SYSTIMESTAMP;
END trg_policy_updated_at;
/

PROMPT === Checks: everything below belongs to DEMO_INSURANCE ===

-- Objects created, by type
SELECT object_type, COUNT(*) AS objects
FROM   dba_objects
WHERE  owner = 'DEMO_INSURANCE'
GROUP  BY object_type
ORDER  BY object_type;

-- Should return no rows
SELECT object_name, object_type, status
FROM   dba_objects
WHERE  owner = 'DEMO_INSURANCE'
AND    status <> 'VALID';

-- The tables
SELECT table_name
FROM   dba_tables
WHERE  owner = 'DEMO_INSURANCE'
ORDER  BY table_name;

-- Row counts
SELECT 'REF_COUNTRY' AS table_name, COUNT(*) AS row_count FROM ref_country
UNION ALL SELECT 'REF_CLAIM_STATUS',  COUNT(*) FROM ref_claim_status
UNION ALL SELECT 'REF_COVERAGE_TYPE', COUNT(*) FROM ref_coverage_type
UNION ALL SELECT 'REF_PREMIUM_BAND',  COUNT(*) FROM ref_premium_band
UNION ALL SELECT 'CFG_SETTING',       COUNT(*) FROM cfg_setting
UNION ALL SELECT 'CUSTOMER',          COUNT(*) FROM customer
UNION ALL SELECT 'POLICY',            COUNT(*) FROM policy
UNION ALL SELECT 'CLAIM',             COUNT(*) FROM claim;

PROMPT === Done. To browse the objects, connect as DEMO_INSURANCE (password in this script). ===
