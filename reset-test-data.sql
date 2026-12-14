-- Reset test data to clean baseline
SET SERVEROUTPUT ON
WHENEVER SQLERROR EXIT FAILURE

-- Connect as DEMO_INSURANCE user
ALTER SESSION SET CURRENT_SCHEMA = demo_insurance;

PROMPT === Cleaning up test data ===

-- Remove test rows added by test scripts
DELETE FROM ref_country WHERE country_code = 'XX';
DELETE FROM ref_claim_status WHERE status_code = 'CLOSED_TEST';

-- Restore values to baseline
UPDATE ref_coverage_type
  SET base_annual_premium = 350,
      internal_notes = NULL,
      last_modified_date = SYSDATE
  WHERE coverage_code = 'HOME_BLDG';

UPDATE cfg_setting
  SET setting_value = 'smtp.example.com'
  WHERE setting_key = 'SMTP_HOST' AND setting_scope = 'ENVIRONMENT';

COMMIT;

PROMPT === Test data cleanup complete ===
PROMPT === Verifying baseline ===

SELECT 'REF_COUNTRY rows: ' || COUNT(*) FROM ref_country;
SELECT 'REF_CLAIM_STATUS rows: ' || COUNT(*) FROM ref_claim_status;
SELECT 'HOME_BLDG premium: ' || base_annual_premium FROM ref_coverage_type WHERE coverage_code = 'HOME_BLDG';

COMMIT;
PROMPT === Ready for testing ===
