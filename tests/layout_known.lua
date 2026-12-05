-- Layout findings of the generated-data sweep that are allowed (AHL-169 emptied this list: fix a finding, do not list it).
-- A row is { kind, widget path, second widget path, cells, ticket }, grouped by page. Paths are the named
-- ancestors down to the widget, so they hold no item or character names. A cell is skin/window size/text size.
-- A finding that is not listed fails the run, and so does a listed cell that no longer shows it.
-- Regenerate with: lua5.1 scripts/real_smoke.lua --layout-only --update-known
return {
}
