SET DEFINE OFF

CREATE SEQUENCE target_v4_1_0.seq_claim_reference NOCACHE;

COMMENT ON TABLE target_v4_1_0.cfg_setting IS 'Static data. GLOBAL rows should match everywhere. ENVIRONMENT rows differ by design, so filter them out (row filter).';

COMMENT ON TABLE target_v4_1_0.ref_coverage_type IS 'Static data. Products on offer. Audit columns and internal notes are candidates for a vertical (column) filter.';

COMMENT ON TABLE target_v4_1_0.ref_country IS 'Static data. Countries where policies can be sold.';

COMMENT ON TABLE target_v4_1_0.customer IS 'Transactional data. People who hold policies. All sample people are fictional.';

COMMENT ON TABLE target_v4_1_0."POLICY" IS 'Transactional data. One row per policy sold.';

COMMENT ON TABLE target_v4_1_0.ref_claim_status IS 'Static data. The lifecycle states of a claim.';

COMMENT ON TABLE target_v4_1_0.claim IS 'Transactional data. Claims made against policies.';

COMMENT ON TABLE target_v4_1_0.ref_premium_band IS 'Static data with NO primary key. Age bands that scale the base premium.';

CREATE OR REPLACE FUNCTION target_v4_1_0.fn_calc_premium (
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

CREATE OR REPLACE PROCEDURE target_v4_1_0.pr_register_claim (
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

CREATE OR REPLACE PACKAGE target_v4_1_0.pkg_customer_util AS
  FUNCTION full_name (p_customer_id IN NUMBER) RETURN VARCHAR2;
  FUNCTION age_in_years (p_customer_id IN NUMBER) RETURN NUMBER;
END pkg_customer_util;

/

CREATE OR REPLACE PACKAGE BODY target_v4_1_0.pkg_customer_util AS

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

CREATE OR REPLACE FORCE VIEW target_v4_1_0.v_active_policy (policy_number,customer_name,coverage_name,annual_premium,end_date) AS
SELECT p.policy_number,
       c.first_name || ' ' || c.last_name AS customer_name,
       ct.coverage_name,
       p.annual_premium,
       p.end_date
FROM   policy p
JOIN   customer c           ON c.customer_id    = p.customer_id
JOIN   ref_coverage_type ct ON ct.coverage_code = p.coverage_code
WHERE  p.status = 'ACTIVE';

CREATE OR REPLACE FORCE VIEW target_v4_1_0.v_open_claim (claim_reference,policy_number,status_name,incident_date,claimed_amount) AS
SELECT cl.claim_reference,
       p.policy_number,
       s.status_name,
       cl.incident_date,
       cl.claimed_amount
FROM   claim cl
JOIN   policy p           ON p.policy_id   = cl.policy_id
JOIN   ref_claim_status s ON s.status_code = cl.status_code
WHERE  s.is_final = 'N';

CREATE OR REPLACE TRIGGER target_v4_1_0.trg_policy_updated_at
BEFORE UPDATE ON target_v4_1_0.policy
FOR EACH ROW
BEGIN
  :NEW.updated_at := SYSTIMESTAMP;
END trg_policy_updated_at;

/


DECLARE

  null_value CHAR(1) := NULL;

  statement CHAR(137);

BEGIN

  statement := 'UPDATE target_v4_1_0.ref_coverage_type SET coverage_name=:0, description=:1, base_annual_premium=:2, is_active=:3 WHERE coverage_code=:w0';

  EXECUTE IMMEDIATE statement USING 'Home buildings', 'Structure of the property', 350, 'Y', 'HOME_BLDG';

END;

/

COMMIT;

