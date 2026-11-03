# Student Portal (React) — Design System Summary

## 1. Color Palette

| Role | Hex |
|---|---|
| **Primary color** (buttons, header, links, active state) | **`#009EAA`** |
| Primary hover | `#00909B` |
| Primary press | `#007079` |
| Primary disabled | `#8AD2D8` |
| **Page background color** | **`#FFFFFF`** |
| Tinted page background (e.g. top of page container) | `#E6F5F7` |
| **Surface / card color** | **`#FFFFFF`** (with a `1px` border of `#E9EAEB`) |
| Disabled surface | `#F5F5F5` |

Primary scale:

| 50 | 100 | 200 | 300 | 400 | 500 | 600 | 700 | 800 | 900 |
|---|---|---|---|---|---|---|---|---|---|
| `#E6F5F7` | `#B0E1E5` | `#8AD2D8` | `#54BEC6` | `#33B1BB` | `#009EAA` | `#00909B` | `#007079` | `#00575E` | `#004247` |

Text colors: heading `#181D27`, secondary `#535862`, tertiary `#A4A7AE`.

Status colors: error `#DC3545`, success `#38CB89`, warning `#FFC107`, info `#00A0D0`.

## 2. Dark Mode / Light Mode

**Light only.** The portal does not support a dark theme. There is no `prefers-color-scheme`, `data-theme` or `.dark` handling, and the PWA `theme_color` is `#ffffff`.

## 3. Persian Font

**IRANYekan X with Persian digits** (`IRANYekanXFaNum`, weights 100–900).

- Registered as `IranYekan` in `src/assets/styles/font.scss` and applied to all elements, body and buttons.
- The document is `<html lang="fa" dir="rtl">`, so the whole portal is RTL.

## 4. Component Style (UI Style)

**Library:** not MUI, Ant Design or Tailwind/Shadcn. The portal uses the in-house Novin System UIKit (`@uikit/core`), built on **Radix UI** primitives (and **vaul** for drawers) and styled with **SCSS Modules** and CSS variables.

**Border radius:**

| Element | Radius |
|---|---|
| Buttons | 12px |
| Fields / inputs | 12px |
| Tags | 16px |
| Cards | 20px |
| Mobile drawer | 32px on the open-edge corners |
| Dialog | No radius found in the dialog styles; confirm from Figma or the browser |

Buttons and dialogs are not pill-shaped. A fully round shape (`9999px`) is used only for small elements such as the drawer handle.

Radius scale: 2, 4, 8, 12, 16, 20, 24, 32, 40px and full.
