# PDF composition

The adapter implementations and their guide live under `native/Modules/Importers/PDF`. Keep this directory as the IO parsing entry point. Do not add provider names or dispatch branches here. ImportKit owns the shared interface; the generated PDFAdapters registry selects by explicit priority.
