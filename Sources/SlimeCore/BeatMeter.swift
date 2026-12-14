import Foundation

/// Whether recent loudness is a beat, and about how long that beat is.
///
/// Feed timestamps and RMS levels. A couple of seconds of that envelope is
/// kept in memory. Quiet, or one blip shorter than about 0.4 seconds, is not
/// music. A steady pulse for about a second sets `hearing`. The spacing of
/// that pulse becomes `beat`, clamped to 0.30...1.00 seconds. A soft accent on
/// every other strum, or a bass note on the slow pulse, keeps the nod instead
/// of the strums. Equal kicks stay fast. A messy pulse can still be heard, and
/// `beat` stays where it last sat, starting at 0.50. `weight` rises when the
/// music gets fuller than the last several seconds. Silence for about 1.5
/// seconds clears `hearing`.
public struct BeatMeter: Sendable {
    public private(set) var hearing = false
    public private(set) var beat: Double
    /// 0 is a thin hit. 1 is a kick as hard as the loudest recent one.
    public private(set) var drive = 0.0
    /// 0 on a hit, rising toward 1 at the next one.
    public private(set) var phase = 0.0
    /// 1 is the size of the music he has been hearing. A fuller chorus sits above 1.
    public private(set) var weight = 1.0
    /// Seconds since the last onset that landed on the beat grid, or a large
    /// number before the first one. When the music stops it climbs past a
    /// beat at once, long before the 1.5 s of silence clears `hearing`.
    public var sinceKick: Double {
        guard let lastKickTime else { return Self.noKick }
        return min(Self.noKick, max(0, latestTime - lastKickTime))
    }

    private var samples: [Sample] = []
    private var lastLoudTime: Double?
    private var fluxes: [Flux] = []
    private var lowFluxes: [Flux] = []
    private var fastLevel = 0.0
    private var slowLevel = 0.0
    private var weightTime = -1.0
    private var usingFineFlux = false
    private var lastPushedLevel: Double?
    private var peakBeat: Double?
    private var gridConfident = false
    private var gridAnchor = 0.0
    private var lastTempoAt = -10.0
    private var loudest = 0.0
    private var loudestAt = 0.0
    private var lowScanAt = -10.0
    private var lowScanPeriod = 0.0
    private var lowScanScore = 0.0
    private var latestTime = 0.0
    private var lastKickTime: Double?
    private var kickPeak = 0.0
    private var kickPeakAt = 0.0

    public init(beat: Double = 0.5) {
        let starting = beat.isFinite ? beat : 0.5
        self.beat = min(Self.slowest, max(Self.fastest, starting))
        samples.reserveCapacity(360)
    }

    public mutating func push(time: Double, level: Double) {
        guard time.isFinite, level.isFinite else { return }
        let level = max(0, level)
        if let previous = samples.last?.time, time + 1e-9 < previous { return }

        if var last = samples.last, time - last.time < 0.005 {
            if level > last.level {
                last.level = level
                samples[samples.count - 1] = last
            }
        } else {
            samples.append(Sample(time: time, level: level))
            trim(now: time)
        }
        if level >= Self.silenceLevel {
            lastLoudTime = time
        }
        latestTime = max(latestTime, time)
        consider(now: time)
        if !usingFineFlux, let previous = lastPushedLevel {
            noteFlux(time: time, value: max(0, level - previous))
        }
        lastPushedLevel = level
        noteWeight(time: time, level: level)
        applyBodyPulse(now: time)
        updatePhase(now: time)
    }

    /// Bass onset, about every 5 ms. A slow bass note can outvote even guitar strums.
    public mutating func addLowFlux(time: Double, value: Double) {
        guard time.isFinite, value.isFinite else { return }
        lowFluxes.append(Flux(time: time, value: max(0, value)))
        if let keep = lowFluxes.firstIndex(where: { time - $0.time <= 6 }) {
            if keep > 0 { lowFluxes.removeFirst(keep) }
        }
        if lowFluxes.count > 1600 {
            lowFluxes.removeFirst(lowFluxes.count - 1400)
        }
    }

