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
        let day = Calendar.current.startOfDay(for: .now)
        let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
        func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
        // ponytail: read on the main thread; one day of events is small. Move it off when the card feels slow.
        agenda = calendars.events(matching: calendars.predicateForEvents(withStart: day, end: next, calendars: nil))
            .filter { $0.status != .canceled }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate, $0.title ?? "") < ($1.isAllDay ? 0 : 1, $1.startDate, $1.title ?? "") }
            .map { event in
                let starts = event.startDate >= day, ends = event.endDate <= next
                let time = event.isAllDay || (!starts && !ends) ? "All day"
                    : !starts ? "until \(clock(event.endDate))"
                    : !ends ? "from \(clock(event.startDate))"
                    : "\(clock(event.startDate)) – \(clock(event.endDate))"
                return AgendaItem(id: "\(event.eventIdentifier ?? "") \(event.startDate.timeIntervalSince1970)",
                                  title: event.title ?? "No title",
                                  time: time,
                                  detail: [event.calendar.title, event.location ?? ""].filter { !$0.isEmpty }.joined(separator: "  ·  "),
                                  color: Color(nsColor: event.calendar.color),
                                  end: event.endDate)
            }
    }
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
