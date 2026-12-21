// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AudioToolbox
import CoreAudio
import Foundation
import os

/// Ultra-low-latency (< 3 ms) polyphonic real-time Core Audio mixer backed by
/// `kAudioUnitSubType_DefaultOutput`. Uses pre-allocated fixed voice slots with
/// zero allocations in the render callback, constant-power 3D stereo panning,
/// linear pitch interpolation, soft peak limiting and automatic 3-second idle
/// hibernation so idle CPU/battery usage is 0%.
final class TactileAudioMixer: @unchecked Sendable {
    private static let maxVoices = 32
    private static let idleHibernateFrames = Int(TactileAudioSupport.sampleRate * 3.0)

    /// Holds contiguous sample memory alive safely across bank switches.
    private final class PinnedBuffer {
        let storage: UnsafeMutableBufferPointer<Float>
        var baseAddress: UnsafePointer<Float> { UnsafePointer(storage.baseAddress!) }
        var count: Int { storage.count }

        init(samples: [Float]) {
            let count = max(1, samples.count)
            storage = UnsafeMutableBufferPointer<Float>.allocate(capacity: count)
            if samples.isEmpty {
                storage[0] = 0
            } else {
                _ = storage.initialize(from: samples)
            }
        }

        deinit {
            storage.deallocate()
        }
    }

    private struct VoiceSlot {
        var active: Bool = false
        var samples: UnsafePointer<Float>?
        var frameCount: Int = 0
        var position: Double = 0
        var pitchRate: Double = 1.0
        var leftGain: Float = 0
        var rightGain: Float = 0
        var age: UInt64 = 0
    }

    private final class CompiledBank {
        let id: String
        let defaultGain: Float
        let groupBuffers: [TactileAudioSupport.KeyGroup: [TactileAudioSupport.KeyPhase: [PinnedBuffer]]]
        let keyOverrides: [UInt16: [TactileAudioSupport.KeyPhase: [PinnedBuffer]]]
        let rowDownBuffers: [Int: PinnedBuffer]

        init(bank: TactileAudioSupport.SampleBank) {
            id = bank.id
            defaultGain = bank.defaultGain
            var gMap: [TactileAudioSupport.KeyGroup: [TactileAudioSupport.KeyPhase: [PinnedBuffer]]] = [:]
            for (group, phases) in bank.groupBuffers {
                var pMap: [TactileAudioSupport.KeyPhase: [PinnedBuffer]] = [:]
                for (phase, variants) in phases {
                    pMap[phase] = variants.map { PinnedBuffer(samples: $0) }
                }
                gMap[group] = pMap
            }
            groupBuffers = gMap

            var kMap: [UInt16: [TactileAudioSupport.KeyPhase: [PinnedBuffer]]] = [:]
            for (keyCode, phases) in bank.keyOverrides {
                var pMap: [TactileAudioSupport.KeyPhase: [PinnedBuffer]] = [:]
                for (phase, variants) in phases {
                    pMap[phase] = variants.map { PinnedBuffer(samples: $0) }
                }
                kMap[keyCode] = pMap
            }
            keyOverrides = kMap

            var rMap: [Int: PinnedBuffer] = [:]
            for (row, samples) in bank.rowDownBuffers {
                rMap[row] = PinnedBuffer(samples: samples)
            }
            rowDownBuffers = rMap
        }

        func resolve(keyCode: UInt16?,
                     group: TactileAudioSupport.KeyGroup,
                     phase: TactileAudioSupport.KeyPhase,
                     variationSeed: Int) -> PinnedBuffer? {
            if let keyCode, let list = keyOverrides[keyCode]?[phase], !list.isEmpty {
                return list[TactileAudioSupport.variantIndex(seed: variationSeed, count: list.count)]
            }
            if group == .alpha, phase == .down, let keyCode, !rowDownBuffers.isEmpty {
                let row = TactileAudioSupport.physicalRow(forKeyCode: keyCode)
                if let exactRow = rowDownBuffers[row] {
                    return exactRow
                }
            }
            if let list = groupBuffers[group]?[phase], !list.isEmpty {
                return list[TactileAudioSupport.variantIndex(seed: variationSeed, count: list.count)]
            }
            if let list = groupBuffers[.alpha]?[phase], !list.isEmpty {
                return list[TactileAudioSupport.variantIndex(seed: variationSeed, count: list.count)]
            }
            return nil
        }
    }

    private let controlQueue = DispatchQueue(label: "dev.aleramos.vorssaint-utils-intel.tactile-audio-ctrl",
                                             qos: .userInteractive)
    private let hibernateSource: DispatchSourceUserDataAdd
    private var voiceLock = os_unfair_lock_s()
    private let voices: UnsafeMutableBufferPointer<VoiceSlot>
    private var voiceAgeCounter: UInt64 = 0
    private var silentFrameCount: Int = 0
    private var hibernateRequested: Bool = false

