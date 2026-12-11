CREATE OR REPLACE FORCE VIEW demo_insurance.v_open_claim (claim_reference,policy_number,status_name,incident_date,claimed_amount) AS
SELECT cl.claim_reference,
       p.policy_number,
       s.status_name,
       cl.incident_date,
       cl.claimed_amount
FROM   claim cl
JOIN   policy p           ON p.policy_id   = cl.policy_id
JOIN   ref_claim_status s ON s.status_code = cl.status_code
WHERE  s.is_final = 'N';