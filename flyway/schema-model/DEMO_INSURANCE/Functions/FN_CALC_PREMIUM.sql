CREATE OR REPLACE FUNCTION demo_insurance.fn_calc_premium (
  p_coverage_code IN VARCHAR2,
  p_age           IN NUMBER
) RETURN NUMBER
IS
  v_base    ref_coverage_type.base_annual_premium%TYPE;
  v_factor  ref_premium_band.rate_factor%TYPE;
BEGIN
  SELECT base_annual_premium
  INTO   v_base
  FROM   ref_coverage_type
  WHERE  coverage_code = p_coverage_code;

  BEGIN
    SELECT rate_factor
    INTO   v_factor
    FROM   ref_premium_band
    WHERE  coverage_code = p_coverage_code
    AND    p_age BETWEEN min_age AND max_age;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      v_factor := 1;
  END;

  RETURN ROUND(v_base * v_factor, 2);
END fn_calc_premium;
/