// Does the Twitch chat reader read real IRCv3 lines? (WATCH-TOGETHER §4.)
// Escaped tag values, a message containing colons, a USERNOTICE event, a bare
// nick with no display-name. If it fails, a host's on-screen chat cuts links or
// garbles notices: fix StudioChatTwitch. No network; tools/test_swift_rules.py
// compiles and runs it.

import Foundation

@main
struct ChatHarness {

    static var failures = 0

    static func check(_ ok: Bool, _ what: String, _ detail: String = "") {
        if ok { print("OK: \(what)") }
        else { print("FAIL: \(what)\(detail.isEmpty ? "" : " — \(detail)")"); failures += 1 }
    }

    static func main() {
        print("WATCH-TOGETHER §4 — Twitch chat, read anonymously\n")

        // ---- 1. the parser, on real shapes
        let privmsg = "@badge-info=;badges=moderator/1;color=#1E90FF;display-name=AdaL;"
            + "emotes=;id=abc-123;mod=1;room-id=1;tmi-sent-ts=1;turbo=0;user-id=2;user-type=mod"
            + " :adal!adal@adal.tmi.twitch.tv PRIVMSG #archivewatch :look at this https://ex.am/p:1 — wild"
        let (tags, rest) = StudioChatTwitch.splitTags(privmsg)
        check(tags["display-name"] == "AdaL", "the display name comes from the tags, not the login",
              "got \(tags["display-name"] ?? "nil")")
        check(tags["id"] == "abc-123", "the message id is the tag id, so a redraw cannot duplicate a line")
        check(StudioChatTwitch.command(in: rest) == "PRIVMSG", "the command is found past the prefix")
        check(StudioChatTwitch.nick(in: rest) == "adal", "the login is recoverable when there is no display name")
        // The trailing parameter must survive colons: most links contain one.
        let body = StudioChatTwitch.trailing(of: rest) ?? ""
        check(body == "look at this https://ex.am/p:1 — wild",
              "a message keeps its own colons", "got \"\(body)\"")

        // Escaped tag values: `\s` is a space, `\:` a semicolon.
        let notice = "@display-name=Ada;id=e1;system-msg=Ada\\ssubscribed\\sfor\\s3\\smonths!"
            + " :tmi.twitch.tv USERNOTICE #archivewatch"
        let (ntags, nrest) = StudioChatTwitch.splitTags(notice)
        check(ntags["system-msg"] == "Ada subscribed for 3 months!",
              "an escaped tag value is unescaped", "got \"\(ntags["system-msg"] ?? "")\"")
        check(StudioChatTwitch.command(in: nrest) == "USERNOTICE", "an event line is recognised as an event")

        // A line with no trailing parameter must not crash or invent one.
        check(StudioChatTwitch.trailing(of: ":tmi.twitch.tv 376 justinfan1 :>") == ">",
              "a trailing parameter of one character still parses")
        check(StudioChatTwitch.trailing(of: "PING") == nil, "a line with no trailing parameter yields nil")

        print(failures == 0 ? "\nPASS: the Twitch reader parses real shapes"
                            : "\nFAIL: \(failures) check(s) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