    /// A finer onset, about every 5 ms. Once this arrives, the coarse level
    /// stream is no longer used to find the tempo.
    public mutating func addFlux(time: Double, value: Double) {
        guard time.isFinite, value.isFinite else { return }
        usingFineFlux = true
        latestTime = max(latestTime, time)
        noteFlux(time: time, value: max(0, value))
        updatePhase(now: time)
    }

    private mutating func consider(now: Double) {
        if let lastLoudTime, now - lastLoudTime >= Self.silenceGap {
            hearing = false
            drive = 0
            loudest = 0
            gridConfident = false
            return
        }

        let run = latestRun(findPeaks())
        guard run.count >= 3, let first = run.first, let last = run.last else { return }
        guard last.time - first.time >= Self.proveSpan else { return }
        guard now - last.time <= Self.longestGap else { return }

        hearing = true
        noteDrive(run, now: now)
        guard let spacing = steadySpacing(zip(run, run.dropFirst()).map { $1.time - $0.time }) else { return }
        let clamped = min(Self.slowest, max(Self.fastest, spacing))
        peakBeat = clamped
        if abs(clamped - beat) > 0.005, !gridConfident, !(hearing && isOctave(clamped, beat)), !keepsDanceTempo(clamped) {
            beat = clamped
        }
        if !gridConfident {
            gridAnchor = last.time
        }
    }

    /// Peaks in the current run, walking backward while the gaps still look like beats.
    private func latestRun(_ peaks: [Peak]) -> [Peak] {
        guard let tail = peaks.last else { return [] }
        var run = [tail]
        var index = peaks.count - 2
        while index >= 0 {
            if run[0].time - peaks[index].time > Self.longestGap { break }
            run.insert(peaks[index], at: 0)
            index -= 1
        }
        return run
    }

    /// How hard the kicks in this run are, next to the loudest kick in the last half minute.
    private mutating func noteDrive(_ run: [Peak], now: Double) {
        let levels = run.map(\.level).sorted()
        let mid = levels[levels.count / 2]
        if loudestAt > 0 {
            let dt = min(2, max(0, now - loudestAt))
            loudest *= pow(0.5, dt / 20)
        }
        loudestAt = now
        loudest = max(loudest, mid)
        let ratio = loudest > 1e-6 ? mid / loudest : 0
        let loud = min(1, max(0, (mid - 0.08) / 0.16))
        let target = min(1, loud * (0.35 + 0.65 * min(1, ratio)))
        if drive == 0 {
            drive = target
        } else {
            drive += (target - drive) * 0.45
        }
    }

    private func findPeaks() -> [Peak] {
        let count = samples.count
        guard count >= 2 else { return [] }
        var peaks: [Peak] = []
        for index in 0..<count {
            let level = samples[index].level
            let previous = index > 0 ? samples[index - 1].level : -1
            guard level > previous else { continue }
            let next = index + 1 < count ? samples[index + 1].level : level
            guard level >= next else { continue }
            guard level >= bumpThreshold(at: index) else { continue }
            if let last = peaks.last, samples[index].time - last.time < Self.minSpacing { continue }
            peaks.append(Peak(time: samples[index].time, level: level))
        }
        return peaks
    }

    /// A bump has to stand above the recent body of the sound, so a flat tone is not a beat.
    private func bumpThreshold(at index: Int) -> Double {
        let now = samples[index].time
        var sum = 0.0
        var count = 0
        var cursor = index - 1
        while cursor >= 0 {
            let age = now - samples[cursor].time
            if age > 0.35 { break }
            if age >= 0.05 {
                sum += samples[cursor].level
                count += 1
            }
            cursor -= 1
        }
        let baseline = count > 0 ? sum / Double(count) : 0
        return max(Self.floorLevel, baseline * 1.35 + 0.008)
    }

