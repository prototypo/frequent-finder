import EventKit
import SwiftUI

/// One event of today or of tomorrow, for the first card.
struct AgendaItem: Identifiable {
    let id: String
    let title: String
    /// "09:00 – 10:30", "All day", "until 10:30" or "from 22:00".
    let time: String
    /// The calendar's name, then the place.
    let detail: String
    let color: Color
    let end: Date
    /// The owner's answer to the invitation. Nil for an event with no invitation, such as one the owner made.
    var reply: Reply? = nil
}

/// The owner's answer to an invitation. Each has a symbol, a colour and a word, so colour is never the only sign.
enum Reply: CaseIterable {
    case yes, maybe, no, notAnswered

    /// From the owner's own line in the event's list of people. Nil when the event has no such line, or its
    /// state is not one of these four.
    init?(_ event: EKEvent) {
        // EventKit can give no list at all, though it says the list is always there.
        guard let me = (event.attendees as [EKParticipant]?)?.first(where: \.isCurrentUser) else { return nil }
        switch me.participantStatus {
        case .accepted: self = .yes
        case .tentative: self = .maybe
        case .declined: self = .no
        case .pending: self = .notAnswered
        default: return nil
        }
    }

    var symbol: String {
        switch self {
        case .yes: "checkmark.circle.fill"
        case .maybe: "questionmark.circle.fill"
        case .no: "xmark.circle.fill"
        case .notAnswered: "ellipsis.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .yes: .green
        case .maybe: .yellow
        case .no: .red
        case .notAnswered: .gray
        }
    }

    var word: String {
        switch self {
        case .yes: "Yes"
        case .maybe: "Maybe"
        case .no: "No"
        case .notAnswered: "Not answered"
        }
    }
}

extension DeckModel {
    /// Reads today's events from the calendars in the Mac's Calendar app. The first call asks the owner.
    /// Read only: the app never saves or removes an event. macOS has no read-only permission, so the limit is this code.
    func loadAgenda() async {
        // A bare binary (`swift run`) has no usage text, and macOS ends a program that asks without one.
        guard Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil,
              (try? await calendars.requestFullAccessToEvents()) == true else {
            agenda = nil
            tomorrow = nil
            return
        }
        agenda = agendaItems(from: calendars)
        tomorrow = agendaItems(from: calendars, daysFromToday: 1)
    }
}

/// Today's events from `store`, in the order of the day. It does not ask the owner: the caller knows the app may read.
@MainActor
func agendaItems(from calendars: EKEventStore, daysFromToday: Int = 0) -> [AgendaItem] {
    let today = Calendar.current.startOfDay(for: .now)
    // The day by the calendar, not 24 hours later: a day can have 23 or 25 hours.
    let day = Calendar.current.date(byAdding: .day, value: daysFromToday, to: today) ?? today.addingTimeInterval(Double(daysFromToday) * 86400)
    let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
    func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
    // ponytail: read on the main thread; one day of events is small. Move it off when the card feels slow.
    // EventKit says an event always has its dates and its calendar, but it can give none: an event of a calendar
    // that goes away, for example. Such an event has no time or no place to show, and a force-unwrap ends the app.
    let events: [(event: EKEvent, start: Date, end: Date)] = calendars
        .events(matching: calendars.predicateForEvents(withStart: day, end: next, calendars: nil))
        .compactMap { event in
            guard event.status != .canceled, let start = event.startDate as Date?, let end = event.endDate as Date? else { return nil }
            return (event, start, end)
        }
    return events
        .sorted { ($0.event.isAllDay ? 0 : 1, $0.start, $0.event.title ?? "") < ($1.event.isAllDay ? 0 : 1, $1.start, $1.event.title ?? "") }
        .map { event, start, end in
            let starts = start >= day, ends = end <= next
            let time = event.isAllDay || (!starts && !ends) ? "All day"
                : !starts ? "until \(clock(end))"
                : !ends ? "from \(clock(start))"
                : "\(clock(start)) – \(clock(end))"
            let calendar = event.calendar as EKCalendar?
            return AgendaItem(id: "\(event.eventIdentifier ?? "") \(start.timeIntervalSince1970)",
                              title: event.title ?? "No title",
                              time: time,
                              detail: [calendar?.title ?? "", event.location ?? ""].filter { !$0.isEmpty }.joined(separator: "  ·  "),
                              color: calendar.map { Color(nsColor: $0.color) } ?? .gray,
                              end: end,
                              reply: Reply(event))
        }
}

