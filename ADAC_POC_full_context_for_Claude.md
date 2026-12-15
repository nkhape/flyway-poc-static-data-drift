# ADAC POC: full context briefing

You are picking up work on a proof of concept (POC). A different Claude session helped plan and review it, and this file brings you up to speed. Read all of it before changing anything. Where this file says something was "not confirmed", treat it as unconfirmed.

---

## 1. Who is who

- **Nick Hape** (the user, Redgate). Has been asked to build the PowerShell part of the POC. He is still learning the details, so explain things plainly, do not assume he knows Flyway internals, and never overclaim results to him.
- **Alex Yates** (Redgate). Nick's colleague. Alex set up the Oracle test database and the Flyway project (with a filter file), and gave Nick the task. Alex is also the person Nick messaged on Slack to confirm the task. (Earlier in this project it was unclear whether "my colleague" and "Alex" were the same person. They are.)
- **ADAC** is the customer. Contacts on the original call included someone called Maximilian. ADAC runs Oracle databases and has an existing deployment process and a deployments (history) table.

## 2. What ADAC wants and the agreed design

ADAC wants to know whether the static data (reference tables) in their Oracle databases has drifted from what is in version control, using Flyway Enterprise.

Agreed after an earlier misunderstanding on the call:

- **Drift detection only.** Flyway will not deploy anything. ADAC's existing deployment pipeline stays as it is.
- **Git is the golden source.** There is no golden database. Reference data and table structure live in a Flyway project in Git, and target databases are compared against it.
- **Version matters.** A target database sits at a specific released version, not at the latest. To compare against the right version, take the git tag that the target database is on, check it out, and compare against that. ADAC's deployments table records a build number that looks like a git tag, plus a source branch. Alex noticed this. ADAC can query that table themselves, so the POC script simply takes the tag as a parameter and does not query the table.
- Maximilian said data can differ between releases (for example 4.0 versus 4.1), which is why the version has to match.
- Tables are small (under about 1,000 rows).
- **The deliverable is a script, not an Azure DevOps pipeline.** Inputs: a git tag (and maybe branch) and a target DB. It checks out that tag of the Flyway project, runs a comparison against the target, and says what differs.

Nick's Slack message to Alex stated this understanding and Alex replied "That's right."

## 3. Alex's Slack reply (key points, paraphrased)

- There is debate over whether the best implementation is `flyway check -drift`, `flyway diff`, or a data compare. Comparing them is part of the POC.
- To build the sample database: start the old SalesDemo VM, start Oracle, clone the repo, and run this from the repo root (password deliberately omitted):

  ```
  echo exit | sqlplus -L system/<password>@//localhost:1521/DEV1 @demo-database/create-demo-database.sql
  ```
  then open the Flyway project in Flyway Desktop.
- Alex said he should probably update the create-demo-database script so it also builds a handful of target databases.
- Then fake history can be built in the project: branches named after releases (e.g. "3.9.0", "4.0.0") and tags, with the various target databases representing different released versions in various states of drift.

## 4. The repo

https://github.com/nkhape/flyway-poc-static-data-drift

- An Oracle demo schema `DEMO_INSURANCE` with 8 tables, and a README listing drift scenarios (should be drift / should not be drift).
- A Flyway project containing a **schema model** (no migrations folder) and static data JSON for four tables: `REF_COUNTRY`, `REF_CLAIM_STATUS`, `REF_COVERAGE_TYPE` (with a column filter that excludes audit/notes columns), and `CFG_SETTING` (with a row filter that keeps only `SETTING_SCOPE = 'GLOBAL'`).
- `flyway.toml` originally defined only a `development` environment.
- `REF_PREMIUM_BAND` has no primary key and is deliberately not in the static data list. Static data comparison needs a primary key. This is a **known limitation that Alex and ADAC already understand. Do not present it as an open question and do not ask Alex about it.**
- `Filter.scpf` and `IgnoreRules.scpf` were referenced in the toml but not committed in the repo. (They may be created by Flyway Desktop. Unconfirmed.)

