CREATE OR REPLACE PACKAGE demo_insurance.pkg_customer_util AS
  FUNCTION full_name (p_customer_id IN NUMBER) RETURN VARCHAR2;
  FUNCTION age_in_years (p_customer_id IN NUMBER) RETURN NUMBER;
END pkg_customer_util;
/