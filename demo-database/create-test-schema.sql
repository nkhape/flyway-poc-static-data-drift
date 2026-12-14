-- ============================================================================
-- create-test-schema.sql
-- Creates DEMO_INSURANCE_TEST as a clone of DEMO_INSURANCE for testing
-- ============================================================================

WHENEVER SQLERROR EXIT FAILURE
SET DEFINE OFF
SET SERVEROUTPUT ON

PROMPT === Connected as ===
SHOW USER
SHOW CON_NAME

DECLARE
  v_count NUMBER;
BEGIN
  IF SYS_CONTEXT('USERENV', 'CON_NAME') = 'CDB$ROOT' THEN
    RAISE_APPLICATION_ERROR(-20001,
      'You are connected to the container root (CDB$ROOT). Connect to a pluggable database using its service name.');
  END IF;
  SELECT COUNT(*) INTO v_count FROM dba_users WHERE username = 'DEMO_INSURANCE_TEST';
  IF v_count > 0 THEN
    FOR s IN (SELECT sid, serial# FROM v$session WHERE username = 'DEMO_INSURANCE_TEST') LOOP
      BEGIN
        EXECUTE IMMEDIATE 'ALTER SYSTEM KILL SESSION ''' || s.sid || ',' || s.serial# || ''' IMMEDIATE';
        DBMS_OUTPUT.PUT_LINE('Disconnected a DEMO_INSURANCE_TEST session.');
      EXCEPTION
        WHEN OTHERS THEN NULL;
      END;
    END LOOP;
    FOR i IN 1 .. 5 LOOP
      BEGIN
        EXECUTE IMMEDIATE 'DROP USER demo_insurance_test CASCADE';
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
    DBMS_OUTPUT.PUT_LINE('Dropped the existing DEMO_INSURANCE_TEST user.');
  END IF;
END;
/

PROMPT === Creating the DEMO_INSURANCE_TEST user ===

CREATE USER demo_insurance_test IDENTIFIED BY "ChangeMe_Demo_123";

GRANT UNLIMITED TABLESPACE TO demo_insurance_test;
GRANT CREATE SESSION       TO demo_insurance_test;
GRANT CREATE TABLE         TO demo_insurance_test;
GRANT CREATE VIEW          TO demo_insurance_test;
GRANT CREATE SEQUENCE      TO demo_insurance_test;
GRANT CREATE PROCEDURE     TO demo_insurance_test;
GRANT CREATE TRIGGER       TO demo_insurance_test;

ALTER SESSION SET CURRENT_SCHEMA = demo_insurance_test;

PROMPT === Cloning tables and data from DEMO_INSURANCE ===

CREATE TABLE ref_country AS SELECT * FROM demo_insurance.ref_country;
CREATE TABLE ref_claim_status AS SELECT * FROM demo_insurance.ref_claim_status;
CREATE TABLE ref_coverage_type AS SELECT * FROM demo_insurance.ref_coverage_type;
CREATE TABLE ref_premium_band AS SELECT * FROM demo_insurance.ref_premium_band;
CREATE TABLE cfg_setting AS SELECT * FROM demo_insurance.cfg_setting;
CREATE TABLE customer AS SELECT * FROM demo_insurance.customer;
CREATE TABLE policy AS SELECT * FROM demo_insurance.policy;
CREATE TABLE claim AS SELECT * FROM demo_insurance.claim;

PROMPT === Creating constraints ===

ALTER TABLE ref_country ADD CONSTRAINT pk_ref_country PRIMARY KEY (country_code);
ALTER TABLE ref_country ADD CONSTRAINT ck_ref_country_active CHECK (is_active IN ('Y','N'));

ALTER TABLE ref_claim_status ADD CONSTRAINT pk_ref_claim_status PRIMARY KEY (status_code);
ALTER TABLE ref_claim_status ADD CONSTRAINT ck_ref_claim_status_final CHECK (is_final IN ('Y','N'));

ALTER TABLE ref_coverage_type ADD CONSTRAINT pk_ref_coverage_type PRIMARY KEY (coverage_code);
ALTER TABLE ref_coverage_type ADD CONSTRAINT ck_ref_coverage_active CHECK (is_active IN ('Y','N'));

ALTER TABLE cfg_setting ADD CONSTRAINT pk_cfg_setting PRIMARY KEY (setting_key);
ALTER TABLE cfg_setting ADD CONSTRAINT ck_cfg_setting_scope CHECK (setting_scope IN ('GLOBAL','ENVIRONMENT'));

ALTER TABLE customer ADD CONSTRAINT pk_customer PRIMARY KEY (customer_id);
ALTER TABLE customer ADD CONSTRAINT uq_customer_email UNIQUE (email);
ALTER TABLE customer ADD CONSTRAINT fk_customer_country FOREIGN KEY (country_code) REFERENCES ref_country (country_code);

ALTER TABLE policy ADD CONSTRAINT pk_policy PRIMARY KEY (policy_id);
ALTER TABLE policy ADD CONSTRAINT uq_policy_number UNIQUE (policy_number);
ALTER TABLE policy ADD CONSTRAINT ck_policy_status CHECK (status IN ('ACTIVE','LAPSED','CANCELLED'));
ALTER TABLE policy ADD CONSTRAINT fk_policy_customer FOREIGN KEY (customer_id) REFERENCES customer (customer_id);
ALTER TABLE policy ADD CONSTRAINT fk_policy_coverage FOREIGN KEY (coverage_code) REFERENCES ref_coverage_type (coverage_code);

ALTER TABLE claim ADD CONSTRAINT pk_claim PRIMARY KEY (claim_id);
ALTER TABLE claim ADD CONSTRAINT uq_claim_reference UNIQUE (claim_reference);
ALTER TABLE claim ADD CONSTRAINT fk_claim_policy FOREIGN KEY (policy_id) REFERENCES policy (policy_id);
ALTER TABLE claim ADD CONSTRAINT fk_claim_status FOREIGN KEY (status_code) REFERENCES ref_claim_status (status_code);

PROMPT === Creating indexes ===

CREATE INDEX ix_policy_customer ON policy (customer_id);
CREATE INDEX ix_claim_policy ON claim (policy_id);

PROMPT === Creating views ===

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

PROMPT === Creating sequence ===

CREATE SEQUENCE seq_claim_reference START WITH 1000 INCREMENT BY 1 NOCACHE;

PROMPT === Creating functions ===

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

PROMPT === Creating procedures ===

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

PROMPT === Creating package ===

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

PROMPT === Creating trigger ===

CREATE OR REPLACE TRIGGER trg_policy_updated_at
BEFORE UPDATE ON policy
FOR EACH ROW
BEGIN
  :NEW.updated_at := SYSTIMESTAMP;
END trg_policy_updated_at;
/

PROMPT === Row counts ===

SELECT 'REF_COUNTRY' AS table_name, COUNT(*) AS row_count FROM ref_country
UNION ALL SELECT 'REF_CLAIM_STATUS',  COUNT(*) FROM ref_claim_status
UNION ALL SELECT 'REF_COVERAGE_TYPE', COUNT(*) FROM ref_coverage_type
UNION ALL SELECT 'REF_PREMIUM_BAND',  COUNT(*) FROM ref_premium_band
UNION ALL SELECT 'CFG_SETTING',       COUNT(*) FROM cfg_setting
UNION ALL SELECT 'CUSTOMER',          COUNT(*) FROM customer
UNION ALL SELECT 'POLICY',            COUNT(*) FROM policy
UNION ALL SELECT 'CLAIM',             COUNT(*) FROM claim;

PROMPT === Done. Test schema DEMO_INSURANCE_TEST created. ===
