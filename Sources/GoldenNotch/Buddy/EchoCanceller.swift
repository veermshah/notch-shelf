import Foundation

/// Takes Buddy's own voice out of what the microphone hears, so that somebody talking over it can be understood.
///
/// The speakers sit right beside the microphones, so while Buddy talks it is louder there than you are. But the app
/// knows exactly what it is playing. This learns how that sound arrives at the microphone (how late, how loud, how
/// the room colors it), works out what should be heard of it, and subtracts that. What is left is everything else.
///
/// A frequency-domain adaptive filter in partitions. One copy keeps learning; the copy in use takes over what was
/// learned only when that proves better, so your talking, which it can't predict, doesn't spoil what it knows.
final class EchoCanceller {
    static let rate = 16_000.0
    /// Samples handled at a time: 16 ms.
    static let block = 256
    /// How long the sound may take to arrive and die away: 16 × 16 ms, a quarter of a second.
    private static let parts = 16
    /// It learns from the last 1.5 seconds over and over, not just from what comes in: that is what makes it quick.
    private static let remembered = 96
    private static let lessons = 4
    private static let step: Float = 0.5

    private struct Spectrum {
        var re = [Float](repeating: 0, count: 2 * EchoCanceller.block)
        var im = [Float](repeating: 0, count: 2 * EchoCanceller.block)
    }

    private let fft = FFT(size: 2 * EchoCanceller.block)
    private var played = [Spectrum](repeating: Spectrum(), count: EchoCanceller.remembered + EchoCanceller.parts)
    private var heardBefore = [[Float]](repeating: [], count: EchoCanceller.remembered + EchoCanceller.parts)
    private var newest = 0
    private var count = 0
    private var lesson = 0
    private var lastPlayed = [Float](repeating: 0, count: EchoCanceller.block)
    private var learning = [Spectrum](repeating: Spectrum(), count: EchoCanceller.parts)
    private var inUse = [Spectrum](repeating: Spectrum(), count: EchoCanceller.parts)
    /// The loudest it has been lately, in any one pitch: what counts as next to nothing.
    private var loudest: Float = 0
    private var tidied = 0
    /// Smoothed loudness of the microphone and of what each copy leaves of it.
    private var heardEnergy: Float = 0
    private var learningEnergy: Float = 0
    private var inUseEnergy: Float = 0
    private var better = 0

    /// Before listening again: it forgets the sounds but not what the room does to them.
    func rest() {
        played = [Spectrum](repeating: Spectrum(), count: played.count)
        heardBefore = [[Float]](repeating: [], count: heardBefore.count)
        lastPlayed = [Float](repeating: 0, count: Self.block)
        count = 0
        lesson = 0
        better = 0
        loudest = 0
        heardEnergy = 0
        learningEnergy = 0
        inUseEnergy = 0
        learning = inUse
    }

    /// One block of the microphone, and what was playing at that time. Returns the microphone without it.
    func remove(_ playing: [Float], from heard: [Float]) -> [Float] {
        let size = Self.block
        // What was played, the last block and this one.
        var now = Spectrum()
        for i in 0..<size {
            now.re[i] = lastPlayed[i]
            now.re[size + i] = playing[i]
        }
        lastPlayed = playing
        fft.forward(&now.re, &now.im)
        newest = (newest + played.count - 1) % played.count
        played[newest] = now
        heardBefore[newest] = heard
        count += 1
        loudest *= 0.995
        for k in 0...size { loudest = max(loudest, now.re[k] * now.re[k] + now.im[k] * now.im[k]) }

        let byInUse = subtract(inUse, from: heard, ago: 0)
        // Nothing playing for a while: nothing to learn from, nothing to take out.
        guard loudest > 1e-3 else { return byInUse }
        let byLearning = subtract(learning, from: heard, ago: 0)
        learn(from: byLearning, ago: 0)
        let known = min(count, Self.remembered)
        for _ in 0..<Self.lessons where known > 1 {
            // Steps of 37 blocks wander all over what is remembered.
            lesson = (lesson + 37) % known
            learn(from: subtract(learning, from: heardBefore[(newest + lesson) % played.count], ago: lesson), ago: lesson)
        }

        func energy(_ samples: [Float]) -> Float { samples.reduce(0) { $0 + $1 * $1 } / Float(size) }
        heardEnergy += 0.15 * (energy(heard) - heardEnergy)
        learningEnergy += 0.15 * (energy(byLearning) - learningEnergy)
        inUseEnergy += 0.15 * (energy(byInUse) - inUseEnergy)
        better = learningEnergy < 0.92 * inUseEnergy ? better + 1 : 0
        if better >= 3 {
            inUse = learning
            inUseEnergy = learningEnergy
            better = 0
        } else if learningEnergy > 3 * inUseEnergy, inUseEnergy < 0.9 * heardEnergy {
            // It has learned nonsense from somebody talking.
            learning = inUse
            learningEnergy = inUseEnergy
        }
        if inUseEnergy > 1.5 * heardEnergy, heardEnergy > 1e-8 {
            // It adds more than it takes away: what it knew no longer holds.
            inUse = [Spectrum](repeating: Spectrum(), count: Self.parts)
            inUseEnergy = heardEnergy
            return heard
        }
        return byInUse
    }

