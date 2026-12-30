import SwiftUI

struct HomeView: View {
    let model: HubModel

    var body: some View {
        HStack(spacing: 24) {
            PlayerView(player: model.player, close: { model.requestClose() }).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 10) {
                EventCard(calendar: model.calendar, now: model.now)
                TimerCard(timer: model.timer)
            }
            .frame(width: 260)
        }
    }
}

struct EventCard: View {
    let calendar: CalendarModel
    let now: Date

    var body: some View {
        HStack(spacing: 10) {
            switch calendar.access {
            case .notAsked:
                text("Your next event", "From Calendar")
                Spacer(minLength: 0)
                Pill(title: "Connect", look: .bright) { calendar.connect() }
            case .denied:
                text("Calendar is off", "Allow it in Settings")
                Spacer(minLength: 0)
                Pill(title: "Open", look: .bright) { SystemSettings.open(.calendars) }
            case .granted:
                if let event = calendar.next {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(CalendarModel.countdown(to: event.start, now: now)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                        Text(event.title).fontWeight(.semibold).lineLimit(1).help(event.title)
                        Text(event.start, format: .dateTime.hour().minute()).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                    }
                    Spacer(minLength: 0)
                    Pill(title: event.link == nil ? "Open" : "Join", look: .bright) { calendar.openNext() }
                } else {
                    text("Nothing coming up", "Free for the next 7 days")
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card()
    }

    private func text(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.semibold)
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet)
        }
        .lineLimit(1)
    }
}

struct TimerCard: View {
    let timer: TimerModel

    var body: some View {
        ZStack {
            if timer.isRunning {
                HStack(spacing: 8) {
                    Text(timer.label)
                        .font(.system(size: timer.remaining >= 3600 ? 24 : 30, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.accent)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(Motion.content, value: timer.remaining)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityLabel("\(timer.label) left")
                    Spacer(minLength: 0)
                    Pill(title: "+5") { timer.addFive() }.accessibilityLabel("Add 5 minutes")
                    Pill(title: "Stop") { timer.stop() }
                }
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Start a timer").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                    HStack(spacing: 8) {
                        ForEach([5, 15, 25], id: \.self) { minutes in
                            Pill(title: "\(minutes) min", fill: true) { timer.start(minutes: minutes) }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card()
    }
}
