-- ============================================================================
-- create-demo-database.sql
-- Creates the DEMO_INSURANCE schema and three target databases for multi-version testing:
--   1. DEMO_INSURANCE - main schema (v1.0.0 on main branch)
--   2. target_v3_9_0 - version 3.9.0 target with intentional drift
--   3. target_v4_0_0 - version 4.0.0 target, clean
--   4. target_v4_1_0 - version 4.1.0 target with intentional drift
--
-- HOW TO RUN:
--   From the repo root:
--   echo exit | sqlplus -L system/<password>@//localhost:1521/DEV1 @demo-database/create-demo-database.sql
--
-- All data is fictional. See README.md for a description of the schema.
-- ============================================================================

WHENEVER SQLERROR EXIT FAILURE
SET DEFINE OFF
SET SERVEROUTPUT ON

PROMPT === Connected as ===
SHOW USER
SHOW CON_NAME

-- Stop early if we are in the wrong place
DECLARE
  v_count NUMBER;
BEGIN
  IF SYS_CONTEXT('USERENV', 'CON_NAME') = 'CDB$ROOT' THEN
    RAISE_APPLICATION_ERROR(-20001,
      'You are connected to the container root (CDB$ROOT). Connect to a pluggable database using its service name.');
  END IF;
  IF SYS_CONTEXT('USERENV', 'SESSION_USER') IN ('DEMO_INSURANCE', 'TARGET_V3_9_0', 'TARGET_V4_0_0', 'TARGET_V4_1_0') THEN
    RAISE_APPLICATION_ERROR(-20002,
      'Connect as SYSTEM (or another DBA user), not as one of the demo users. This script creates those users.');
  END IF;
END;
/

-- Drop existing users if they exist
DECLARE
  v_users  DBMS_SQL.VARCHAR2_TABLE;
  v_index  PLS_INTEGER;
BEGIN
  v_users(1) := 'DEMO_INSURANCE';
  v_users(2) := 'TARGET_V3_9_0';
  v_users(3) := 'TARGET_V4_0_0';
  v_users(4) := 'TARGET_V4_1_0';
  v_users(5) := 'TARGET_V4_2_0';

  FOR i IN v_users.FIRST .. v_users.LAST LOOP
    BEGIN
      -- Disconnect any open sessions
      FOR s IN (SELECT sid, serial# FROM v$session WHERE username = v_users(i)) LOOP
        BEGIN
          EXECUTE IMMEDIATE 'ALTER SYSTEM KILL SESSION ''' || s.sid || ',' || s.serial# || ''' IMMEDIATE';
          DBMS_OUTPUT.PUT_LINE('Disconnected a ' || v_users(i) || ' session.');
        EXCEPTION
          WHEN OTHERS THEN NULL;
        END;
      END LOOP;

      -- Try to drop the user
      FOR j IN 1 .. 5 LOOP
        BEGIN
          EXECUTE IMMEDIATE 'DROP USER ' || v_users(i) || ' CASCADE';
          DBMS_OUTPUT.PUT_LINE('Dropped the existing ' || v_users(i) || ' user.');
          EXIT;
        EXCEPTION
          WHEN OTHERS THEN
            IF SQLCODE = -1940 AND j < 5 THEN
              DBMS_SESSION.SLEEP(2);
            ELSIF SQLCODE = -1918 THEN
              DBMS_OUTPUT.PUT_LINE(v_users(i) || ' user does not exist (OK on first run).');
              EXIT;
            ELSE
              RAISE;
            END IF;
        END;
      END LOOP;
    END;
  END LOOP;
END;
/

PROMPT === Creating users ===
CREATE USER demo_insurance IDENTIFIED BY "ChangeMe_Demo_123";
CREATE USER target_v3_9_0 IDENTIFIED BY "ChangeMe_Demo_123";
CREATE USER target_v4_0_0 IDENTIFIED BY "ChangeMe_Demo_123";
CREATE USER target_v4_1_0 IDENTIFIED BY "ChangeMe_Demo_123";
CREATE USER target_v4_2_0 IDENTIFIED BY "ChangeMe_Demo_123";

-- Grant privileges to all users
DECLARE
  v_usernames SYS.ODCIVARCHAR2LIST := SYS.ODCIVARCHAR2LIST('DEMO_INSURANCE', 'TARGET_V3_9_0', 'TARGET_V4_0_0', 'TARGET_V4_1_0', 'TARGET_V4_2_0');
BEGIN
  FOR i IN 1 .. v_usernames.COUNT LOOP
    EXECUTE IMMEDIATE 'GRANT UNLIMITED TABLESPACE TO ' || v_usernames(i);
    EXECUTE IMMEDIATE 'GRANT CREATE SESSION TO ' || v_usernames(i);
    EXECUTE IMMEDIATE 'GRANT CREATE TABLE TO ' || v_usernames(i);
    EXECUTE IMMEDIATE 'GRANT CREATE VIEW TO ' || v_usernames(i);
    EXECUTE IMMEDIATE 'GRANT CREATE SEQUENCE TO ' || v_usernames(i);
    EXECUTE IMMEDIATE 'GRANT CREATE PROCEDURE TO ' || v_usernames(i);
    EXECUTE IMMEDIATE 'GRANT CREATE TRIGGER TO ' || v_usernames(i);
  END LOOP;
END;
/

-- ============================================================================
-- Create schema objects in DEMO_INSURANCE (main/v1.0.0)
-- ============================================================================
PROMPT === Creating DEMO_INSURANCE schema (v1.0.0) ===
ALTER SESSION SET CURRENT_SCHEMA = demo_insurance;

CREATE TABLE ref_country (
  country_code VARCHAR2(2) NOT NULL,
  country_name VARCHAR2(60) NOT NULL,
  region VARCHAR2(30) NOT NULL,
  is_active CHAR(1) DEFAULT 'Y' NOT NULL,
  CONSTRAINT pk_ref_country PRIMARY KEY (country_code),
  CONSTRAINT ck_ref_country_active CHECK (is_active IN ('Y','N'))
);

CREATE TABLE ref_claim_status (
  status_code VARCHAR2(10) NOT NULL,
  status_name VARCHAR2(40) NOT NULL,
  is_final CHAR(1) DEFAULT 'N' NOT NULL,
  CONSTRAINT pk_ref_claim_status PRIMARY KEY (status_code),
  CONSTRAINT ck_ref_claim_status_final CHECK (is_final IN ('Y','N'))
);

CREATE TABLE ref_coverage_type (
  coverage_code VARCHAR2(20) NOT NULL,
  coverage_name VARCHAR2(60) NOT NULL,
  description VARCHAR2(200),
  base_annual_premium NUMBER(10,2) NOT NULL,
  is_active CHAR(1) DEFAULT 'Y' NOT NULL,
  last_modified_by VARCHAR2(30),
  last_modified_date DATE,
  internal_notes VARCHAR2(200),
  CONSTRAINT pk_ref_coverage_type PRIMARY KEY (coverage_code),
  CONSTRAINT ck_ref_coverage_active CHECK (is_active IN ('Y','N'))
);

CREATE TABLE ref_premium_band (
  coverage_code VARCHAR2(20) NOT NULL,
  min_age NUMBER(3) NOT NULL,
  max_age NUMBER(3) NOT NULL,
  rate_factor NUMBER(4,2) NOT NULL,
  CONSTRAINT fk_premium_band_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code)
);

CREATE TABLE cfg_setting (
  setting_key VARCHAR2(60) NOT NULL,
  setting_value VARCHAR2(200),
  setting_scope VARCHAR2(12) NOT NULL,
  description VARCHAR2(200),
  CONSTRAINT pk_cfg_setting PRIMARY KEY (setting_key),
  CONSTRAINT ck_cfg_setting_scope CHECK (setting_scope IN ('GLOBAL','ENVIRONMENT'))
);

CREATE TABLE customer (
  customer_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000),
  first_name VARCHAR2(40) NOT NULL,
  last_name VARCHAR2(40) NOT NULL,
  email VARCHAR2(100) NOT NULL,
  date_of_birth DATE NOT NULL,
  country_code VARCHAR2(2) NOT NULL,
  created_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT pk_customer PRIMARY KEY (customer_id),
  CONSTRAINT uq_customer_email UNIQUE (email),
  CONSTRAINT fk_customer_country FOREIGN KEY (country_code) REFERENCES ref_country (country_code)
);

CREATE TABLE policy (
  policy_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000),
  policy_number VARCHAR2(20) NOT NULL,
  customer_id NUMBER NOT NULL,
  coverage_code VARCHAR2(20) NOT NULL,
  start_date DATE NOT NULL,
  end_date DATE NOT NULL,
  annual_premium NUMBER(10,2) NOT NULL,
  status VARCHAR2(10) DEFAULT 'ACTIVE' NOT NULL,
  updated_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT pk_policy PRIMARY KEY (policy_id),
  CONSTRAINT uq_policy_number UNIQUE (policy_number),
  CONSTRAINT ck_policy_status CHECK (status IN ('ACTIVE','LAPSED','CANCELLED')),
  CONSTRAINT fk_policy_customer FOREIGN KEY (customer_id) REFERENCES customer (customer_id),
  CONSTRAINT fk_policy_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code)
);

CREATE TABLE claim (
  claim_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000),
  claim_reference VARCHAR2(20) NOT NULL,
  policy_id NUMBER NOT NULL,
  status_code VARCHAR2(10) DEFAULT 'OPEN' NOT NULL,
  incident_date DATE NOT NULL,
  claimed_amount NUMBER(10,2) NOT NULL,
  description VARCHAR2(200),
  CONSTRAINT pk_claim PRIMARY KEY (claim_id),
  CONSTRAINT uq_claim_reference UNIQUE (claim_reference),
  CONSTRAINT fk_claim_policy FOREIGN KEY (policy_id) REFERENCES policy (policy_id),
  CONSTRAINT fk_claim_status FOREIGN KEY (status_code) REFERENCES ref_claim_status (status_code)
);

