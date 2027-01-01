# deslop-ui audit: Home, title page, My List, Settings

Skill: `gwevans/skills` `deslop-ui`, commit 0215c2b. Judged on a 1080p Android TV build. "Fixed" means changed on
this branch; "kept" says why not.

## Text

| Violation | Where | Result |
|---|---|---|
| Facts joined with ` · ` | title page meta line, backdrop cards, Continue watching, "If you like" menu, My List badges and rows, the picker, episode order menu, Settings account rows | Fixed: spacing instead (`facts()` in `core/format.dart`, or a `Wrap`) |
| My List totals shown twice, under the title and on the filter tabs | `library/my_list_toolbar.dart` | Fixed: text removed. The empty line stays: a project test holds My List's rows level with Movies, TV Shows and Anime, and the skill puts project rules first |
| Percent watched shown twice, in the badge and as the progress bar | `library/my_list_badge.dart` | Fixed: badge keeps the episode only |
| Section tab named again by the heading under it (Cast / Starring, Trailers / 5 videos, More like this / Picked from what fans of this also watch) | `details/details_page.dart` | Fixed on a TV: headings removed (elsewhere the header also holds the mouse's paging arrows) |
| Franchise heading explains itself ("The Avengers · 6 films, in release order") | `details/details_page.dart` | Fixed: the series' name only; the cards are numbered |
| Runtime, and "Status: Released" beside the release date, repeated in Details | `details/details_sections.dart` | Fixed: removed (other statuses stay) |
| "S1:E3 Episode 3" says the number twice | `home/continue_watching.dart` | Fixed: generic names dropped |
| Settings blurb on the row, then again on the page it opens; page name as a heading twice | `profile/profile_page.dart`, `profile/settings/settings_kit.dart`, `appearance_tab.dart`, `playback_tab.dart` | Fixed: said once, on the row |
| Over-explained sublabels | Settings: Home and Navigation | Fixed: cut or shortened |
| Email in the Settings header and again under Account | `profile/profile_page.dart` | Fixed: only under Account |
| Eyebrow in spaced accent type ("S01 · E04") over the episode title, "EPISODES 1–24" | `details/episode_explorer.dart`, `episode_timeline.dart` | Fixed: the episode joins the facts under the title; sentence case |
| Zero-padded numbers (season "01", "E04", ghost "04" on the still) | `details/episode_explorer.dart`, `episode_season_controls.dart` | Fixed: plain numbers, ghost number removed |
| All caps ("CONTINUE WATCHING", "TRENDING", "TOP 10") | `home/home_page.dart`, `widgets/media_rows.dart` | Fixed: sentence case; the Top 10 tag repeated the row's title and is gone |
| Cute copy ("Hot right now", "Series everyone is watching", "Anime picks", "All-time greats", "Can't decide?", "Tonight, watch", "Spin again") | Home rows, My List picker | Fixed: Trending, Popular series, Popular anime, Top rated, Pick for me, Your pick, Pick again |
| Two words for one thing: Films / Movies; the same feed as "Hot right now" and "TRENDING" | Home, title page, My List | Fixed on Home, the title page and My List; Settings descriptions still say "film" |
| Jargon: "TMDB default" on the episode order button | `details/episode_season_controls.dart` | Fixed: "Default episode order" |

## Less UI

| Violation | Where | Result |
|---|---|---|
| Coloured left bar on the selected season | `details/episode_season_controls.dart` | Fixed: removed; solid against outlined numerals already says it |
| Badge for plain metadata (Movie, PG-13) | `widgets/hero_info.dart`, `details/details_header.dart` | Fixed: plain text |
| Colour without meaning: rank tags and the "If you like" button in the accent, which is also the focus ring's colour | `widgets/media_rows.dart`, `home/home_page.dart` | Fixed: neutral |
| Glow behind Settings and behind the whole app | `profile/profile_page.dart`, `shell/shell.dart` | Fixed: the page's removed, the app's off on a TV |
| Glows and gradients: progress bars, timeline, picker, select bar, empty My List | `library/my_list_*`, `details/episode_timeline.dart` | Fixed |
| Nested borders: bordered card, dividers, bordered segments | `profile/settings/settings_kit.dart`, `profile/panel_kit.dart` | Fixed: card borders removed |
| A rule over every cell of Details, a divider beside the seasons, a rule over Home's footer | `details/*`, `home/home_page.dart` | Fixed: spacing |
| Low-value data: vote count, "added 3 d ago" | title page, My List rows | Fixed: removed |
| Decorative illustration on an empty My List; decorative accent icon on Settings pages | `library/my_list_page.dart`, `settings_kit.dart` | Fixed |
| Heart on Save, bookmark for My List in the rail | `details/details_actions.dart` | Fixed: bookmark on both |

## Layout

| Violation | Where | Result |
|---|---|---|
| Mark watched differs from its siblings in height, corner and type size | `widgets/watched_marks.dart` | Fixed on a TV: the same button |
| Tabs and timeline numbers change weight when selected, so neighbours shift | `widgets/tv.dart`, `details/episode_timeline.dart` | Fixed: one weight |
| Settings segments grow a check when selected | `widgets/m3.dart` | Kept, see TV conflicts |

## Behaviour and consistency

No fixes needed: one primary button per view, whole rows are the target, one skeleton per row, no nested modals,
components are shared. The app's own TV rules (one filled button only under focus) already cover the rest.

## TV conflicts, TV behaviour kept

- "Hold OK for more" and the spotlight's key hints are secondary text the skill would put in a tooltip. A tooltip
  needs a pointer, and nothing else tells a remote user about them.
- Descriptions on Settings rows stay for the same reason.
- The amber focus ring is a border, a glow and a colour. It is the only thing that shows where the remote is.
- The check on a selected Settings segment moves its neighbours, but the fill alone is hard to tell apart at 3 m.
- Scrims over artwork are gradients. Titles are unreadable without them.
- "Save" does not become "Add to My List": a wider button wraps the row and Down no longer reaches the tabs.

## Skipped as not applicable

- Tabs and filters in the URL: there is no address bar.
- OS scrollbars, hover cues and narrow widths: one fixed 960x540 dp viewport, focus instead of hover.
- 14-inch laptop fold: read as the 1080p first screen.
- Charts, HTML input labels, placeholder metrics, sparkle and emoji icons, monospace: none on these screens.
- Three options in a design tool: skipped as instructed.

## Left alone

- The tagline is a slogan, but it is the film's own data.
- "TV Shows" in the rail against "Series" elsewhere: the rail and Discover are out of scope.
- Account opens a list with a single row. Flattening it changes the structure.
- Row titles from addons can hold ` · `: that is the addon's own text.
- Branches drawn only on phones and desktops (gradient chips, My List's blurred header, the accent bar beside row
  titles) break the same rules but could not be checked here.
