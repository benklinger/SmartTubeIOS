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

// MARK: - VideoOwnerParsingTests (fork addition)
//
// The signed-in Home feed of the TV client gives no channel ID at all. The app
// then gets the channel of a video from the WEB `/next` answer. The JSON shape
// below is cut down from a live answer.

@Suite("Channel of a video from the /next answer")
struct VideoOwnerParsingTests {

    @Test("videoOwnerRenderer gives the channel ID and the largest picture")
    func ownerIsFound() {
        let json: [String: Any] = [
            "contents": [
                "twoColumnWatchNextResults": [
                    "results": [
                        "results": [
                            "contents": [
                                ["videoPrimaryInfoRenderer": ["title": ["runs": [["text": "A video"]]]]],
                                [
                                    "videoSecondaryInfoRenderer": [
                                        "owner": [
                                            "videoOwnerRenderer": [
                                                "thumbnail": [
                                                    "thumbnails": [
                                                        ["url": "https://yt3.ggpht.com/a=s48", "width": 48],
                                                        ["url": "https://yt3.ggpht.com/a=s176", "width": 176],
                                                    ]
                                                ],
                                                "navigationEndpoint": [
                                                    "browseEndpoint": ["browseId": "UCSMOQeBJ2RAnuFungnQOxLg"]
                                                ],
                                            ]
                                        ]
                                    ]
                                ],
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let owner = InnerTubeAPI.parseVideoOwner(from: json)
        #expect(owner.channelId == "UCSMOQeBJ2RAnuFungnQOxLg")
        #expect(owner.thumbnailURL == URL(string: "https://yt3.ggpht.com/a=s176"))
    }

    @Test("No owner in the answer: nothing found, no crash")
    func noOwner() {
        let owner = InnerTubeAPI.parseVideoOwner(from: ["contents": [:]])
        #expect(owner == VideoOwner(channelId: nil, thumbnailURL: nil))
    }
}
