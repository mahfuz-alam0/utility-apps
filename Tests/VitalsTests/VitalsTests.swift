import AppKit
import Testing

@testable import Vitals

@Test func hottestIgnoresJunkReadings() {
  #expect(hottest([33.4, -22.1, 51.8, 0, 200]) == 51.8)
  #expect(hottest([-22]) == nil)
  #expect(hottest([]) == nil)
}

@Test func usedMemoryIsAppPlusWiredPlusCompressed() {
  var stats = vm_statistics64()
  stats.internal_page_count = 100
  stats.purgeable_count = 10
  stats.wire_count = 20
  stats.compressor_page_count = 5
  stats.free_count = 999  // free and file cache do not count as used
  stats.external_page_count = 999
  let memory = Memory(stats: stats, pageSize: 1, total: 200)
  #expect(memory.used == 115)
  #expect(memory.free == 85)
  #expect(Memory(app: 8, total: 16).percent == 50)
  #expect(Memory(app: 1, total: 0).percent == 0)
}

@Test func cpuLoadFromTickDeltas() {
  #expect(CPULoad(ticks: [30, 20, 40, 10]) == CPULoad(user: 0.4, system: 0.2))  // nice counts as user
  #expect(CPULoad(ticks: [0, 0, 0, 0]) == nil)
}

@Test func networkDeltaSurvivesCounterWrapAndUnplug() {
  let before = ["en0": Counters(rx: UInt32.max - 9, tx: 100), "en5": Counters(rx: 1, tx: 1)]
  let after = ["en0": Counters(rx: 10, tx: 150), "en6": Counters(rx: 999, tx: 999)]  // en5 unplugged, en6 new
  let bytes = moved(from: before, to: after)
  #expect(bytes.rx == 20)
  #expect(bytes.tx == 50)
}

@Test func formatting() {
  #expect(speed(0) == "0 KB/s")
  #expect(speed(340_000) == "340 KB/s")
  #expect(speed(999_600) == "1.0 MB/s")
  #expect(speed(1_234_000) == "1.2 MB/s")
  #expect(speed(150_000_000) == "150 MB/s")
  #expect(speed(2_500_000_000) == "2.5 GB/s")
  #expect(uptime(since: Date(timeIntervalSince1970: 0), now: Date(timeIntervalSince1970: 3 * 86400 + 4 * 3600 + 59)) == "3d 4h")
  #expect(uptime(since: Date(timeIntervalSince1970: 0), now: Date(timeIntervalSince1970: 5 * 3600 + 12 * 60)) == "5h 12m")
}

@Test func menuBarFollowsDisplayModes() {
  var s = Sample()
  s.temperature = 44.4
  s.pressurePercent = 47
  s.network = NetRate(up: 0, down: 5000)
  let parts = MenuBar.parts(s, [.temperature: .value, .load: .off, .memory: .gauge, .network: .value])
  #expect(parts.count == 2)
  #expect(parts[0] == Part(lines: ["44°"], reserve: "88°", under: [Part.Bar(fill: 0.45)]))  // memory bar (47 % in 5 % steps) under the temperature
  #expect(parts[1].gauge == nil && parts[1].lines == ["↑ 0 KB/s", "↓ 5 KB/s"])
  #expect(MenuBar.parts(s, [.memory: .gauge]) == [Part(gauge: .bar(0.45))])  // no temperature: a bar of its own
  #expect([20, 30, 32, 35, 45, 57, 58, 70, 95].map(MenuBar.tempHeat) == [-0.5, -0.5, -0.3, 0, 0, 0.48, 0.52, 1, 1])  // sky blue, plain, orange, red
  #expect(MenuBar.tempHeat(46) == 0.04)  // 1 °C = 8 % of a colour
  #expect([45.4, 45.5, 46.4, 46.5].map(MenuBar.tempHeat) == [0, 0.04, 0.04, 0.08])  // one colour per shown number
  let loadSteps = [0, 0.4, 0.404, 0.406, 0.414, 0.42, 0.7, 1].map { (MenuBar.loadHeat($0) * 60).rounded() }
  #expect(loadSteps == [0, 0, 0, 1, 1, 2, 30, 60])  // plain to 40 %, then one step per shown 1 %: orange at 30, red at 60
  #expect(MenuBar.memoryHeat(47) == 0 && MenuBar.memoryHeat(70) == 0.5)
  s.load = CPULoad(user: 0.5, system: 0.2)
  #expect(MenuBar.parts(s, [.temperature: .value, .load: .gauge, .memory: .gauge])
    == [Part(lines: ["44°"], reserve: "88°", under: [Part.Bar(fill: 0.7, heat: 0.5), Part.Bar(fill: 0.45)])])  // load bar on top
  #expect(MenuBar.parts(s, [.network: .both])[0].lines == ["0 KB/s", "5 KB/s"])  // gauge draws the arrows
  #expect(MenuBar.parts(s, [:]).isEmpty)
  s.temperature = nil  // e.g. Intel: the metric drops out instead of showing a blank
  #expect(MenuBar.parts(s, [.temperature: .both]).isEmpty)
  #expect(MenuBar.image(parts).isTemplate)  // all normal: plain system look
  #expect(!MenuBar.image([Part(lines: ["85°"], heat: 0.65)]).isTemplate)
  #expect(!MenuBar.image([Part(lines: ["33°"], heat: -0.5)]).isTemplate)  // cold is tinted too
  #expect(!MenuBar.image([Part(lines: ["50°"], under: [Part.Bar(fill: 0.9, heat: 0.5)])]).isTemplate)
  #expect(MenuBar.tempHeat(46) < 0.1 && MenuBar.tempHeat(50) < MenuBar.tempHeat(55))  // creeps in, no jump at one reading
}

@Test func headlineNamesTheWorstProblem() {
  var s = Sample()
  #expect(s.health.headline == "All vitals normal")
  s.pressure = .warning
  s.thermal = .critical
  #expect(s.health.headline == "Overheating")
}

@Test @MainActor func prefsPersist() {
  let name = "vitals-test-\(UUID())"
  let store = UserDefaults(suiteName: name)!
  defer { store.removePersistentDomain(forName: name) }
  let first = Prefs(store: store)
  #expect(first[.temperature] == .value && first[.memory] == .gauge && first[.network] == .off)
  first[.network] = .both
  first[.temperature] = .off
  let second = Prefs(store: store)
  #expect(second[.network] == .both && second[.temperature] == .off && second[.memory] == .gauge)
}

@Test func sensorsReadOnThisMac() {
  #expect(Memory.current() != nil)
  #expect(Pressure.percent().map { (0...100).contains($0) } == true)
  #expect(bootDate != nil)
  let cpu = CPUMeter()
  let net = NetMeter()
  #expect(cpu.read() == nil && net.read() == nil)  // a rate needs two readings
  usleep(100_000)
  #expect(cpu.read() != nil)
  #expect(net.read() != nil)
  #if arch(arm64)
    if let temp = Thermometer()?.read() { #expect((1..<150).contains(temp)) }
  #endif
}

@Test func gridlinesLandOnRoundNumbers() {
  #expect(ticks(0...100) == [0, 50, 100])
  #expect(ticks(39...75) == [40, 50, 60, 70])
  #expect(ticks(36...48) == [40, 45])
  #expect(ticks(0...20_000) == [0, 5_000, 10_000, 15_000, 20_000])
  #expect(ticks(5...5) == [])
}
