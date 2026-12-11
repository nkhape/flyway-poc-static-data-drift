CREATE OR REPLACE FORCE VIEW demo_insurance.v_active_policy (policy_number,customer_name,coverage_name,annual_premium,end_date) AS
SELECT p.policy_number,
       c.first_name || ' ' || c.last_name AS customer_name,
       ct.coverage_name,
       p.annual_premium,
       p.end_date
FROM   policy p
JOIN   customer c           ON c.customer_id    = p.customer_id
JOIN   ref_coverage_type ct ON ct.coverage_code = p.coverage_code
WHERE  p.status = 'ACTIVE';