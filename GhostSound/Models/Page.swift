import Foundation

struct Page<Element: Decodable>: Decodable {
    let collection: [Element]
    let next_href: URL?
    init(from decoder: Decoder) throws {
        if let array = try? decoder.singleValueContainer().decode([Element].self) { collection = array; next_href = nil }
        else {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            collection = try values.decode([Element].self, forKey: .collection)
            next_href = try values.decodeIfPresent(URL.self, forKey: .next_href)
        }
    }
    private enum CodingKeys: String, CodingKey { case collection, next_href }
}
