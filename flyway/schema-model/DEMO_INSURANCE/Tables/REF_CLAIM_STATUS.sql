CREATE TABLE demo_insurance.ref_claim_status (
  status_code VARCHAR2(10 BYTE) NOT NULL,
  status_name VARCHAR2(40 BYTE) NOT NULL,
  is_final CHAR DEFAULT 'N' NOT NULL CONSTRAINT ck_ref_claim_status_final CHECK (is_final IN ('Y','N')),
  CONSTRAINT pk_ref_claim_status PRIMARY KEY (status_code)
);
COMMENT ON TABLE demo_insurance.ref_claim_status IS 'Static data. The lifecycle states of a claim.';