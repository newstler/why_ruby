# Projects view on the community front page

Status: approved and implemented. Items marked **(my call)** were filled in by the agent and not discussed.

## Intent

The front page of Ruby Community shows people. Add a second view of the same page that shows what they build: every project in the database, personal and contributed. The site is about the community, so the map stays about people.

## Switching

- A **Show Projects** button sits above the noun in the headline ("developers").
- In the projects view the button reads **Show Developers**.
- The projects view lives at `/projects` on rubycommunity.org, and at `/community/projects` in development **(my call)**.
- "Open to work" filters people only: the projects view has no such toggle and ignores it.
- Switching keeps the location, company and map area filters, and resets the sort, since the two views sort by different things **(my call)**.

## What is listed

- Visible, unarchived personal projects of public members.
- Contributed repositories that already count on profiles: Ruby, available, not a fork, at least one star, and not hidden by that contributor.
- One card per GitHub repository. A repository that is both is listed once.
- A project its owner has hidden stays out, even if other members contributed to it **(my call)**.

About 8,500 projects in the local database on 2026-12-30.

## Page

Same layout as the people view: map, headline with a count, sort menu, three, two or one columns, infinite scroll, and the "other parts of the country" section when filtering by city.

Cards follow the project cards on profiles: name, stars, today's gain, description, and the star chart where history exists. Contributed repositories show the owner in the name. Each card also shows the small avatars of the members who own or contribute to it, linking to their profiles **(my call: it keeps people visible in this view)**. A card shows eight and then "+N" **(my call)**. The owner of a member's project comes first, then people by merged pull requests in it.

## Sorting **(my call)**

| Sort | Order |
|---|---|
| Trending today (default) | stars gained since yesterday, then stars |
| Top stars | repository stars |
| Most contributors | members who own or contributed to it, then stars |
| Recently updated | the later of last push and last merge by a member |
| A–Z | repository name |

## Map

Pins are people, as now, limited to those with at least one listed project. Clicking a pin opens the profile. Moving or zooming the map lists the projects that someone in view owns or contributes to. A project with no located member appears only when no location or map filter is set (about 7% of projects).

We only know contributors who are members, so a project's places are our members' places.

## Star history for contributed repositories **(my call)**

There is none today. The nightly update starts recording one snapshot per contributed repository per day. Until two nights have passed they have no gain, and their charts fill in from the first night.

## Approaches for the map

| Approach | Trade-off | Decision |
|---|---|---|
| Pins are people | Map stays as it is; a pin does not show one project's reach | **Chosen** |
| Pins are projects, one at each contributor's location | About 9,700 pins, repeated projects, cluster numbers stop counting projects | No |
| One pin per project at a single location | Wrong for projects with people in several countries | No |

## Not in scope

Project pages of our own, searching projects, contributors who are not members, non-Ruby repositories.

## Left to the builder

How the two sources are combined and paged, keeping the page fast at this size. All new text goes through i18n.
