import Foundation

/// 导入后探测书源：分类页或搜索能解析出书，才算当前可用。
nonisolated enum SourceAvailability {
    enum Outcome: Sendable, Equatable {
        case books
        case empty
        case unreachable
    }

    static func probe(_ source: UniversalBookSource, session: URLSession = RuleBasedBookCatalog.configuredSession) async -> Outcome {
        let catalog = RuleBasedBookCatalog(recordID: source.id, source: source, session: session)
        let channels = ExploreURLParser.channels(from: source.exploreRule)
        if let channel = channels.first, !channel.urlTemplate.isEmpty {
            do {
                let books = try await catalog.explore(channel: channel, selections: channel.defaultSelections(), page: 1)
                if !books.isEmpty { return .books }
            } catch {
                // 分类失败时再试搜索。
            }
        }
        do {
            let books = try await catalog.search(query: "我")
            return books.isEmpty ? .empty : .books
        } catch {
            return .unreachable
        }
    }
}
