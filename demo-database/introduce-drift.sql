-- ============================================================================
-- introduce-drift.sql
-- Introduces various drift scenarios in DEMO_INSURANCE for testing detection
-- Run this as SYSTEM user connected to DEV1 PDB
-- ============================================================================

WHENEVER SQLERROR EXIT FAILURE
SET DEFINE OFF
SET SERVEROUTPUT ON

ALTER SESSION SET CURRENT_SCHEMA = demo_insurance;

PROMPT === Drift scenario 1: An extra row in REF_COUNTRY ===
INSERT INTO ref_country VALUES ('XX', 'Testland', 'Other', 'Y');
COMMIT;

SELECT COUNT(*) AS ref_country_rows FROM ref_country;