    private func steadySpacing(_ intervals: [Double]) -> Double? {
        guard intervals.count >= 2, intervals.allSatisfy({ $0 > 0 }) else { return nil }
        let sorted = intervals.sorted()
        let mid = sorted.count / 2
        let middle = sorted.count.isMultiple(of: 2)
            ? (sorted[mid - 1] + sorted[mid]) / 2
            : sorted[mid]
        guard middle > 0, let low = sorted.first, let high = sorted.last else { return nil }
        guard (high - low) / middle <= 0.15 else { return nil }
        return middle
    }

    private mutating func trim(now: Double) {
        if let keep = samples.firstIndex(where: { now - $0.time <= Self.memory }) {
            if keep > 0 { samples.removeFirst(keep) }
        }
        if samples.count > 420 {
            samples.removeFirst(samples.count - 360)
        }
    }

    private struct Sample {
        var time: Double
        var level: Double
    }

    private struct Peak {
        var time: Double
        var level: Double
    }

    private struct Flux {
        var time: Double
        var value: Double
    }

    /// Onset autocorrelation. A strum every half-beat must not become the tempo,
    /// and a kick on every other beat must not hide a fast song.
    private mutating func noteFlux(time: Double, value: Double) {
        noteKick(time: time, value: max(0, value))
        fluxes.append(Flux(time: time, value: max(0, value)))
        if let keep = fluxes.firstIndex(where: { time - $0.time <= 6 }) {
            if keep > 0 { fluxes.removeFirst(keep) }
        }
        if fluxes.count > 1600 {
            fluxes.removeFirst(fluxes.count - 1400)
        }
        guard time - lastTempoAt >= 0.12, fluxes.count > 40 else { return }
        lastTempoAt = time
        reconcileTempo(now: time)
    }

    private mutating func reconcileTempo(now: Double) {
        let hop = 0.005
        let bins = 1200
        let start = now - Double(bins) * hop
        var grid = [Double](repeating: 0, count: bins)
        defer { applyBodyPulse(now: now) }
        for flux in fluxes {
            let index = Int(((flux.time - start) / hop).rounded(.down))
            guard grid.indices.contains(index) else { continue }
            grid[index] += flux.value
        }
        let binMean = grid.reduce(0, +) / Double(bins)

        func score(_ lag: Int) -> Double {
            guard lag > 1, lag < bins / 2 else { return -1 }
            var dot = 0.0
            var left = 0.0
            var right = 0.0
            let count = bins - lag
            for index in 0..<count {
                let x = grid[index] - binMean
                let y = grid[index + lag] - binMean
                dot += x * y
                left += x * x
                right += y * y
            }
            let denom = (left * right).squareRoot()
            return denom > 1e-8 ? dot / denom : -1
        }

        let minLag = 60
        let maxLag = 200
        var raw = [Double](repeating: -1, count: maxLag + 1)
        for lag in minLag...maxLag {
            raw[lag] = score(lag)
        }
        var smooth = raw
        if maxLag > minLag + 4 {
            for lag in (minLag + 2)...(maxLag - 2) {
                smooth[lag] = (raw[lag - 2] + raw[lag - 1] + raw[lag] + raw[lag + 1] + raw[lag + 2]) / 5
            }
        }

        var peaks: [(lag: Int, score: Double)] = []
        for lag in (minLag + 1)..<maxLag where smooth[lag] > 0.10 {
            if smooth[lag] > smooth[lag - 1], smooth[lag] >= smooth[lag + 1] {
                peaks.append((lag, smooth[lag]))
            }
        }
        peaks.sort { $0.score > $1.score }
        var kept: [(lag: Int, score: Double)] = []
        for peak in peaks {
            let near = kept.contains { abs(Double($0.lag - peak.lag)) / Double(peak.lag) <= 0.08 }
            if !near { kept.append(peak) }
            if kept.count == 4 { break }
        }
        guard let best = kept.first else {
            gridConfident = false
            return
        }

        let chosen = dancePulse(among: kept, hop: hop) ?? best
        let acBeat = Double(chosen.lag) * hop
        func scoreNear(_ seconds: Double) -> Double {
            let lag = Int((seconds / hop).rounded())
            guard smooth.indices.contains(lag), lag >= minLag, lag <= maxLag else { return -1 }
            return smooth[lag]
        }

        guard let peak = peakBeat else {
            if best.score >= 0.18 {
                beat = min(Self.slowest, max(Self.fastest, acBeat))
                gridConfident = true
                alignAnchor(grid: grid, start: start, hop: hop, now: now)
            }
            return
        }
        let ratio = acBeat / peak
        let fastIsOnlyStrums = ratio > 1.7 && ratio < 2.4 && scoreNear(peak) < 0.18
        let peaksWereHalfTime = ratio > 0.42 && ratio < 0.58 && best.score >= 0.18
        let nod = acBeat >= 0.42 && acBeat <= 0.56 && chosen.score >= best.score * 0.62 && chosen.score >= 0.12
        if keepsDanceTempo(acBeat) {
            gridConfident = true
            alignAnchor(grid: grid, start: start, hop: hop, now: now)
        } else if fastIsOnlyStrums || peaksWereHalfTime || nod {
            beat = min(Self.slowest, max(Self.fastest, acBeat))
            gridConfident = true
            alignAnchor(grid: grid, start: start, hop: hop, now: now)
        } else if abs(acBeat - beat) / max(beat, 0.3) < 0.12 {
            gridConfident = true
            alignAnchor(grid: grid, start: start, hop: hop, now: now)
        } else if !hearing {
            gridConfident = false
        }
    }

