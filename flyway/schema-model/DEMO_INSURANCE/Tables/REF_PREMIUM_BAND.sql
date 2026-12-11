CREATE TABLE demo_insurance.ref_premium_band (
  coverage_code VARCHAR2(20 BYTE) NOT NULL,
  min_age NUMBER(3) NOT NULL,
  max_age NUMBER(3) NOT NULL,
  rate_factor NUMBER(4,2) NOT NULL,
  CONSTRAINT fk_premium_band_coverage FOREIGN KEY (coverage_code) REFERENCES demo_insurance.ref_coverage_type (coverage_code)
);
COMMENT ON TABLE demo_insurance.ref_premium_band IS 'Static data with NO primary key. Age bands that scale the base premium.';