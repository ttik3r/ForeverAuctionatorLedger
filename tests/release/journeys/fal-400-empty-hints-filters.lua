-- Activity with a search that matches nothing: the empty feed names the search and the range that hide its rows, in a
-- second line under "No activity for this filter".
return {
  name = "fal-400-empty-hints-filters",
  title = "An empty Activity list names the search and the range that hide its rows",
  covers = { "fal-400-empty-hints-filters" },
  features = { "Activity" },
  run = function(P)
    local A = P.A
    P.open("activity")
    local pg = P.view().pages.activity
    P.step("search for an item nothing was sold under")
    P.type(pg.searchBox.edit, "NoSuchAuctionFixture")
    P.see("No activity for this filter")
    local text = pg.feed.empty:GetText() or ""
    local want = 'Current filters: "NoSuchAuctionFixture"'
    local range = A.UI.Range()
    if range ~= "all" then want = want .. "; Current range: " .. A.UI.RANGE_NAME[range] end
    P.expect(text:find("\n" .. want, 1, true) ~= nil, "a second line names the search and the range: " .. text)
    P.look("empty activity names its filters")
    P.type(pg.searchBox.edit, "")
    P.expect(#pg.feed.rows > 0, "clearing the search brings the events back")
  end,
}
