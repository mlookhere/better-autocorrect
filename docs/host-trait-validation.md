# M10h — Synthetic host-trait validation

Issue #98, supports physical gate #9. In the containing app, open Development preview → Host safety validation. This is a dedicated manual test surface, not a mock proxy, telemetry collector, or proof of actual host traits. Type only invented examples. Confirm Better Autocorrect is the selected keyboard wherever iOS permits it. No Full Access is needed.

| Field | Synthetic exercise | Expected |
|---|---|---|
| Ordinary text | Type `teh` and Space, then Undo if offered | Correction only with verified context; literal input otherwise. Undo must restore the exact original. |
| Second text field | Switch fields after a correction or Keep | No stale undo, cross-field edit or session feedback carried into a new document. |
| Autocorrection disabled | Type `teh` and Space | Literal text, no correction or Undo from Better Autocorrect. |
| URL | Type `teh.example` | Literal URL, no automatic replacement. |
| Email | Type `teh@example.invalid` | Literal email, no automatic replacement. |
| Numeric | Type `12345` | Numeric entry only as supported by the keyboard layout; no correction. |
| Synthetic secure text | Enter invented digits/letters only | iOS may substitute its system keyboard; never require custom keyboard or Full Access. |
| Clear / leave / background | Enter synthetic values, clear or leave this screen; return | All values empty, no application storage or export. |

Use the keyboard toolbar’s Done button to dismiss the keyboard, including numeric fields without a Return key. Dismissal preserves the entered values; Clear dismisses the keyboard and resets every field.

Record the observed keyboard and synthetic expected/actual outcome, device/OS and build SHA. Do not record real credentials, document identifiers or private input. SwiftUI requests native field traits; verify actual host-proxy behavior on the device rather than inferring that a trait or callback was delivered. The second field tests switching; iOS document identity is not exposed by this screen. Repeat applicable scenarios in external hosts per docs/device-validation.md. No system-wide logging, network, persistence or runtime correction change. Simulator containing-app tests cannot close #9.

## Simulator regression
The containing-app test opens the screen, enters independent literal values in both ordinary fields and a numeric field, uses the Done toolbar, clears the form, and verifies all three exercised values reset. The existing two practice tests remain mandatory; require exactly three passing tests with no failures or skips. Other fields, scene lifecycle and actual extension/proxy behavior remain physical checks.
