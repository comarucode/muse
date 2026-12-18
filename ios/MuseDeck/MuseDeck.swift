import AppIntents
import SwiftUI
import WidgetKit

/// The Muse home screen widgets on iPhone: the same fifteen designs as on
/// Android. Muse draws each one (lib/deck.dart) into the App Group folder;
/// here they are only shown, with the buttons laid over them.
struct Design {
  let index: Int
  let name: String
  let width: CGFloat, height: CGFloat
  let keys: String
  let cx: CGFloat, cy: CGFloat, bandW: CGFloat, bandH: CGFloat

  var family: WidgetFamily {
    if height >= 240 { return .systemLarge }
    if width <= 160 && height >= 80 && width == height { return .systemSmall }
    if width == 80 { return .systemSmall }
    return .systemMedium
  }
}

// Kept in step with lib/deck_specs.dart and the widget names on Android.
let designs: [Design] = [
  Design(index: 0, name: "Орбита", width: 80, height: 80, keys: "p", cx: 0.5, cy: 0.5, bandW: 1, bandH: 1),
  Design(index: 1, name: "Дуэт", width: 160, height: 80, keys: "pn", cx: 0.5, cy: 0.5, bandW: 1, bandH: 1),
  Design(index: 2, name: "Обложка", width: 160, height: 160, keys: "p", cx: 0.77, cy: 0.77, bandW: 0.44, bandH: 0.44),
  Design(index: 3, name: "Винил", width: 160, height: 160, keys: "p", cx: 0.5, cy: 0.425, bandW: 0.55, bandH: 0.55),
  Design(index: 4, name: "Любимое", width: 160, height: 160, keys: "lp", cx: 0.5, cy: 0.8, bandW: 0.93, bandH: 0.4),
  Design(index: 5, name: "Строка", width: 240, height: 80, keys: "pn", cx: 0.79, cy: 0.5, bandW: 0.42, bandH: 1),
  Design(index: 6, name: "Приёмник", width: 240, height: 160, keys: "bpn", cx: 0.5, cy: 0.8, bandW: 0.94, bandH: 0.4),
  Design(index: 7, name: "Кассета", width: 240, height: 160, keys: "bpn", cx: 0.5, cy: 0.825, bandW: 0.84, bandH: 0.35),
  Design(index: 8, name: "Свет", width: 320, height: 80, keys: "bpn", cx: 0.77, cy: 0.5, bandW: 0.46, bandH: 1),
  Design(index: 9, name: "Пульс", width: 320, height: 80, keys: "pn", cx: 0.84, cy: 0.5, bandW: 0.31, bandH: 1),
  Design(index: 10, name: "Студия", width: 320, height: 160, keys: "bpnl", cx: 0.705, cy: 0.74, bandW: 0.57, bandH: 0.45),
  Design(index: 11, name: "Далее", width: 320, height: 160, keys: "pn", cx: 0.828, cy: 0.25, bandW: 0.33, bandH: 0.46),
  Design(index: 12, name: "Билет", width: 320, height: 160, keys: "p", cx: 0.86, cy: 0.5, bandW: 0.28, bandH: 0.7),
  Design(index: 13, name: "Панорама", width: 320, height: 240, keys: "sbpnr", cx: 0.5, cy: 0.835, bandW: 0.94, bandH: 0.32),
  Design(index: 14, name: "Космос", width: 320, height: 320, keys: "lbpnr", cx: 0.5, cy: 0.855, bandW: 0.94, bandH: 0.26),
]

enum Deck {
  static var group: String {
    Bundle.main.object(forInfoDictionaryKey: "MuseAppGroup") as? String ?? "group.dev.muse.muse"
  }

  static var folder: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
      .appendingPathComponent("deck", isDirectory: true)
  }

  static func frame(_ index: Int) -> UIImage? {
    guard let file = folder?.appendingPathComponent("frame\(index).png") else { return nil }
    return UIImage(contentsOfFile: file.path)
  }
}

struct Frame: TimelineEntry {
  let date: Date
  let image: UIImage?
}

struct Provider: TimelineProvider {
  let index: Int

  func placeholder(in context: Context) -> Frame { Frame(date: Date(), image: nil) }

  func getSnapshot(in context: Context, completion: @escaping (Frame) -> Void) {
    completion(Frame(date: Date(), image: Deck.frame(index)))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<Frame>) -> Void) {
    // Muse asks for a redraw itself when something changes.
    let entry = Frame(date: Date(), image: Deck.frame(index))
    completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(30 * 60))))
  }
}

struct DeckView: View {
  let design: Design
  let entry: Frame