    /// When a song has several pulses, the one near a normal dance tempo wins
    /// if it is almost as strong as the slow grouping. 131 stays 131, not 87.
    private func dancePulse(
        among kept: [(lag: Int, score: Double)],
        hop: Double
    ) -> (lag: Int, score: Double)? {
        guard let best = kept.first, best.score > 0 else { return kept.first }
        let floor = best.score * 0.62
        let nod = kept.filter { peak in
            let period = Double(peak.lag) * hop
            return peak.score >= floor && period >= 0.42 && period <= 0.56
        }
        return nod.max { $0.score < $1.score }
    }

    /// A dance kick near 120–140 should not be replaced by the 3:2 grouping
    /// (131 becoming 87). That is what made him jump off the music.
    private func keepsDanceTempo(_ period: Double) -> Bool {
        guard hearing, beat >= 0.42, beat <= 0.56 else { return false }
        let ratio = period / beat
        return (ratio > 1.35 && ratio < 1.7) || (ratio > 0.58 && ratio < 0.74)
    }

    /// Last word on the pulse. A soft every-other accent, or the bass, can slow a strum grid.
    /// Runs after the raw tempo so a later sample cannot put the strums back.
    private mutating func applyBodyPulse(now: Double) {
        let before = beat
        foldSoftAccent()
        foldBass(now: now, hop: 0.005)
        // Hats can win the full mix while the kick lives in the bass.
        // A fast lock follows the bass when the bass has its own steady pulse.
        if beat < 0.42, let body = dominantLowPeriod(now: now, hop: 0.005), body.period > beat * 1.35 {
            beat = min(Self.slowest, body.period)
        }
        guard abs(beat - before) > 0.05 else { return }
        gridConfident = true
        let hop = 0.005
        let bins = 1200
        let start = now - Double(bins) * hop
        var grid = [Double](repeating: 0, count: bins)
        for flux in fluxes {
            let index = Int(((flux.time - start) / hop).rounded(.down))
            if grid.indices.contains(index) { grid[index] += flux.value }
        }
        alignAnchor(grid: grid, start: start, hop: hop, now: now)
    }

    /// A fast pulse whose every other hit is a little stronger is a strum, not the nod.
    /// Equal kicks stay fast: their hits weigh the same.
    private mutating func foldSoftAccent() {
        guard beat < 0.43, beat >= Self.fastest else { return }
        let slower = min(Self.slowest, beat * 2)
        guard slower > beat + 0.12 else { return }
        guard peakPairAccent(period: beat) >= 0.05 else { return }
        beat = slower
    }

