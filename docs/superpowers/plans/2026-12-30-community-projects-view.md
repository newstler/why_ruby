# Community Projects View Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use checkbox (`- [x]`) syntax.

**Goal:** A projects view of the Ruby Community front page, with the same map, filters and layout as the people view.

**Architecture:** `CommunityProject` combines `projects` and counted contributed repositories in one SQL query, filtered by a `User` relation (the same one that filters people). `ProjectsController` and `UsersController` share the people filtering and the page header. Map pins stay people.

**Spec:** `docs/superpowers/specs/2026-12-30-community-projects-view-design.md`

## Global Constraints

- TDD with Minitest and fixtures. Baseline: 480 runs, 0 failures.
- All new text through i18n. UUIDv7 string keys. No service objects.
- No commits unless the user asks.

## Review Focus

- One repository in different letter case in the two sources → one card.
- Hidden by owner, hidden contribution, private member → not listed / not shown on the card.
- `page`, `sort`, `dir` junk in the URL → default page, no error.
- Map area crossing the date line → same result as the people view.
- A project with no star history or one snapshot → no gain, no error.

### Task 1: Star history for contributed repositories

**Files:** migration `create_repository_star_snapshots`; `app/models/repository_star_snapshot.rb`; modify `contributed_repository.rb`, `user/contribution_syncable.rb`; test `test/models/repository_star_snapshot_test.rb`.

**Produces:** `RepositoryStarSnapshot.record!(on: Date.current)`, `.histories(repositories) -> {repository_id => [[date, stars]]}`.

- [x] Tests: records one row per countable repository; second run same day updates, no duplicate; deletes rows older than `StarSnapshot::HISTORY_WINDOW`; nightly `update_contributions!` records, single-user run does not.
- [x] Implement, migrate, tests pass.

### Task 2: `CommunityProject`

**Files:** `app/models/community_project.rb`; test `test/models/community_project_test.rb`.

**Produces:**
- `CommunityProject.page(people: User.visible, except: [], sort: "trending", dir: "desc", page: 1, per: 20)` → Kaminari array of `CommunityProject` (`name`, `owner` (nil for a member's own project), `url`, `description`, `stars`, `history`, `members`; `gained` is derived from `history`)
- `CommunityProject.keys(people:)` → keys of every project of those people
- `CommunityProject.member_ids` → Set of user ids with a listed project
- `CommunityProject::SORTS = %w[trending stars contributors recent az]`

- [x] Tests: merge and case; hidden/archived/private/hidden contribution; own-login repository; `people:` filter; `except:`; each sort and direction; members; gained.
- [x] Implement: CTE `entries` (own UNION ALL contributed) grouped by `LOWER(url)`; trending joins latest-two-snapshot gains; records for the page loaded in bulk.

### Task 3: Page, routes, switch, infinite scroll

**Files:** `config/routes.rb`; `app/controllers/concerns/community_filtering.rb`; `users_controller.rb`; `projects_controller.rb`; `application_helper`; `views/community/_map`, `_header`, `_cta`; `views/users/_community_sort`, `index(.turbo_stream)`; `views/projects/index(.turbo_stream)`, `_card`, `_section`, `_pagination`, `_sort_menu`, `_other_country`; `config/locales/en.yml`; test `test/controllers/projects_controller_test.rb`.

- [x] Tests: `/community/projects` lists cards; "Show Developers" there and "Show Projects" on `/community` (signed in and out) keeping filters and dropping sort; filters; city filter shows other-country section; turbo_stream page 2; junk params.
- [x] Implement; full suite passes.

### Task 4: Map

**Files:** `users/map_data_controller.rb`, `community_map_controller.js`; test `test/controllers/users_map_data_test.rb`.

- [x] Tests: `has_projects` true/false per person.
- [x] Implement `view` and `contentUrl` values; fit the map to `@bounds` on load.

### Task 5: Verify

- [x] Suite, rubocop, brakeman, `i18n-tasks missing/unused`, timing on the development database, browser check of both views, one fresh reviewer.
