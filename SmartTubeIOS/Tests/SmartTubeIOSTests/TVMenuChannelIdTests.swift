import Foundation
import Testing

@testable import SmartTubeIOSCore

// MARK: - TVMenuChannelIdTests (fork addition)
//
// The TV client gives the channel of a video only in the long-press menu
// ("Go to channel"). The parsers must read the channel ID from there, or the
// card has no channel picture and no channel link. The JSON shapes below are
// cut down from a live TVHTML5 response.

@Suite("Channel ID from the TV long-press menu")
struct TVMenuChannelIdTests {

    private let api = InnerTubeAPI()
    private static let channelId = "UCooTDp-fERMGRHIQ4VL4qlg"

    private static var menu: [String: Any] {
        [
            "showMenuCommand": [
                "subtitle": ["simpleText": "Some Channel • 1M views"],
                "menu": [
                    "menuRenderer": [
                        "items": [
                            [
                                "menuNavigationItemRenderer": [
                                    "text": ["runs": [["text": "Play"]]],
                                    "navigationEndpoint": ["watchEndpoint": ["videoId": "aqz-KE-bpKQ"]],
                                ]
                            ],
                            [
                                "menuNavigationItemRenderer": [
                                    "text": ["runs": [["text": "Go to channel"]]],
                                    "navigationEndpoint": ["browseEndpoint": ["browseId": channelId]],
                                ]
                            ],
                        ]
                    ]
                ],
            ]
        ]
    }

    @Test("lockupViewModel: the channel ID comes from the menu")
    func lockupUsesMenu() async throws {
        let json: [String: Any] = [
            "items": [
                [
                    "lockupViewModel": [
                        "contentId": "aqz-KE-bpKQ",
                        "contentType": "LOCKUP_CONTENT_TYPE_VIDEO",
                        "metadata": [
                            "lockupMetadataViewModel": [
                                "title": ["content": "A video"],
                                "metadata": [
                                    "contentMetadataViewModel": [
                                        "metadataRows": [
                                            ["metadataParts": [["text": ["content": "Some Channel"]]]]
                                        ]
                                    ]
                                ],
                            ]
                        ],
                        "rendererContext": [
                            "commandContext": [
                                "onTap": ["innertubeCommand": ["watchEndpoint": ["videoId": "aqz-KE-bpKQ"]]],
                                "onLongPress": ["innertubeCommand": Self.menu],
                            ]
                        ],
                    ]
                ]
            ]
        ]
        let group = try await api.parseVideoGroupForTesting(json, title: nil)
        #expect(group.videos.count == 1)
        #expect(group.videos.first?.channelId == Self.channelId)
    }

    @Test("tileRenderer: the channel ID comes from the menu")
    func tileUsesMenu() async throws {
        let json: [String: Any] = [
            "items": [
                [
                    "tileRenderer": [
                        "contentType": "TILE_CONTENT_TYPE_VIDEO",
                        "onSelectCommand": ["watchEndpoint": ["videoId": "aqz-KE-bpKQ"]],
                        "metadata": [
                            "tileMetadataRenderer": ["title": ["simpleText": "A video"]]
                        ],
                        "header": [
                            "tileHeaderRenderer": [
                                "thumbnail": [
                                    "thumbnails": [
                                        ["url": "https://example.com/thumb.jpg", "width": 480, "height": 270]
                                    ]
                                ],
                                "thumbnailOverlays": [
                                    [
                                        "thumbnailOverlayTimeStatusRenderer": [
                                            "text": ["simpleText": "8:34"], "style": "DEFAULT",
                                        ]
                                    ]
                                ],
                            ]
                        ],
                        "onLongPressCommand": Self.menu,
                    ]
                ]
            ]
        ]
        let group = try await api.parseVideoGroupForTesting(json, title: nil)
        #expect(group.videos.count == 1)
        #expect(group.videos.first?.channelId == Self.channelId)
    }

    @Test("No menu: no channel ID, no crash")
    func noMenu() {
        #expect(InnerTubeAPI.channelIdFromLongPressMenu(nil) == nil)
        #expect(InnerTubeAPI.channelIdFromLongPressMenu(["showMenuCommand": ["menu": [:]]]) == nil)
    }
}
