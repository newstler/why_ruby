# Contributions to other people's projects

Status: approved and implemented. Items marked **(my call)** were filled in by the agent and not discussed.

## Intent

The community ranking sorts by personal stars. People who contribute a lot to public projects but own few of them have asked for a fairer ranking. This adds a contribution score, shows the projects behind it on the profile, and keeps a history for later charts.

## Score

For each repository:

    points = repository stars × (user's merged PRs / all merged PRs in the repository)

A user's contribution score is the sum over repositories. No weighting by lines or size.

A repository counts when all of these hold:

- public, with at least 1 star
- primary language Ruby **(my call: matches how stars are counted today)**
- not under the user's own login (those are personal projects)

Organisation repositories count, including organisations the user owns. The share of stars already limits what they can give.

Only merged pull requests count. Direct commits do not.

## Ratings on the community page

People see one number: stars. It is the stars on their own projects plus their contribution points, and the green bubble is both gains added together. Points are never shown under their own name, because they are a share of stars and looked like a PR count when shown apart. Since 2026-12-30 the community card shows that one total, and tells own from contributed stars only by colour on its daily chart.

| Rating | Sorted by | Tie-break |
|---|---|---|
| Default | stars gained today + contribution points today | total stars |
| Top creators (added 2026-12-30) | stars on own projects | total stars |
| Most projects (was "Top projects"; own projects only since 2026-12-30) | own projects, the number the card shows | total stars |
| Top contributors (fifth in the menu, after the two trending sorts, Top creators and Most projects) | total stars | |
| Contributions, all time | all-time points | personal stars **(my call)** |
| Contributions, today | points today | all-time points **(my call)** |

- "Most trending" (added 2026-12-30, second in the menu) sorts by the number of days a person led "Trending today": each day since gains were first recorded goes to whoever earned the most stars, own plus contributed, with the larger total winning a tie. The nightly update recounts every day, so past contributed points are valued at today's repository stars.
- "Points today" uses PRs merged in the 24 hours before the nightly update, with the same formula.
- A user's totals are rounded to whole stars when stored.
- The default replaces the current "Trending today" default. The posts, comments and stars sorts are removed; stars duplicated Top contributors.
- The user card shows own projects and contributed projects, as icons with counts, either side of a bar, as wide on every card, that splits by those two counts.

## Profile page

A **Contributions** tab next to Projects, with a count of repositories. It lists every counted repository, ordered by points: name (linked to GitHub), description, repository stars, a PR icon with "N of M merged PRs", and the user's share as a greyed-out star with a whole number. The profile header shows total stars. Users with no counted repositories see no tab. All text goes through i18n.

## Hiding (added 2026-12-30)

The profile owner can hide a contributed repository, as they can hide a project. It leaves the public profile and no longer counts toward stars, merged PRs or repositories, and stays hidden through nightly updates.

## History for charts

One row per user per day, alongside the existing `star_snapshots`: date, personal stars, contribution points, points that day (kept apart here so charts can split them), merged PRs, contributed repositories. **(my call: a per-user table; `star_snapshots` is the only history table today and it is per project)**

Charts are not part of this work. History starts on the day this ships.

## Data

- Store every merged PR in somebody else's public repository once (user, repository, number, merge time) and apply the counting rules when scoring. This makes repeated or overlapping fetches safe, and a repository that starts to qualify needs no refetch. A full fetch stored 81,688 PRs across 7,848 repositories.
- Store each repository once: stars, total merged PRs, language, description.
- Store the computed totals on the user for sorting.

## Updating

- **First time per user:** fetch their whole PR history in a background job, never during sign-in. GitHub search returns at most 1,000 results per query, so heavy users are split by date range. A full run for 449 users, including repository totals, took 42 minutes.
- **Nightly:** fetch PRs merged since each user's last successful fetch, then refresh repository stars and totals: Ruby and new repositories every night (about 3,800), the others once a week. Refreshing every repository every night measured about 11 minutes for the whole run (about 80 of GitHub's 5,000 hourly points); the weekly split was added after that and has not been timed.
- A failed fetch keeps the previous data and is retried the next night from the same point.
- A repository that becomes private or disappears stops counting.
- Uses the same API token as the nightly GitHub sync.

## Approaches

| Approach | Trade-off | Decision |
|---|---|---|
| Separate sort only, default unchanged | Small, but most visitors never see it | No |
| Combined default plus separate sorts | Fixes the complaint; some users with many stars move down | **Chosen** |
| Rank only recent activity | Lively, but drops long-time contributors | No |

For the score: line counts (by share of repository lines, or by PR size) were tried on real data and dropped. Repository line totals are expensive or unavailable for large projects, and size weighting changed places only slightly at the weight discussed. A same-day share of a repository was dropped because one small PR in a quiet project earned all its stars.

## Known limits, accepted

- A day's ranking can be won by many small merged PRs.
- Work committed without a pull request is not counted, including in projects that merge that way.
- A tiny change and a large one count the same.

## Not in scope

Charts, line counts, non-Ruby repositories, anti-spam rules.
