# Contributions to other people's projects

Status: waiting for approval. Items marked **(my call)** were filled in by the agent and not discussed.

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

| Rating | Sorted by | Tie-break |
|---|---|---|
| Default | stars gained today + contribution points today | personal stars + all-time points |
| Contributions, all time | all-time points | personal stars **(my call)** |
| Contributions, today | points today | all-time points **(my call)** |

- "Points today" uses PRs merged in the 24 hours before the nightly update, with the same formula.
- The default replaces the current "Trending today" default. Other existing sorts stay. **(my call)**
- Personal stars and points weigh the same. On current data the totals are close (103,657 stars, about 106,000 points), and contributions make up 36% of the top 20's combined score.
- The user tile shows points next to stars, so the order can be read. **(my call)**

## Profile page

A **Contributions** tab next to Projects, with a count of repositories. It lists every counted repository, ordered by points: name (linked to GitHub), description, stars, "N of M merged PRs" and points. The profile header shows the total points next to stars **(my call)**. Users with no counted repositories see no tab. All text goes through i18n.

## History for charts

One row per user per day, alongside the existing `star_snapshots`: date, personal stars, contribution points, points that day, merged PRs, contributed repositories. **(my call: a per-user table; `star_snapshots` is the only history table today and it is per project)**

Charts are not part of this work. History starts on the day this ships.

## Data

- Store each counted merged PR once (user, repository, number, merge time). This makes repeated or overlapping fetches safe. Today that is about 44,500 rows across 3,800 repositories.
- Store each repository once: stars, total merged PRs, language, description.
- Store the computed totals on the user for sorting.

## Updating

- **First time per user:** fetch their whole PR history in a background job, never during sign-in. GitHub search returns at most 1,000 results per query, so heavy users are split by date range. This took under an hour for 444 users.
- **Nightly:** fetch PRs merged since each user's last successful fetch, then refresh repository stars and totals. The PR fetch measured 45 requests and under 3 minutes for 444 users. Refreshing 3,800 repositories adds about 130 requests (estimate).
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

Charts, hiding individual contributions, line counts, non-Ruby repositories, anti-spam rules.