## 5. What has been built

`Test-StaticDataDrift.ps1`, a PowerShell script:

- Takes `-Tag` (required), `-TargetUrl`, `-Schema`, `-RepoPath`, `-ProjectSubfolder` (default `flyway`) and optionally `-Branch`.
- Checks that Flyway (Enterprise) and git are available, fetches tags, checks out the tag into a **temporary git worktree** (so the user's working copy is untouched), and runs `flyway diff` with `-diff.source=schemaModel` and `-diff.target=<environment>`, producing an artifact and a text report (`flyway diffText`).
- Credentials come only from environment variables `DRIFT_TARGET_USER` and `DRIFT_TARGET_PASSWORD`.
- Exit codes: 0 = no drift, 1 = drift, 2 = error.
- Current decision: **the tag alone selects the version.** The branch is at most an optional sanity check (warn if the tag is not on that branch). Reasons: a tag points at exactly one commit, so the branch adds nothing to the checkout. Things that would weaken this: tags being moved or reused, or the tag not being in the database repo.

Key finding already made: data drift was not detected until `checkTablesForData = true` was set in `flyway.toml` (it had been false). With this set, extra row, missing row and changed value scenarios are detected, and the filtered column and filtered row are correctly not reported. These were reported as 6/6 passing using a test script called `test-all-scenarios-clean.ps1`. **The reviewer has not seen that script or its raw output.** Ask for it or re-run it.

Flyway background (from Redgate docs, checked earlier):
- `flyway diff` compares a source (such as the schema model) with a target environment and writes a diff artifact; `diffText` renders it.
- `flyway check -drift` is designed around migrations-based projects (it compares the target with what migrations build). This project is schema-model only, so it may not apply. The one attempt reported "Invalid flag: -environments...", which may be a command mistake and does not prove the method is unusable. It needs a proper retry.

## 6. The main documentation file

`ADAC-POC-COMPLETE.md` is meant to be the **single source of truth**. Nick does not want a separate summary for Alex. Do **not** create `ADAC-POC-SUMMARY-FOR-ALEX.md` or `CORRECTIONS-APPLIED.md`; if they exist, fold anything useful into the main file and delete them.

The latest version reviewed (`ADAC-POC-COMPLETE_1.md`) already has: no real passwords, "production ready" toned down, a more honest method comparison, the primary key limitation stated plainly, scope creep removed, and Step 2 framed as POC work. It was reviewed *before* the follow-up below, so Step 2 was still only planned.

## 7. Remaining problems to fix in the document

1. **Exit code snippet is still wrong** in the "Integration" section: `$result = & .\Test-StaticDataDrift.ps1 ...; if ($result -eq 1)`. A script's exit code is in `$LASTEXITCODE`, not its output. Correct it:
   ```powershell
   & .\Test-StaticDataDrift.ps1 -Tag $tag -TargetUrl $url -Schema $schema -RepoPath $repo
   switch ($LASTEXITCODE) { 0 { 'No drift' } 1 { 'Drift found' } default { 'Error' } }
   ```
   Also remove the "In deployment pipeline" framing. Pipeline integration is out of scope.
2. **`check -drift` conclusion is overstated.** Record the exact command and output. Retry with correct arguments for a schema-model project. Only call it unsuitable if it still fails in a valid setup, and say what the output showed rather than asserting "requires migrations config".
3. **Data compare:** change "out of scope, requires separate tool setup" to "not tested yet" unless you try it.
4. **Remove leftover "production" language:** "Production-ready PowerShell script", "Main production script", "For ADAC Production Deployment", "Deploy Step 1 script to ADAC's pipeline for production use", "Production simulation", "Test against ADAC production reference tables". It is a POC on demo data.
5. **Contradictory closing steps:** remove "Integrate into deployment pipeline" and "Consider Step 2 ... later". Step 2 is current POC work.
6. **Step 2 appears twice** (a roadmap and a "Next Steps" section) and the two disagree about the drift in the v4.1.0 target (extra CFG_SETTING row versus changed value plus a filtered change). Merge into one description.
7. **Audience conflict:** the header says personal use only and the end says keep it private, but there are "For Alex" sections. Pick one audience and make the wording consistent.
8. Unverified claim: the default value of `checkTablesForData` should read "observed in this project" unless you verify it in the Flyway documentation.
9. Make the setup command consistent: the doc uses both `FREEPDB1` and `DEV1`.

## 8. Do the Step 2 work now (do not wait for Alex)

Treat multi-version testing as part of the POC.

**Run the tests that were only reasoned about:**
- `flyway check -drift` against this project, recording the exact command and output.
- The missing-row scenario (`DELETE FROM ref_claim_status WHERE status_code = 'CLOSED'`) against a target, then run the script, and record the result.

**Build the multi-version environment:**
- Git history: release branches (e.g. `release/3.9.0`, `release/4.0.0`, `release/4.1.0`) each with a tag (`v3.9.0`, `v4.0.0`, `v4.1.0`), with different static data JSON and a small schema change in 4.0.0. Each version builds on the previous one.
- Target databases or PDBs, each with a `DEMO_INSURANCE` schema:
  - target at 3.9.0 with drift (extra row and missing row)
  - target at 4.0.0, clean (expect exit code 0)
  - target at 4.1.0 with drift (changed value), plus a filtered change that must **not** be reported
- **Do not use differently named schemas in one database.** The schema model is for `DEMO_INSURANCE`, so renamed schemas would probably cause spurious differences. If a single database is unavoidable, first verify how Flyway maps schema names.
- Run the script for each tag/target pair and record exit code and report. Also test **wrong pairings** (for example tag v4.0.0 against the 3.9.0 target) to prove that checking out the correct version matters.
- Make sure each scenario starts from a clean database and say how that was done.

## 9. Decisions: do not ask Alex about these

Alex does not need to be asked about any of the following. Decide, document, and move on:

- Separate databases or PDBs (Alex already said he would build several target databases).
- Whether the branch is needed (tag selects the version; branch optional sanity check).
- Which versions and drift scenarios to use.
- Timelines.
- The primary key limitation (known).

There should be **no "open questions for Alex" list** in the document. If you hit a real technical blocker, report the exact command and output to Nick so he can raise it.

## 10. Ground rules

- **Do not invent results.** If something was not run, write "not tested".
- Keep scope to **drift detection only**: no deployments, dashboards, automatic remediation, or pipeline integration.
- **Credentials:** never write real passwords into any file or chat. Use environment variables or `<password>` placeholders. Run this against demo/synthetic data only. If it is ever pointed at real ADAC systems, check with Redgate Security first.
- One document: keep `ADAC-POC-COMPLETE.md` as the single source of truth.
- Be honest with Nick. He would rather hear "this part did not work" than see an inflated status.

## 11. Deliverables

1. An updated `ADAC-POC-COMPLETE.md` reflecting what is actually going on: what was built, the `checkTablesForData` finding, a method comparison table (what was run, what it caught, what it missed, verdict, with "not tested" where true), and a multi-version results table (tag, target, expected result, actual result).
2. The raw evidence saved in `drift-reports/` (exit codes and reports per scenario) and referenced from the document.
3. In your reply (not a new file), a short list of anything you could not confirm.

## 12. First things to do

1. Run these and show the output; fix whatever remains:
   ```powershell
   Select-String -Path *.md,*.sql,*.ps1,*.txt -Pattern 'Dr4g0nfly1','PRODUCTION READY','production-ready','secure_password' -CaseSensitive:$false
   Select-String -Path *.md -Pattern '\$result -eq'
   ```
   The first should return nothing and the second should find nothing once the exit code example is fixed.
2. Work through section 7, then section 8, then update the document.