    private var currentBank: CompiledBank?
    private var audioUnit: AudioComponentInstance?
    private var isUnitRunning = false
    private var outputDeviceListener: AudioObjectPropertyListenerBlock?
    private var sampleRateListener: AudioObjectPropertyListenerBlock?
    private var observedOutputDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var wakeObserver: NSObjectProtocol?
    private var triggerCounter: Int = 0

    init() {
        voices = UnsafeMutableBufferPointer<VoiceSlot>.allocate(capacity: Self.maxVoices)
        voices.initialize(repeating: VoiceSlot())
        hibernateSource = DispatchSource.makeUserDataAddSource(queue: controlQueue)
        hibernateSource.setEventHandler { [weak self] in
            guard let self else { return }
            os_unfair_lock_lock(&self.voiceLock)
            let stillSilent = self.hibernateRequested
            os_unfair_lock_unlock(&self.voiceLock)
            if stillSilent {
                self.stopAudioUnitRunning()
            }
        }
        hibernateSource.resume()
        installOutputDeviceObserver()
        installWakeObserver()
    }

    deinit {
        removeWakeObserver()
        removeOutputDeviceObserver()
        teardownAudioUnitSync()
        hibernateSource.cancel()
        voices.deinitialize()
        voices.deallocate()
    }

    func loadBank(_ bank: TactileAudioSupport.SampleBank) {
        let compiled = CompiledBank(bank: bank)
        controlQueue.sync {
            // Silence active voices before swapping raw buffer pointers so no
            // render callback can ever dereference freed memory.
            os_unfair_lock_lock(&voiceLock)
            for i in 0..<Self.maxVoices {
                voices[i].active = false
                voices[i].samples = nil
            }
            os_unfair_lock_unlock(&voiceLock)
            currentBank = compiled
        }
    }

    /// Triggers a single low-latency tactile sound immediately. Safe to call
    /// directly from the high-priority passive EventTap thread.
    func trigger(keyCode: UInt16?,
                 group: TactileAudioSupport.KeyGroup,
                 phase: TactileAudioSupport.KeyPhase,
                 volume: Float,
                 pan: Float,
                 spatialWidth: Float,
                 pitchJitter: Float) {
        guard volume.isFinite, volume > 0.001 else { return }

        controlQueue.async { [weak self] in
            guard let self, let bank = self.currentBank else { return }
            self.triggerCounter &+= 1
            guard let pinned = bank.resolve(keyCode: keyCode, group: group, phase: phase, variationSeed: self.triggerCounter) else {
                return
            }

            let safePan = TactileAudioSupport.clampedFinite(pan, min: -1, max: 1, fallback: 0)
            let safeWidth = TactileAudioSupport.clampedFinite(spatialWidth, min: 0, max: 1, fallback: 0)
            let gains = TactileAudioSupport.stereoGains(pan: safePan, spatialWidth: safeWidth)
            let safeDefaultGain = TactileAudioSupport.clampedFinite(bank.defaultGain, min: 0, max: 2.0, fallback: 1.0)
            let clampedGain = TactileAudioSupport.clampedFinite(volume * safeDefaultGain, min: 0, max: 1.5, fallback: 0)
            guard clampedGain > 0.001 else { return }

            // Subtle organic pitch + velocity micro-variation so real switch
            // recordings never feel mechanical or repetitive during bursts.
            let jitter = TactileAudioSupport.clampedFinite(pitchJitter, min: 0, max: 0.10, fallback: 0)
            let hash = UInt32(truncatingIfNeeded: self.triggerCounter &* 2654435761)
            let unit = (Float(hash & 0xFFFF) / 32767.5) - 1.0 // -1..+1
            let rate = TactileAudioSupport.clampedFinite(Double(1.0 + unit * jitter), min: 0.5, max: 2.0, fallback: 1.0)
            let velHash = UInt32(truncatingIfNeeded: (self.triggerCounter &+ 13) &* 2246822519)
            let velUnit = (Float(velHash & 0xFFFF) / 65535.0) // 0..1
            let organicGain = clampedGain * (0.91 + velUnit * 0.16)
            let leftGain = TactileAudioSupport.clampedFinite(gains.left * organicGain, min: 0, max: 2.5, fallback: 0)
            let rightGain = TactileAudioSupport.clampedFinite(gains.right * organicGain, min: 0, max: 2.5, fallback: 0)

            // Queue voice before waking Core Audio so the first render buffer
            // already contains the transient (eliminates first-buffer wake latency).
            os_unfair_lock_lock(&self.voiceLock)
            self.voiceAgeCounter &+= 1
            self.silentFrameCount = 0
            self.hibernateRequested = false

            // Pick first free slot, or steal the oldest playing voice.
            var targetIndex = 0
            var oldestAge = UInt64.max
            for i in 0..<Self.maxVoices {
                if !self.voices[i].active {
                    targetIndex = i
                    break
                }
                if self.voices[i].age < oldestAge {
                    oldestAge = self.voices[i].age
                    targetIndex = i
                }
            }

            self.voices[targetIndex] = VoiceSlot(
                active: true,
                samples: pinned.baseAddress,
                frameCount: pinned.count,
                position: 0,
                pitchRate: rate,
                leftGain: leftGain,
                rightGain: rightGain,
                age: self.voiceAgeCounter
            )
            os_unfair_lock_unlock(&self.voiceLock)

            if !self.isUnitRunning {
                self.ensureAudioUnitRunning()
            }
        }
    }

