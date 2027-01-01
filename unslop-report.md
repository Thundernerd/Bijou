# Unslop pass on Bijou (Android TV)

Skill: [heydamir/unslop](https://github.com/heydamir/unslop) at `86c7e48`, by Damir Sokolovsky ([@heydamir](https://x.com/heydamir)), CC BY 4.0. Written for React/HTML/CSS and translated here to Flutter.
Screens: Home, title details, My List, Settings. Judged from emulator screenshots at 1920x1080 and from the code a TV renders.

## Verdict: light slop

The TV layer (`lib/widgets/tv.dart`, `lib/core/tv_theme.dart`) is already designed: one accent, an 8/12 radius system, TV Material sizes, artwork as the only rich thing on screen. By the skill's own rule that means polish mode: fix only what the audit found, keep the palette, layout and brand, and leave bigger ideas as suggestions.

## Audit

| # | Sign | Where |
| --- | --- | --- |
| 1 | Radial colour wash behind content (orange to violet) | Settings, top right: `VyseColors.haze` through `PageGlow` |
| 2 | Coloured glow | My List progress lines, search box while typing, pick dialog, empty state |
| 3 | Headings at 800 to 900 | My List title, profile name, season number, episode title, pick dialog |
| 4 | Uppercase tracked labels | `CONTINUE WATCHING` / `TRENDING` in the "If you like" menu, `EPISODE 03`, `EPISODES 1–12`; tracking alone on `S01 · E03` and "Tonight, watch" |
| 5 | Italic and quote marks for emphasis | Tagline on the details page |
| 6 | Decoration that says nothing | Ghost "03" over the episode still, already written beside it |
| 7 | One button out of the set | "Mark watched" is a square-cornered 38px box between 40px pills |
| 8 | Accent on things that are not the focus, selection or progress | "If you like" picker has an amber outline at rest, episode code, all ten rank tags |
| 9 | Boxed badge for plain meta | `Movie` on the Home hero, at 10.5px; the details page writes it as plain text |
| 10 | Off-grid spacing: 3, 5, 6, 7, 10, 14, 18, 22, 26, 34 | All four screens, most visible in Settings and the details header |
| 11 | Same thing, two sizes | Meta line mixes 12, 13 and 14; poster radius 9 in My List and 12 everywhere else |
| 12 | Full stops on one-line captions | Settings tab blurbs |

## Direction

- **Product.** Bijou finds, saves and plays films and series from your own sources, for someone on a sofa with a remote.
- **Character.** Dim, warm, unhurried.
- **World.** A small neighbourhood cinema, which is what a bijou is: house lights down, one lit sign, a ticket stub (already the logo).
- **Moments.** The film's own artwork: the Home backdrop and the episode still. Nothing else competes with it.
- **Signature.** The amber light. It marks where the remote is, and how far you have watched or what is next. It is taken off everything else.

## What changed, by pass

1. **Spacing.** The audited one-off values in these screens moved to the 4px grid (details header, episode panel, My List tiles and toolbar, Settings rows and sections). Settings rows and sections now share one 16px inset; they were 18 and 22.
2. **Colour.** The orange and violet wash is gone on TV. Glows are gone from progress lines, the episode timeline, the search box, the pick dialog and the empty state. The "If you like" picker is neutral at rest, and rank tags use the dark tag My List already had. Amber stays for focus, selection, progress and "Next" badges.
3. **Icons.** Rating stars are 16 with a 4 gap. Settings row icons are 24 like the tab icons, and turn white rather than amber under focus.
4. **Copy.** Settings captions lost their full stops. The tagline lost its added quote marks. `CONTINUE WATCHING`, `TRENDING`, `EPISODE 03` and `EPISODES 1–12` are sentence case.
5. **Type.** On what a TV draws in these screens' main views, 700 to 900 became 600, with no tracking on small labels and no italic. The rating, year and type on the Home hero match the details page at 14; the type was 10.5.
6. **Layout.** Nothing moved. Same sections, same order, same focus order.
7. **Details.** "Mark watched" and "Mark all watched" are now the same TV pill as Play and Save. My List posters use the 12 radius of every other TV card. The `Movie` box is plain text.
8. **Visuals.** The ghost "03" over the episode still is gone. Nothing was added or generated.
9. **Motion.** Two overshoot curves became ease-out.

## Where TV won over the skill

- **Focus.** The skill removes glows, `hover:scale` and neon borders. The amber focus ring, its glow and the 1.05 to 1.1 focus growth all stay: from a sofa they are the cursor.
- **Weights.** The skill prefers 400 to 500. Titles and buttons stay at 600, because thin light-on-dark text breaks up at a distance.
- **Sizes.** Its 12 to 13px meta, 16 to 18px icons and 32 to 36px rows suit a desk. TV keeps 12px as the floor, 20 to 24 icons and 40px or taller controls.
- **Pills.** "Not everything is a pill" loses to TV Material's pill buttons, which show focus by filling.
- **Hero.** "One primary, one secondary action" is not applied. Home and details keep their extra buttons, since a remote has no hover or right-click to hide them behind.
- **Grid.** Two values miss the ideal on purpose. The episode panel gap is 28 and the Settings chevron gap 8, because the first attempt (32 and 12) wrapped text and pushed the episode code off screen.

## Not applicable

The web scripts and story video, image generation, RTL and CJK rules, landing-page and hero-scene rules, chart and stat-card rules, `dir`/`lang`, Tailwind transitions, mobile stacking, and swapping the font (Roboto is the TV system face).

## Left as suggestions

- The surfaces and secondary text are navy and lavender. The skill would make them near-grey, but they are the app's default theme, and polish mode keeps the palette. The app's "solid" style already does this.
- `settingsDanger` and the scheme's error red are two nearly identical reds.
- The logo's ticket stub could become the signature shape, for example on rank tags.
- Settings sub-pages and their dialogs, the phone and desktop layouts, and the anime details page still have 700 to 800 weights.

## Checks

- `flutter analyze` on the changed files: no errors or warnings, 13 deprecation infos.
- 188 focused tests passed (not the full suite), and 34 of them were rerun after the last fixes.
- Compared on the emulator with the same remote path and focus. The pick dialog was only looked at after the change. The empty My List, the "If you like" menu, the search box while typing and "Mark all watched" were not looked at on the emulator.
- Shared widgets changed, so Movies, TV Shows, Anime, Discover, Search, phone and desktop are affected too. None of those were looked at.
