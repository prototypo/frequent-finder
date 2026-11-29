import EventKit
import SwiftUI

/// One event of today, for the first card.
struct AgendaItem: Identifiable {
    let id: String
    let title: String
    /// "09:00 – 10:30", "All day", "until 10:30" or "from 22:00".
    let time: String
    /// The calendar's name, then the place.
    let detail: String
    let color: Color
    let end: Date
}

extension DeckModel {
    /// Reads today's events from the calendars in the Mac's Calendar app. The first call asks the owner.
    /// Read only: the app never saves or removes an event. macOS has no read-only permission, so the limit is this code.
    func loadAgenda() async {
        // A bare binary (`swift run`) has no usage text, and macOS ends a program that asks without one.
        guard Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil,
              (try? await calendars.requestFullAccessToEvents()) == true else {
            agenda = nil
            return
        }
        agenda = agendaItems(from: calendars)
    }
}

/// Today's events from `store`, in the order of the day. It does not ask the owner: the caller knows the app may read.
@MainActor
func agendaItems(from calendars: EKEventStore) -> [AgendaItem] {
    let day = Calendar.current.startOfDay(for: .now)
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
                              end: end)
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

/// Today's events on the first card. `items` is nil when the app may not read the calendars.
struct AgendaView: View {
    let items: [AgendaItem]?

    var body: some View {
        if let items, !items.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(items) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(item.time).monospacedDigit().opacity(0.75).frame(width: 170, alignment: .leading)
                            // The calendar's colour; its name is in the small line, so colour is not the only sign.
                            Circle().fill(item.color).frame(width: 10, height: 10).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).fontWeight(.medium).lineLimit(2)
                                Text(item.detail).font(.system(size: 14)).opacity(0.65).lineLimit(1)
                            }
                        }
                        // An event that is over is dim.
                        .opacity(item.end < .now ? 0.5 : 1)
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 19))
        } else {
            Text(items == nil ? "To see your day here, allow this app in System Settings > Privacy & Security > Calendars."
                : "Nothing in your calendars today.")
                .font(.title2)
                .opacity(0.8)
        }
    }
}
