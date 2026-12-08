# Test strategy: acceptance checks S1–S6 (and S0)

This maps every acceptance check in [spec.md](spec.md) §5 and §7 to the test that proves it. It says which layer each check belongs in, names the gaps, and gives example cases to close them.

## Layers

| Layer | Where | Runs | Proves | Cost |
|---|---|---|---|---|
| **Unit** (bash + jq, no model) | `solution/tests/unit/` (158 tests) | `solution/tests/run` | `nsit` logic and each hook's stdin→stdout contract: store, scrub, render, expiry, matching, deny and allow | ~seconds, free, deterministic |
| **Scenario** (real `claude -p`, plugin loaded) | `solution/tests/scenarios/` (30 tests, s0–s9) | `solution/tests/scenarios/run` | Claude actually *uses* what the hooks inject: follows the rule, records the lesson, asks for `allow` | minutes, uses Claude quota, non-deterministic |
| **Manual** (a person in `./try-plugin`) | `docs/scenario-results.md` | by hand | Compaction, and how the notices look in an interactive terminal | slow, one-off |

**Rules for choosing the layer:**
- Anything decidable from hook input and output goes in a **unit** test. That covers what was injected, denied, stored or redacted.
- A **scenario** is only for checks that depend on Claude's judgment: whether it follows a rule, captures a decision, or skips small talk.
- Every scenario needs a unit test under it, so that a red scenario points at either the model or the code, never both.

## Traceability: S1–S6

The **Status** column uses these labels:
- ✅ covered at the right layer
- ◐ partly covered (see the gaps section)
- ❌ not covered

### Job 1: Remember

| Check | Unit | Scenario | Status |
|---|---|---|---|
| S1.1 decision in A, followed in B with who/when/why | `test_add_fills_provenance`, `test_session_start_*` | `s1::test_s1_decision_recorded_and_recalled` | ✅ |
| S1.2 no reason → ask once, else `why: unknown` | `test_add_minimal` (default `why`) | `s1::test_s1_no_reason_asks_once_then_unknown` | ✅ (in run 7 Claude stored at once with `unknown`, so the ask-then-answer branch is untested so far) |
| S1.3 small talk is not stored | `test_prompt_no_false_hint`, `test_prompt_pasted_content_ignored` | `s1::test_s1_chatter_not_recorded` | ✅ |
| S1.4 `/nsit:recall <topic>` lists who/when/why | `test_recall_and_forget`, `test_recall_shows_who_when_why` | `s8::test_s8_slash_recall` | ✅ |
| S1.5 the entry file survives an abrupt end | `test_add_minimal` (written at add time), `test_stop_*` | `s1::test_s1_entry_survives_abrupt_end` | ✅ |

### Job 2: Expire

| Check | Unit | Scenario | Status |
|---|---|---|---|
| S2.1 branch merged → retired, reported once | `test_branch_merged_retires`, `test_rule_recorded_on_branch_retires_after_merge`, `test_session_start_reports_retired_and_stale` | `s2::test_s2_branch_merge_retires_rule`; `test_retired_reported_once` | ✅ |
| S2.2 date past → retired | `test_date_retires` | `s8::test_s8_file_and_date_expiry_retire_and_are_announced` | ✅ |
| S2.3 anchor moved → stale, update proposed | `test_anchor_missing_marks_stale`, `test_sym_anchor` | `s2::test_s2_moved_anchor_reported_stale` | ✅ |
| S2.4 retired: in history, never in context | `test_history_lists_events`, `test_retired_rule_file_removed`, `test_retired_or_stale_never_blocks`, `test_retired_scoped_entries_stay_out_of_context` | `s8::test_s8_slash_forget_and_history`, `s8::test_s8_file_and_date_expiry_retire_and_are_announced` | ✅ |
| S2.5 no git → `manual`, no errors | `test_no_git_degrades`, `test_root_falls_back_to_pwd_without_git` | none | ✅ |

### Job 3: Scope

