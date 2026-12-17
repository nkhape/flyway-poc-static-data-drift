# Drift scenario results

- Run: 20261217-115931
- Repo commit: 42bc0f8 on branch poc/real-history
- Result: 6 of 6 scenarios matched the expectation

Exit codes: 0 = no drift, 1 = drift, 2 = error.

| # | Tag | Schema | Expected | Actual | Result | Check | Data rows (Table:Change) | Scenario |
|---|-----|--------|----------|--------|--------|-------|--------------------------|----------|
| 1 | poc-v3.9.0 | TARGET_V3_9_0 | 1 | 1 | DRIFT | MATCH | REF_COUNTRY:Delete | Planted drift: extra row XX in the database (expect REF_COUNTRY:Delete) |
| 2 | poc-v4.0.0 | TARGET_V4_0_0 | 1 | 1 | DRIFT | MATCH | CFG_SETTING:Add | Planted drift: ENVIRONMENT_BANNER missing in the database (expect CFG_SETTING:Add) |
| 3 | poc-v4.1.0 | TARGET_V4_1_0 | 1 | 1 | DRIFT | MATCH | REF_COVERAGE_TYPE:Edit | Planted drift: HOME_BLDG premium 360 instead of 350 (expect REF_COVERAGE_TYPE:Edit) |
| 4 | poc-v4.2.0 | TARGET_V4_2_0 | 0 | 0 | CLEAN | MATCH |  | Clean baseline: must report no drift |
| 5 | poc-v4.0.0 | TARGET_V3_9_0 | 1 | 1 | DRIFT | MATCH | REF_CLAIM_STATUS:Add|REF_COVERAGE_TYPE:Add|REF_COUNTRY:Edit | WRONG PAIRING on purpose: 3.9.0 database against the 4.0.0 tag, must show drift |
| 6 | poc-v3.9.0 | TARGET_V4_2_0 | 1 | 1 | DRIFT | MATCH | CFG_SETTING:Delete|REF_CLAIM_STATUS:Delete|REF_COUNTRY:Delete|REF_COVERAGE_TYPE:Delete | WRONG PAIRING on purpose: 4.2.0 database against the 3.9.0 tag, must show drift |

## Row-level detail of the drift found

### 1. poc-v3.9.0 vs TARGET_V3_9_0

```
   Table REF_COUNTRY   columns: COUNTRY_CODE, COUNTRY_NAME, REGION, IS_ACTIVE
     EXTRA in database   : XX, Testland, Other, Y
```

### 2. poc-v4.0.0 vs TARGET_V4_0_0

```
   Table CFG_SETTING   columns: SETTING_KEY, SETTING_VALUE, SETTING_SCOPE, DESCRIPTION
     MISSING in database : ENVIRONMENT_BANNER, DEV ENVIRONMENT, ENVIRONMENT, Text shown in the application header
```

### 3. poc-v4.1.0 vs TARGET_V4_1_0

```
   Table REF_COVERAGE_TYPE   columns: COVERAGE_CODE, COVERAGE_NAME, DESCRIPTION, BASE_ANNUAL_PREMIUM, IS_ACTIVE
     VALUE DIFFERS (HOME_BLDG)
         git      : HOME_BLDG, Home buildings, Structure of the property, 350, Y
         database : HOME_BLDG, Home buildings, Structure of the property, 360, Y
```

### 5. poc-v4.0.0 vs TARGET_V3_9_0

```
   Table REF_COUNTRY   columns: COUNTRY_CODE, COUNTRY_NAME, REGION, IS_ACTIVE
     MISSING in database : BE, Belgium, Western Europe, Y
     MISSING in database : GR, Greece, Southern Europe, Y
     EXTRA in database   : XX, Testland, Other, Y
   Table REF_CLAIM_STATUS   columns: STATUS_CODE, STATUS_NAME, IS_FINAL
     MISSING in database : CLOSED, Closed, Y
   Table REF_COVERAGE_TYPE   columns: COVERAGE_CODE, COVERAGE_NAME, DESCRIPTION, BASE_ANNUAL_PREMIUM, IS_ACTIVE
     MISSING in database : HEALTH_BASIC, Basic health, Supplementary private health cover, 1200, Y
     MISSING in database : LIFE_TERM, Term life, Fixed sum paid on death within the term, 240, Y
```

### 6. poc-v3.9.0 vs TARGET_V4_2_0

```
   Table REF_CLAIM_STATUS   columns: STATUS_CODE, STATUS_NAME, IS_FINAL
     EXTRA in database   : CLOSED, Closed, Y
   Table REF_COVERAGE_TYPE   columns: COVERAGE_CODE, COVERAGE_NAME, DESCRIPTION, BASE_ANNUAL_PREMIUM, IS_ACTIVE
     EXTRA in database   : HEALTH_BASIC, Basic health, Supplementary private health cover, 1200, Y
     EXTRA in database   : LIFE_TERM, Term life, Fixed sum paid on death within the term, 240, Y
     EXTRA in database   : PET_BASIC, Pet basic, Vet fees for dogs and cats, 160, N
   Table CFG_SETTING   columns: SETTING_KEY, SETTING_VALUE, SETTING_SCOPE, DESCRIPTION
     EXTRA in database   : LOG_LEVEL, DEBUG, ENVIRONMENT, Application logging level
   Table REF_COUNTRY   columns: COUNTRY_CODE, COUNTRY_NAME, REGION, IS_ACTIVE
     EXTRA in database   : BE, Belgium, Western Europe, Y
     EXTRA in database   : CH, Switzerland, Central Europe, Y
     EXTRA in database   : ES, Spain, Southern Europe, Y
     EXTRA in database   : GR, Greece, Southern Europe, Y
     EXTRA in database   : IE, Ireland, Western Europe, Y
```