    func stop() {
        controlQueue.sync {
            os_unfair_lock_lock(&voiceLock)
            for i in 0..<Self.maxVoices {
                voices[i].active = false
                voices[i].samples = nil
            }
            os_unfair_lock_unlock(&voiceLock)
            stopAudioUnitRunning()
        }
    }

    // MARK: - Core Audio AudioUnit Setup & Hibernation

    private func ensureAudioUnitRunning() {
        if audioUnit == nil {
            createAudioUnit()
        }
        guard let unit = audioUnit, !isUnitRunning else { return }
        if AudioOutputUnitStart(unit) == noErr {
            isUnitRunning = true
            return
        }
        // Start failed (e.g. stale graph after device route or wake change):
        // tear down and recreate once before retrying.
        teardownAudioUnitSync()
        createAudioUnit()
        if let recreated = audioUnit, AudioOutputUnitStart(recreated) == noErr {
            isUnitRunning = true
        }
    }

    private func stopAudioUnitRunning() {
        guard let unit = audioUnit, isUnitRunning else { return }
        AudioOutputUnitStop(unit)
        isUnitRunning = false
    }

    private func teardownAudioUnitSync() {
        if let unit = audioUnit {
            if isUnitRunning {
                AudioOutputUnitStop(unit)
                isUnitRunning = false
            }
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
            audioUnit = nil
        }
    }

