import AVFoundation
import Foundation
import Observation

@MainActor @Observable final class VoiceNoteService:NSObject,AVAudioRecorderDelegate,AVAudioPlayerDelegate {
    static let shared=VoiceNoteService()
    var recording=false
    var playing=false
    var duration=0.0
    var level=0.0
    var file:URL?
    var error:String?
    private var recorder:AVAudioRecorder?
    private var player:AVAudioPlayer?
    private var timer:Task<Void,Never>?
    private var onFinish:(()->Void)?
    /// The loudness over time, for the picture of the voice in the chat.
    private(set) var levels:[Double]=[]
    var waveform:[Double] {guard levels.count>60 else {return levels};return (0..<60).map{i in levels[(i*levels.count/60)..<max(i*levels.count/60+1,(i+1)*levels.count/60)].max() ?? 0}}
    /// The microphone is on its way. Counts every start and stop, so a late one never records on its own.
    private(set) var starting=false
    private var attempt=0
    private struct Ready:@unchecked Sendable {let recorder:AVAudioRecorder,url:URL}
    func record(limit:TimeInterval=60) async {
        EveningPlaylistService.shared.stop()
        if AVAudioApplication.shared.recordPermission != .granted {guard await AVAudioApplication.requestRecordPermission() else{error="Bitte Mikrofonzugriff erlauben.";return}}
        MomentVideoAudio.shared.stop();stop();error=nil
        attempt+=1;let mine=attempt;starting=true;duration=0;level=0;levels=[];file=nil
        do {
            // iOS needs a moment to switch the microphone on. The button is already there meanwhile.
            let ready=try await AudioSessionGate.prepare {
            let session=AVAudioSession.sharedInstance();try session.setCategory(.playAndRecord,mode:.default,options:[.defaultToSpeaker]);try? session.setAllowHapticsAndSystemSoundsDuringRecording(true);try session.setActive(true)
            let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".m4a")
            let recorder=try AVAudioRecorder(url:url,settings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:44100,AVNumberOfChannelsKey:1,AVEncoderBitRateKey:96000]);recorder.isMeteringEnabled=true
            guard recorder.record(forDuration:limit) else{throw MediaError.unreadable}
            return Ready(recorder:recorder,url:url)
            }
            guard mine==attempt else {ready.recorder.stop();try? FileManager.default.removeItem(at:ready.url);if !starting {AudioSessionGate.release()};return}
            starting=false;ready.recorder.delegate=self;recorder=ready.recorder;file=ready.url;recording=true
            timer=Task{[weak self] in while !Task.isCancelled {guard let self,let recorder=self.recorder else{return};self.duration=recorder.currentTime;recorder.updateMeters();self.level=max(0,min(1,pow(10,Double(recorder.averagePower(forChannel:0))/35)));self.levels.append(self.level);try? await Task.sleep(for:.milliseconds(80))}}
        }catch{if mine==attempt {starting=false;self.error=error.localizedDescription}}
    }
    func stopRecording(){attempt+=1;starting=false;if let recorder{duration=recorder.currentTime;recorder.stop()};recorder=nil;recording=false;timer?.cancel();timer=nil;if !EveningPlaylistService.shared.active && !MomentVideoAudio.shared.active {AudioSessionGate.release()}}
    func play(_ url:URL,volume:Double=1,onFinish:(()->Void)?=nil) throws {
        MomentVideoAudio.shared.stop();EveningPlaylistService.shared.stop();stop();let session=AVAudioSession.sharedInstance();try session.setCategory(.playback,mode:.default);AudioSessionGate.settle();try session.setActive(true)
        let player=try AVAudioPlayer(contentsOf:url);player.delegate=self;player.volume=Float(max(0.05,min(1,volume)))
        guard player.play() else{throw MediaError.unreadable};self.player=player;playing=true;self.onFinish=onFinish
    }
    func speak(_ text:String,volume:Double=1){MomentVideoAudio.shared.stop();EveningPlaylistService.shared.stop();SpeechPlayback.shared.speak(text,volume:Float(volume))}
    func stop(){stopRecording();player?.stop();player=nil;playing=false;onFinish=nil;SpeechPlayback.shared.stop();if !EveningPlaylistService.shared.active && !MomentVideoAudio.shared.active {AudioSessionGate.release()}}
    nonisolated func audioRecorderDidFinishRecording(_ recorder:AVAudioRecorder,successfully flag:Bool){let ended=ObjectIdentifier(recorder);Task{@MainActor [weak self] in guard let self,let current=self.recorder,ObjectIdentifier(current)==ended else{return};self.stopRecording()}}  // the news about an old recording must not end the next one
    nonisolated func audioPlayerDidFinishPlaying(_ player:AVAudioPlayer,successfully flag:Bool){Task{@MainActor [weak self] in guard let self,self.player === player else{return};let callback=self.onFinish;self.stop();callback?()}}
}
@MainActor final class SpeechPlayback:NSObject,AVSpeechSynthesizerDelegate {
    static let shared=SpeechPlayback();private let synthesizer=AVSpeechSynthesizer()
    func speak(_ text:String,volume:Float){AudioSessionGate.settle();let utterance=AVSpeechUtterance(string:text);utterance.voice=AVSpeechSynthesisVoice(language:"de-DE");utterance.volume=max(0.05,min(1,volume));synthesizer.speak(utterance)}
    func stop(){synthesizer.stopSpeaking(at:.immediate)}
}