CREATE INDEX ix_policy_customer ON policy (customer_id);
CREATE INDEX ix_claim_policy ON claim (policy_id);

-- v1.0.0 reference data (12 countries, 8 coverage types)
INSERT ALL
  INTO ref_country VALUES ('DE', 'Germany', 'Central Europe', 'Y')
  INTO ref_country VALUES ('AT', 'Austria', 'Central Europe', 'Y')
  INTO ref_country VALUES ('CH', 'Switzerland', 'Central Europe', 'Y')
  INTO ref_country VALUES ('PL', 'Poland', 'Central Europe', 'Y')
  INTO ref_country VALUES ('NL', 'Netherlands', 'Western Europe', 'Y')
  INTO ref_country VALUES ('BE', 'Belgium', 'Western Europe', 'Y')
  INTO ref_country VALUES ('FR', 'France', 'Western Europe', 'Y')
  INTO ref_country VALUES ('GB', 'United Kingdom', 'Western Europe', 'N')
  INTO ref_country VALUES ('IE', 'Ireland', 'Western Europe', 'Y')
  INTO ref_country VALUES ('IT', 'Italy', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('ES', 'Spain', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('GR', 'Greece', 'Southern Europe', 'Y')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_claim_status VALUES ('OPEN', 'Open', 'N')
  INTO ref_claim_status VALUES ('IN_REVIEW', 'In review', 'N')
  INTO ref_claim_status VALUES ('APPROVED', 'Approved', 'N')
  INTO ref_claim_status VALUES ('PAID', 'Paid', 'Y')
  INTO ref_claim_status VALUES ('REJECTED', 'Rejected', 'Y')
  INTO ref_claim_status VALUES ('CLOSED', 'Closed', 'Y')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_coverage_type VALUES ('MOTOR_TPL', 'Motor third party', 'Liability cover for damage to others', 420.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('MOTOR_COMP', 'Motor comprehensive', 'Third party plus damage to your own vehicle', 780.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('HOME_BLDG', 'Home buildings', 'Structure of the property', 350.00, 'Y', 'mlopez', DATE '2026-02-02', 'Flood surcharge under review')
  INTO ref_coverage_type VALUES ('HOME_CONT', 'Home contents', 'Belongings inside the property', 180.00, 'Y', 'mlopez', DATE '2026-02-02', NULL)
  INTO ref_coverage_type VALUES ('TRAVEL', 'Travel single trip', 'Medical and cancellation cover for one trip', 95.00, 'Y', 'akhan', DATE '2026-03-15', NULL)
  INTO ref_coverage_type VALUES ('LIFE_TERM', 'Term life', 'Fixed sum paid on death within the term', 240.00, 'Y', 'akhan', DATE '2026-03-15', 'Actuarial table v3')
  INTO ref_coverage_type VALUES ('HEALTH_BASIC', 'Basic health', 'Supplementary private health cover', 1200.00, 'Y', 'jsmith', DATE '2026-04-01', NULL)
  INTO ref_coverage_type VALUES ('PET_BASIC', 'Pet basic', 'Vet fees for dogs and cats', 160.00, 'N', 'mlopez', DATE '2026-04-20', 'Withdrawn from sale')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_premium_band VALUES ('MOTOR_TPL', 18, 24, 1.60)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 65, 99, 1.10)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 18, 24, 1.80)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 65, 99, 1.20)
  INTO ref_premium_band VALUES ('LIFE_TERM', 18, 24, 0.60)
  INTO ref_premium_band VALUES ('LIFE_TERM', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('LIFE_TERM', 40, 64, 2.20)
  INTO ref_premium_band VALUES ('LIFE_TERM', 65, 99, 5.50)
SELECT 1 FROM dual;

INSERT ALL
  INTO cfg_setting VALUES ('CLAIM_REFERENCE_PREFIX', 'CLM', 'GLOBAL', 'Prefix for generated claim references')
  INTO cfg_setting VALUES ('CLAIM_AUTO_APPROVE_LIMIT', '500', 'GLOBAL', 'Claims up to this amount can be approved automatically')
  INTO cfg_setting VALUES ('DEFAULT_CURRENCY', 'EUR', 'GLOBAL', 'Currency for premiums and claims')
  INTO cfg_setting VALUES ('MIN_CUSTOMER_AGE', '18', 'GLOBAL', 'Youngest age at which a policy can be sold')
  INTO cfg_setting VALUES ('POLICY_GRACE_PERIOD_DAYS', '30', 'GLOBAL', 'Days after a missed payment before a policy lapses')
  INTO cfg_setting VALUES ('RENEWAL_NOTICE_DAYS', '45', 'GLOBAL', 'Days before expiry that a renewal notice is sent')
  INTO cfg_setting VALUES ('SMTP_HOST', 'mail-dev.example.com', 'ENVIRONMENT', 'Outgoing mail server')
  INTO cfg_setting VALUES ('PAYMENT_GATEWAY_URL', 'https://payments.dev.example.com', 'ENVIRONMENT', 'Payment provider endpoint')
  INTO cfg_setting VALUES ('DOCUMENT_STORE_PATH', '/data/dev/documents', 'ENVIRONMENT', 'Where generated documents are stored')
  INTO cfg_setting VALUES ('BATCH_SCHEDULE_CRON', '0 2 * * *', 'ENVIRONMENT', 'When nightly batch jobs run')
  INTO cfg_setting VALUES ('ENVIRONMENT_BANNER', 'DEV ENVIRONMENT', 'ENVIRONMENT', 'Text shown in the application header')
  INTO cfg_setting VALUES ('EXTERNAL_RATING_API_KEY_NAME', 'rating-dev-key', 'ENVIRONMENT', 'Name of the secret used for the rating service')
SELECT 1 FROM dual;

-- Customer and transaction data (same for all versions)
INSERT ALL
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (1, 'Anna', 'Keller', 'anna.keller@example.com', DATE '1985-03-14', 'DE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (2, 'Ben', 'Okafor', 'ben.okafor@example.com', DATE '1992-07-02', 'GB')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (3, 'Clara', 'Dimitriou', 'clara.dimitriou@example.com', DATE '1978-11-23', 'GR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (4, 'Daniel', 'Meyer', 'daniel.meyer@example.com', DATE '1969-01-30', 'AT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (5, 'Elena', 'Rossi', 'elena.rossi@example.com', DATE '1990-05-17', 'IT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (6, 'Felix', 'Novak', 'felix.novak@example.com', DATE '2001-09-08', 'PL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (7, 'Greta', 'Janssen', 'greta.janssen@example.com', DATE '1983-12-05', 'NL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (8, 'Hugo', 'Martin', 'hugo.martin@example.com', DATE '1975-04-21', 'FR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (9, 'Isabel', 'Torres', 'isabel.torres@example.com', DATE '1996-02-11', 'ES')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (10, 'Jonas', 'Weber', 'jonas.weber@example.com', DATE '1958-08-19', 'CH')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (11, 'Katrin', 'Peeters', 'katrin.peeters@example.com', DATE '1988-06-27', 'BE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (12, 'Liam', 'Doyle', 'liam.doyle@example.com', DATE '1994-10-03', 'IE')
SELECT 1 FROM dual;

INSERT ALL
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (1, 'POL-2026-0001', 1, 'MOTOR_COMP', DATE '2026-01-01', DATE '2026-12-31', 702.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (2, 'POL-2026-0002', 2, 'MOTOR_TPL', DATE '2026-02-01', DATE '2027-01-31', 420.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (3, 'POL-2026-0003', 3, 'HOME_BLDG', DATE '2026-02-15', DATE '2027-02-14', 350.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (4, 'POL-2026-0004', 4, 'LIFE_TERM', DATE '2026-03-01', DATE '2036-02-29', 528.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (5, 'POL-2026-0005', 5, 'HOME_CONT', DATE '2026-03-20', DATE '2027-03-19', 180.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (6, 'POL-2026-0006', 6, 'MOTOR_COMP', DATE '2026-04-05', DATE '2027-04-04', 780.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (7, 'POL-2026-0007', 7, 'TRAVEL', DATE '2026-05-10', DATE '2026-05-24', 95.00, 'LAPSED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (8, 'POL-2026-0008', 8, 'HEALTH_BASIC', DATE '2026-06-01', DATE '2027-05-31', 1200.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (9, 'POL-2026-0009', 9, 'PET_BASIC', DATE '2026-06-15', DATE '2027-06-14', 160.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (10, 'POL-2026-0010', 10, 'LIFE_TERM', DATE '2026-07-01', DATE '2036-06-30', 1320.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (11, 'POL-2026-0011', 11, 'HOME_BLDG', DATE '2026-07-20', DATE '2027-07-19', 350.00, 'CANCELLED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (12, 'POL-2026-0012', 12, 'MOTOR_TPL', DATE '2026-08-01', DATE '2027-07-31', 420.00, 'ACTIVE')
SELECT 1 FROM dual;

INSERT ALL
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (1, 'CLM-000001', 1, 'PAID', DATE '2026-02-14', 1250.00, 'Rear bumper damage after parking collision')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (2, 'CLM-000002', 2, 'PAID', DATE '2026-03-03', 3400.00, 'Damage to a third party fence')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (3, 'CLM-000003', 3, 'APPROVED', DATE '2026-05-19', 8200.00, 'Storm damage to roof tiles')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (4, 'CLM-000004', 5, 'REJECTED', DATE '2026-06-02', 450.00, 'Laptop theft with no sign of forced entry')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (5, 'CLM-000005', 6, 'IN_REVIEW', DATE '2026-09-21', 2150.00, 'Windscreen and bonnet damage')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (6, 'CLM-000006', 8, 'OPEN', DATE '2026-10-30', 320.00, 'Specialist consultation fees')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (7, 'CLM-000007', 9, 'OPEN', DATE '2026-11-12', 780.00, 'Emergency veterinary treatment')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (8, 'CLM-000008', 12, 'OPEN', DATE '2026-11-28', 1900.00, 'Collision with a stationary vehicle')
SELECT 1 FROM dual;

COMMIT;
DBMS_OUTPUT.PUT_LINE('DEMO_INSURANCE populated (v1.0.0)');

-- ============================================================================
-- Create target_v3_9_0 (v3.9.0 with drift: extra row + missing row)
-- ============================================================================
PROMPT === Creating target_v3_9_0 schema (v3.9.0 with DRIFT #1) ===
ALTER SESSION SET CURRENT_SCHEMA = target_v3_9_0;

CREATE TABLE ref_country (country_code VARCHAR2(2) NOT NULL, country_name VARCHAR2(60) NOT NULL, region VARCHAR2(30) NOT NULL, is_active CHAR(1) DEFAULT 'Y' NOT NULL, CONSTRAINT pk_ref_country PRIMARY KEY (country_code), CONSTRAINT ck_ref_country_active CHECK (is_active IN ('Y','N')));
CREATE TABLE ref_claim_status (status_code VARCHAR2(10) NOT NULL, status_name VARCHAR2(40) NOT NULL, is_final CHAR(1) DEFAULT 'N' NOT NULL, CONSTRAINT pk_ref_claim_status PRIMARY KEY (status_code), CONSTRAINT ck_ref_claim_status_final CHECK (is_final IN ('Y','N')));
CREATE TABLE ref_coverage_type (coverage_code VARCHAR2(20) NOT NULL, coverage_name VARCHAR2(60) NOT NULL, description VARCHAR2(200), base_annual_premium NUMBER(10,2) NOT NULL, is_active CHAR(1) DEFAULT 'Y' NOT NULL, last_modified_by VARCHAR2(30), last_modified_date DATE, internal_notes VARCHAR2(200), CONSTRAINT pk_ref_coverage_type PRIMARY KEY (coverage_code), CONSTRAINT ck_ref_coverage_active CHECK (is_active IN ('Y','N')));
CREATE TABLE ref_premium_band (coverage_code VARCHAR2(20) NOT NULL, min_age NUMBER(3) NOT NULL, max_age NUMBER(3) NOT NULL, rate_factor NUMBER(4,2) NOT NULL, CONSTRAINT fk_premium_band_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code));
CREATE TABLE cfg_setting (setting_key VARCHAR2(60) NOT NULL, setting_value VARCHAR2(200), setting_scope VARCHAR2(12) NOT NULL, description VARCHAR2(200), CONSTRAINT pk_cfg_setting PRIMARY KEY (setting_key), CONSTRAINT ck_cfg_setting_scope CHECK (setting_scope IN ('GLOBAL','ENVIRONMENT')));
CREATE TABLE customer (customer_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), first_name VARCHAR2(40) NOT NULL, last_name VARCHAR2(40) NOT NULL, email VARCHAR2(100) NOT NULL, date_of_birth DATE NOT NULL, country_code VARCHAR2(2) NOT NULL, created_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL, CONSTRAINT pk_customer PRIMARY KEY (customer_id), CONSTRAINT uq_customer_email UNIQUE (email), CONSTRAINT fk_customer_country FOREIGN KEY (country_code) REFERENCES ref_country (country_code));
CREATE TABLE policy (policy_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), policy_number VARCHAR2(20) NOT NULL, customer_id NUMBER NOT NULL, coverage_code VARCHAR2(20) NOT NULL, start_date DATE NOT NULL, end_date DATE NOT NULL, annual_premium NUMBER(10,2) NOT NULL, status VARCHAR2(10) DEFAULT 'ACTIVE' NOT NULL, updated_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL, CONSTRAINT pk_policy PRIMARY KEY (policy_id), CONSTRAINT uq_policy_number UNIQUE (policy_number), CONSTRAINT ck_policy_status CHECK (status IN ('ACTIVE','LAPSED','CANCELLED')), CONSTRAINT fk_policy_customer FOREIGN KEY (customer_id) REFERENCES customer (customer_id), CONSTRAINT fk_policy_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code));
CREATE TABLE claim (claim_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), claim_reference VARCHAR2(20) NOT NULL, policy_id NUMBER NOT NULL, status_code VARCHAR2(10) DEFAULT 'OPEN' NOT NULL, incident_date DATE NOT NULL, claimed_amount NUMBER(10,2) NOT NULL, description VARCHAR2(200), CONSTRAINT pk_claim PRIMARY KEY (claim_id), CONSTRAINT uq_claim_reference UNIQUE (claim_reference), CONSTRAINT fk_claim_policy FOREIGN KEY (policy_id) REFERENCES policy (policy_id), CONSTRAINT fk_claim_status FOREIGN KEY (status_code) REFERENCES ref_claim_status (status_code));
CREATE INDEX ix_policy_customer ON policy (customer_id);
CREATE INDEX ix_claim_policy ON claim (policy_id);

-- v3.9.0 data: 7 countries, 5 coverage types (no HEALTH_BASIC, no PET_BASIC)
INSERT ALL
  INTO ref_country VALUES ('AT', 'Austria', 'Central Europe', 'Y')
  INTO ref_country VALUES ('DE', 'Germany', 'Central Europe', 'Y')
  INTO ref_country VALUES ('FR', 'France', 'Western Europe', 'Y')
  INTO ref_country VALUES ('GB', 'United Kingdom', 'Western Europe', 'N')
  INTO ref_country VALUES ('IT', 'Italy', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('NL', 'Netherlands', 'Western Europe', 'Y')
  INTO ref_country VALUES ('PL', 'Poland', 'Central Europe', 'Y')
  INTO ref_country VALUES ('XX', 'Testland', 'Other', 'Y')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_claim_status VALUES ('OPEN', 'Open', 'N')
  INTO ref_claim_status VALUES ('IN_REVIEW', 'In review', 'N')
  INTO ref_claim_status VALUES ('APPROVED', 'Approved', 'N')
  INTO ref_claim_status VALUES ('PAID', 'Paid', 'Y')
  INTO ref_claim_status VALUES ('REJECTED', 'Rejected', 'Y')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_coverage_type VALUES ('HOME_BLDG', 'Home buildings', 'Structure of the property', 350.00, 'Y', 'mlopez', DATE '2026-02-02', 'Flood surcharge under review')
  INTO ref_coverage_type VALUES ('HOME_CONT', 'Home contents', 'Belongings inside the property', 180.00, 'Y', 'mlopez', DATE '2026-02-02', NULL)
  INTO ref_coverage_type VALUES ('MOTOR_COMP', 'Motor comprehensive', 'Third party plus damage to your own vehicle', 780.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('MOTOR_TPL', 'Motor third party', 'Liability cover for damage to others', 420.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('TRAVEL', 'Travel single trip', 'Medical and cancellation cover for one trip', 95.00, 'Y', 'akhan', DATE '2026-03-15', NULL)
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_premium_band VALUES ('MOTOR_COMP', 18, 24, 1.80)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 65, 99, 1.20)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 18, 24, 1.60)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 65, 99, 1.10)
SELECT 1 FROM dual;

INSERT ALL
  INTO cfg_setting VALUES ('CLAIM_REFERENCE_PREFIX', 'CLM', 'GLOBAL', 'Prefix for generated claim references')
  INTO cfg_setting VALUES ('CLAIM_AUTO_APPROVE_LIMIT', '500', 'GLOBAL', 'Claims up to this amount can be approved automatically')
  INTO cfg_setting VALUES ('DEFAULT_CURRENCY', 'EUR', 'GLOBAL', 'Currency for premiums and claims')
  INTO cfg_setting VALUES ('MIN_CUSTOMER_AGE', '18', 'GLOBAL', 'Youngest age at which a policy can be sold')
  INTO cfg_setting VALUES ('POLICY_GRACE_PERIOD_DAYS', '30', 'GLOBAL', 'Days after a missed payment before a policy lapses')
  INTO cfg_setting VALUES ('RENEWAL_NOTICE_DAYS', '45', 'GLOBAL', 'Days before expiry that a renewal notice is sent')
  INTO cfg_setting VALUES ('SMTP_HOST', 'mail-dev.example.com', 'ENVIRONMENT', 'Outgoing mail server')
  INTO cfg_setting VALUES ('PAYMENT_GATEWAY_URL', 'https://payments.dev.example.com', 'ENVIRONMENT', 'Payment provider endpoint')
  INTO cfg_setting VALUES ('DOCUMENT_STORE_PATH', '/data/dev/documents', 'ENVIRONMENT', 'Where generated documents are stored')
  INTO cfg_setting VALUES ('BATCH_SCHEDULE_CRON', '0 2 * * *', 'ENVIRONMENT', 'When nightly batch jobs run')
  INTO cfg_setting VALUES ('ENVIRONMENT_BANNER', 'DEV ENVIRONMENT', 'ENVIRONMENT', 'Text shown in the application header')
  INTO cfg_setting VALUES ('EXTERNAL_RATING_API_KEY_NAME', 'rating-dev-key', 'ENVIRONMENT', 'Name of the secret used for the rating service')
SELECT 1 FROM dual;

INSERT ALL
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (1, 'Anna', 'Keller', 'anna.keller@example.com', DATE '1985-03-14', 'DE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (2, 'Ben', 'Okafor', 'ben.okafor@example.com', DATE '1992-07-02', 'GB')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (3, 'Clara', 'Dimitriou', 'clara.dimitriou@example.com', DATE '1978-11-23', 'IT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (4, 'Daniel', 'Meyer', 'daniel.meyer@example.com', DATE '1969-01-30', 'AT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (5, 'Elena', 'Rossi', 'elena.rossi@example.com', DATE '1990-05-17', 'IT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (6, 'Felix', 'Novak', 'felix.novak@example.com', DATE '2001-09-08', 'PL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (7, 'Greta', 'Janssen', 'greta.janssen@example.com', DATE '1983-12-05', 'NL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (8, 'Hugo', 'Martin', 'hugo.martin@example.com', DATE '1975-04-21', 'FR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (9, 'Isabel', 'Torres', 'isabel.torres@example.com', DATE '1996-02-11', 'FR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (10, 'Jonas', 'Weber', 'jonas.weber@example.com', DATE '1958-08-19', 'AT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (11, 'Katrin', 'Peeters', 'katrin.peeters@example.com', DATE '1988-06-27', 'NL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (12, 'Liam', 'Doyle', 'liam.doyle@example.com', DATE '1994-10-03', 'GB')
SELECT 1 FROM dual;

INSERT ALL
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (1, 'POL-2026-0001', 1, 'MOTOR_COMP', DATE '2026-01-01', DATE '2026-12-31', 702.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (2, 'POL-2026-0002', 2, 'MOTOR_TPL', DATE '2026-02-01', DATE '2027-01-31', 420.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (3, 'POL-2026-0003', 3, 'HOME_BLDG', DATE '2026-02-15', DATE '2027-02-14', 350.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (4, 'POL-2026-0004', 4, 'MOTOR_TPL', DATE '2026-03-01', DATE '2036-02-29', 420.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (5, 'POL-2026-0005', 5, 'HOME_CONT', DATE '2026-03-20', DATE '2027-03-19', 180.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (6, 'POL-2026-0006', 6, 'MOTOR_COMP', DATE '2026-04-05', DATE '2027-04-04', 780.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (7, 'POL-2026-0007', 7, 'TRAVEL', DATE '2026-05-10', DATE '2026-05-24', 95.00, 'LAPSED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (8, 'POL-2026-0008', 8, 'MOTOR_COMP', DATE '2026-06-01', DATE '2027-05-31', 780.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (9, 'POL-2026-0009', 9, 'TRAVEL', DATE '2026-06-15', DATE '2027-06-14', 95.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (10, 'POL-2026-0010', 10, 'HOME_BLDG', DATE '2026-07-01', DATE '2036-06-30', 350.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (11, 'POL-2026-0011', 11, 'HOME_BLDG', DATE '2026-07-20', DATE '2027-07-19', 350.00, 'CANCELLED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (12, 'POL-2026-0012', 12, 'MOTOR_TPL', DATE '2026-08-01', DATE '2027-07-31', 420.00, 'ACTIVE')
SELECT 1 FROM dual;

INSERT ALL
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (1, 'CLM-000001', 1, 'PAID', DATE '2026-02-14', 1250.00, 'Rear bumper damage after parking collision')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (2, 'CLM-000002', 2, 'PAID', DATE '2026-03-03', 3400.00, 'Damage to a third party fence')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (3, 'CLM-000003', 3, 'APPROVED', DATE '2026-05-19', 8200.00, 'Storm damage to roof tiles')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (4, 'CLM-000004', 5, 'REJECTED', DATE '2026-06-02', 450.00, 'Laptop theft with no sign of forced entry')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (5, 'CLM-000005', 6, 'IN_REVIEW', DATE '2026-09-21', 2150.00, 'Windscreen and bonnet damage')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (6, 'CLM-000006', 8, 'OPEN', DATE '2026-10-30', 320.00, 'Specialist consultation fees')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (7, 'CLM-000007', 9, 'OPEN', DATE '2026-11-12', 95.00, 'Trip cancellation claim')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (8, 'CLM-000008', 12, 'OPEN', DATE '2026-11-28', 1900.00, 'Collision with a stationary vehicle')
SELECT 1 FROM dual;

COMMIT;
DBMS_OUTPUT.PUT_LINE('target_v3_9_0 populated (v3.9.0 with DRIFT #1: extra XX row + missing CLOSED status)');

-- ============================================================================
-- Create target_v4_0_0 (v4.0.0 clean, no drift)
-- ============================================================================
PROMPT === Creating target_v4_0_0 schema (v4.0.0 CLEAN - no drift) ===
ALTER SESSION SET CURRENT_SCHEMA = target_v4_0_0;

CREATE TABLE ref_country (country_code VARCHAR2(2) NOT NULL, country_name VARCHAR2(60) NOT NULL, region VARCHAR2(30) NOT NULL, is_active CHAR(1) DEFAULT 'Y' NOT NULL, CONSTRAINT pk_ref_country PRIMARY KEY (country_code), CONSTRAINT ck_ref_country_active CHECK (is_active IN ('Y','N')));
CREATE TABLE ref_claim_status (status_code VARCHAR2(10) NOT NULL, status_name VARCHAR2(40) NOT NULL, is_final CHAR(1) DEFAULT 'N' NOT NULL, CONSTRAINT pk_ref_claim_status PRIMARY KEY (status_code), CONSTRAINT ck_ref_claim_status_final CHECK (is_final IN ('Y','N')));
CREATE TABLE ref_coverage_type (coverage_code VARCHAR2(20) NOT NULL, coverage_name VARCHAR2(60) NOT NULL, description VARCHAR2(200), base_annual_premium NUMBER(10,2) NOT NULL, is_active CHAR(1) DEFAULT 'Y' NOT NULL, last_modified_by VARCHAR2(30), last_modified_date DATE, internal_notes VARCHAR2(200), CONSTRAINT pk_ref_coverage_type PRIMARY KEY (coverage_code), CONSTRAINT ck_ref_coverage_active CHECK (is_active IN ('Y','N')));
CREATE TABLE ref_premium_band (coverage_code VARCHAR2(20) NOT NULL, min_age NUMBER(3) NOT NULL, max_age NUMBER(3) NOT NULL, rate_factor NUMBER(4,2) NOT NULL, CONSTRAINT fk_premium_band_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code));
CREATE TABLE cfg_setting (setting_key VARCHAR2(60) NOT NULL, setting_value VARCHAR2(200), setting_scope VARCHAR2(12) NOT NULL, description VARCHAR2(200), CONSTRAINT pk_cfg_setting PRIMARY KEY (setting_key), CONSTRAINT ck_cfg_setting_scope CHECK (setting_scope IN ('GLOBAL','ENVIRONMENT')));
CREATE TABLE customer (customer_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), first_name VARCHAR2(40) NOT NULL, last_name VARCHAR2(40) NOT NULL, email VARCHAR2(100) NOT NULL, date_of_birth DATE NOT NULL, country_code VARCHAR2(2) NOT NULL, created_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL, CONSTRAINT pk_customer PRIMARY KEY (customer_id), CONSTRAINT uq_customer_email UNIQUE (email), CONSTRAINT fk_customer_country FOREIGN KEY (country_code) REFERENCES ref_country (country_code));
CREATE TABLE policy (policy_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), policy_number VARCHAR2(20) NOT NULL, customer_id NUMBER NOT NULL, coverage_code VARCHAR2(20) NOT NULL, start_date DATE NOT NULL, end_date DATE NOT NULL, annual_premium NUMBER(10,2) NOT NULL, status VARCHAR2(10) DEFAULT 'ACTIVE' NOT NULL, updated_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL, CONSTRAINT pk_policy PRIMARY KEY (policy_id), CONSTRAINT uq_policy_number UNIQUE (policy_number), CONSTRAINT ck_policy_status CHECK (status IN ('ACTIVE','LAPSED','CANCELLED')), CONSTRAINT fk_policy_customer FOREIGN KEY (customer_id) REFERENCES customer (customer_id), CONSTRAINT fk_policy_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code));
CREATE TABLE claim (claim_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), claim_reference VARCHAR2(20) NOT NULL, policy_id NUMBER NOT NULL, status_code VARCHAR2(10) DEFAULT 'OPEN' NOT NULL, incident_date DATE NOT NULL, claimed_amount NUMBER(10,2) NOT NULL, description VARCHAR2(200), CONSTRAINT pk_claim PRIMARY KEY (claim_id), CONSTRAINT uq_claim_reference UNIQUE (claim_reference), CONSTRAINT fk_claim_policy FOREIGN KEY (policy_id) REFERENCES policy (policy_id), CONSTRAINT fk_claim_status FOREIGN KEY (status_code) REFERENCES ref_claim_status (status_code));
CREATE INDEX ix_policy_customer ON policy (customer_id);
CREATE INDEX ix_claim_policy ON claim (policy_id);

-- v4.0.0 data: 9 countries, 7 coverage types (adds HEALTH_BASIC, still no PET_BASIC)
-- NOTE: DRIFT INTENTIONALLY INTRODUCED - Missing 'ENVIRONMENT_BANNER' cfg_setting to test drift detection
INSERT ALL
  INTO ref_country VALUES ('AT', 'Austria', 'Central Europe', 'Y')
  INTO ref_country VALUES ('BE', 'Belgium', 'Western Europe', 'Y')
  INTO ref_country VALUES ('DE', 'Germany', 'Central Europe', 'Y')
  INTO ref_country VALUES ('FR', 'France', 'Western Europe', 'Y')
  INTO ref_country VALUES ('GB', 'United Kingdom', 'Western Europe', 'N')
  INTO ref_country VALUES ('GR', 'Greece', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('IT', 'Italy', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('NL', 'Netherlands', 'Western Europe', 'Y')
  INTO ref_country VALUES ('PL', 'Poland', 'Central Europe', 'Y')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_claim_status VALUES ('OPEN', 'Open', 'N')
  INTO ref_claim_status VALUES ('IN_REVIEW', 'In review', 'N')
  INTO ref_claim_status VALUES ('APPROVED', 'Approved', 'N')
  INTO ref_claim_status VALUES ('PAID', 'Paid', 'Y')
  INTO ref_claim_status VALUES ('REJECTED', 'Rejected', 'Y')
  INTO ref_claim_status VALUES ('CLOSED', 'Closed', 'Y')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_coverage_type VALUES ('HEALTH_BASIC', 'Basic health', 'Supplementary private health cover', 1200.00, 'Y', 'jsmith', DATE '2026-04-01', NULL)
  INTO ref_coverage_type VALUES ('HOME_BLDG', 'Home buildings', 'Structure of the property', 350.00, 'Y', 'mlopez', DATE '2026-02-02', 'Flood surcharge under review')
  INTO ref_coverage_type VALUES ('HOME_CONT', 'Home contents', 'Belongings inside the property', 180.00, 'Y', 'mlopez', DATE '2026-02-02', NULL)
  INTO ref_coverage_type VALUES ('LIFE_TERM', 'Term life', 'Fixed sum paid on death within the term', 240.00, 'Y', 'akhan', DATE '2026-03-15', 'Actuarial table v3')
  INTO ref_coverage_type VALUES ('MOTOR_COMP', 'Motor comprehensive', 'Third party plus damage to your own vehicle', 780.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('MOTOR_TPL', 'Motor third party', 'Liability cover for damage to others', 420.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('TRAVEL', 'Travel single trip', 'Medical and cancellation cover for one trip', 95.00, 'Y', 'akhan', DATE '2026-03-15', NULL)
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_premium_band VALUES ('LIFE_TERM', 18, 24, 0.60)
  INTO ref_premium_band VALUES ('LIFE_TERM', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('LIFE_TERM', 40, 64, 2.20)
  INTO ref_premium_band VALUES ('LIFE_TERM', 65, 99, 5.50)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 18, 24, 1.80)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 65, 99, 1.20)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 18, 24, 1.60)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 65, 99, 1.10)
SELECT 1 FROM dual;

INSERT ALL
  INTO cfg_setting VALUES ('CLAIM_REFERENCE_PREFIX', 'CLM', 'GLOBAL', 'Prefix for generated claim references')
  INTO cfg_setting VALUES ('CLAIM_AUTO_APPROVE_LIMIT', '500', 'GLOBAL', 'Claims up to this amount can be approved automatically')
  INTO cfg_setting VALUES ('DEFAULT_CURRENCY', 'EUR', 'GLOBAL', 'Currency for premiums and claims')
  INTO cfg_setting VALUES ('MIN_CUSTOMER_AGE', '18', 'GLOBAL', 'Youngest age at which a policy can be sold')
  INTO cfg_setting VALUES ('POLICY_GRACE_PERIOD_DAYS', '30', 'GLOBAL', 'Days after a missed payment before a policy lapses')
  INTO cfg_setting VALUES ('RENEWAL_NOTICE_DAYS', '45', 'GLOBAL', 'Days before expiry that a renewal notice is sent')
  INTO cfg_setting VALUES ('SMTP_HOST', 'mail-dev.example.com', 'ENVIRONMENT', 'Outgoing mail server')
  INTO cfg_setting VALUES ('PAYMENT_GATEWAY_URL', 'https://payments.dev.example.com', 'ENVIRONMENT', 'Payment provider endpoint')
  INTO cfg_setting VALUES ('DOCUMENT_STORE_PATH', '/data/dev/documents', 'ENVIRONMENT', 'Where generated documents are stored')
  INTO cfg_setting VALUES ('BATCH_SCHEDULE_CRON', '0 2 * * *', 'ENVIRONMENT', 'When nightly batch jobs run')
  INTO cfg_setting VALUES ('EXTERNAL_RATING_API_KEY_NAME', 'rating-dev-key', 'ENVIRONMENT', 'Name of the secret used for the rating service')
SELECT 1 FROM dual;

INSERT ALL
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (1, 'Anna', 'Keller', 'anna.keller@example.com', DATE '1985-03-14', 'DE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (2, 'Ben', 'Okafor', 'ben.okafor@example.com', DATE '1992-07-02', 'GB')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (3, 'Clara', 'Dimitriou', 'clara.dimitriou@example.com', DATE '1978-11-23', 'GR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (4, 'Daniel', 'Meyer', 'daniel.meyer@example.com', DATE '1969-01-30', 'AT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (5, 'Elena', 'Rossi', 'elena.rossi@example.com', DATE '1990-05-17', 'IT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (6, 'Felix', 'Novak', 'felix.novak@example.com', DATE '2001-09-08', 'PL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (7, 'Greta', 'Janssen', 'greta.janssen@example.com', DATE '1983-12-05', 'NL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (8, 'Hugo', 'Martin', 'hugo.martin@example.com', DATE '1975-04-21', 'FR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (9, 'Isabel', 'Torres', 'isabel.torres@example.com', DATE '1996-02-11', 'FR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (10, 'Jonas', 'Weber', 'jonas.weber@example.com', DATE '1958-08-19', 'AT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (11, 'Katrin', 'Peeters', 'katrin.peeters@example.com', DATE '1988-06-27', 'BE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (12, 'Liam', 'Doyle', 'liam.doyle@example.com', DATE '1994-10-03', 'GB')
SELECT 1 FROM dual;

INSERT ALL
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (1, 'POL-2026-0001', 1, 'MOTOR_COMP', DATE '2026-01-01', DATE '2026-12-31', 702.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (2, 'POL-2026-0002', 2, 'MOTOR_TPL', DATE '2026-02-01', DATE '2027-01-31', 420.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (3, 'POL-2026-0003', 3, 'HOME_BLDG', DATE '2026-02-15', DATE '2027-02-14', 350.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (4, 'POL-2026-0004', 4, 'LIFE_TERM', DATE '2026-03-01', DATE '2036-02-29', 528.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (5, 'POL-2026-0005', 5, 'HOME_CONT', DATE '2026-03-20', DATE '2027-03-19', 180.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (6, 'POL-2026-0006', 6, 'MOTOR_COMP', DATE '2026-04-05', DATE '2027-04-04', 780.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (7, 'POL-2026-0007', 7, 'TRAVEL', DATE '2026-05-10', DATE '2026-05-24', 95.00, 'LAPSED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (8, 'POL-2026-0008', 8, 'HEALTH_BASIC', DATE '2026-06-01', DATE '2027-05-31', 1200.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (9, 'POL-2026-0009', 9, 'LIFE_TERM', DATE '2026-06-15', DATE '2027-06-14', 240.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (10, 'POL-2026-0010', 10, 'LIFE_TERM', DATE '2026-07-01', DATE '2036-06-30', 1320.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (11, 'POL-2026-0011', 11, 'HOME_BLDG', DATE '2026-07-20', DATE '2027-07-19', 350.00, 'CANCELLED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (12, 'POL-2026-0012', 12, 'MOTOR_TPL', DATE '2026-08-01', DATE '2027-07-31', 420.00, 'ACTIVE')
SELECT 1 FROM dual;

INSERT ALL
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (1, 'CLM-000001', 1, 'PAID', DATE '2026-02-14', 1250.00, 'Rear bumper damage after parking collision')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (2, 'CLM-000002', 2, 'PAID', DATE '2026-03-03', 3400.00, 'Damage to a third party fence')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (3, 'CLM-000003', 3, 'APPROVED', DATE '2026-05-19', 8200.00, 'Storm damage to roof tiles')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (4, 'CLM-000004', 5, 'REJECTED', DATE '2026-06-02', 450.00, 'Laptop theft with no sign of forced entry')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (5, 'CLM-000005', 6, 'IN_REVIEW', DATE '2026-09-21', 2150.00, 'Windscreen and bonnet damage')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (6, 'CLM-000006', 8, 'OPEN', DATE '2026-10-30', 320.00, 'Specialist consultation fees')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (7, 'CLM-000007', 9, 'OPEN', DATE '2026-11-12', 780.00, 'Medical expenses claim')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (8, 'CLM-000008', 12, 'OPEN', DATE '2026-11-28', 1900.00, 'Collision with a stationary vehicle')
SELECT 1 FROM dual;

COMMIT;
DBMS_OUTPUT.PUT_LINE('target_v4_0_0 populated (v4.0.0 with DRIFT #3: Missing ENVIRONMENT_BANNER setting)');

-- ============================================================================
-- Create target_v4_1_0 (v4.1.0 with drift: changed value)
-- ============================================================================
PROMPT === Creating target_v4_1_0 schema (v4.1.0 with DRIFT #2) ===
ALTER SESSION SET CURRENT_SCHEMA = target_v4_1_0;

CREATE TABLE ref_country (country_code VARCHAR2(2) NOT NULL, country_name VARCHAR2(60) NOT NULL, region VARCHAR2(30) NOT NULL, is_active CHAR(1) DEFAULT 'Y' NOT NULL, CONSTRAINT pk_ref_country PRIMARY KEY (country_code), CONSTRAINT ck_ref_country_active CHECK (is_active IN ('Y','N')));
CREATE TABLE ref_claim_status (status_code VARCHAR2(10) NOT NULL, status_name VARCHAR2(40) NOT NULL, is_final CHAR(1) DEFAULT 'N' NOT NULL, CONSTRAINT pk_ref_claim_status PRIMARY KEY (status_code), CONSTRAINT ck_ref_claim_status_final CHECK (is_final IN ('Y','N')));
CREATE TABLE ref_coverage_type (coverage_code VARCHAR2(20) NOT NULL, coverage_name VARCHAR2(60) NOT NULL, description VARCHAR2(200), base_annual_premium NUMBER(10,2) NOT NULL, is_active CHAR(1) DEFAULT 'Y' NOT NULL, last_modified_by VARCHAR2(30), last_modified_date DATE, internal_notes VARCHAR2(200), CONSTRAINT pk_ref_coverage_type PRIMARY KEY (coverage_code), CONSTRAINT ck_ref_coverage_active CHECK (is_active IN ('Y','N')));
CREATE TABLE ref_premium_band (coverage_code VARCHAR2(20) NOT NULL, min_age NUMBER(3) NOT NULL, max_age NUMBER(3) NOT NULL, rate_factor NUMBER(4,2) NOT NULL, CONSTRAINT fk_premium_band_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code));
CREATE TABLE cfg_setting (setting_key VARCHAR2(60) NOT NULL, setting_value VARCHAR2(200), setting_scope VARCHAR2(12) NOT NULL, description VARCHAR2(200), CONSTRAINT pk_cfg_setting PRIMARY KEY (setting_key), CONSTRAINT ck_cfg_setting_scope CHECK (setting_scope IN ('GLOBAL','ENVIRONMENT')));
CREATE TABLE customer (customer_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), first_name VARCHAR2(40) NOT NULL, last_name VARCHAR2(40) NOT NULL, email VARCHAR2(100) NOT NULL, date_of_birth DATE NOT NULL, country_code VARCHAR2(2) NOT NULL, created_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL, CONSTRAINT pk_customer PRIMARY KEY (customer_id), CONSTRAINT uq_customer_email UNIQUE (email), CONSTRAINT fk_customer_country FOREIGN KEY (country_code) REFERENCES ref_country (country_code));
CREATE TABLE policy (policy_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), policy_number VARCHAR2(20) NOT NULL, customer_id NUMBER NOT NULL, coverage_code VARCHAR2(20) NOT NULL, start_date DATE NOT NULL, end_date DATE NOT NULL, annual_premium NUMBER(10,2) NOT NULL, status VARCHAR2(10) DEFAULT 'ACTIVE' NOT NULL, updated_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL, CONSTRAINT pk_policy PRIMARY KEY (policy_id), CONSTRAINT uq_policy_number UNIQUE (policy_number), CONSTRAINT ck_policy_status CHECK (status IN ('ACTIVE','LAPSED','CANCELLED')), CONSTRAINT fk_policy_customer FOREIGN KEY (customer_id) REFERENCES customer (customer_id), CONSTRAINT fk_policy_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code));
CREATE TABLE claim (claim_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), claim_reference VARCHAR2(20) NOT NULL, policy_id NUMBER NOT NULL, status_code VARCHAR2(10) DEFAULT 'OPEN' NOT NULL, incident_date DATE NOT NULL, claimed_amount NUMBER(10,2) NOT NULL, description VARCHAR2(200), CONSTRAINT pk_claim PRIMARY KEY (claim_id), CONSTRAINT uq_claim_reference UNIQUE (claim_reference), CONSTRAINT fk_claim_policy FOREIGN KEY (policy_id) REFERENCES policy (policy_id), CONSTRAINT fk_claim_status FOREIGN KEY (status_code) REFERENCES ref_claim_status (status_code));
CREATE INDEX ix_policy_customer ON policy (customer_id);
CREATE INDEX ix_claim_policy ON claim (policy_id);

-- v4.1.0 data: 12 countries, 8 coverage types (adds PET_BASIC)
-- BUT: HOME_BLDG premium is CHANGED to 360 (should be 350) - DRIFT!
INSERT ALL
  INTO ref_country VALUES ('AT', 'Austria', 'Central Europe', 'Y')
  INTO ref_country VALUES ('BE', 'Belgium', 'Western Europe', 'Y')
  INTO ref_country VALUES ('CH', 'Switzerland', 'Central Europe', 'Y')
  INTO ref_country VALUES ('DE', 'Germany', 'Central Europe', 'Y')
  INTO ref_country VALUES ('ES', 'Spain', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('FR', 'France', 'Western Europe', 'Y')
  INTO ref_country VALUES ('GB', 'United Kingdom', 'Western Europe', 'N')
  INTO ref_country VALUES ('GR', 'Greece', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('IE', 'Ireland', 'Western Europe', 'Y')
  INTO ref_country VALUES ('IT', 'Italy', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('NL', 'Netherlands', 'Western Europe', 'Y')
  INTO ref_country VALUES ('PL', 'Poland', 'Central Europe', 'Y')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_claim_status VALUES ('OPEN', 'Open', 'N')
  INTO ref_claim_status VALUES ('IN_REVIEW', 'In review', 'N')
  INTO ref_claim_status VALUES ('APPROVED', 'Approved', 'N')
  INTO ref_claim_status VALUES ('PAID', 'Paid', 'Y')
  INTO ref_claim_status VALUES ('REJECTED', 'Rejected', 'Y')
  INTO ref_claim_status VALUES ('CLOSED', 'Closed', 'Y')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_coverage_type VALUES ('HEALTH_BASIC', 'Basic health', 'Supplementary private health cover', 1200.00, 'Y', 'jsmith', DATE '2026-04-01', NULL)
  INTO ref_coverage_type VALUES ('HOME_BLDG', 'Home buildings', 'Structure of the property', 360.00, 'Y', 'mlopez', DATE '2026-02-02', 'Flood surcharge under review')
  INTO ref_coverage_type VALUES ('HOME_CONT', 'Home contents', 'Belongings inside the property', 180.00, 'Y', 'mlopez', DATE '2026-02-02', NULL)
  INTO ref_coverage_type VALUES ('LIFE_TERM', 'Term life', 'Fixed sum paid on death within the term', 240.00, 'Y', 'akhan', DATE '2026-03-15', 'Actuarial table v3')
  INTO ref_coverage_type VALUES ('MOTOR_COMP', 'Motor comprehensive', 'Third party plus damage to your own vehicle', 780.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('MOTOR_TPL', 'Motor third party', 'Liability cover for damage to others', 420.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('PET_BASIC', 'Pet basic', 'Vet fees for dogs and cats', 160.00, 'N', 'mlopez', DATE '2026-04-20', 'Withdrawn from sale')
  INTO ref_coverage_type VALUES ('TRAVEL', 'Travel single trip', 'Medical and cancellation cover for one trip', 95.00, 'Y', 'akhan', DATE '2026-03-15', NULL)
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_premium_band VALUES ('LIFE_TERM', 18, 24, 0.60)
  INTO ref_premium_band VALUES ('LIFE_TERM', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('LIFE_TERM', 40, 64, 2.20)
  INTO ref_premium_band VALUES ('LIFE_TERM', 65, 99, 5.50)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 18, 24, 1.80)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 65, 99, 1.20)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 18, 24, 1.60)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 65, 99, 1.10)
SELECT 1 FROM dual;

INSERT ALL
  INTO cfg_setting VALUES ('CLAIM_REFERENCE_PREFIX', 'CLM', 'GLOBAL', 'Prefix for generated claim references')
  INTO cfg_setting VALUES ('CLAIM_AUTO_APPROVE_LIMIT', '500', 'GLOBAL', 'Claims up to this amount can be approved automatically')
  INTO cfg_setting VALUES ('DEFAULT_CURRENCY', 'EUR', 'GLOBAL', 'Currency for premiums and claims')
  INTO cfg_setting VALUES ('MIN_CUSTOMER_AGE', '18', 'GLOBAL', 'Youngest age at which a policy can be sold')
  INTO cfg_setting VALUES ('POLICY_GRACE_PERIOD_DAYS', '30', 'GLOBAL', 'Days after a missed payment before a policy lapses')
  INTO cfg_setting VALUES ('RENEWAL_NOTICE_DAYS', '45', 'GLOBAL', 'Days before expiry that a renewal notice is sent')
  INTO cfg_setting VALUES ('SMTP_HOST', 'mail-dev.example.com', 'ENVIRONMENT', 'Outgoing mail server')
  INTO cfg_setting VALUES ('PAYMENT_GATEWAY_URL', 'https://payments.dev.example.com', 'ENVIRONMENT', 'Payment provider endpoint')
  INTO cfg_setting VALUES ('DOCUMENT_STORE_PATH', '/data/dev/documents', 'ENVIRONMENT', 'Where generated documents are stored')
  INTO cfg_setting VALUES ('BATCH_SCHEDULE_CRON', '0 2 * * *', 'ENVIRONMENT', 'When nightly batch jobs run')
  INTO cfg_setting VALUES ('ENVIRONMENT_BANNER', 'DEV ENVIRONMENT', 'ENVIRONMENT', 'Text shown in the application header')
  INTO cfg_setting VALUES ('EXTERNAL_RATING_API_KEY_NAME', 'rating-dev-key', 'ENVIRONMENT', 'Name of the secret used for the rating service')
  INTO cfg_setting VALUES ('LOG_LEVEL', 'DEBUG', 'ENVIRONMENT', 'Application logging level')
SELECT 1 FROM dual;

INSERT ALL
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (1, 'Anna', 'Keller', 'anna.keller@example.com', DATE '1985-03-14', 'DE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (2, 'Ben', 'Okafor', 'ben.okafor@example.com', DATE '1992-07-02', 'GB')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (3, 'Clara', 'Dimitriou', 'clara.dimitriou@example.com', DATE '1978-11-23', 'GR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (4, 'Daniel', 'Meyer', 'daniel.meyer@example.com', DATE '1969-01-30', 'AT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (5, 'Elena', 'Rossi', 'elena.rossi@example.com', DATE '1990-05-17', 'IT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (6, 'Felix', 'Novak', 'felix.novak@example.com', DATE '2001-09-08', 'PL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (7, 'Greta', 'Janssen', 'greta.janssen@example.com', DATE '1983-12-05', 'NL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (8, 'Hugo', 'Martin', 'hugo.martin@example.com', DATE '1975-04-21', 'FR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (9, 'Isabel', 'Torres', 'isabel.torres@example.com', DATE '1996-02-11', 'ES')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (10, 'Jonas', 'Weber', 'jonas.weber@example.com', DATE '1958-08-19', 'CH')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (11, 'Katrin', 'Peeters', 'katrin.peeters@example.com', DATE '1988-06-27', 'BE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (12, 'Liam', 'Doyle', 'liam.doyle@example.com', DATE '1994-10-03', 'IE')
SELECT 1 FROM dual;

INSERT ALL
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (1, 'POL-2026-0001', 1, 'MOTOR_COMP', DATE '2026-01-01', DATE '2026-12-31', 702.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (2, 'POL-2026-0002', 2, 'MOTOR_TPL', DATE '2026-02-01', DATE '2027-01-31', 420.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (3, 'POL-2026-0003', 3, 'HOME_BLDG', DATE '2026-02-15', DATE '2027-02-14', 360.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (4, 'POL-2026-0004', 4, 'LIFE_TERM', DATE '2026-03-01', DATE '2036-02-29', 528.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (5, 'POL-2026-0005', 5, 'HOME_CONT', DATE '2026-03-20', DATE '2027-03-19', 180.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (6, 'POL-2026-0006', 6, 'MOTOR_COMP', DATE '2026-04-05', DATE '2027-04-04', 780.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (7, 'POL-2026-0007', 7, 'TRAVEL', DATE '2026-05-10', DATE '2026-05-24', 95.00, 'LAPSED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (8, 'POL-2026-0008', 8, 'HEALTH_BASIC', DATE '2026-06-01', DATE '2027-05-31', 1200.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (9, 'POL-2026-0009', 9, 'PET_BASIC', DATE '2026-06-15', DATE '2027-06-14', 160.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (10, 'POL-2026-0010', 10, 'LIFE_TERM', DATE '2026-07-01', DATE '2036-06-30', 1320.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (11, 'POL-2026-0011', 11, 'HOME_BLDG', DATE '2026-07-20', DATE '2027-07-19', 360.00, 'CANCELLED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (12, 'POL-2026-0012', 12, 'MOTOR_TPL', DATE '2026-08-01', DATE '2027-07-31', 420.00, 'ACTIVE')
SELECT 1 FROM dual;

INSERT ALL
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (1, 'CLM-000001', 1, 'PAID', DATE '2026-02-14', 1250.00, 'Rear bumper damage after parking collision')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (2, 'CLM-000002', 2, 'PAID', DATE '2026-03-03', 3400.00, 'Damage to a third party fence')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (3, 'CLM-000003', 3, 'APPROVED', DATE '2026-05-19', 8200.00, 'Storm damage to roof tiles')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (4, 'CLM-000004', 5, 'REJECTED', DATE '2026-06-02', 450.00, 'Laptop theft with no sign of forced entry')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (5, 'CLM-000005', 6, 'IN_REVIEW', DATE '2026-09-21', 2150.00, 'Windscreen and bonnet damage')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (6, 'CLM-000006', 8, 'OPEN', DATE '2026-10-30', 320.00, 'Specialist consultation fees')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (7, 'CLM-000007', 9, 'OPEN', DATE '2026-11-12', 780.00, 'Emergency veterinary treatment')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (8, 'CLM-000008', 12, 'OPEN', DATE '2026-11-28', 1900.00, 'Collision with a stationary vehicle')
SELECT 1 FROM dual;

COMMIT;
DBMS_OUTPUT.PUT_LINE('target_v4_1_0 populated (v4.1.0 with DRIFT #2: HOME_BLDG premium changed to 360)');

-- ============================================================================
-- Create target_v4_2_0 (v4.2.0 CLEAN - matches schema model perfectly)
-- ============================================================================
PROMPT === Creating target_v4_2_0 schema (v4.2.0 CLEAN - no drift) ===
ALTER SESSION SET CURRENT_SCHEMA = target_v4_2_0;

CREATE TABLE ref_country (country_code VARCHAR2(2) NOT NULL, country_name VARCHAR2(60) NOT NULL, region VARCHAR2(30) NOT NULL, is_active CHAR(1) DEFAULT 'Y' NOT NULL, CONSTRAINT pk_ref_country PRIMARY KEY (country_code), CONSTRAINT ck_ref_country_active CHECK (is_active IN ('Y','N')));
CREATE TABLE ref_claim_status (status_code VARCHAR2(10) NOT NULL, status_name VARCHAR2(40) NOT NULL, is_final CHAR(1) DEFAULT 'N' NOT NULL, CONSTRAINT pk_ref_claim_status PRIMARY KEY (status_code), CONSTRAINT ck_ref_claim_status_final CHECK (is_final IN ('Y','N')));
CREATE TABLE ref_coverage_type (coverage_code VARCHAR2(20) NOT NULL, coverage_name VARCHAR2(60) NOT NULL, description VARCHAR2(200), base_annual_premium NUMBER(10,2) NOT NULL, is_active CHAR(1) DEFAULT 'Y' NOT NULL, last_modified_by VARCHAR2(30), last_modified_date DATE, internal_notes VARCHAR2(200), CONSTRAINT pk_ref_coverage_type PRIMARY KEY (coverage_code), CONSTRAINT ck_ref_coverage_active CHECK (is_active IN ('Y','N')));
CREATE TABLE ref_premium_band (coverage_code VARCHAR2(20) NOT NULL, min_age NUMBER(3) NOT NULL, max_age NUMBER(3) NOT NULL, rate_factor NUMBER(4,2) NOT NULL, CONSTRAINT fk_premium_band_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code));
CREATE TABLE cfg_setting (setting_key VARCHAR2(60) NOT NULL, setting_value VARCHAR2(200), setting_scope VARCHAR2(12) NOT NULL, description VARCHAR2(200), CONSTRAINT pk_cfg_setting PRIMARY KEY (setting_key), CONSTRAINT ck_cfg_setting_scope CHECK (setting_scope IN ('GLOBAL','ENVIRONMENT')));
CREATE TABLE customer (customer_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), first_name VARCHAR2(40) NOT NULL, last_name VARCHAR2(40) NOT NULL, email VARCHAR2(100) NOT NULL, date_of_birth DATE NOT NULL, country_code VARCHAR2(2) NOT NULL, created_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL, CONSTRAINT pk_customer PRIMARY KEY (customer_id), CONSTRAINT uq_customer_email UNIQUE (email), CONSTRAINT fk_customer_country FOREIGN KEY (country_code) REFERENCES ref_country (country_code));
CREATE TABLE policy (policy_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), policy_number VARCHAR2(20) NOT NULL, customer_id NUMBER NOT NULL, coverage_code VARCHAR2(20) NOT NULL, start_date DATE NOT NULL, end_date DATE NOT NULL, annual_premium NUMBER(10,2) NOT NULL, status VARCHAR2(10) DEFAULT 'ACTIVE' NOT NULL, updated_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL, CONSTRAINT pk_policy PRIMARY KEY (policy_id), CONSTRAINT uq_policy_number UNIQUE (policy_number), CONSTRAINT ck_policy_status CHECK (status IN ('ACTIVE','LAPSED','CANCELLED')), CONSTRAINT fk_policy_customer FOREIGN KEY (customer_id) REFERENCES customer (customer_id), CONSTRAINT fk_policy_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code));
CREATE TABLE claim (claim_id NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH 1000), claim_reference VARCHAR2(20) NOT NULL, policy_id NUMBER NOT NULL, status_code VARCHAR2(10) DEFAULT 'OPEN' NOT NULL, incident_date DATE NOT NULL, claimed_amount NUMBER(10,2) NOT NULL, description VARCHAR2(200), CONSTRAINT pk_claim PRIMARY KEY (claim_id), CONSTRAINT uq_claim_reference UNIQUE (claim_reference), CONSTRAINT fk_claim_policy FOREIGN KEY (policy_id) REFERENCES policy (policy_id), CONSTRAINT fk_claim_status FOREIGN KEY (status_code) REFERENCES ref_claim_status (status_code));
CREATE INDEX ix_policy_customer ON policy (customer_id);
CREATE INDEX ix_claim_policy ON claim (policy_id);

-- v4.2.0 data: 12 countries, 8 coverage types (clean - matches v4.1.0 schema model perfectly)
INSERT ALL
  INTO ref_country VALUES ('AT', 'Austria', 'Central Europe', 'Y')
  INTO ref_country VALUES ('BE', 'Belgium', 'Western Europe', 'Y')
  INTO ref_country VALUES ('CH', 'Switzerland', 'Central Europe', 'Y')
  INTO ref_country VALUES ('DE', 'Germany', 'Central Europe', 'Y')
  INTO ref_country VALUES ('ES', 'Spain', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('FR', 'France', 'Western Europe', 'Y')
  INTO ref_country VALUES ('GB', 'United Kingdom', 'Western Europe', 'N')
  INTO ref_country VALUES ('GR', 'Greece', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('IE', 'Ireland', 'Western Europe', 'Y')
  INTO ref_country VALUES ('IT', 'Italy', 'Southern Europe', 'Y')
  INTO ref_country VALUES ('NL', 'Netherlands', 'Western Europe', 'Y')
  INTO ref_country VALUES ('PL', 'Poland', 'Central Europe', 'Y')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_claim_status VALUES ('OPEN', 'Open', 'N')
  INTO ref_claim_status VALUES ('IN_REVIEW', 'In review', 'N')
  INTO ref_claim_status VALUES ('APPROVED', 'Approved', 'N')
  INTO ref_claim_status VALUES ('PAID', 'Paid', 'Y')
  INTO ref_claim_status VALUES ('REJECTED', 'Rejected', 'Y')
  INTO ref_claim_status VALUES ('CLOSED', 'Closed', 'Y')
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_coverage_type VALUES ('HEALTH_BASIC', 'Basic health', 'Supplementary private health cover', 1200.00, 'Y', 'jsmith', DATE '2026-04-01', NULL)
  INTO ref_coverage_type VALUES ('HOME_BLDG', 'Home buildings', 'Structure of the property', 350.00, 'Y', 'mlopez', DATE '2026-02-02', 'Flood surcharge under review')
  INTO ref_coverage_type VALUES ('HOME_CONT', 'Home contents', 'Belongings inside the property', 180.00, 'Y', 'mlopez', DATE '2026-02-02', NULL)
  INTO ref_coverage_type VALUES ('LIFE_TERM', 'Term life', 'Fixed sum paid on death within the term', 240.00, 'Y', 'akhan', DATE '2026-03-15', 'Actuarial table v3')
  INTO ref_coverage_type VALUES ('MOTOR_COMP', 'Motor comprehensive', 'Third party plus damage to your own vehicle', 780.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('MOTOR_TPL', 'Motor third party', 'Liability cover for damage to others', 420.00, 'Y', 'jsmith', DATE '2026-01-10', NULL)
  INTO ref_coverage_type VALUES ('PET_BASIC', 'Pet basic', 'Vet fees for dogs and cats', 160.00, 'N', 'mlopez', DATE '2026-04-20', 'Withdrawn from sale')
  INTO ref_coverage_type VALUES ('TRAVEL', 'Travel single trip', 'Medical and cancellation cover for one trip', 95.00, 'Y', 'akhan', DATE '2026-03-15', NULL)
SELECT 1 FROM dual;

INSERT ALL
  INTO ref_premium_band VALUES ('LIFE_TERM', 18, 24, 0.60)
  INTO ref_premium_band VALUES ('LIFE_TERM', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('LIFE_TERM', 40, 64, 2.20)
  INTO ref_premium_band VALUES ('LIFE_TERM', 65, 99, 5.50)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 18, 24, 1.80)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_COMP', 65, 99, 1.20)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 18, 24, 1.60)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 25, 39, 1.00)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 40, 64, 0.90)
  INTO ref_premium_band VALUES ('MOTOR_TPL', 65, 99, 1.10)
SELECT 1 FROM dual;

INSERT ALL
  INTO cfg_setting VALUES ('CLAIM_REFERENCE_PREFIX', 'CLM', 'GLOBAL', 'Prefix for generated claim references')
  INTO cfg_setting VALUES ('CLAIM_AUTO_APPROVE_LIMIT', '500', 'GLOBAL', 'Claims up to this amount can be approved automatically')
  INTO cfg_setting VALUES ('DEFAULT_CURRENCY', 'EUR', 'GLOBAL', 'Currency for premiums and claims')
  INTO cfg_setting VALUES ('MIN_CUSTOMER_AGE', '18', 'GLOBAL', 'Youngest age at which a policy can be sold')
  INTO cfg_setting VALUES ('POLICY_GRACE_PERIOD_DAYS', '30', 'GLOBAL', 'Days after a missed payment before a policy lapses')
  INTO cfg_setting VALUES ('RENEWAL_NOTICE_DAYS', '45', 'GLOBAL', 'Days before expiry that a renewal notice is sent')
  INTO cfg_setting VALUES ('SMTP_HOST', 'mail-dev.example.com', 'ENVIRONMENT', 'Outgoing mail server')
  INTO cfg_setting VALUES ('PAYMENT_GATEWAY_URL', 'https://payments.dev.example.com', 'ENVIRONMENT', 'Payment provider endpoint')
  INTO cfg_setting VALUES ('DOCUMENT_STORE_PATH', '/data/dev/documents', 'ENVIRONMENT', 'Where generated documents are stored')
  INTO cfg_setting VALUES ('BATCH_SCHEDULE_CRON', '0 2 * * *', 'ENVIRONMENT', 'When nightly batch jobs run')
  INTO cfg_setting VALUES ('ENVIRONMENT_BANNER', 'DEV ENVIRONMENT', 'ENVIRONMENT', 'Text shown in the application header')
  INTO cfg_setting VALUES ('EXTERNAL_RATING_API_KEY_NAME', 'rating-dev-key', 'ENVIRONMENT', 'Name of the secret used for the rating service')
  INTO cfg_setting VALUES ('LOG_LEVEL', 'DEBUG', 'ENVIRONMENT', 'Application logging level')
SELECT 1 FROM dual;

INSERT ALL
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (1, 'Anna', 'Keller', 'anna.keller@example.com', DATE '1985-03-14', 'DE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (2, 'Ben', 'Okafor', 'ben.okafor@example.com', DATE '1992-07-02', 'GB')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (3, 'Clara', 'Dimitriou', 'clara.dimitriou@example.com', DATE '1978-11-23', 'GR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (4, 'Daniel', 'Meyer', 'daniel.meyer@example.com', DATE '1969-01-30', 'AT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (5, 'Elena', 'Rossi', 'elena.rossi@example.com', DATE '1990-05-17', 'IT')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (6, 'Felix', 'Novak', 'felix.novak@example.com', DATE '2001-09-08', 'PL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (7, 'Greta', 'Janssen', 'greta.janssen@example.com', DATE '1983-12-05', 'NL')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (8, 'Hugo', 'Martin', 'hugo.martin@example.com', DATE '1975-04-21', 'FR')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (9, 'Isabel', 'Torres', 'isabel.torres@example.com', DATE '1996-02-11', 'ES')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (10, 'Jonas', 'Weber', 'jonas.weber@example.com', DATE '1958-08-19', 'CH')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (11, 'Katrin', 'Peeters', 'katrin.peeters@example.com', DATE '1988-06-27', 'BE')
  INTO customer (customer_id, first_name, last_name, email, date_of_birth, country_code) VALUES (12, 'Liam', 'Doyle', 'liam.doyle@example.com', DATE '1994-10-03', 'IE')
SELECT 1 FROM dual;

INSERT ALL
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (1, 'POL-2026-0001', 1, 'MOTOR_COMP', DATE '2026-01-01', DATE '2026-12-31', 702.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (2, 'POL-2026-0002', 2, 'MOTOR_TPL', DATE '2026-02-01', DATE '2027-01-31', 420.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (3, 'POL-2026-0003', 3, 'HOME_BLDG', DATE '2026-02-15', DATE '2027-02-14', 350.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (4, 'POL-2026-0004', 4, 'LIFE_TERM', DATE '2026-03-01', DATE '2036-02-29', 528.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (5, 'POL-2026-0005', 5, 'HOME_CONT', DATE '2026-03-20', DATE '2027-03-19', 180.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (6, 'POL-2026-0006', 6, 'MOTOR_COMP', DATE '2026-04-05', DATE '2027-04-04', 780.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (7, 'POL-2026-0007', 7, 'TRAVEL', DATE '2026-05-10', DATE '2026-05-24', 95.00, 'LAPSED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (8, 'POL-2026-0008', 8, 'HEALTH_BASIC', DATE '2026-06-01', DATE '2027-05-31', 1200.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (9, 'POL-2026-0009', 9, 'PET_BASIC', DATE '2026-06-15', DATE '2027-06-14', 160.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (10, 'POL-2026-0010', 10, 'LIFE_TERM', DATE '2026-07-01', DATE '2036-06-30', 1320.00, 'ACTIVE')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (11, 'POL-2026-0011', 11, 'HOME_BLDG', DATE '2026-07-20', DATE '2027-07-19', 350.00, 'CANCELLED')
  INTO policy (policy_id, policy_number, customer_id, coverage_code, start_date, end_date, annual_premium, status) VALUES (12, 'POL-2026-0012', 12, 'MOTOR_TPL', DATE '2026-08-01', DATE '2027-07-31', 420.00, 'ACTIVE')
SELECT 1 FROM dual;

INSERT ALL
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (1, 'CLM-000001', 1, 'PAID', DATE '2026-02-14', 1250.00, 'Rear bumper damage after parking collision')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (2, 'CLM-000002', 2, 'PAID', DATE '2026-03-03', 3400.00, 'Damage to a third party fence')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (3, 'CLM-000003', 3, 'APPROVED', DATE '2026-05-19', 8200.00, 'Storm damage to roof tiles')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (4, 'CLM-000004', 5, 'REJECTED', DATE '2026-06-02', 450.00, 'Laptop theft with no sign of forced entry')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (5, 'CLM-000005', 6, 'IN_REVIEW', DATE '2026-09-21', 2150.00, 'Windscreen and bonnet damage')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (6, 'CLM-000006', 8, 'OPEN', DATE '2026-10-30', 320.00, 'Specialist consultation fees')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (7, 'CLM-000007', 9, 'OPEN', DATE '2026-11-12', 780.00, 'Medical expenses claim')
  INTO claim (claim_id, claim_reference, policy_id, status_code, incident_date, claimed_amount, description) VALUES (8, 'CLM-000008', 12, 'OPEN', DATE '2026-11-28', 1900.00, 'Collision with a stationary vehicle')
SELECT 1 FROM dual;

COMMIT;
DBMS_OUTPUT.PUT_LINE('target_v4_2_0 populated (v4.2.0 CLEAN - matches schema model perfectly)');

-- ============================================================================
-- Summary
-- ============================================================================
PROMPT === Done ===
PROMPT
PROMPT Databases created:
PROMPT  - demo_insurance: v1.0.0 baseline
PROMPT  - target_v3_9_0: v3.9.0 with drift (extra country XX, missing CLOSED status)
PROMPT  - target_v4_0_0: v4.0.0 with drift (missing ENVIRONMENT_BANNER setting)
PROMPT  - target_v4_1_0: v4.1.0 with drift (HOME_BLDG premium 360 instead of 350)
PROMPT  - target_v4_2_0: v4.2.0 CLEAN (no drift - matches schema model perfectly)
PROMPT
PROMPT Use these with the drift detection script:
PROMPT   Run-DriftDetectionDemo.ps1 -ProvisionDatabases
PROMPT