/// Writes today's events to a file only the owner can read, for a prompt card that asks for the calendar.
/// One event per line: time, title, then calendar and place. The caller deletes the file after the job.
@MainActor
func writeAgendaFile(_ items: [AgendaItem]) -> URL? {
    let text = items.isEmpty ? "No events today.\n" : items.map { "\($0.time)\t\($0.title)\t\($0.detail)\n" }.joined()
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("ff-agenda-\(UUID().uuidString).txt")
    return FileManager.default.createFile(atPath: file.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) ? file : nil
}

/// The first card: today's events and tomorrow's, side by side. Each list is nil when the app may not read the calendars.
struct AgendaView: View {
    let today: [AgendaItem]?
    let tomorrow: [AgendaItem]?

    var body: some View {
        if let today, let tomorrow {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView {
                    HStack(alignment: .top, spacing: 36) {
                        // Today's date is in the line above the card's title.
                        day("Today", nil, today, none: "Nothing in your calendars today.")
                        day("Tomorrow", Calendar.current.date(byAdding: .day, value: 1, to: .now), tomorrow, none: "Nothing in your calendars tomorrow.")
                    }
                }
                .font(.system(size: 19))
                // What the symbols mean, when an event has one.
                if (today + tomorrow).contains(where: { $0.reply != nil }) {
                    HStack(spacing: 18) {
                        Text("Your answer:").opacity(0.6)
                        ForEach(Reply.allCases, id: \.self) { reply in
                            HStack(spacing: 6) {
                                Image(systemName: reply.symbol)
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(reply == .maybe ? .black : .white, reply.color)
                                Text(reply.word).opacity(0.75)
                            }
                        }
                    }
                    .font(.system(size: 14))
                    .accessibilityHidden(true)
                }
            }
        } else {
            Text("To see your days here, allow this app in System Settings > Privacy & Security > Calendars.")
                .font(.title2)
                .opacity(0.8)
        }
    }

    /// One day as a panel: its name, with its date when given, then its events, or a line that says there are none.
    private func day(_ name: String, _ date: Date?, _ items: [AgendaItem], none: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text((name + (date.map { "  ·  " + $0.formatted(.dateTime.weekday(.wide).day().month(.wide)) } ?? "")).uppercased())
                .font(.system(size: 13, weight: .semibold))
                .tracking(1.5)
                .opacity(0.65)
            if items.isEmpty { Text(none).font(.system(size: 18)).opacity(0.8) }
            ForEach(items) { item in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(item.time).monospacedDigit().opacity(0.75).frame(width: 150, alignment: .leading)
                    // The calendar's colour; its name is in the small line, so colour is not the only sign.
                    Circle().fill(item.color).frame(width: 10, height: 10).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        // An event the owner said no to is crossed out.
                        Text(item.title).fontWeight(.medium).lineLimit(2).strikethrough(item.reply == .no)
                        if !item.detail.isEmpty { Text(item.detail).font(.system(size: 14)).opacity(0.65).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    if let reply = item.reply {
                        // The owner's answer to the invitation: a symbol with a colour, and its word for VoiceOver.
                        Image(systemName: reply.symbol)
                            .font(.system(size: 22))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(reply == .maybe ? .black : .white, reply.color)
                            .accessibilityLabel("Your answer: \(reply.word)")
                    }
                }
                // An event that is over is dim.
                .opacity(item.end < .now ? 0.5 : 1)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.1), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}
