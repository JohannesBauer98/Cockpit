# Working in Portfolio Performance XML

- Keep XStream identities, ordering, unknown nodes, and unknown attributes intact during round trips.
- Use legacy hydration for fields that an older snapshot left absent. Preserve explicitly empty values.
- Reject or report changes that cannot be represented reliably. Add matching reference cases in `native/Checks/IO/XML`.
