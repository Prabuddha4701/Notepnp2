# AGENTS.md
# Project UI/UX Design System — Kitty

These guidelines define the permanent UI/UX design identity for this Flutter application. Follow them whenever creating, modifying, or improving application screens and components.

# 1. Overall Design Identity

The application must follow a **Minimalist + Cute Ginger Cat + Premium Productivity** design philosophy.

The design should combine:
- Minimalist and elegant layouts.
- A cute, cartoonish ginger cat character called "Kitty".
- Warm, friendly visual elements.
- Smooth and delightful micro-animations.
- Professional productivity application aesthetics.

The application should feel like a premium productivity application with a friendly ginger cat companion.

IMPORTANT:
Do not make the application look like a children's game. Kitty is the application's visual identity, not a reason to make every component cartoonish.

Maintain a balance between minimalism and playful character design.

# 2. Visual Identity — Kitty

Kitty is a cartoonish ginger cat that acts as the application's mascot and companion.

## Character appearance

- Cute cartoon-style ginger/orange cat.
- Soft orange fur with slightly darker orange stripes.
- Cream or light-colored muzzle and belly.
- Large expressive eyes.
- Small pink nose.
- Rounded, friendly body proportions.
- Soft outlines and subtle shading.
- Consistent character proportions across all screens.

## Character personality

Kitty should feel:
- Friendly.
- Curious.
- Calm.
- Playful.
- Encouraging.
- Occasionally sleepy or mischievous.

Maintain the same character identity throughout the application. Do not generate completely different-looking cats for different screens.

## Character usage

Kitty can appear in:
- Welcome screens.
- Empty states.
- Loading screens.
- Successful actions.
- Error messages.
- Onboarding screens.
- Handwriting and note-taking experiences.
- Small decorative UI elements.

Avoid placing Kitty everywhere unnecessarily. Use it where it improves the user experience.

# 3. Color Palette

Use a warm, soft color palette inspired by ginger cats.

## Primary colors

- Primary Ginger: #E99545
- Deep Ginger: #C97532
- Soft Ginger: #F7D7B5
- Cream: #FFF8EF
- Warm White: #FFFFFF
- Dark Brown: #49382F

## Supporting colors

- Light Background: #FFFAF4
- Secondary Background: #F7F1E9
- Primary Text: #332B27
- Secondary Text: #887B70
- Border Color: #EDE4DA
- Success: #6FA783
- Error: #D97777

## Color guidelines

- Use ginger orange as the primary accent color.
- Use cream and warm white for backgrounds.
- Use dark brown for primary text.
- Avoid excessive saturated colors.
- Avoid using orange for every single component.
- Maintain sufficient text contrast.

Centralize all colors in Flutter theme definitions. Never repeatedly hardcode colors in individual widgets.

# 4. Typography

Use a modern, friendly and highly readable font.

Preferred font:
- Nunito or another clean, rounded sans-serif font.

Typography hierarchy:

- Large headings: Bold or ExtraBold.
- Section headings: SemiBold.
- Body text: Regular.
- Secondary descriptions: Regular with softer color.
- Buttons: Medium or SemiBold.

Maintain consistent font sizes and line spacing throughout the application.

Avoid excessively decorative fonts.

# 5. Layout and Component Design

Follow minimalist UI principles.

## General layout

- Use generous whitespace.
- Avoid unnecessary visual elements.
- Maintain consistent horizontal and vertical spacing.
- Use clear visual hierarchy.
- Avoid overcrowded screens.

## Cards

- Soft rounded corners.
- Subtle borders or shadows.
- Warm neutral backgrounds.
- Consistent internal padding.

## Buttons

- Rounded corners.
- Ginger-orange primary buttons.
- Soft neutral secondary buttons.
- Clear icons and labels.
- Subtle pressed-state animations.

## Input fields

- Clean and minimal appearance.
- Rounded corners.
- Soft borders.
- Clear focus states.
- Comfortable input spacing.

## Navigation

- Simple and intuitive navigation.
- Consistent iconography.
- Clear selected states.
- Avoid unnecessary navigation elements.

# 6. Kitty-Themed UI Components

Create reusable Kitty-themed components where appropriate.

Examples:

## KittyEmptyState

Display a cute Kitty illustration when a screen has no content.

Examples:
- No notes available.
- No search results.
- Empty notebook.
- No recent activity.

Include a short, friendly message and an appropriate action.

## KittyLoading

Create a subtle animated Kitty loading component.

Possible animations:
- Kitty blinking.
- Kitty sleeping and waking up.
- Kitty's tail moving.
- Kitty walking slowly.
- Kitty looking around curiously.

Avoid displaying a generic circular progress indicator everywhere when a Kitty loading animation would improve the experience.

## KittySuccess

Display Kitty with a happy expression when an operation succeeds.

Examples:
- Note saved.
- Handwriting converted successfully.
- Document created.
- Changes synchronized.

## KittyError

Display Kitty with a confused or concerned expression when something goes wrong.

Keep error messages clear and informative. The illustration must never replace the actual error explanation.

## KittyAssistant

Where appropriate, Kitty can appear as a small companion inside the application.

For example:
- A small floating Kitty character.
- A contextual hint.
- A friendly onboarding guide.

Do not implement a chatbot or AI assistant merely because this component exists.

# 7. Animation Guidelines

Animations are an important part of the application's identity.

All animations must be smooth, subtle and purposeful.

Preferred animation ideas:

- Kitty blinking naturally.
- Tail swaying gently.
- Kitty sleeping with subtle breathing movement.
- Kitty stretching.
- Kitty walking into an empty state.
- Kitty celebrating after successful actions.
- Small transitions when opening or closing panels.