    private func createAudioUnit() {
        var desc = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_DefaultOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        guard let component = AudioComponentFindNext(nil, &desc) else { return }
        var instance: AudioComponentInstance?
        guard AudioComponentInstanceNew(component, &instance) == noErr, let unit = instance else { return }

        var format = AudioStreamBasicDescription(
            mSampleRate: TactileAudioSupport.sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: UInt32(MemoryLayout<Float>.size),
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(MemoryLayout<Float>.size),
            mChannelsPerFrame: 2,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        guard AudioUnitSetProperty(
            unit,
            kAudioUnitProperty_StreamFormat,
            kAudioUnitScope_Input,
            0,
            &format,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        ) == noErr else {
            AudioComponentInstanceDispose(unit)
            return
        }

        var callbackStruct = AURenderCallbackStruct(
            inputProc: Self.renderCallback,
            inputProcRefCon: Unmanaged.passUnretained(self).toOpaque()
        )
        guard AudioUnitSetProperty(
            unit,
            kAudioUnitProperty_SetRenderCallback,
            kAudioUnitScope_Input,
            0,
            &callbackStruct,
            UInt32(MemoryLayout<AURenderCallbackStruct>.size)
        ) == noErr else {
            AudioComponentInstanceDispose(unit)
            return
        }

        guard AudioUnitInitialize(unit) == noErr else {
            AudioComponentInstanceDispose(unit)
            return
        }
        audioUnit = unit
    }

    private static let renderCallback: AURenderCallback = {
        inRefCon, _, _, _, inNumberFrames, ioData in
        let mixer = Unmanaged<TactileAudioMixer>.fromOpaque(inRefCon).takeUnretainedValue()
        return mixer.render(frameCount: Int(inNumberFrames), ioData: ioData)
    }

    /// Real-time audio render callback: zero heap allocations, zero Swift ARC.
    private func render(frameCount: Int, ioData: UnsafeMutablePointer<AudioBufferList>?) -> OSStatus {
        guard frameCount > 0, let ioData else { return noErr }
        let bufferList = UnsafeMutableAudioBufferListPointer(ioData)
        let requiredBytes = frameCount * MemoryLayout<Float>.size
        guard bufferList.count >= 2,
              let leftRaw = bufferList[0].mData,
              let rightRaw = bufferList[1].mData,
              Int(bufferList[0].mDataByteSize) >= requiredBytes,
              Int(bufferList[1].mDataByteSize) >= requiredBytes else {
            return noErr
        }
        let leftOut = leftRaw.assumingMemoryBound(to: Float.self)
        let rightOut = rightRaw.assumingMemoryBound(to: Float.self)

        // Zero output buffers first
        for f in 0..<frameCount {
            leftOut[f] = 0
            rightOut[f] = 0
        }

        guard os_unfair_lock_trylock(&voiceLock) else {
            return noErr
        }

        var anyActive = false
        for i in 0..<Self.maxVoices {
            guard voices[i].active, let samples = voices[i].samples else { continue }
            let totalFrames = voices[i].frameCount
            var pos = voices[i].position
            let rate = voices[i].pitchRate
            let gainL = voices[i].leftGain
            let gainR = voices[i].rightGain

            guard totalFrames > 0,
                  pos.isFinite, pos >= 0,
                  rate.isFinite, rate > 0,
                  gainL.isFinite, gainR.isFinite else {
                voices[i].active = false
                continue
            }

            anyActive = true
            let totalFramesDouble = Double(totalFrames)
            for f in 0..<frameCount {
                if !(pos >= 0 && pos < totalFramesDouble) {
                    voices[i].active = false
                    break
                }
                let idx = Int(pos)
                let s0 = samples[idx]
                let s1 = (idx + 1 < totalFrames) ? samples[idx + 1] : 0
                let frac = Float(pos - Double(idx))
                let sample = s0 + (s1 - s0) * frac
                leftOut[f] += sample * gainL
                rightOut[f] += sample * gainR
                pos += rate
            }
            voices[i].position = pos
        }

        var shouldHibernate = false
        if anyActive {
            silentFrameCount = 0
        } else {
            silentFrameCount += frameCount
            if silentFrameCount >= Self.idleHibernateFrames && !hibernateRequested {
                hibernateRequested = true
                shouldHibernate = true
            }
        }
        os_unfair_lock_unlock(&voiceLock)

        // Peak-softening limiter to prevent clipping under rapid bursts
        if anyActive {
            for f in 0..<frameCount {
                leftOut[f] = TactileAudioSupport.softClip(leftOut[f])
                rightOut[f] = TactileAudioSupport.softClip(rightOut[f])
            }
        }

        if shouldHibernate {
            hibernateSource.add(data: 1)
        }

        return noErr
    }

    // MARK: - Default Audio Output Device, Sample Rate & Wake Observation

    private static let defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    private static let nominalSampleRateAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyNominalSampleRate,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    private func installOutputDeviceObserver() {
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.rebindDefaultOutputSampleRateListener()
            self.teardownAudioUnitSync()
        }
        var address = Self.defaultOutputAddress
        if AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            controlQueue,
            listener
        ) == noErr {
            outputDeviceListener = listener
        }
        controlQueue.async { [weak self] in
            self?.rebindDefaultOutputSampleRateListener()
        }
    }

    private func removeOutputDeviceObserver() {
        controlQueue.sync {
            removeSampleRateListenerLocked()
        }
        guard let listener = outputDeviceListener else { return }
        var address = Self.defaultOutputAddress
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            controlQueue,
            listener
        )
        outputDeviceListener = nil
    }

    private func rebindDefaultOutputSampleRateListener() {
        removeSampleRateListenerLocked()
        var address = Self.defaultOutputAddress
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        ) == noErr, deviceID != AudioObjectID(kAudioObjectUnknown) else {
            return
        }

        let srListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.teardownAudioUnitSync()
        }
        var srAddress = Self.nominalSampleRateAddress
        if AudioObjectAddPropertyListenerBlock(deviceID, &srAddress, controlQueue, srListener) == noErr {
            observedOutputDeviceID = deviceID
            sampleRateListener = srListener
        }
    }

    private func removeSampleRateListenerLocked() {
        guard let listener = sampleRateListener,
              observedOutputDeviceID != AudioObjectID(kAudioObjectUnknown) else {
            sampleRateListener = nil
            observedOutputDeviceID = AudioObjectID(kAudioObjectUnknown)
            return
        }
        var srAddress = Self.nominalSampleRateAddress
        AudioObjectRemovePropertyListenerBlock(observedOutputDeviceID, &srAddress, controlQueue, listener)
        sampleRateListener = nil
        observedOutputDeviceID = AudioObjectID(kAudioObjectUnknown)
    }

    private func installWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.controlQueue.async {
                guard let self else { return }
                self.rebindDefaultOutputSampleRateListener()
                self.teardownAudioUnitSync()
            }
        }
    }

    private func removeWakeObserver() {
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            wakeObserver = nil
        }
    }
}
