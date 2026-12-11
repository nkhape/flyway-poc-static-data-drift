CREATE OR REPLACE TRIGGER demo_insurance.trg_policy_updated_at
BEFORE UPDATE ON demo_insurance.policy
FOR EACH ROW
BEGIN
  :NEW.updated_at := SYSTIMESTAMP;
END trg_policy_updated_at;
/