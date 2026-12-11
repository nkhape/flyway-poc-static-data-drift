-- ============================================================================
-- 99_drop_user.sql
-- Removes the demo schema and everything in it, so you can start again.
-- Run as the same privileged user that ran 00_create_user.sql.
-- Disconnect any sessions logged in as DEMO_INSURANCE first.
-- ============================================================================

DROP USER demo_insurance CASCADE;
