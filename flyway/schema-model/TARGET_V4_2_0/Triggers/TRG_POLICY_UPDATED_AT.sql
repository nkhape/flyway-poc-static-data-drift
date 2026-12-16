CREATE OR REPLACE TRIGGER TARGET_V4_2_0.trg_policy_updated_at
BEFORE UPDATE ON TARGET_V4_2_0.policy
FOR EACH ROW
BEGIN
  :NEW.updated_at := SYSTIMESTAMP;
END trg_policy_updated_at;
/