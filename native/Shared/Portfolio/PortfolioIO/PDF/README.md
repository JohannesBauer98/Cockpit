# PDF statement import

`PDFImport.swift` dispatches extracted statement text and owns shared parsing helpers. `PDFLayoutNormalization.swift` handles equivalent layouts. `Adapters/` groups provider-specific code by institution or shared statement family. `Adapters/LegacyBrokers` contains the shared fallback for Baader Bank, Scalable Capital, and Trade Republic.

The app extracts text from PDFs before calling this module. Parser checks use recorded text and independent Portfolio Performance 0.90.0 results.
