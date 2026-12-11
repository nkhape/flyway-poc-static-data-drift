CREATE TABLE demo_insurance.ref_country (
  country_code VARCHAR2(2 BYTE) NOT NULL,
  country_name VARCHAR2(60 BYTE) NOT NULL,
  region VARCHAR2(30 BYTE) NOT NULL,
  is_active CHAR DEFAULT 'Y' NOT NULL CONSTRAINT ck_ref_country_active CHECK (is_active IN ('Y','N')),
  CONSTRAINT pk_ref_country PRIMARY KEY (country_code)
);
COMMENT ON TABLE demo_insurance.ref_country IS 'Static data. Countries where policies can be sold.';