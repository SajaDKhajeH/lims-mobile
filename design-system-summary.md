# Student Portal (React) — Design System Summary

## 1. Color Palette

| Role | Hex |
|---|---|
| **Primary color** (buttons, header, links, active state) | **`#009EAA`** |
| Primary hover | `#00909B` |
| Primary press | `#007079` |
| Primary disabled | `#009EAA` with an opacity of 0.5 |
| **Page background color** | **`#FFFFFF`** |
| Tinted page background (e.g. top of page container) | `#E6F5F7` |
| **Surface / card color** | **`#FFFFFF`** (with a `1px` border of `#E9EAEB`) |
| Disabled surface | `#F5F5F5` |

Primary scale:

| 50 | 100 | 200 | 300 | 400 | 500 | 600 | 700 | 800 | 900 |
|---|---|---|---|---|---|---|---|---|---|
| `#E6F5F7` | `#B0E1E5` | `#8AD2D8` | `#54BEC6` | `#33B1BB` | `#009EAA` | `#00909B` | `#007079` | `#00575E` | `#004247` |

Text colors: heading `#181D27`, secondary `#535862`, tertiary `#A4A7AE`.

Status colors: error `#DC3545` (texts and input borders `#C8303F`), success `#38CB89`, warning `#FFC107`, info `#00A0D0`.

## 2. Dark Mode / Light Mode

**Light only.** The portal does not support a dark theme. There is no `prefers-color-scheme`, `data-theme` or `.dark` handling, and the PWA `theme_color` is `#ffffff`.

## 3. Persian Font

**IRANYekan X with Persian digits** (`IRANYekanXFaNum`, weights 100–900).

- Registered as `IranYekan` in `src/assets/styles/font.scss` and applied to all elements, body and buttons.
- The document is `<html lang="fa" dir="rtl">`, so the whole portal is RTL.

The app uses Vazirmatn instead (open licence). IRANYekan X is a commercial font and this repository is public.

## 4. Component Style

The portal has two libraries. **`@ui-kit/components`** (SCSS, CSS variables) is behind most pages and the login page in use, and is
the model for the app. `@uikit/core` (Radix UI, vaul) is behind the new `/auth/*` pages, which are not released; its buttons have a
radius of 12px, for example. Both set variables with the same names; `@ui-kit/components` wins.

Source: `@ui-kit/components` 0.67.8, and the computed styles of the login page on stage (2026-12-28).

### Buttons (`medium`, the default)

Height 40px, side padding 16px, radius 8px, text 14px / 500, gap between two buttons 8px.

| State | Primary | Secondary | Text |
|---|---|---|---|
| Normal | `#009EAA`, white text | white, text and 1px border `#009EAA` | text `#009EAA` |
| Hover | `#00909B` | background `#E6F5F7` | text `#00909B`, background `#E6F5F7` |
| Pressed | `#007079` | background `#B0E1E5` | text `#007079`, background `#B0E1E5` |
| Disabled | opacity 0.5 | opacity 0.5 | opacity 0.5 |
| Loading | normal color, four blinking dots of 4px instead of the text | the same | the same |

### Inputs (`large`)

Height 48px, radius 12px, padding 8px 16px, text 14px / 28px. Border 1px `#A4A7AE`, invalid `#C8303F`, disabled `#D5D7DA`; no
change on focus. Placeholder `#757575` (the browser's default). Error text 12px `#C8303F`.

### Other

| Element | Style |
|---|---|
| Tabs | 14px / 500 `#414651`; active 600 `#009EAA` with a 1px line below |
| Card | radius 16px, border 1px `#E9EAEB` |
| Dialog | radius 20px, padding 24px, backdrop black 30% |
| Bottom sheet | radius 28px, handle 32 x 4px `#79747E`, backdrop black 40% |
| Toast | radius 12px, padding 16px, text 16px; background, icon, text: info `#E6F6FA` `#00A0D0` `#005872`, success `#EBFAF3` `#33B97D` `#1F704B`, error `#FCEBEC` `#C8303F` `#791D26` |
| Logo on the login page | 80px tile `#E6F5F7`, radius 25px, logo 48px |
| Titles | 18px / 32px / 600 and 16px / 28px / 500 |
| Loading | LIMS wordmark 136 x 48px; the dot moves 0 to 5 to 0 units (of 24) in 1.5 s, ease-in-out |

The app shows its messages at the bottom, the portal its toasts at the top.
