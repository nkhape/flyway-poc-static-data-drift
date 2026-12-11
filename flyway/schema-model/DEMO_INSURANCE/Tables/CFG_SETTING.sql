CREATE TABLE demo_insurance.cfg_setting (
  setting_key VARCHAR2(60 BYTE) NOT NULL,
  setting_value VARCHAR2(200 BYTE),
  setting_scope VARCHAR2(12 BYTE) NOT NULL CONSTRAINT ck_cfg_setting_scope CHECK (setting_scope IN ('GLOBAL','ENVIRONMENT')),
  description VARCHAR2(200 BYTE),
  CONSTRAINT pk_cfg_setting PRIMARY KEY (setting_key)
);
COMMENT ON TABLE demo_insurance.cfg_setting IS 'Static data. GLOBAL rows should match everywhere. ENVIRONMENT rows differ by design, so filter them out (row filter).';