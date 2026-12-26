import SwiftUI

/// The layout of every page: a list on the left and the selected item's details on the right.
struct BlitzListDetail<ListContent: View, Detail: View>: View {
  @ViewBuilder let list: () -> ListContent
  @ViewBuilder let detail: () -> Detail

  var body: some View {
    HStack(spacing: 0) {
      list().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      Rectangle().fill(BlitzUI.separator).frame(width: 1)
      ScrollView {
        detail().frame(maxWidth: .infinity, alignment: .topLeading).padding(BlitzUI.pagePadding)
      }.frame(width: BlitzUI.detailWidth)
    }
    // An always-visible scroll bar takes width, which moves values away from their column titles.
    .scrollIndicators(.never)
  }
}

/// One selectable row: icon, name, then right-aligned values in fixed columns.
struct BlitzListRow<Leading: View, Trailing: View>: View {
  let title: String
  let isSelected: Bool
  var indent: CGFloat = 0
  let select: () -> Void
  @ViewBuilder let leading: () -> Leading
  @ViewBuilder let trailing: () -> Trailing

  var body: some View {
    Button(action: select) {
      HStack(spacing: 10) {
        leading().frame(width: 24, height: 24)
        Text(title).font(BlitzType.callout).foregroundStyle(BlitzUI.primaryText)
          .lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 8)
        trailing()
      }
      .padding(.leading, 12 + indent).padding(.trailing, 12)
      .frame(maxWidth: .infinity, minHeight: 38).contentShape(Rectangle())
    }
    .buttonStyle(BlitzSelectionButtonStyle(isSelected: isSelected))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// A right-aligned value in a list column; every row and its column title share the width.
struct BlitzColumn: View {
  let text: String
  let width: CGFloat
  var tone: BlitzStatusTone = .muted

  var body: some View {
    Text(text).font(BlitzType.callout).monospacedDigit().lineLimit(1)
      .foregroundStyle(tone == .warning || tone == .critical ? tone.color : BlitzUI.secondaryText)
      .frame(width: width, alignment: .trailing)
  }
}

/// Icon, name and one line about its state, at the top of the details.
struct BlitzDetailHeader<Icon: View>: View {
  let title: String
  let status: String?
  let tone: BlitzStatusTone
  @ViewBuilder let icon: () -> Icon

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      icon().padding(.bottom, 12)
      Text(title).font(BlitzType.title).fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
      if let status {
        Text(status).font(BlitzType.callout)
          .foregroundStyle(
            tone == .warning || tone == .critical ? tone.color : BlitzUI.secondaryText
          )
          .fixedSize(horizontal: false, vertical: true).padding(.top, 3)
      }
    }
  }
}

/// Name and value pairs. Long values such as paths shorten in the middle and show in full on hover.
struct BlitzFacts: View {
  struct Fact: Identifiable {
    let name: String
    let value: String
    var id: String { name }
  }

  let facts: [Fact]

  init(_ facts: [(String, String?)]) {
    self.facts = facts.compactMap { name, value in value.map { Fact(name: name, value: $0) } }
  }

  var body: some View {
    if !facts.isEmpty {
      VStack(spacing: 9) {
        ForEach(facts) { fact in
          HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(fact.name).foregroundStyle(BlitzUI.secondaryText).fixedSize()
            Spacer(minLength: 0)
            Text(fact.value).monospacedDigit().lineLimit(1).truncationMode(.middle)
              .help(fact.value).textSelection(.enabled)
          }.font(BlitzType.callout).accessibilityElement(children: .combine)
        }
      }
    }
  }
}

/// A full-width action in the details. A running action keeps its label and shows progress beside it.
struct BlitzDetailButton: View {
  let title: String
  var emphasis: BlitzButtonEmphasis = .secondary
  var role: ButtonRole? = nil
  var isBusy = false
  let action: () -> Void

  var body: some View {
    Button(role: role, action: action) {
      HStack(spacing: 6) {
        if isBusy { ProgressView().controlSize(.mini) }
        Text(title)
      }.frame(maxWidth: .infinity)
    }.blitzButton(emphasis).controlSize(.large).disabled(isBusy)
  }
}

/// A choice in the details that stays on or off.
struct BlitzDetailToggle: View {
  let title: String
  let isOn: Bool
  let set: (Bool) -> Void

  var body: some View {
    Toggle(title, isOn: Binding(get: { isOn }, set: set))
      .toggleStyle(BlitzSwitchStyle()).font(BlitzType.callout)
  }
}

struct BlitzDetailNote: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text).font(BlitzType.body).foregroundStyle(BlitzUI.secondaryText)
      .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
      .textSelection(.enabled)
  }
}

private struct BlitzArrowKeys: ViewModifier {
  let ids: [String]
  let selected: String
  let select: (String) -> Void
  @FocusState private var focused: Bool

  func body(content: Content) -> some View {
    ScrollViewReader { proxy in
      content.focusable().focusEffectDisabled().focused($focused)
        .onMoveCommand { direction in
          let step = direction == .up ? -1 : direction == .down ? 1 : 0
          guard step != 0 else { return }
          let next = (ids.firstIndex(of: selected) ?? -1) + step
          guard ids.indices.contains(next) else { return }
          select(ids[next])
          proxy.scrollTo(ids[next])
        }
        .onChange(of: selected) { focused = true }
        .onAppear { focused = true }
    }
  }
}

extension View {
  /// Up and down arrows move the selection through `ids`.
  func blitzArrowKeys(
    _ ids: [String], selected: String, select: @escaping (String) -> Void
  ) -> some View {
    modifier(BlitzArrowKeys(ids: ids, selected: selected, select: select))
  }

  /// The review before a permanent or bulk action, over the bottom of the page.
  func blitzConfirmation(_ pending: Binding<PendingProcessAction?>) -> some View {
    overlay(alignment: .bottom) {
      if let action = pending.wrappedValue {
        BlitzConfirmation(
          title: action.title, message: action.message, confirmTitle: action.confirmTitle,
          onConfirm: {
            pending.wrappedValue = nil
            action.perform()
          }, onCancel: { pending.wrappedValue = nil })
      }
    }
  }
}
