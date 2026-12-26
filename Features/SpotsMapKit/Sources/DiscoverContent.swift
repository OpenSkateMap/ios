/// What Discover shows under its header, one at a time. Spots are only ever in `list`; the messages go below the
/// collection cards.
enum DiscoverContent {
    case list
    case loading
    case failed
    case noCity
    case noMatches
    case emptyCollection
}