  var body: some View {
    GeometryReader { geo in
      let box = fitted(in: geo.size)
      ZStack(alignment: .topLeading) {
        if let image = entry.image {
          Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: box.width, height: box.height)
            .offset(x: box.minX, y: box.minY)
        } else {
          VStack(spacing: 6) {
            Text("Muse").font(.system(size: 22, weight: .heavy)).foregroundColor(.white)
            Text("Откройте Muse и включите музыку")
              .font(.system(size: 12, weight: .medium))
              .foregroundColor(Color.white.opacity(0.55))
              .multilineTextAlignment(.center)
          }
          .frame(width: geo.size.width, height: geo.size.height)
        }
        buttons(in: box)
      }
    }
    .widgetURL(URL(string: "muse://open"))
    .deckBackground()
  }

  /// The picture's place: filling the widget when the shapes are close,
  /// whole and centred when they are not.
  private func fitted(in size: CGSize) -> CGRect {
    let want = design.width / design.height
    let have = size.width / max(size.height, 1)
    if abs(want - have) / have < 0.18 { return CGRect(origin: .zero, size: size) }
    let scale = min(size.width / design.width, size.height / design.height)
    let w = design.width * scale, h = design.height * scale
    return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
  }

  @ViewBuilder
  private func buttons(in box: CGRect) -> some View {
    let keys = Array(design.keys)
    let bandW = box.width * design.bandW, bandH = box.height * design.bandH
    let left = box.minX + box.width * design.cx - bandW / 2
    let top = box.minY + box.height * design.cy - bandH / 2
    let slot = bandW / CGFloat(keys.count)
    ForEach(0..<keys.count, id: \.self) { i in
      Press(key: String(keys[i]), small: design.family == .systemSmall)
        .frame(width: slot, height: bandH)
        .offset(x: left + slot * CGFloat(i), y: top)
    }
  }
}

/// One button over the picture. iOS 17 runs it right from the home screen;
/// earlier ones open Muse with the command.
struct Press: View {
  let key: String
  let small: Bool

  var body: some View {
    if #available(iOSApplicationExtension 17.0, *) {
      Button(intent: DeckPress(key: key)) { Color.clear.contentShape(Rectangle()) }
        .buttonStyle(.plain)
    } else {
      older
    }
  }

  @ViewBuilder
  private var older: some View {
    if small {
      // Small widgets take only one link: the whole widget.
      Color.clear
    } else {
      Link(destination: URL(string: "muse://deck/\(key)")!) {
        Color.clear.contentShape(Rectangle())
      }
    }
  }
}

extension View {
  @ViewBuilder
  func deckBackground() -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      containerBackground(for: .widget) { Color.black }
    } else {
      background(Color.black)
    }
  }
}

/// One design's configuration; the Deck0…Deck14 types below wrap it.
struct DeckWidget {
  let design: Design

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "MuseDeck\(design.index)", provider: Provider(index: design.index)) { entry in
      DeckView(design: design, entry: entry)
    }
    .configurationDisplayName("Muse · \(design.name)")
    .description("То, что играет в Muse, и кнопки управления")
    .supportedFamilies([design.family])
    .contentMarginsDisabled()
  }
}

// Widget needs init() without arguments: one small type per design.
struct Deck0: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[0]).body } }
struct Deck1: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[1]).body } }
struct Deck2: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[2]).body } }
struct Deck3: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[3]).body } }
struct Deck4: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[4]).body } }
struct Deck5: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[5]).body } }
struct Deck6: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[6]).body } }
struct Deck7: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[7]).body } }
struct Deck8: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[8]).body } }
struct Deck9: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[9]).body } }
struct Deck10: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[10]).body } }
struct Deck11: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[11]).body } }
struct Deck12: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[12]).body } }
struct Deck13: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[13]).body } }
struct Deck14: Widget { var body: some WidgetConfiguration { DeckWidget(design: designs[14]).body } }

// A bundle's builder takes up to ten widgets: two bundles in one.
struct FirstDecks: WidgetBundle {
  var body: some Widget {
    Deck0()
    Deck1()
    Deck2()
    Deck3()
    Deck4()
    Deck5()
    Deck6()
    Deck7()
  }
}

struct SecondDecks: WidgetBundle {
  var body: some Widget {
    Deck8()
    Deck9()
    Deck10()
    Deck11()
    Deck12()
    Deck13()
    Deck14()
  }
}

@main
struct MuseDecks: WidgetBundle {
  var body: some Widget {
    FirstDecks().body
    SecondDecks().body
  }
}