    /// The bass period with the strongest repeat, if it is clearly a pulse.
    /// Scanned a few times a second. The grid is long, and the kick does not move that fast.
    private mutating func dominantLowPeriod(now: Double, hop: Double) -> (period: Double, score: Double)? {
        guard lowFluxes.count > 40 else { return nil }
        if now - lowScanAt < 0.12, lowScanScore > 0.14 {
            return (lowScanPeriod, lowScanScore)
        }
        if now - lowScanAt < 0.12 { return nil }
        lowScanAt = now
        var bestPeriod = 0.0
        var bestScore = 0.0
        var period = 0.42
        while period <= 0.96 {
            let score = lowCorrelation(at: period, now: now, hop: hop)
            if score > bestScore {
                bestScore = score
                bestPeriod = period
            }
            period += 0.02
        }
        lowScanPeriod = bestPeriod
        lowScanScore = bestScore
        guard bestScore > 0.14 else { return nil }
        return (bestPeriod, bestScore)
    }

    private func isOctave(_ period: Double, _ other: Double) -> Bool {
        guard other > 0.05 else { return false }
        let ratio = period / other
        if ratio > 1.7, ratio < 2.5 { return true }
        if ratio > 0.40, ratio < 0.59 { return true }
        if ratio > 2.6, ratio < 3.6 { return true }
        if ratio > 0.28, ratio < 0.38 { return true }
        return false
    }

    /// Bass notes on the slow pulse outvote even strums. Bass kicks on the fast pulse do not.
    private mutating func foldBass(now: Double, hop: Double) {
        guard lowFluxes.count > 40, beat < 0.42 else { return }
        let slower = beat * 2
        guard slower <= Self.slowest, slower > beat + 0.12 else { return }
        let slowScore = lowCorrelation(at: slower, now: now, hop: hop)
        let fastScore = lowCorrelation(at: beat, now: now, hop: hop)
        guard slowScore > 0.12, slowScore > fastScore + 0.05 else { return }
        beat = slower
    }

    /// Even hits against the odd ones, when the gaps really are `period`.
    /// A perfect kick train scores about 0. A ballad with a soft downbeat does not.
    private func peakPairAccent(period: Double) -> Double {
        let minGap = period * 0.45
        var peaks: [(time: Double, value: Double)] = []
        for flux in fluxes where flux.value > 0.01 {
            if let last = peaks.last, flux.time - last.time < minGap {
                if flux.value > last.value {
                    peaks[peaks.count - 1] = (flux.time, flux.value)
                }
                continue
            }
            peaks.append((flux.time, flux.value))
        }
        guard peaks.count >= 8 else { return 0 }
        let gaps = zip(peaks, peaks.dropFirst()).map { $1.time - $0.time }.sorted()
        let middle = gaps[gaps.count / 2]
        guard middle > 0, abs(middle - period) / period < 0.18 else { return 0 }
        var even = 0.0
        var odd = 0.0
        for (index, peak) in peaks.enumerated() {
            if index % 2 == 0 { even += peak.value } else { odd += peak.value }
        }
        let evenCount = (peaks.count + 1) / 2
        let oddCount = peaks.count / 2
        guard oddCount > 3 else { return 0 }
        let meanEven = even / Double(evenCount)
        let meanOdd = odd / Double(oddCount)
        let mean = (meanEven + meanOdd) / 2
        guard mean > 1e-8 else { return 0 }
        return abs(meanEven - meanOdd) / mean
    }

