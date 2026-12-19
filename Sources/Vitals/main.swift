import AppKit
import Combine

// Menu-bar vitals, e.g. "52° 47%": CPU temperature, memory pressure, and optionally CPU load and network,
// each as a number, a gauge or both. Click for the popup. Temperature, CPU load and memory each blend from the plain
// menu-bar colour through orange to red as they climb, so colour creeps in instead of flipping at one reading; CPU load
// and memory as gauges sit as bars under the temperature.

@MainActor
private final class App: NSObject, NSApplicationDelegate, NSViewToolTipOwner {
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let monitor = Monitor()
  private let prefs = Prefs()
  private lazy var popup = PopupController(monitor: monitor, prefs: prefs)
  // Re-setting an unchanged image still relayouts the status item; that was most of the app's CPU, so skip it.
  private var shown: [Part]?
  private var watch: AnyCancellable?
  private var tipArea = NSRect.zero

  func applicationDidFinishLaunching(_ notification: Notification) {
    if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
      return NSApp.terminate(nil)
    }
    guard let button = item.button else { return }
    button.target = self
    button.action = #selector(toggle)
    button.sendAction(on: [.leftMouseDown, .rightMouseDown])  // open on press, like a menu
    // after the click's own tracking ends, or the button un-highlights itself on mouse-up
    popup.onVisible = { [weak button] on in DispatchQueue.main.async { button?.highlight(on) } }
    watch = monitor.$sample.combineLatest(prefs.$display).sink { [weak self] in self?.render($0, $1) }
    monitor.start()
  }

  private func render(_ s: Sample, _ display: [Metric: Display]) {
    guard let button = item.button else { return }
    // Never button.toolTip = …: assigning it on every sample re-shows a tooltip that is still fading out, at the cursor,
    // wherever that is by now. Registered once per size instead; AppKit asks for the text when it shows it.
    if button.bounds != tipArea {
      tipArea = button.bounds
      button.removeAllToolTips()
      button.addToolTip(tipArea, owner: self, userData: nil)
    }
    let parts = MenuBar.parts(s, display)
    guard parts != shown else { return }
    shown = parts
    button.image = parts.isEmpty
      ? NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "Vitals")  // everything off: still clickable
      : MenuBar.image(parts)
    button.setAccessibilityLabel("Vitals: " + MenuBar.summary(s))
  }

  func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
    MenuBar.summary(monitor.sample)
  }

  @objc private func toggle() {
    if let window = item.button?.window { popup.toggle(below: window) }
  }
}

MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = App()
  app.delegate = delegate
  app.setActivationPolicy(.accessory)
  app.run()
}
