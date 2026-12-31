# Contributions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Score merged pull requests into other people's Ruby repositories, show them on profiles and in the community ranking, and keep daily history.

**Architecture:** Three new tables (repositories, merged PRs, daily snapshots) plus cached totals on `users`. Two `User` concerns: `Contributing` (scoring, snapshots, no network) and `ContributionSyncable` (GitHub GraphQL). A thin nightly job drives them.

**Tech Stack:** Rails 8.2, SQLite, SolidQueue, Minitest + WebMock.

**Spec:** `docs/superpowers/specs/2026-12-29-contributions-design.md`

## Global Constraints

- `points = stars × (user's merged PRs / all merged PRs in the repository)`, capped at the stars.
- Counted repository: public, stars ≥ 1, primary language Ruby, not a fork, not under the user's own login. Archived counts.
- "Today" = PRs merged in the 24 hours before the update.
- Default order: stars gained today + points today; tie: personal stars + all-time points. Weight 1:1.
- UUIDv7 string primary keys (`default: -> { "uuid7()" }`). All new UI text in `config/locales/en.yml`.
- No service objects. Jobs are thin delegators.

## Review Focus

- A failed or partial GitHub response → previous PRs and `contributions_synced_at` stay; the next run starts from the same point.
- Overlapping or repeated fetches → no duplicate PRs.
- A repository with 0 total merged PRs, or a user count above the total → 0 points / capped at stars, never an error.
- More than 1,000 results for one user → the date range is split.
- A profile with contributions but no projects, posts or comments → the Contributions tab shows and is selected.

---

### Task 1: Tables, models, scoring

**Files:** `db/migrate/20261229150000_create_contributions.rb`, `db/schema.rb`, `app/models/{contributed_repository,merged_pull_request,contribution_snapshot}.rb`, `app/models/concerns/user/contributing.rb`, `app/models/user.rb`, `test/fixtures/{contributed_repositories,merged_pull_requests}.yml`, `test/models/concerns/user/contributing_test.rb`

**Produces:**
- `contributed_repositories(github_id:string uniq, name_with_owner, description, language, stars:int, merged_prs_count:int, fork:bool, available:bool, refreshed_at)`
- `merged_pull_requests(user_id, contributed_repository_id, number:int, merged_at)` unique on the three ids/number
- `contribution_snapshots(user_id, recorded_on, stars, score:float, score_today:float, merged_prs_count, repos_count)` unique `(user_id, recorded_on)`
- `users.contribution_score:float`, `contribution_score_today:float`, `contributed_repos_count:int` (all default 0, not null), `contributions_synced_at`
- `ContributedRepository.countable`, `#url`, `#points_for(count) → Float`
- `User#contributions → [User::Contributing::Contribution(repository, merged_count, points)]` by points desc
- `User#recalculate_contributions!(now: Time.current)`, `User#record_contribution_snapshot!`

- [ ] Write failing tests: points = stars × share; own-login, non-Ruby, fork, unavailable and 0-star repositories excluded; 0 total → 0; share capped at 1; today counts only `merged_at >= now - 24.hours`; snapshot is one row per day and updates on a second call.
- [ ] Run `bin/rails test test/models/concerns/user/contributing_test.rb` → fails.
- [ ] Migrate, write models and concern. Run → passes.
- [ ] Commit.

### Task 2: GitHub sync

**Files:** `app/models/concerns/user/contribution_syncable.rb`, `app/models/concerns/user/github_syncable.rb` (add `variables:` to `github_graphql_request`), `test/models/concerns/user/contribution_syncable_test.rb`

**Consumes:** Task 1.
**Produces:** `User.sync_contributions!(users, api_token: nil, now: Time.current) → {updated:, failed:, errors:}`, `User.refresh_contributed_repositories!(api_token:, before:)`.

- [ ] Write failing WebMock tests: first sync stores repositories and PRs and sets `contributions_synced_at`; a second sync asks `merged:>=` (synced_at − 1 day) and adds no duplicates; an HTTP error leaves data and `synced_at`; `issueCount > 1000` splits the range; pagination follows `endCursor`; refresh updates stars/total and marks a `NOT_FOUND` or private repository unavailable; missing token changes nothing.
- [ ] Run → fails.
- [ ] Implement. Search query: `author:U is:pr is:merged is:public -user:U` with GraphQL variables. First sync per user, alone, range `2008-01-01..today`. Later syncs in batches of 10 aliases; a failed batch splits in half; a user with more pages is fetched alone. Refresh by `nodes(ids:)`, 50 at a time.
- [ ] Run → passes. Commit.

### Task 3: Job, schedule, sign-up

**Files:** `app/jobs/update_contributions_job.rb`, `config/recurring.yml`, `app/models/user.rb` (`from_omniauth`), `test/jobs/update_contributions_job_test.rb`

**Produces:** `UpdateContributionsJob.perform(user_id = nil)` → `User.update_contributions!(user_id)`: sync, refresh repositories (nightly only), recalculate and snapshot every synced user in scope.

- [ ] Failing tests: job recalculates and snapshots; a user whose fetch failed is still recalculated (stale "today" clears); sign-in of a never-synced user enqueues the job; a synced user does not.
- [ ] Implement; schedule `every day at 3am` in development and production. Run → passes. Commit.

### Task 4: Ranking, profile tab, tiles

**Files:** `app/controllers/users_controller.rb`, `app/views/users/{index,show,_user_tile,_profile_stars}.html.erb`, `app/views/users/{_contributions_panel,_contribution_tile}.html.erb`, `app/views/shared/_contribution_score.html.erb`, `app/assets/images/pull-request.svg`, `app/javascript/controllers/tabs_controller.js`, `config/locales/en.yml`, `test/controllers/users_controller_test.rb`

**Consumes:** `User#contributions`, the cached columns.

- [ ] Failing tests: default order puts today's points + gained stars first, ties by stars + points; `sort=contributions` and `sort=contributions_today` order correctly; profile shows the tab, each repository, "N of M merged PRs" and points; no tab without contributions.
- [ ] Implement sorts `contributions`, `contributions_today`; tab next to Projects; points next to stars in header and tiles (shown when they round to ≥ 1); tabs controller falls back to the first tab when there is no `projects` tab.
- [ ] Run → passes. `bundle exec i18n-tasks health`. Commit.

### Task 5: Verify and open the PR

- [ ] `bin/rails test`, `bin/rubocop`, `bin/brakeman --no-pager`, `bundle exec i18n-tasks health` all clean.
- [ ] Run a real sync on a copy of the development database (inside the gitignored worktree), check numbers and view a profile and the ranking in a browser.
- [ ] Fresh reviewer on the whole branch; fix findings.
- [ ] Push `contributions`, open the PR against `main`.