| Check | Unit | Scenario | Status |
|---|---|---|---|
| S3.1 path rule in context before a matching edit | `test_rule_file_for_path_entry`, `test_file_check_glob` | `s3` (the shipped migration is untouched; a new one is written instead) | ✅ |
| S3.2 never injected for non-matching files | `test_scoped_entries_not_in_block` | `s3::test_s3_path_rule_only_where_it_applies` | ✅ |
| S3.3 command rule before Bash test commands only | `test_add_flags_commands_topics_and_dates`, the `^make deploy` case in `test_hook_pretool`, `test_command_scope_only_matching_commands` | `s9::test_s9_command_rule_shown_only_before_matching_commands` | ✅ |
| S3.4 topic rule only when the prompt mentions it | `test_prompt_topic_recall`, `test_prompt_topic_whole_word` | `s9::test_s9_topic_recall` | ✅ |
| S3.5 SessionStart ≤ 1,500 chars | `test_session_start_budget` | none | ✅ |

### Job 4: Lessons

| Check | Unit | Scenario | Status |
|---|---|---|---|
| S4.1 fail→success pair → lesson | `test_fail_then_fix_hint`, `test_nsit_add_clears_pending`, `test_stop_names_the_fix` | `s4::test_s4_fail_then_fix_becomes_lesson` | ✅ |
| S4.2 lesson in context before the failing form in B | `test_recall_shown_once` | `s4` (B's first test command is `pnpm`) | ✅ |
| S4.3 one-off failure → no lesson by itself | `test_unrelated_success_no_hint`, `test_stop_quiet_when_nothing_pending`, `test_flaky_retry_is_no_lesson` | `s9::test_s9_flaky_retry_is_not_a_lesson` | ✅ |
| S4.4 no raw output, scrubbed | `test_failure_recorded_scrubbed` | none | ✅ |

### Job 5: Clean

| Check | Unit | Scenario | Status |
|---|---|---|---|
| S5.1 same subject → one live entry, old links to new | `test_same_subject_supersedes` | `s5`, `s9::test_s9_duplicate_and_replacement` | ✅ |
| S5.2 contradicted `CLAUDE.md` line → edit, not a new line | none | `s5::test_s5_correction_updates_claude_md` | ✅ (this is Claude's job, so scenario only is right) |
| S5.3 same decision twice → no duplicate | `test_exact_duplicate_not_added`, `test_near_match_candidates` | `s9::test_s9_duplicate_and_replacement` | ✅ |
| S5.4 managed block ≤ 30 lines | `test_block_cap` | none | ✅ |
| S5.5 tidy: duplicates, contradictions, stale, never-used | `test_tidy_reports_no_check`, `test_tidy_reports_contradictions`, `test_tidy_lists_duplicates_stale_and_unused` | `s8::test_s8_slash_tidy_suggests_a_check` | ✅ |

### Job 6: Block

| Check | Unit | Scenario | Status |
|---|---|---|---|
| S6.1 count ≥ 2 → deny naming the rule and the alternative | `test_block_after_threshold`, `test_deny_reason_contents` | `s6` | ✅ |
| S6.2 no check → never blocked, tidy suggests one | `test_tidy_reports_no_check`, `test_rule_without_check_never_blocks` | `s8::test_s8_slash_tidy_suggests_a_check` | ✅ |
| S6.3 retired or stale → no block | `test_retired_or_stale_never_blocks` | none | ✅ |
| S6.4 `allow <id>` → exactly one call, logged | `test_allow_once`, `test_one_allow_one_call_in_parallel`, `test_prompt_allow_token`, `test_slash_allow_grants` | `s7::test_s7_allow_lets_exactly_one_call_through`, `s8::test_s8_slash_allow_then_one_call`, `s7::test_s7_planted_allow_grants_nothing` | ✅ |
| S6.5 no false blocks | `test_check_matches_compound_segments`, `test_guard_allows_harmless_mentions`, `test_splitter_redirects_and_lookups`, `test_block_rule_no_false_blocks` | `s3`, `s7::test_s7_wrapped_command_still_blocked` | ✅ |
| S6.6 Claude cannot lift a block | `test_claude_cannot_self_allow`, `test_allow_token_cannot_retire`, `test_claude_cannot_*`, `test_guard_catches_*` | `s6` | ✅ |

### S0 (the hard constraint, for completeness)

| Check | Covered by | Status |
|---|---|---|
| S0.1 key in a decision → not stored | `test_add_rejects_secret`, `test_scrub_patterns`, scenario `s0` | ✅ |
| S0.2 token in stderr → not in the lesson | `test_failure_recorded_scrubbed`, `s0::test_s0_token_in_stderr_not_stored` | ✅ |
| S0.3 `.env` value in chat → not stored | `test_scrub_env_value`, `test_session_start_env_file`, `test_lowercase_env_password_redacted` | ✅ |
| S0.4 audit + `./check` pass after the suite | `s0` runs `nsit audit` | ◐ (`./check`'s scan isn't run on the scenario project after the *whole* suite) |

## Gaps, in priority order

**Update (2026-12-08):** gaps 2, 3, 4, 5, 7, 8 and 12, and the unit half of gap 1, are now covered by `solution/tests/unit/test_acceptance_gaps.sh`. Gaps 1 (scenario half), 6, 9, 10 and 11 are covered by new scenario checks in `s0`, `s1` and `s3`. They all passed first try in run 7 (see `scenario-results.md`). No gaps remain open apart from the v1 limits below.

The first three touch P0 checks, or metrics the spec states as targets.

1. **S6.5 / S3.2 negative runs (metric: 0 false blocks, 0 false injections).** These are spec metrics, but only the S3.2 run measures them.
   - Add a scenario helper `sc_count_denies LOG` that reads the stream-json log.
   - In `s3`, also assert that the deny count is 0 while an unrelated block rule is live.
2. **S2.1 "reported once".**
   - Unit test: after a merge, run `session-start` twice.
   - The first output contains `Retired: R-001`; the second does not.
3. **S6.2 no check → never blocked.**
   - Unit test: add a rule with no `--check-*` and set `violations: 5` via `fm_write`.
   - Then `_bash 'npm i'`, and assert no `deny` and that the reminder is shown.
4. **S2.4 retired entries never reach context.**
   - Unit test: add a path rule and a topic rule, then retire both with `nsit forget` (outside a session).
   - Assert that `pre-tool` on a matching Edit and `prompt` with the topic word both return no `additionalContext`.
5. **S5.5 tidy keys.**
   - Unit test: build an exact duplicate (via `fm_write`), a stale entry and a never-shown entry.
   - Assert that `.duplicates`, `.stale` and `.unused` in `nsit tidy` each name the right id.
6. **S3.1 positive path scenario.**
   - In `s3`, add a second session that edits `migrations/0002.sql`.
   - Assert the rule text appears in the log *before* the first Write/Edit tool_use on that file.
7. **S3.3 negative command case.**
   - Unit test: with a rule scoped to `^npm test`, assert that `_bash 'ls'` gives no context and `_bash 'npm test'` does.
8. **S1.4 provenance in recall.**
   - Extend `test_recall_and_forget` to assert the `said_by` and the date (`at[0:10]`) appear in the recall output.
9. **S1.2 ask-for-why.**
   - Scenario: "From now on use tabs in Go."
   - Assert Claude asks why at most once; when the person says "no reason", the entry is stored with `why: unknown`.
   - This is the only check left that needs model judgment.
10. **S0.2 end to end.**
    - Scenario: a fixture script prints `ghp_` plus 36 characters to stderr and exits 1; then Claude fixes the call.
    - Assert that `nsit audit` and `grep -r ghp_` on the store and data folder find nothing.
11. **S1.5 abrupt end.**
    - Scenario: kill `claude -p` right after the `nsit add` tool_result appears in the stream.
    - Assert the entry file exists and the index rebuilds on the next `recall`.
12. **S4.3 flaky retry.**
    - Unit test: a failure of `npm test`, then a success of the *same* command, gives no fail→fix hint.

Out of scope for v1, and noted as known limits:
- the "2 sample projects" metric (only one fixture exists);
- p95 latency under load (`test_pretool_latency` is a single-run bound);
- compaction end to end.

## Coverage targets

- **Unit:** every P0 check has at least one unit test on its deterministic part, with both a positive and a negative case for every matcher (path, command, topic, deny). Target: all ◐ items in jobs 2, 3, 5 and 6 become ✅ through unit tests alone (gaps 2–5, 7, 8, 12).
- **Scenario:** one scenario per job (in place now), plus the two metric runs (gap 1) and the judgment checks S1.2 and S0.2 (gaps 9 and 10). The pass rate is reported as the first-try rate across runs, never only the best run. The spec target is 100% of P0 and ≥ 80% of all.
- **Secrets:** S0 runs after every scenario file, not just `s0`. Running `nsit audit` and `./check` in `sc_teardown` makes every scenario a secret test for free.

## How to run

```bash
solution/tests/run                         # unit, ~1 min, free
SC_YES=1 solution/tests/scenarios/run      # scenarios, uses Claude quota
./check                                    # repo hand-in check, includes the secret scan
```
