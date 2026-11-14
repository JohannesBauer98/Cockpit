# Securities

`State` contains drafts and presentation operations that can run without a window. `Views` contains SwiftUI presentation. Shared components live in DesignSystem.

Mac and iPhone manual quote editors use
`AppPresentation/Securities/PriceEditOperations.swift`. The latest quote is independent
from history. Changing a historical date with an existing price requires
explicit replacement confirmation.
 Both platforms use the same note
mutation and validate the resulting PP XML before saving an edited note.
The split preview uses the existing `PortfolioCore.previewStockSplit`.
