-- ============================================================================
-- 00_create_user.sql
-- Creates the schema owner for the demo database.
--
-- Run this ONCE as a privileged user (for example SYSTEM or an admin account),
-- connected to a pluggable database (PDB), not the CDB root.
-- In SQL Developer: open this file and press F5 (Run Script).
--
-- In Oracle, a "schema" is simply a user that owns objects, so we create a user.
-- Change the password before using this anywhere other than a throwaway demo.
-- ============================================================================

CREATE USER demo_insurance IDENTIFIED BY "ChangeMe_Demo_123"
  DEFAULT TABLESPACE users
  QUOTA UNLIMITED ON users;

GRANT CREATE SESSION   TO demo_insurance;
GRANT CREATE TABLE     TO demo_insurance;
GRANT CREATE VIEW      TO demo_insurance;
GRANT CREATE SEQUENCE  TO demo_insurance;
GRANT CREATE PROCEDURE TO demo_insurance;
GRANT CREATE TRIGGER   TO demo_insurance;

-- Note: Flyway itself may need additional privileges (for example to read the
-- data dictionary, or to create the schema history table). Grant those to the
-- user Flyway connects as. See the README.
