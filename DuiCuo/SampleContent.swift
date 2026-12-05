//
//  SampleContent.swift
//  DuiCuo
//

import Foundation

enum SampleContent {
    static let conversationTitle = "没回消息的那天晚上"
    static let sampleSubtitle = "一次因为没回消息引发的争执"

    static let messages: [ChatMessage] = [
        ChatMessage(
            id: ID.m1,
            speaker: .me,
            text: "昨晚我问你几点到，等了半小时都没收到回复。"
        ),
        ChatMessage(
            id: ID.m2,
            speaker: .other,
            text: "我那会儿在开车，到家才看到。"
        ),
        ChatMessage(
            id: ID.m3,
            speaker: .me,
            text: "你每次都这样，根本没把我当回事。"
        ),
        ChatMessage(
            id: ID.m4,
            speaker: .other,
            text: "那我开车也得回你吗？"
        ),
        ChatMessage(
            id: ID.m5,
            speaker: .me,
            text: "我没让你开车回。我是不知道还要不要等。"
        ),
        ChatMessage(
            id: ID.m6,
            speaker: .other,
            text: "明白了。下次出发前我告诉你大概几点到，路上就不看手机。"
        )
    ]

    static func conversation() -> Conversation {
        Conversation(
            id: UUID(),
            title: conversationTitle,
            messages: messages,
            isSample: true,
            sampleFingerprint: fingerprint(for: messages)
        )
    }

    static func emptyConversation() -> Conversation {
        Conversation(
            title: "未命名对话",
            messages: [
                ChatMessage(speaker: .me, text: ""),
                ChatMessage(speaker: .other, text: "")
            ]
        )
    }

    static func fingerprint(for messages: [ChatMessage]) -> String {
        messages
            .map { "\($0.speaker.rawValue)|\($0.isImage ? "img" : "txt")|\($0.quote ?? "")|\($0.imageFile ?? "")|\($0.text)" }
            .joined(separator: "\n")
    }