    private func subtract(_ filter: [Spectrum], from heard: [Float], ago: Int) -> [Float] {
        let size = Self.block
        var sum = Spectrum()
        for part in 0..<Self.parts {
            let sound = played[(newest + ago + part) % played.count], arrives = filter[part]
            for k in 0...size {
                sum.re[k] += sound.re[k] * arrives.re[k] - sound.im[k] * arrives.im[k]
                sum.im[k] += sound.re[k] * arrives.im[k] + sound.im[k] * arrives.re[k]
            }
        }
        Self.mirror(&sum)
        fft.inverse(&sum.re, &sum.im)
        return (0..<size).map { heard[$0] - sum.re[size + $0] }
    }

    private func learn(from left: [Float], ago: Int) {
        let size = Self.block
        var error = Spectrum()
        for i in 0..<size { error.re[size + i] = left[i] }
        fft.forward(&error.re, &error.im)
        // Measured by how loud that moment was itself.
        var power = [Float](repeating: loudest * 3e-3 + 1e-4, count: size + 1)
        for part in 0..<Self.parts {
            let sound = played[(newest + ago + part) % played.count]
            for k in 0...size { power[k] += sound.re[k] * sound.re[k] + sound.im[k] * sound.im[k] }
        }
        for part in 0..<Self.parts {
            let sound = played[(newest + ago + part) % played.count]
            for k in 0...size {
                let step = Self.step / power[k]
                learning[part].re[k] += step * (sound.re[k] * error.re[k] + sound.im[k] * error.im[k])
                learning[part].im[k] += step * (sound.re[k] * error.im[k] - sound.im[k] * error.re[k])
            }
        }
        // Each part may only describe its own 16 ms. Tidied a few at a time.
        for _ in 0..<4 {
            tidied = (tidied + 1) % Self.parts
            var part = learning[tidied]
            Self.mirror(&part)
            fft.inverse(&part.re, &part.im)
            for i in 0..<size { part.re[size + i] = 0 }
            for i in 0..<2 * size { part.im[i] = 0 }
            fft.forward(&part.re, &part.im)
            learning[tidied] = part
        }
    }

    /// The upper half of a real signal's spectrum follows from the lower.
    private static func mirror(_ spectrum: inout Spectrum) {
        let count = spectrum.re.count
        for k in 1..<count / 2 {
            spectrum.re[count - k] = spectrum.re[k]
            spectrum.im[count - k] = -spectrum.im[k]
        }
        spectrum.im[0] = 0
        spectrum.im[count / 2] = 0
    }
}

/// A little of Buddy's voice always stays. This follows how much, so that anything clearly louder is somebody else.
struct Leftover {
    /// What stays of it, as a share.
    private var share: Float = 1
    /// How long it has had to find out, in blocks.
    private var tries = 0
    private var taken: Float = 0
    private var left: Float = 0

    /// One block of what Buddy plays, and of the microphone before and after. Returns how loud it is now, and how
    /// loud it may be with only Buddy talking.
    mutating func measure(playing: [Float], before: [Float], after: [Float]) -> (loudness: Float, allowed: Float) {
        var takenNow: Float = 0, leftNow: Float = 0
        if playing.contains(where: { abs($0) > 0.01 }) { tries += 1 }
        for index in after.indices {
            let echo = before[index] - after[index]
            takenNow += echo * echo
            leftNow += after[index] * after[index]
        }
        let size = Float(max(1, after.count))
        taken += 0.25 * (takenNow / size - taken)
        left += 0.25 * (leftNow / size - left)
        if taken > 1e-6 {
            // Quick to see that less is left, slow to believe that it's more: that may be you.
            let now = min((left / taken).squareRoot(), 1)
            share += (now - share) * (now < share ? 0.08 : 0.004)
        }
        // The first moments of an answer, before most of it is gone: too early to tell, for a second and a half at most.
        if tries > 0, tries < 94, share > 0.3 { return (left.squareRoot(), .infinity) }
        return (left.squareRoot(), 3 * share * taken.squareRoot())
    }
}

/// A plain radix-2 Fourier transform.
struct FFT {
    private let size: Int
    private let cosines: [Float]
    private let sines: [Float]
    private let order: [Int]

    init(size: Int) {
        self.size = size
        cosines = (0..<size / 2).map { Float(cos(2 * Double.pi * Double($0) / Double(size))) }
        sines = (0..<size / 2).map { Float(sin(2 * Double.pi * Double($0) / Double(size))) }
        let bits = size.trailingZeroBitCount
        order = (0..<size).map { index in (0..<bits).reduce(0) { $0 | ((index >> $1) & 1) << (bits - 1 - $1) } }
    }

    func forward(_ re: inout [Float], _ im: inout [Float]) { run(&re, &im, sign: -1) }

    func inverse(_ re: inout [Float], _ im: inout [Float]) {
        run(&re, &im, sign: 1)
        let scale = 1 / Float(size)
        for i in 0..<size {
            re[i] *= scale
            im[i] *= scale
        }
    }

    private func run(_ re: inout [Float], _ im: inout [Float], sign: Float) {
        re.withUnsafeMutableBufferPointer { re in
            im.withUnsafeMutableBufferPointer { im in
                for i in 0..<size where order[i] > i {
                    re.swapAt(i, order[i])
                    im.swapAt(i, order[i])
                }
                var half = 1
                while half < size {
                    let stride = size / (2 * half)
                    var start = 0
                    while start < size {
                        for offset in 0..<half {
                            let c = cosines[offset * stride], s = sign * sines[offset * stride]
                            let a = start + offset, b = a + half
                            let real = re[b] * c - im[b] * s, imaginary = re[b] * s + im[b] * c
                            re[b] = re[a] - real
                            im[b] = im[a] - imaginary
                            re[a] += real
                            im[a] += imaginary
                        }
                        start += 2 * half
                    }
                    half *= 2
                }
            }
        }
    }
}
