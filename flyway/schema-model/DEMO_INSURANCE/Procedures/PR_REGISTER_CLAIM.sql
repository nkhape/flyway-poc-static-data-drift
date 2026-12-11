CREATE OR REPLACE PROCEDURE demo_insurance.pr_register_claim (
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