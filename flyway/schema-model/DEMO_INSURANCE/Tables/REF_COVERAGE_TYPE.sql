CREATE TABLE demo_insurance.ref_coverage_type (
  coverage_code VARCHAR2(20 BYTE) NOT NULL,
  coverage_name VARCHAR2(60 BYTE) NOT NULL,
  description VARCHAR2(200 BYTE),
  base_annual_premium NUMBER(10,2) NOT NULL,
  is_active CHAR DEFAULT 'Y' NOT NULL CONSTRAINT ck_ref_coverage_active CHECK (is_active IN ('Y','N')),
  last_modified_by VARCHAR2(30 BYTE),
  last_modified_date DATE,
  internal_notes VARCHAR2(200 BYTE),
  CONSTRAINT pk_ref_coverage_type PRIMARY KEY (coverage_code)
);
COMMENT ON TABLE demo_insurance.ref_coverage_type IS 'Static data. Products on offer. Audit columns and internal notes are candidates for a vertical (column) filter.';