# DesignSystem

Use the [UI component catalog](../../../../docs/contributing/ui-components.md)
to choose a card header, selection popover, or editor before adding another
layout or control style.

Shared presentation components, editor hosts and reusable reporting adapters. Depend only on AppContracts, AppInterface and the portfolio libraries; never import a Feature target. Keep Core financial algorithms independent of presentation. Editor implementations live in separate files.

`Components/GuidanceHighlight.swift` provides a layout-neutral outline for guided help. Set the active `guidanceTarget` environment value and mark an existing control with `guidanceTarget(_:)`. Supply an adjacent textual instruction; the decoration never handles input or exposes financial content.