    static func report(for conversation: Conversation) -> ReviewReport {
        ReviewReport(
            id: UUID(),
            title: conversationTitle,
            createdAt: Date(),
            conversation: conversation,
            isSample: true,
            turningPoint: TurningPoint(
                beforeMessageID: ID.m2,
                afterMessageID: ID.m3,
                explanation: "对方刚说明自己在开车，话题还停在“为什么没回”。下一句用“你每次都这样”把一次迟到回复收成习惯，再推断成“没把我当回事”。事情从到没到、回没回，转成了在不在乎。"
            ),
            myReview: PartyReview(
                speaker: .me,
                dimensions: [
                    DimensionScore(
                        id: "me-clarity",
                        title: "表达清晰",
                        value: .points(3),
                        reason: "开头把等待和没收到回复说清楚了，第三句却改口去讲“每次”和动机。"
                    ),
                    DimensionScore(
                        id: "me-response",
                        title: "回应对方",
                        value: .points(4),
                        reason: "第五句接住了开车不能回的事实，没有继续要求边开边回。"
                    ),
                    DimensionScore(
                        id: "me-action",
                        title: "协商行动",
                        value: .points(2),
                        reason: "真正想要的是“还要不要等”，直到后半段才说出来，前面没有提出可执行的安排。"
                    )
                ],
                didWell: "第五句把诉求从“你不在乎我”拉回“我不知道还要不要等”，立场还在，攻击性下去了。",
                couldAdjust: "“你每次都这样，根本没把我当回事”把一次事件做成性格判断。等这件事本身是合理的，用动机概括对方会把讨论锁死。"
            ),
            theirReview: PartyReview(
                speaker: .other,
                dimensions: [
                    DimensionScore(
                        id: "other-clarity",
                        title: "表达清晰",
                        value: .points(4),
                        reason: "开车、到家才看到，原因具体，后面也给出了下次怎么做。"
                    ),
                    DimensionScore(
                        id: "other-response",
                        title: "回应对方",
                        value: .points(2),
                        reason: "第四句用反问顶回“你是不是要我边开边回”，没有先接住对方等了半小时。"
                    ),
                    DimensionScore(
                        id: "other-action",
                        title: "协商行动",
                        value: .points(5),
                        reason: "最后提出出发前报时间、路上不看手机，对方不用猜，自己也不用违章回消息。"
                    )
                ],
                didWell: "第六句承认了信息缺口，并给出开车时也能执行的办法，没有把“不能回”说成“不该在意”。",
                couldAdjust: "第四句把对方的着急听成无理要求。等的人要的是到没到的消息，不是让你方向盘上打字。"
            ),
            notes: [
                MessageNote(
                    id: UUID(),
                    messageID: ID.m1,
                    tag: "陈述事实",
                    impact: "把昨晚问过、等了半小时、没有回复三件事摆出来，争执有具体起点。",
                    rewrite: "昨晚我问你几点到，等了半小时没看到回复。我当时不确定还要不要等。"
                ),
                MessageNote(
                    id: UUID(),
                    messageID: ID.m2,
                    tag: "说明限制",
                    impact: "给出了没回的原因，但还没碰到对方真正卡住的点：要不要继续等。",
                    rewrite: "我当时在开车，到家才看到。让你空等是我这边信息给晚了。"
                ),
                MessageNote(
                    id: UUID(),
                    messageID: ID.m3,
                    tag: "推断动机",
                    impact: "从这一句开始，讨论不再是几点到，而是对方把不把我当回事。概括和动机推断叠在一起，后面只能防御。",
                    rewrite: "等了这么久没回音，我会觉得自己被放下了。我不是要你边开边回，我是怕白等。"
                ),
                MessageNote(
                    id: UUID(),
                    messageID: ID.m4,
                    tag: "防御反问",
                    impact: "把上一句听成“开车也必须回”，用安全问题挡回去，对方的等待没有被接住。",
                    rewrite: "开车时我没法看手机。你等着又没回音，是我没提前说。"
                ),
                MessageNote(
                    id: UUID(),
                    messageID: ID.m5,
                    tag: "明确请求",
                    impact: "把“没让你开车回”和“不知道还要不要等”分开，给了对方可以答应的目标。",
                    rewrite: "我没让你开车回。下次如果晚点，出发前告诉我大概几点到，我就不用猜还要不要等。"
                ),
                MessageNote(
                    id: UUID(),
                    messageID: ID.m6,
                    tag: "尝试修复",
                    impact: "把约定落到出发前报时间、路上不看手机，两边都能执行。",
                    rewrite: "下次出门前我先告诉你大概几点到。路上不看手机，到了或改时间再发你。"
                )
            ],
            nextTime: NextTimeAdvice(
                mine: "你到家再说也行。我卡住的是不知道还要不要等。下次你出发前告诉我大概几点到，我就按那个时间等。",
                theirs: "我开车看不了手机。下次出门前我先发你一个大概时间，路上有变化到了再告诉你。",
                agreement: "出发前报一个大概到达时间；路上不看手机。时间有变，停车或到了再更新。"
            ),
            moves: [
                ConflictMove(
                    id: UUID(),
                    messageID: ID.m3,
                    kind: .criticism,
                    note: "「你每次都这样，根本没把我当回事」把一次没回消息收成习惯，再推断成不在乎。",
                    received: nil
                ),
                ConflictMove(
                    id: UUID(),
                    messageID: ID.m4,
                    kind: .defensiveness,
                    note: "「那我开车也得回你吗」把上一句听成无理要求，用反问挡回去。",
                    received: nil
                ),
                ConflictMove(
                    id: UUID(),
                    messageID: ID.m5,
                    kind: .repair,
                    note: "「我没让你开车回。我是不知道还要不要等」把指责收回来，改说自己卡住的点。",
                    received: true
                )
            ],
            cycle: PursuitCycle(
                summary: "我方从等到没等到，追到「是不是没把我当回事」。对方先用开车挡住，没有马上接住等待。最后一轮对方给出出发前报时间，追问停下来了。",
                pursuer: .me,
                withdrawer: .other,
                turns: [
                    CycleTurn(id: UUID(), messageID: ID.m3, role: .pursue),
                    CycleTurn(id: UUID(), messageID: ID.m4, role: .withdraw),
                    CycleTurn(id: UUID(), messageID: ID.m5, role: .pursue)
                ]
            ),
            readings: [
                LineReading(
                    id: UUID(),
                    messageID: ID.m3,
                    observation: "昨晚问了到达时间，等了半小时没有回复。",
                    feeling: "被放下、不被当回事。",
                    need: "确认自己还在对方的安排里。",
                    request: "原文没说。这一句只有指责，没有说出想要对方做什么。"
                ),
                LineReading(
                    id: UUID(),
                    messageID: ID.m5,
                    observation: "我方没有要求对方开车时回复。卡住的是不知道还要不要等。",
                    feeling: "不确定。",
                    need: "一个可以据此决定等不等的消息。",
                    request: "原文把请求留到了下一句才被对方说出来。这一句先把误听拆开了。"
                )
            ]
        )
    }

    private enum ID {
        static let m1 = UUID(uuidString: "A1A1A1A1-A1A1-A1A1-A1A1-A1A1A1A1A1A1")!
        static let m2 = UUID(uuidString: "A2A2A2A2-A2A2-A2A2-A2A2-A2A2A2A2A2A2")!
        static let m3 = UUID(uuidString: "A3A3A3A3-A3A3-A3A3-A3A3-A3A3A3A3A3A3")!
        static let m4 = UUID(uuidString: "A4A4A4A4-A4A4-A4A4-A4A4-A4A4A4A4A4A4")!
        static let m5 = UUID(uuidString: "A5A5A5A5-A5A5-A5A5-A5A5-A5A5A5A5A5A5")!
        static let m6 = UUID(uuidString: "A6A6A6A6-A6A6-A6A6-A6A6-A6A6A6A6A6A6")!
    }
}
