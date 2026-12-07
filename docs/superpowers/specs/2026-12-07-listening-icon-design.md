# Menu bar icon: steam while automatic listening is on

Date: 2026-12-07. Status: waits for approval.

## Intent

The human wants to see from the menu bar that automatic listening is on, so they can launch an agent without starting a timer first.

## Goals

- The icon shows whether automatic listening is on, in every state: at rest, timer running, no limit, held by leases.
- The marker never hides the tea level.

## Non-goals

- No marker for "a lease holds the Mac awake now". The cup already fills.
- No colour: menu bar icons stay template images.

## Approaches (picked: A)

- **A. Thin steam (picked by the human):** two wisps in the 4 px free above the cup; the cup does not change. The human compared A to the others at real size on the canvas "TeaShot – icône écoute auto".
- B. Steam with a cup reduced by 15 %: more legible steam, but a smaller cup in every state.
- C. Badge dot at the top right: generic, reads as a notification.
- D. Listening arcs at the top right.

## Design

- `CupGlyph.image(level:listening:)` draws the cup as today. With `listening`, it also strokes two wisps, at line width 1.1, inside the 18 × 18 pt image: `M6.4 3.2 C5.5 2.4 7.3 1.4 6.4 0.4` and `M9.6 3.2 C8.7 2.4 10.5 1.4 9.6 0.4` (flipped coordinates, as the cup).
- `StatusItemController.updateButton` passes `model.settings.listensForLeases`. The observation tracking already re-renders the button when the setting changes.
- VoiceOver: the button label adds "automatic listening on" after the status while listening is on. New string in English, French, Italian and Spanish. (Designer's call.)
- The README screenshots stay as they are. (Designer's call.)

## Left to the builder

- The test: an image with `listening` has opaque pixels in the top 4 pt; one without has none.