    private func lowCorrelation(at period: Double, now: Double, hop: Double) -> Double {
        let bins = 1200
        let start = now - Double(bins) * hop
        var grid = [Double](repeating: 0, count: bins)
        for flux in lowFluxes {
            let index = Int(((flux.time - start) / hop).rounded(.down))
            guard grid.indices.contains(index) else { continue }
            grid[index] += flux.value
        }
        let lag = Int((period / hop).rounded())
        guard lag > 1, lag < bins / 2 else { return -1 }
        let mean = grid.reduce(0, +) / Double(bins)
        var dot = 0.0
        var left = 0.0
        var right = 0.0
        let count = bins - lag
        for index in 0..<count {
            let x = grid[index] - mean
            let y = grid[index + lag] - mean
            dot += x * y
            left += x * x
            right += y * y
        }
        let denom = (left * right).squareRoot()
        return denom > 1e-8 ? dot / denom : -1
    }

    /// A chorus is heavier than the verse it grew out of. A steady stretch stays near 1.
    private mutating func noteWeight(time: Double, level: Double) {
        if weightTime < 0 {
            fastLevel = level
            slowLevel = max(level, 0.02)
            weightTime = time
            return
        }
        let dt = min(0.1, max(0, time - weightTime))
        weightTime = time
        func glide(_ value: Double, toward: Double, seconds: Double) -> Double {
            let keep = exp(-dt / seconds)
            return value * keep + toward * (1 - keep)
        }
        fastLevel = glide(fastLevel, toward: level, seconds: 0.45)
        slowLevel = glide(slowLevel, toward: level, seconds: 14)
        let ratio = fastLevel / max(slowLevel, 0.015)
        let target = min(1.45, max(0.82, 0.55 + 0.45 * ratio))
        weight += (target - weight) * min(1, dt / 0.25)
    }

    private mutating func alignAnchor(grid: [Double], start: Double, hop: Double, now: Double) {
        let lag = max(1, Int((beat / hop).rounded()))
        guard lag < grid.count else { return }
        var bestShift = 0
        var bestSum = -1.0
        for shift in 0..<lag {
            var sum = 0.0
            var index = shift
            while index < grid.count {
                sum += grid[index]
                index += lag
            }
            if sum > bestSum {
                bestSum = sum
                bestShift = shift
            }
        }
        let hit = start + Double(bestShift) * hop
        let behind = floor((now - hit) / beat)
        gridAnchor = hit + behind * beat
    }

    private mutating func updatePhase(now: Double) {
        guard gridAnchor > 0, beat > 0 else {
            phase = 0
            return
        }
        var cycles = (now - gridAnchor) / beat
        cycles -= floor(cycles)
        if cycles < 0 { cycles += 1 }
        phase = cycles
    }

    /// An onset a quarter as strong as the recent kicks, near a beat of the
    /// grid, is a kick. Off-beat hats and strums are not. Before the grid
    /// is sure of itself, any such onset counts, and so does any onset more
    /// than half as strong as the kicks.
    private mutating func noteKick(time: Double, value: Double) {
        let age = min(10, max(0, time - kickPeakAt))
        kickPeak *= pow(0.5, age / Self.kickMemory)
        kickPeakAt = time
        kickPeak = max(kickPeak, value)
        guard value > 1e-5, value >= Self.kickShare * kickPeak else { return }
        // A strong onset is a kick wherever it lands, so a new tempo is not
        // mistaken for silence while the grid catches up.
        if value < Self.sureKickShare * kickPeak, gridConfident, gridAnchor > 0, beat > 0 {
            var cycles = (time - gridAnchor) / beat
            cycles -= floor(cycles)
            guard cycles < Self.kickWindow || cycles > 1 - Self.kickWindow else { return }
        }
        lastKickTime = time
    }

    /// Quieter than this RMS level is silence.
    public static let silenceLevel = 0.004
    private static let silenceGap = 1.5
    private static let floorLevel = 0.008
    private static let minSpacing = 0.22
    private static let memory = 2.8
    private static let proveSpan = 0.90
    private static let longestGap = 1.05
    private static let fastest = 0.30
    private static let slowest = 1.00
    private static let kickShare = 0.25
    private static let sureKickShare = 0.6
    /// Seconds for the remembered kick strength to halve.
    private static let kickMemory = 1.5
    /// How near a beat, as a share of it, an onset must land to be a kick.
    private static let kickWindow = 0.15
    static let noKick = 60.0
}
