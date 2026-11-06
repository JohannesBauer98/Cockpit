# Working in PDF statement import

- Put each provider's parser and support files together under `Adapters/`. Keep common helpers at this level.
- Treat dispatch priority as observable behavior. Test shared sender identifiers and ambiguous layouts before changing routing order.
- Preserve printed field labels and regex patterns as source-format data. Translate code comments and developer documentation into English.
- Verify booking signs, gross and net amounts, currency units, fee and tax components, and unsupported documents using the matching cases under `native/Checks/IO/PDF`.
