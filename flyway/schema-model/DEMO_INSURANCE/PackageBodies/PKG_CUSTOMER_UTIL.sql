CREATE OR REPLACE PACKAGE BODY demo_insurance.pkg_customer_util AS

  FUNCTION full_name (p_customer_id IN NUMBER) RETURN VARCHAR2 IS
    v_name VARCHAR2(100);
  BEGIN
    SELECT first_name || ' ' || last_name
    INTO   v_name
    FROM   customer
    WHERE  customer_id = p_customer_id;
    RETURN v_name;
  END full_name;

  FUNCTION age_in_years (p_customer_id IN NUMBER) RETURN NUMBER IS
    v_dob DATE;
  BEGIN
    SELECT date_of_birth
    INTO   v_dob
    FROM   customer
    WHERE  customer_id = p_customer_id;
    RETURN TRUNC(MONTHS_BETWEEN(SYSDATE, v_dob) / 12);
  END age_in_years;

END pkg_customer_util;
/